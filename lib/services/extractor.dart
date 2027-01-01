import 'dart:convert';
import 'dart:math';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as hp;

import '../models.dart';
import '../translate/quick_translator.dart';
import 'ad_block.dart' show siteOf;
import 'chapter_list.dart';
import 'genres.dart';
import 'text_cleaner.dart';

/// Bóc tách truyện từ HTML. Thuần Dart, không phụ thuộc mạng hay WebView.
class Extractor {
  static final _chapHref = RegExp(
    r'(?:chuong|chapter|chap|hoi)[-_/]?(\d+(?:[-_.]\d+)?)',
    caseSensitive: false,
  );
  static final _junk = RegExp(
    r'(?:^|[-_\s])(?:ads?|adsbygoogle|advert\w*|quang-?cao|banner|sponsor\w*|popup|modal|'
    r'social|share|comments?|binh-?luan|related|breadcrumbs?|report|rating|toolbar|'
    r'chapter-nav|navigation|pagination)(?:[-_\s\d]|$)',
    caseSensitive: false,
  );
  /// Khung của trình phát video quảng cáo.
  static final _player = RegExp(
    r'(?:^|[-_\s])(?:video-?js|vjs|jw-?player|jwplayer\w*|plyr|player|videos?|pre-?roll|out-?stream|in-?stream|vast|adv)(?:[-_\s\d]|$)',
    caseSensitive: false,
  );
  static final _nextText = RegExp(
    r'^[^\p{L}\p{N}]*(?:(?:đọc\s*)?chương\s*(?:sau|tiếp(?:\s*theo)?|kế(?:\s*tiếp)?|tới)|(?:trang\s*)?tiếp(?:\s*theo)?|sau|'
    r'next(?:\s*chap(?:ter)?)?|下一?[章节節话話回篇]|[后後]一章)(?:[^\p{L}\p{N}]*|\s*[:：].{0,60})$',
    caseSensitive: false,
    unicode: true,
  );
  static final _nextPart = RegExp(
    r'^[^\p{L}\p{N}]*(?:下一?[页頁]|trang\s*(?:sau|tiếp)|next\s*page)[^\p{L}\p{N}]*$',
    caseSensitive: false,
    unicode: true,
  );
  static final _lastPage = RegExp(r'^[^\p{L}\p{N}]*(?:尾[页頁]|末[页頁]|最[后後]一?[页頁]|trang cuối|cuối|last)[^\p{L}\p{N}]*$', caseSensitive: false, unicode: true);

  /// Chữ điều hướng, không bao giờ là tên chương.
  static final _navText = RegExp(
    r'^[^\p{L}\p{N}]{0,3}(?:(?:开始|開始|在线|在線|点击|點擊|立即|马上|继续|免费|全文)?(?:阅读|閱讀)(?:全文|本书)?|返回(?:.{0,8}(?:目录|目錄|列表))?|返回(?:首页|首頁|书页|書頁|顶部|頂部|本书|上一?[页頁])|[上下]一?[章页頁节節话話].*|首页|首頁|尾页|末页|目录|目錄|(?:查看|点击|全部|完整|所有|更多|展开|显示).{0,6}(?:章节|章節|目录|目錄).*|'
    r'加入(?:书架|書架|书签|書籤|收藏)|收藏(?:本[书書站])?|(?:投票)?推[荐薦](?:本[书書]|票)?|投推?[荐薦]?票(?:推[荐薦])?|(?:txt|电子书|電子書|全[文本集]|打包|章[节節])*下[载載].{0,6}|txt.*|报错.*|举报.*|登[录錄]|注[册冊]|书架|書架|(?:书|書)?[评評][论論](?:区|區)?|最新章[节節]|直[达達](?:底部|顶部|頂部)|倒序.{0,3}|正序.{0,3}|排序|更多|换源|[<>«»\s]+|đọc.*|xem.*)[^\p{L}\p{N}]{0,3}$',
    caseSensitive: false,
    unicode: true,
  );

  /// Dòng quảng cáo mà trang web chèn vào giữa truyện.
  static final _adLine = RegExp(
    r'(?:一秒记住|请记住本|手机用户请|最快更新|最新网址|本章未完|点击下一页|加入书签|无弹窗|一秒記住|請記住本|手機用戶請|最新網址|點擊下一頁|加入書籤|無彈窗|'
    r'请收藏本站|求推荐票|求月票|天才本站|read\s+at\s+|đọc (?:truyện )?(?:tại|trên) (?:web|trang))',
    caseSensitive: false,
    unicode: true,
  );
  /// Câu quảng cáo chèn vào cuối một đoạn truyện.
  static final _adSentence = RegExp(
    r'(?:本[书書站])?(?:更多|最新|最快)[^。！？\n]{0,12}章[节節][^。！？\n]{0,8}[请請](?:访问|訪問|登[录錄陆陸]|到|上)[^。！？\n]{0,40}[。！]?',
    unicode: true,
  );
  static final _locked = RegExp(
    r'(?:đăng nhập|mở khóa|mở khoá|mua chương|chương vip|nạp|登录后|登陆后|请登录|VIP章节|订阅|购买本章|unlock|log ?in|purchase)',
    caseSensitive: false,
    unicode: true,
  );
  static const _contentSelectors = [
    '#chapter-c',
    '.chapter-c',
    '#chapter-content',
    '.chapter-content',
    '#chr-content',
    '.chr-c',
    '#noidungtruyen',
    '.noidungtruyen',
    '#chaptercontent', '#htmlContent', '#booktxt', '#BookText', '#nr1', '.txtnav',
    '.read-content', '.showtxt', '.novelcontent', '#txt', '#nr',
    '#chapter-reading-content',
    '.reading-content',
    '.chapter-text',
    '.box-chap',
    '.content-chapter',
    '.truyen',
    '[itemprop="articleBody"]',
    '.entry-content',
    '#bookContentBody',
    '#content',
    '.article-content',
  ];
  static const _blocks = {
    'p', 'div', 'section', 'article', 'li', 'ul', 'ol', 'blockquote', 'tr', //
    'table', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'hr', 'pre', 'center',
  };

  /// Link dẫn tới mục lục đầy đủ khi trang giới thiệu chỉ liệt kê vài chương.
  static final _fullToc = RegExp(
    r'^[^\p{L}\p{N}]*(?:(?:xem\s*)?(?:tất cả|toàn bộ|đầy đủ|thêm)\s*(?:các\s*|danh sách\s*)?chương|(?:xem\s*)?danh sách chương|(?:xem\s*)?mục lục(?:\s*đầy đủ)?)[^\p{L}\p{N}]*$|'
    r'^[\s>»《》【】\[\]·|-]*(?:点击|點擊)?(?:查看|显示|顯示|展开|展開|浏览|瀏覽|进入|進入|返回|回)?(?:本书|本書|小说|小說|书籍|書籍)?(?:全部|完整|所有|更多|全)?(?:章节|章節|目录|目錄|书目)(?:目录|目錄|列表|大全)?\s*(?:[（(]\s*(?:共\s*)?\d+\s*章?\s*[)）])?[\s>»《》【】\[\]·|.…-]*$',
    caseSensitive: false,
    unicode: true,
  );
  static final _readNow = RegExp(r'^[^\p{L}\p{N}]{0,3}(?:(?:开始|開始|在线|在線|点击|點擊|立即|马上|免费)(?:阅读|閱讀)|(?:全文)?(?:阅读|閱讀)(?:全文)?)[^\p{L}\p{N}]{0,3}$', unicode: true);

  static bool isChapterLabel(String s) => ChapterNames.likely(s);
  static String _norm(String s) =>
      s.replaceAll(RegExp(r'[\s\u00a0\u200b\ufeff]+'), ' ').trim();

  static Uri? _resolve(Uri base, String? href) {
    if (href == null) return null;
    final h = href.trim();
    if (h.isEmpty || h.startsWith('#')) return null;
    try {
      final u = base.resolve(h);
      if (u.scheme != 'http' && u.scheme != 'https') return null;
      return u.removeFragment();
    } on FormatException {
      return null;
    }
  }

  static Uri _base(Document d, Uri page) =>
      _resolve(page, d.querySelector('base[href]')?.attributes['href']) ?? page;

  /// Cùng một web, kể cả khi chương nằm ở tên miền con khác.
  static bool _sameSite(Uri a, Uri b) => _host(a) == _host(b) || siteOf(a.host) == siteOf(b.host) && a.host.contains(RegExp('[a-z]'));

  static String _host(Uri u) => u.host.replaceFirst(RegExp(r'^(www|m)\.'), '');

  static String? _meta(Document d, String key) {
    final e =
        d.querySelector('meta[property="$key"]') ??
        d.querySelector('meta[name="$key"]');
    final v = _norm(e?.attributes['content'] ?? '');
    return v.isEmpty ? null : v;
  }

  // ---------------------------------------------------------------- Mục lục

  static NovelInfo novel(String html, String pageUrl) {
    final doc = hp.parse(html);
    final page = Uri.parse(pageUrl).removeFragment();
    final base = _base(doc, page);
    final links = _chapterLinks(doc, base, page);
    final (pages, at) = _tocPages(doc, base, page);

    return NovelInfo(
      title: _novelTitle(doc),
      author: _author(doc),
      genres: _genres(doc),
      description: _description(doc),
      coverUrl: _cover(doc, base),
      sourceUrl: page.toString(),
      chapters: _withLatest(doc, base, page, links),
      morePages: pages,
      tocIndex: at,
      fullToc: _fullTocUrl(doc, base, page, links.isEmpty),
      latest: _latestName(doc),
    );
  }

  /// Trang Trung thường ghi chương mới nhất trong thẻ meta (nhiều trang gõ nhầm "lastest").
  static String? _latestName(Document d) => _meta(d, 'og:novel:latest_chapter_name') ?? _meta(d, 'og:novel:lastest_chapter_name');

  static List<ChapterRef> _withLatest(Document d, Uri base, Uri page, List<ChapterRef> links) {
    final u = _resolve(base, _meta(d, 'og:novel:latest_chapter_url') ?? _meta(d, 'og:novel:lastest_chapter_url'));
    final name = _latestName(d);
    if (links.isEmpty || u == null || name == null || !_sameSite(u, page)) return links;
    final k = urlKey('$u');
    // Chỉ nhận khi cùng kiểu địa chỉ với các chương khác, kẻo thêm một địa chỉ khác của chương đã có.
    if (links.any((c) => urlKey(c.url) == k || ChapterNames.key(c.title) == ChapterNames.key(name)) || _dir(u) != _dir(Uri.parse(links.last.url))) return links;
    return [...links, ChapterRef(name, '$u', side: true)];
  }

  static final _notCover = RegExp(r'logo|favicon|banner|avatar|qr|no[-_]?(cover|image|img)|default|placeholder|loading|blank|\.svg', caseSensitive: false);

  /// Ảnh bìa: ảnh chia sẻ của trang, rồi tới ảnh trong khung thông tin truyện.
  static String? _cover(Document d, Uri base) {
    String? use(String? v) {
      if (v == null || v.trim().isEmpty || v.startsWith('data:') || _notCover.hasMatch(v)) return null;
      final u = _resolve(base, v.trim());
      return u != null && u.scheme.startsWith('http') ? '$u' : null;
    }

    String? img(Element? e) {
      if (e == null) return null;
      // Ảnh tải chậm để địa chỉ thật ở thuộc tính data-*.
      for (final a in const ['data-src', 'data-original', 'data-lazy-src', 'data-lazy', '_src', 'src']) {
        final u = use(e.attributes[a]);
        if (u != null) return u;
      }
      return null;
    }

    for (final k in const ['og:image', 'twitter:image']) {
      final u = use(_meta(d, k));
      if (u != null) return u;
    }
    for (final s in const [
      '[itemprop="image"]', '#fmimg img', '.book-img img', '.bookimg img', '.bookimg2 img', '.book-cover img', '.novel-cover img', //
      '.cover img', 'img.cover', '.cover-info img', '.book img', '.books img', '.book-info img', '.bookinfo img', '.info img', '.pic img', '.thumb img', '.poster img',
    ]) {
      for (final e in d.querySelectorAll(s).take(3)) {
        final u = e.localName == 'meta' ? use(e.attributes['content']) : img(e);
        if (u != null) return u;
      }
    }
    final t = _novelTitle(d);
    for (final e in d.querySelectorAll('img[alt]')) {
      if (t.length > 1 && _norm(e.attributes['alt']!).contains(t)) {
        final u = img(e);
        if (u != null) return u;
      }
    }
    return null;
  }

  static String _novelTitle(Document d) {
    final named = _meta(d, 'og:novel:book_name');
    if (named != null) return named;
    for (final s in ['h1', 'h3.title', '.book-title', '[itemprop="name"]']) {
      final t = _norm(d.querySelector(s)?.text ?? '');
      if (t.length > 1 && t.length < 150) return t;
    }
    final raw =
        _meta(d, 'og:title') ?? _norm(d.querySelector('title')?.text ?? '');
    final cut = raw.split(RegExp(r'\s+[|–]\s+|\s+-\s+')).first.trim();
    return cut.isEmpty ? 'Truyện chưa đặt tên' : cut;
  }

  static List<String> _genres(Document d) {
    final out = <String>{};
    void add(String t) {
      final g = _norm(t).replaceAll('|', ' ');
      if (g.length > 1 && g.length < 24 && !Genres.junk(g)) out.add(g);
    }

    final m = _meta(d, 'og:novel:category') ?? _meta(d, 'book:genre');
    if (m != null) m.split(RegExp(m.runes.any(QuickTranslator.isHan) ? r'[,，、/| ]+' : r'[,，、/|]+')).forEach(add);
    _labelled(d).forEach(add);
    for (final j in d.querySelectorAll('script[type="application/ld+json"]')) {
      final g = RegExp(r'"genre"\s*:\s*(\[[^\]]*\]|"[^"]*")').firstMatch(j.text)?[1];
      if (g == null) continue;
      try {
        final v = jsonDecode(g);
        for (final x in v is List ? v : '$v'.split(',')) {
          add('$x');
        }
      } on FormatException {
        continue;
      }
    }
    // Đường dẫn đầu trang và link thẻ: chỉ nhận chữ chắc chắn là thể loại.
    for (final a in d.querySelectorAll('.breadcrumb a,.breadcrumbs a,.crumbs a,.con_top a,.path a,.bread a,[class*="genre"] a,[class*="tag"] a,a[href*="/tag"],a[href*="genre="],a[href*="/sort/"],a[href*="/class/"],a[href*="/fenlei/"]').take(60)) {
      if (Genres.known(a.text) && (a.parent?.querySelectorAll('a').length ?? 0) <= 12) add(a.text);
    }
    for (final a in d.querySelectorAll(
      '[itemprop="genre"],a[href*="the-loai/"],a[href*="/genre/"],a[href*="/category/"]',
    )) {
      // Menu thể loại của cả trang có hàng chục mục, không phải của truyện.
      if (a.parent != null && a.parent!.querySelectorAll('a').length > 8) continue;
      var p = a.parent;
      var menu = false;
      while (p != null && !menu) {
        menu = const {'nav', 'header', 'footer', 'li'}.contains(p.localName) ||
            RegExp('menu|dropdown|nav').hasMatch(p.className);
        p = p.parent;
      }
      final t = _norm(a.text);
      if (!menu) add(t);
    }
    final seen = <String>{};
    return out.where((g) => seen.add(Genres.tidy([g]).firstOrNull ?? g)).take(8).toList();
  }

  static final _genreLabel = RegExp(r'^\W*(?:thể loại(?: truyện)?|genres?|tags?|nhãn|小说类型|小說類型|作品类型|作品分类|类别|類別|分类|分類|类型|類型|标签|標籤|题材|題材)\s*[:：]\s*', caseSensitive: false, unicode: true);

  /// "Thể loại: Tiên hiệp, Trọng sinh", "类别：玄幻小说" trong khung thông tin truyện.
  static Iterable<String> _labelled(Document d) sync* {
    for (final e in d.querySelectorAll('p,span,div,li,td,th,dt,dd,b,strong,label,h3,h4')) {
      final t = _norm(e.text);
      if (t.length > 160) continue;
      final m = _genreLabel.firstMatch(t);
      if (m == null) continue;
      var box = e;
      var rest = t.substring(m.end);
      if (rest.isEmpty) {
        // Nhãn đứng riêng, giá trị nằm ở phần tử kế bên.
        final next = e.nextElementSibling ?? e.parent;
        if (next == null) continue;
        box = next;
        rest = _norm(next.text).replaceFirst(_genreLabel, '');
        if (rest.length > 160) continue;
      }
      final links = box.querySelectorAll('a').map((a) => _norm(a.text)).where((x) => x.isNotEmpty).toList();
      if (links.isNotEmpty && links.length <= 15) {
        yield* links;
      } else if (rest.runes.any(QuickTranslator.isHan)) {
        // "类别：玄幻 作者：…": chỉ lấy tới khoảng trắng đầu tiên.
        yield* rest.split(RegExp(r'\s')).first.split(RegExp('[,，、/]'));
      } else {
        yield* rest.split(RegExp(r'\s*[,，;/•·|]\s*|\s+-\s+'));
      }
      return;
    }
  }

  static String _author(Document d) {
    final named = _meta(d, 'og:novel:author');
    if (named != null) return named;
    for (final s in [
      '[itemprop="author"]',
      'a[href*="tac-gia"]',
      'a[href*="/author/"]',
      '.author',
    ]) {
      final t = _norm(
        d.querySelector(s)?.text ?? '',
      ).replaceFirst(RegExp(r'^tác giả\s*:?\s*', caseSensitive: false), '');
      if (t.isNotEmpty && t.length < 80) return t;
    }
    final body = _norm(d.body?.text ?? '');
    final m =
        RegExp(r'作\s*者\s*[:：]\s*((?:(?!第[\d一二三四五六七八九十]+章)[^\s|,，/]){1,20})').firstMatch(body) ??
        RegExp(
          r'tác giả\s*[:：]\s*([^\s|,/]{2,20}(?: [^\s|,/:]{1,12}){0,3})',
          caseSensitive: false,
          unicode: true,
        ).firstMatch(body);
    return m?.group(1) ?? '';
  }

  static String _description(Document d) {
    for (final s in [
      '[itemprop="description"]',
      '.desc-text',
      '.summary__content',
    ]) {
      final e = d.querySelector(s);
      if (e == null || e.localName == 'meta') continue;
      final t = _toText(e);
      if (t.length > 40) return t;
    }
    return _meta(d, 'og:description') ?? _meta(d, 'description') ?? '';
  }

  static double? _number(String text, Uri url) {
    final n = ChapterNames.number(text);
    // Trang Trung: số trong địa chỉ thường là mã truyện hay mã chương, không phải số thứ tự.
    if (n != null || text.runes.any(QuickTranslator.isHan)) return n;
    return _hrefNumber(url.toString());
  }

  /// Chỗ ghi số chương trong địa chỉ: .../chuong-12-ten-chuong. Bỏ qua /chapter/{mã truyện}/{mã chương}.
  static Match? _hrefMatch(String href) {
    final m = _chapHref.allMatches(href).lastOrNull;
    return m == null || RegExp(r'^(?:[^/\d]|-)[^/]*/?$|^/?$').hasMatch(href.substring(m.end)) ? m : null;
  }

  static double? _hrefNumber(String href) {
    final h = _hrefMatch(href)?.group(1);
    return h == null ? null : double.tryParse(h.replaceAll(RegExp('[-_]'), '.'));
  }

  static final _indexPage = RegExp(r'^(?:index|all|ml|mulu|list|dir|catalog(?:ue)?|chapters?|menu|toc|txt|down(?:load)?|end|last(?:chapter)?)(?:_\d+)?(?:\.\w+)?$', caseSensitive: false);

  static String _path(Uri u) => u.path.replaceFirst(RegExp(r'/+$'), '');

  /// Thư mục chứa trang; địa chỉ dạng ?bid=7&cid=12 thì gộp theo tên tham số.
  static String _dir(Uri u) {
    final p = _path(u);
    if (u.hasQuery && RegExp(r'\d').hasMatch(u.query)) return '${u.origin}$p?${(u.queryParametersAll.keys.toList()..sort()).join('&')}';
    return '${u.origin}${p.substring(0, p.lastIndexOf('/') + 1)}';
  }

  static String _name(Uri u) => u.hasQuery && RegExp(r'\d').hasMatch(u.query) ? u.query : _path(u).split('/').last;
  static String _ext(Uri u) => RegExp(r'\.\w+$').firstMatch(_path(u))?[0] ?? (u.path.endsWith('/') ? '/' : '');

  static final _latestHead = RegExp(r'最新|最近|更新|mới|latest|recent', caseSensitive: false);
  static final _mainHead = RegExp(r'正文|目录|目錄|全部|所有|列表|danh sách|mục lục|tất cả', caseSensitive: false);

  static List<ChapterRef> _chapterLinks(Document doc, Uri base, Uri page) {
    final all = <_Link>[];
    final heads = <String>[''];
    final top = _path(page);
    void walk(Node n) {
      if (n is! Element) return;
      if (n.localName == 'a') {
        final u = _resolve(base, n.attributes['href']);
        if (u == null || !_sameSite(u, page) || u == page) return;
        final text = _norm(n.text), attr = _norm(n.attributes['title'] ?? '');
        final label = !ChapterNames.sure(text) && ChapterNames.sure(attr) ? attr : text;
        all.add(_Link(u, label, heads.length - 1));
        return;
      }
      final h = RegExp(r'^(?:dt|h[1-6]|strong|b|p|div|span|th|li|td)$').hasMatch(n.localName!);
      if (h && n.text.length < 60) {
        final t = _norm(n.text);
        final big = n.localName == 'dt' || n.localName!.startsWith('h');
        if (t.isNotEmpty && !n.querySelectorAll('a').any((a) => ChapterNames.likely(_norm(a.text))) && (big || (_latestHead.hasMatch(t) || _mainHead.hasMatch(t)) && !ChapterNames.likely(t))) heads.add(t);
      }
      n.nodes.forEach(walk);
    }

    if (doc.body != null) walk(doc.body!);

    // Link cùng thư mục thuộc cùng một truyện.
    final groups = <String, List<_Link>>{};
    for (final l in all) {
      final href = '${l.url}', hm = _hrefMatch(href);
      l.sure = ChapterNames.sure(l.label) || hm != null;
      (groups[hm != null ? href.substring(0, hm.start) : _dir(l.url)] ??= []).add(l);
    }
    int score(List<_Link> g) => {for (final l in g) if (l.sure) l.url}.length;
    final real = {for (final e in groups.entries) if (score(e.value) > 0) e.key: e.value};

    // Bỏ link chương của truyện khác (cột "mới cập nhật", "đề cử"...).
    List<MapEntry<String, List<_Link>>> mine(Map<String, List<_Link>> from) {
      for (final part in page.pathSegments.reversed) {
        final slug = part.replaceFirst(RegExp(r'\.\w+$'), '');
        if (slug.length < 2 && !RegExp(r'\d').hasMatch(slug) || _indexPage.hasMatch(part)) continue;
        for (final k in ['/$slug/', '/$slug-', '/${slug}_']) {
          final own = from.entries.where((e) => e.key.contains(k)).toList();
          if (own.isNotEmpty) return own;
        }
        if (!RegExp(r'\d').hasMatch(slug)) break;
      }
      return const [];
    }

    bool nav(_Link l) => l.label.isEmpty || _navText.hasMatch(l.label) || _lastPage.hasMatch(l.label);
    final digit = RegExp(r'\d');
    bool numbered(_Link l) => digit.hasMatch(_name(l.url)) && !_indexPage.hasMatch(_name(l.url)) && !_pageNo.hasMatch('${l.url}') && !nav(l);
    var own = mine(real);
    if (own.isEmpty && real.isNotEmpty) own = [real.entries.reduce((a, b) => score(b.value) > score(a.value) ? b : a)];
    // Tên chương viết kiểu lạ: cần một danh sách đủ dài nằm đúng trong thư mục của truyện.
    final most = own.fold(0, (m, e) => max(m, score(e.value)));
    final odd = mine({for (final e in groups.entries) if ({for (final l in e.value) if (numbered(l)) l.url}.length >= max(5, most * 2)) e.key: e.value})
        .where((e) => !top.startsWith(_path(Uri.parse(e.key))) || e.key == _dir(page.replace(path: '$top/x')))
        .toList();
    if (odd.isNotEmpty && own.every((e) => odd.every((o) => o.key != e.key))) own = odd;
    if (own.isEmpty) return const [];

    final picked = <_Link>[];
    for (final g in own) {
      final n = score(g.value);
      final ext = <String, int>{};
      for (final l in g.value) {
        if (l.sure || n == 0 && numbered(l)) ext[_ext(l.url)] = (ext[_ext(l.url)] ?? 0) + 1;
      }
      for (final l in g.value) {
        // Chương không ghi số (番外, 请假条…) nằm lẫn trong danh sách, cùng kiểu địa chỉ.
        if (l.sure || (n >= 3 || n == 0 || ChapterNames.likely(l.label)) && ext.containsKey(_ext(l.url)) && numbered(l)) picked.add(l);
      }
    }

    // Một địa chỉ có thể xuất hiện vài lần ("开始阅读", khối mới nhất, danh sách chính): lấy tên đầy đủ nhất.
    final best = <String, String>{};
    for (final l in picked) {
      final k = '${l.url}', old = best[k];
      if (nav(l) && old != null) continue;
      final a = ChapterNames.sure(l.label), b = old != null && ChapterNames.sure(old);
      if (old == null || _navText.hasMatch(old) || a && !b || a == b && l.label.length > old.length) best[k] = l.label;
    }
    final order = {for (final l in all) l: all.indexOf(l)};
    picked.sort((a, b) => order[a]!.compareTo(order[b]!));

    // Khối "chương mới nhất": có tiêu đề riêng và trang còn danh sách khác.
    final runs = {for (final l in picked) l.run};
    final side = {for (final r in runs) if (_latestHead.hasMatch(heads[r]) && !_mainHead.hasMatch(heads[r])) r};
    if (runs.length > 1 && side.isEmpty && _latestHead.hasMatch(heads[runs.first])) side.add(runs.first);
    if (side.length == runs.length) side.clear();

    final seen = <String>{};
    final items = <(double?, ChapterRef)>[];
    // Đi từ cuối lên để lần xuất hiện sau cùng (danh sách chính) quyết định vị trí.
    for (final l in picked.reversed) {
      final url = '${l.url}';
      if (!seen.add(l.run < 0 || side.contains(l.run) ? 's$url' : url)) continue;
      final label = best[url]!;
      final n = _number(label, l.url);
      final named = label.isNotEmpty && !_navText.hasMatch(label) && (ChapterNames.sure(label) || n == null || label.runes.any(QuickTranslator.isHan));
      final title = named ? label : (n == null ? 'Chương' : 'Chương ${n == n.roundToDouble() ? n.toInt() : n}');
      items.add((n, ChapterRef(title, url, side: side.contains(l.run))));
    }
    return ChapterNames.arrange(items.reversed.toList());
  }

  static List<ChapterRef> sortChapters(List<(double?, ChapterRef)> items) => ChapterNames.arrange(items);

  /// Gộp nhiều trang mục lục rồi sắp lại toàn bộ.
  static List<ChapterRef> mergeChapters(Iterable<List<ChapterRef>> pages) {
    final main = <String>{}, side = <String>{};
    final all = <(double?, ChapterRef)>[];
    for (final p in pages) {
      for (final c in p) {
        if ((c.side ? side : main).add(urlKey(c.url))) all.add((_number(c.title, Uri.parse(c.url)), c));
      }
    }
    all.removeWhere((e) => e.$2.side && main.contains(urlKey(e.$2.url)));
    return sortChapters(all);
  }

  /// Khoá so sánh địa chỉ: bỏ khác biệt http/https, www, dấu / cuối và chữ hoa.
  static String urlKey(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    final path = u.path.replaceFirst(RegExp(r'/+$'), '');
    return '${_host(u)}${u.hasPort ? ':${u.port}' : ''}$path${u.hasQuery ? '?${u.query}' : ''}'.toLowerCase();
  }

  /// Số chương theo tên hoặc theo địa chỉ; null nếu không đánh số.
  static double? chapterNumber(String title, String url) {
    final u = Uri.tryParse(url);
    return u == null ? null : _number(title, u);
  }

  /// Đoán địa chỉ chương kế khi trang không có nút "chương sau" đọc được:
  /// .../chuong-12 → .../chuong-13. Chỉ dùng khi sau số không còn tên chương.
  static String? guessNext(String url) {
    final m = RegExp(r'^(.*(?:chuong|chapter|chap|hoi)[-_/]?)(\d+)(/?|\.html?)$', caseSensitive: false).firstMatch(url);
    if (m == null) return null;
    final next = '${int.parse(m[2]!) + 1}'.padLeft(m[2]!.length, '0');
    return '${m[1]}$next${m[3]}';
  }

  static String? _fullTocUrl(Document doc, Uri base, Uri page, bool empty) {
    String? read;
    for (final a in doc.querySelectorAll('a[href]')) {
      final t = _norm(a.text);
      final full = _fullToc.hasMatch(t);
      if (!full && !(empty && read == null && _readNow.hasMatch(t))) continue;
      final u = _resolve(base, a.attributes['href']);
      if (u == null || !_sameSite(u, page) || u == page || u.path.length < 2) continue;
      if (full) return u.toString();
      read = u.toString();
    }
    return read;
  }

  /// Link về mục lục trên trang đọc chương.
  static String? tocLink(String html, String url) {
    final page = Uri.parse(url), doc = hp.parse(html), base = _base(doc, page);
    final u = _fullTocUrl(doc, base, page, false);
    if (u != null) return u;
    // Nút chương sau của chương cuối, hoặc đường dẫn trên đầu trang, thường trỏ về trang truyện.
    for (final a in doc.querySelectorAll('a[href]')) {
      final t = _resolve(base, a.attributes['href']);
      if (t != null && _sameSite(t, page) && _path(t).length > 1 && t != page && '${page.origin}${page.path}'.startsWith('${t.origin}${_path(t)}/')) return '$t';
    }
    return null;
  }

  static final _pageNo = RegExp(
    r'(?:trang[-/]|page[-/]|[?&](?:page|trang|p)=)(\d+)',
    caseSensitive: false,
  );

  static int? pageNumber(String url) => int.tryParse(_pageNo.allMatches(url).lastOrNull?.group(1) ?? '');

  /// Các trang mục lục còn lại, và vị trí của trang này giữa chúng.
  static (List<String>, int) _tocPages(Document doc, Uri base, Uri page) {
    // Kiểu trang Trung Quốc: chọn trang mục lục bằng <select>.
    final options = <String>{};
    for (final o in doc.querySelectorAll('select option[value]')) {
      final u = _resolve(base, o.attributes['value']);
      if (u != null && _sameSite(u, page) && RegExp(r'[章页頁]|chương|trang|^\W*\d+\s*[-–—~～至到]\s*\d+', caseSensitive: false).hasMatch(o.text)) {
        options.add(u.toString());
      }
    }
    if (options.length > 1) {
      final list = options.toList(), me = urlKey('$page');
      final at = list.indexWhere((u) => urlKey(u) == me);
      if (at >= 0) list.removeAt(at);
      return (list.take(2000).toList(), max(0, at));
    }
    final (pages, at) = _pagedByNumber(doc, base, page);
    return pages.isNotEmpty ? (pages, at) : (_pagedByButton(doc, base, page), 0);
  }

  /// Số đứng cuối địa chỉ: /12_3/, /12/3.html, index_3.html.
  static final _endNo = RegExp(r'(\d+)(?=/?$|\.\w+$)');

  /// Nút 下一页, 尾页 hoặc dãy số trang mà địa chỉ không ghi chữ "page".
  static List<String> _pagedByButton(Document doc, Uri base, Uri page) {
    Uri? next, last;
    var lastNo = 0;
    for (final a in doc.querySelectorAll('a[href]')) {
      final t = _norm(a.text);
      final u = _resolve(base, a.attributes['href']);
      if (u == null || u == page || !_sameSite(u, page)) continue;
      if (next == null && _nextPart.hasMatch(t)) next = u;
      if (_lastPage.hasMatch(t)) last = u;
      final k = int.tryParse(RegExp(r'^[\[(第\s]*(\d{1,4})[\])页頁\s]*$').firstMatch(t)?[1] ?? '');
      if (k == null || k < 2 || k <= lastNo || _endNo.firstMatch('$u')?[1] != '$k') continue;
      Element? p = a.parent;
      for (var i = 0; i < 3 && p != null; i++, p = p.parent) {
        if (!RegExp('page|pagination|fenye|listpage', caseSensitive: false).hasMatch('${p.id} ${p.className}')) continue;
        lastNo = k;
        last ??= u;
        if ((int.tryParse(_endNo.firstMatch('$last')?[1] ?? '') ?? 0) < k) last = u;
        break;
      }
    }
    final end = last == null ? null : _endNo.firstMatch('$last');
    final no = int.tryParse(end?[1] ?? '');
    if (end != null && no != null && no >= 2 && no <= 2000) {
      String at(int i) => '$last'.replaceRange(end.start, end.start + end[1]!.length, '$i');
      // Trang kế phải đúng là trang số 2 theo cùng khuôn, không thì chỉ lần theo nút.
      final mine = int.tryParse(_endNo.firstMatch('$page')?[1] ?? '');
      final here = mine != null && at(mine) == '$page' ? mine : 1;
      if (next == null || at(here + 1) == '$next') return [for (var i = here + 1; i <= no; i++) at(i)];
    }
    return next == null ? const [] : ['$next'];
  }

  static (List<String>, int) _pagedByNumber(Document doc, Uri base, Uri page) {
    final self = page.toString();
    final root = self
        .replaceFirst(_pageNo, '')
        .replaceFirst(RegExp(r'\.html?$'), '')
        .replaceFirst(RegExp(r'[/?&]+$'), '');
    var last = 0;
    String? sample;
    for (final a in doc.querySelectorAll('a[href]')) {
      final u = _resolve(base, a.attributes['href'])?.toString();
      if (u == null || !u.startsWith(root)) continue;
      // Loại /truyen-khac... khi root chỉ là tiền tố ngẫu nhiên.
      if (u.length > root.length && !'/?&.'.contains(u[root.length])) continue;
      final m = _pageNo.allMatches(u).lastOrNull;
      final n = int.tryParse(m?.group(1) ?? '');
      if (n == null || n <= last) continue;
      last = n;
      sample = u;
    }
    if (sample == null || last < 2) return (const [], 0);
    final m = _pageNo.allMatches(sample).last;
    final cur =
        int.tryParse(_pageNo.allMatches(self).lastOrNull?.group(1) ?? '') ?? 1;
    final digits = m.group(1)!.length;
    return ([
      for (var i = 1; i <= min(last, 2000); i++)
        if (i != cur) sample.replaceRange(m.end - digits, m.end, '$i'),
    ], cur - 1);
  }

  // --------------------------------------------------------------- Nội dung

  static ChapterContent chapter(
    String html,
    String pageUrl, {
    String? selector,
    int minScore = 200,
    bool first = true,
  }) {
    final doc = hp.parse(html);
    final page = Uri.parse(pageUrl);
    final base = _base(doc, page);
    final part = _partUrl(doc, base, page, first);
    final next = _nextUrl(doc, base, page);
    final title = _chapterTitle(doc);
    final whole = _norm(doc.body?.text ?? '');

    for (final e in doc.querySelectorAll(
      'script,style,noscript,iframe,ins,form,button,nav,header,footer,aside,'
      'select,svg,template,video,audio,object,embed,canvas,dialog,textarea,input',
    )) {
      e.remove();
    }

    Element? best;
    if (selector != null && selector.trim().isNotEmpty) {
      best = doc.querySelector(selector.trim());
    } else {
      for (final s in _contentSelectors) {
        for (final e in doc.querySelectorAll(s)) {
          if (_score(e) >= minScore && (best == null || _score(e) > _score(best))) {
            best = e;
          }
        }
        if (best != null) break;
      }
      best ??= _densest(doc);
    }
    if (best == null) {
      return ChapterContent(
        title: title,
        text: '',
        nextUrl: next,
        nextPart: part,
        looksLocked: _locked.hasMatch(whole),
      );
    }
    _strip(best);
    var text = TextCleaner.clean(_toText(best));
    // Bỏ dòng đầu nếu lặp lại tên chương.
    final nl = text.indexOf('\n');
    if (nl > 0 && text.substring(0, nl).toLowerCase() == title.toLowerCase()) {
      text = text.substring(nl + 1);
    }
    return ChapterContent(
      title: title,
      text: text,
      nextUrl: next,
      nextPart: part,
      looksLocked: text.length < 300 && _locked.hasMatch(text),
    );
  }

  static String _chapterTitle(Document d) {
    for (final e in d.querySelectorAll('.chapter-title,.chr-title,h1,h2,h3')) {
      final t = _norm(e.text);
      if (t.length < 200 && ChapterNames.sure(t)) return t;
    }
    final raw = _norm(d.querySelector('title')?.text ?? '');
    for (final part in raw.split(RegExp(r'\s+[-|–]\s+'))) {
      if (ChapterNames.sure(part)) return part.trim();
    }
    final h = _norm(d.querySelector('h1')?.text ?? '');
    return h.isNotEmpty ? h : (raw.isEmpty ? 'Chương' : raw);
  }

  static String? _nextUrl(Document d, Uri base, Uri page) {
    final cand = [
      ...d.querySelectorAll('a[rel~="next"],link[rel~="next"]'),
      ...d.querySelectorAll('a#next_chap,a#next-chap,a#nextChap,a#next_url,a#linkNext,a.next-chap,a.next-chapter,a.next_page'),
      ...d
          .querySelectorAll('a[href]')
          .where(
            (a) =>
                _nextText.hasMatch(_norm(a.text)) ||
                _nextText.hasMatch(_norm(a.attributes['title'] ?? '')) ||
                _nextText.hasMatch(_norm(a.attributes['aria-label'] ?? '')),
          ),
    ];
    for (final a in cand) {
      final u = _resolve(base, a.attributes['href']);
      if (u != null &&
          _sameSite(u, page) &&
          u != page.removeFragment() &&
          (_hrefMatch(u.toString()) != null || _sibling(u, page))) {
        return u.toString();
      }
    }
    // Nút bấm chuyển trang bằng JavaScript: onclick="location.href='...'".
    for (final e in d.querySelectorAll('[onclick]')) {
      if (!_nextText.hasMatch(_norm(e.text))) continue;
      final u = _resolve(base, RegExp('''location[^'"]*['"]([^'"]+)['"]''').firstMatch(e.attributes['onclick']!)?.group(1));
      if (u != null && _host(u) == _host(page) && u != page.removeFragment()) return u.toString();
    }
    // Địa chỉ chương sau ghi trong đoạn mã: var nextpage = "/12/346.html".
    for (final e in d.querySelectorAll('script')) {
      for (final m in _scriptNext.allMatches(e.text)) {
        final u = _resolve(base, m[1]!.replaceAll(r'\/', '/').replaceAll('&amp;', '&'));
        if (u != null && _sameSite(u, page) && u != page.removeFragment() && (_hrefMatch('$u') != null || _sibling(u, page))) return '$u';
      }
    }
    return null;
  }

  static final _scriptNext = RegExp('''(?:next_?-?(?:page|url|chapter|chap|link|href)?(?:_?url)?|url_?next)["']?\\s*[:=]\\s*["']([^"'<>\\s]+)["']''', caseSensitive: false);

  /// Cùng thư mục, tên file có số: /book/12/345.html → /book/12/346.html.
  static bool _sibling(Uri a, Uri b) => _dir(a) == _dir(b) && _name(a).contains(RegExp(r'\d')) && !_indexPage.hasMatch(_name(a));

  /// Phần tiếp theo của cùng một chương: 345.html → 345_2.html.
  /// [first] là trang mở đầu chương: 12_57.html khi đó là chương 57, phần sau phải là 12_57_2.html.
  static String? _partUrl(Document d, Uri base, Uri page, bool first) {
    String whole(Uri u) => _path(u).replaceFirst(RegExp(r'\.\w+$'), '');
    final own = first && !RegExp(r'[_-]1$').hasMatch(whole(page)) ? whole(page) : null;
    String stem(Uri u) => u.path
        .replaceFirst(RegExp(r'\.\w+$'), '')
        .replaceFirst(RegExp(r'[_-]\d{1,2}$'), '');
    for (final a in d.querySelectorAll('a[href]')) {
      final page1 = _nextPart.hasMatch(_norm(a.text));
      if (!page1 && !_nextText.hasMatch(_norm(a.text))) continue;
      final u = _resolve(base, a.attributes['href']);
      if (u == null || u == page || _host(u) != _host(page)) continue;
      if (RegExp(r'[_-]\d{1,2}(?:\.\w+)?$').hasMatch(u.path) &&
          (own != null ? stem(u) == own : stem(u) == stem(page) && (page1 || !first)) &&
          !RegExp(r'(?:chuong|chapter|chap|hoi)[-_]\d+$', caseSensitive: false).hasMatch(u.path.replaceFirst(RegExp(r'[/]?(?:\.\w+)?$'), ''))) {
        return u.toString();
      }
    }
    return null;
  }

  /// Độ dài chữ, trừ phần nằm trong link.
  /// Độ dài quy đổi: một chữ Hán mang lượng nội dung bằng khoảng ba chữ cái.
  static int _len(String s) {
    final t = _norm(s);
    return t.length + 2 * t.codeUnits.where(QuickTranslator.isHan).length;
  }

  static int _score(Element e) {
    final all = _len(e.text);
    final link = e
        .querySelectorAll('a')
        .fold<int>(0, (s, a) => s + _len(a.text));
    return all - 2 * link;
  }

  /// Khối có nhiều chữ trực tiếp nhất (text node, <p>, <span>...).
  static Element? _densest(Document d) {
    Element? best;
    var top = 200;
    for (final e in d.querySelectorAll('div,article,section,main,td')) {
      if (_junk.hasMatch('${e.id} ${e.className}')) continue;
      var s = 0;
      for (final n in e.nodes) {
        if (n is Text) s += _len(n.data);
        if (n is Element &&
            const {
              'p',
              'span',
              'em',
              'i',
              'b',
              'strong',
              'font',
              'blockquote',
            }.contains(n.localName)) {
          s += _score(n);
        }
      }
      if (s > top) {
        top = s;
        best = e;
      }
    }
    return best;
  }

  static void _strip(Element root) {
    final total = max(1, _norm(root.text).length);
    for (final e in root.querySelectorAll('*').toList()) {
      final style = (e.attributes['style'] ?? '').replaceAll(' ', '');
      final hidden =
          style.contains('display:none') || e.attributes.containsKey('hidden');
      final junk = _junk.hasMatch('${e.id} ${e.className}') || _player.hasMatch('${e.id} ${e.className}');
      // Không xoá khối chứa phần lớn nội dung dù tên lớp trông giống rác.
      if (hidden || (junk && _norm(e.text).length < total * 0.4)) e.remove();
    }
  }

  static String _toText(Element root) {
    final b = StringBuffer();
    void walk(Node n) {
      if (n is Text) {
        b.write(n.data.replaceAll(RegExp(r'\s+'), ' '));
      } else if (n is Element) {
        if (const {'script', 'style', 'noscript'}.contains(n.localName)) return;
        final block = n.localName == 'br' || _blocks.contains(n.localName);
        if (block) b.write('\n');
        n.nodes.forEach(walk);
        if (block) b.write('\n');
      }
    }

    root.nodes.forEach(walk);
    return b
        .toString()
        .split('\n')
        .map(_norm)
        .map((l) => l.replaceAll(_adSentence, '').trim())
        .where((l) => l.isNotEmpty && !(l.length < 120 && _adLine.hasMatch(l)))
        .join('\n');
  }

  static String htmlToText(String html) {
    final d = hp.parse(html);
    return d.body == null ? '' : _toText(d.body!);
  }

  static String? firstHeading(String html) {
    final d = hp.parse(html);
    final t = _norm(d.querySelector('h1,h2,h3')?.text ?? '');
    return t.isEmpty || t.length > 200 ? null : t;
  }
}

class _Link {
  _Link(this.url, this.label, this.run);
  final Uri url;
  final String label;

  /// Nằm dưới tiêu đề thứ mấy của trang.
  final int run;
  bool sure = false;
}
