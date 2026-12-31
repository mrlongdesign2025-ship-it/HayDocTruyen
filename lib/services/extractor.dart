import 'dart:convert';
import 'dart:math';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as hp;

import '../models.dart';
import '../translate/quick_translator.dart';
import 'genres.dart';
import 'text_cleaner.dart';

/// Bóc tách truyện từ HTML. Thuần Dart, không phụ thuộc mạng hay WebView.
class Extractor {
  static final _chapText = RegExp(
    r'^\W*(?:(?:quyển|tập|vol(?:ume)?\.?)\s*[\divx]+\s*[-–:,.]?\s*)?'
    r'(?:chương|chuong|chapter|chap|ch\.|hồi|tiết)\s*(\d+(?:[.,]\d+)?)'
    r'|^\W*第\s*([\d零〇一二两三四五六七八九十百千万]+)\s*[章回节]',
    caseSensitive: false,
    unicode: true,
  );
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
    r'^\W*(?:(?:đọc\s*)?chương\s*(?:sau|tiếp(?:\s*theo)?|kế(?:\s*tiếp)?|tới)|(?:trang\s*)?tiếp(?:\s*theo)?|sau|'
    r'next(?:\s*chap(?:ter)?)?|下一[章节節话話回]|下[章节節]|[后後]一章)\W*$',
    caseSensitive: false,
    unicode: true,
  );
  static final _nextPart = RegExp(
    r'^\W*(?:下一[页頁]|下[页頁]|trang\s*(?:sau|tiếp)|next\s*page)\W*$',
    caseSensitive: false,
    unicode: true,
  );

  /// Dòng quảng cáo mà trang web chèn vào giữa truyện.
  static final _adLine = RegExp(
    r'(?:一秒记住|请记住本|手机用户请|最快更新|最新网址|本章未完|点击下一页|加入书签|无弹窗|'
    r'请收藏本站|求推荐票|求月票|天才本站|read\s+at\s+|đọc (?:truyện )?(?:tại|trên) (?:web|trang))',
    caseSensitive: false,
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
    r'^\W*(?:(?:xem\s*)?(?:tất cả|toàn bộ|đầy đủ|thêm)\s*(?:các\s*|danh sách\s*)?chương|(?:xem\s*)?danh sách chương|(?:xem\s*)?mục lục(?:\s*đầy đủ)?|'
    r'(?:查看|点击|點擊)?(?:全部|完整|所有|更多)(?:章节|章節|目录|目錄)(?:列表)?|(?:查看|章节|章節)(?:目录|目錄|列表)|目录|目錄)\W*$',
    caseSensitive: false,
    unicode: true,
  );

  static bool isChapterLabel(String s) => _chapText.hasMatch(s);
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

    return NovelInfo(
      title: _novelTitle(doc),
      author: _author(doc),
      genres: _genres(doc),
      description: _description(doc),
      coverUrl: _cover(doc, base),
      sourceUrl: page.toString(),
      chapters: _chapterLinks(doc, base, page),
      morePages: _tocPages(doc, base, page),
      fullToc: _fullTocUrl(doc, base, page),
    );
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
    final hit = _chapText.firstMatch(text);
    final m = hit?.group(1);
    if (m != null) return double.tryParse(m.replaceAll(',', '.'));
    final zh = hit?.group(2);
    if (zh != null) return QuickTranslator.parseNumber(zh)?.toDouble();
    final h = _chapHref.allMatches(url.toString()).lastOrNull?.group(1);
    return h == null
        ? null
        : double.tryParse(h.replaceAll(RegExp('[-_]'), '.'));
  }

  static final _indexPage = RegExp(r'^(?:index|all|ml|mulu|list|dir)(?:_\d+)?(?:\.\w+)?$');

  static List<ChapterRef> _chapterLinks(Document doc, Uri base, Uri page) {
    final groups = <String, Map<String, String>>{};
    for (final a in doc.querySelectorAll('a[href]')) {
      final u = _resolve(base, a.attributes['href']);
      if (u == null || _host(u) != _host(page) || u == page) continue;
      final text = _norm(a.text);
      final href = u.toString();
      final hm = _chapHref.allMatches(href).lastOrNull;
      if (hm == null && !_chapText.hasMatch(text)) continue;
      // Tiền tố URL trước phần "chuong-12" xác định link thuộc truyện nào.
      final prefix = hm != null
          ? href.substring(0, hm.start)
          : href.substring(0, href.lastIndexOf('/') + 1);
      final g = groups.putIfAbsent(prefix, () => {});
      final attr = _norm(a.attributes['title'] ?? '');
      var label = text;
      if (!_chapText.hasMatch(label) && _chapText.hasMatch(attr)) label = attr;
      final old = g[href];
      if (old == null ||
          (!_chapText.hasMatch(old) && _chapText.hasMatch(label)) ||
          (_chapText.hasMatch(label) && label.length > old.length)) {
        g[href] = label;
      }
    }
    if (groups.isEmpty) return const [];

    // Bỏ link chương của truyện khác (cột "mới cập nhật", "đề cử"...).
    final slug = page.pathSegments
        .where((s) => s.isNotEmpty && !_indexPage.hasMatch(s))
        .lastOrNull
        ?.replaceFirst(RegExp(r'\.\w+$'), '');
    List<MapEntry<String, Map<String, String>>> having(String part) =>
        slug == null
        ? []
        : groups.entries.where((e) => e.key.contains(part)).toList();
    var own = having('/$slug/');
    if (own.isEmpty) own = having('/$slug-');
    if (own.isEmpty) {
      own = [
        groups.entries.reduce(
          (a, b) => b.value.length > a.value.length ? b : a,
        ),
      ];
    }

    final items = <(double?, ChapterRef)>[];
    for (final g in own) {
      g.value.forEach((url, label) {
        final n = _number(label, Uri.parse(url));
        final ok = label.isNotEmpty && _chapText.hasMatch(label);
        final title = ok || n == null
            ? (label.isEmpty ? 'Chương ${items.length + 1}' : label)
            : 'Chương ${n == n.roundToDouble() ? n.toInt() : n}';
        items.add((n, ChapterRef(title, url)));
      });
    }
    return sortChapters(items);
  }

  static List<ChapterRef> sortChapters(List<(double?, ChapterRef)> items) {
    final nums = items.map((e) => e.$1).toList();
    final unique = nums.whereType<double>().toSet().length;
    // Chỉ sắp theo số khi số chương đáng tin (gần như không trùng/thiếu).
    if (!nums.contains(null) && unique >= items.length * 0.95) {
      final idx = List.generate(items.length, (i) => i)
        ..sort((a, b) {
          final c = nums[a]!.compareTo(nums[b]!);
          return c != 0 ? c : a.compareTo(b);
        });
      return [for (final i in idx) items[i].$2];
    }
    // Đánh số lại theo quyển: giữ thứ tự trang, đảo lại nếu trang xếp giảm dần.
    var up = 0, down = 0;
    for (var i = 1; i < nums.length; i++) {
      final a = nums[i - 1], b = nums[i];
      if (a == null || b == null) continue;
      if (b > a) up++;
      if (b < a) down++;
    }
    final refs = [for (final e in items) e.$2];
    return down > up ? refs.reversed.toList() : refs;
  }

  /// Gộp nhiều trang mục lục rồi sắp lại toàn bộ.
  static List<ChapterRef> mergeChapters(Iterable<List<ChapterRef>> pages) {
    final seen = <String>{};
    final all = <(double?, ChapterRef)>[];
    for (final p in pages) {
      for (final c in p) {
        if (seen.add(urlKey(c.url))) all.add((_number(c.title, Uri.parse(c.url)), c));
      }
    }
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

  static String? _fullTocUrl(Document doc, Uri base, Uri page) {
    for (final a in doc.querySelectorAll('a[href]')) {
      if (!_fullToc.hasMatch(_norm(a.text))) continue;
      final u = _resolve(base, a.attributes['href']);
      if (u == null || _host(u) != _host(page) || u == page || u.path.length < 2) continue;
      return u.toString();
    }
    return null;
  }

  static final _pageNo = RegExp(
    r'(?:trang[-/]|page[-/]|[?&](?:page|trang|p)=)(\d+)',
    caseSensitive: false,
  );

  static int? pageNumber(String url) => int.tryParse(_pageNo.allMatches(url).lastOrNull?.group(1) ?? '');

  static List<String> _tocPages(Document doc, Uri base, Uri page) {
    // Kiểu trang Trung Quốc: chọn trang mục lục bằng <select>.
    final options = <String>{};
    for (final o in doc.querySelectorAll('select option[value]')) {
      final u = _resolve(base, o.attributes['value']);
      if (u != null && _host(u) == _host(page) && RegExp('[章页頁]|chương|trang', caseSensitive: false).hasMatch(o.text)) {
        options.add(u.toString());
      }
    }
    if (options.length > 1) {
      options.remove(page.toString());
      return options.take(2000).toList();
    }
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
    if (sample == null || last < 2) return const [];
    final m = _pageNo.allMatches(sample).last;
    final cur =
        int.tryParse(_pageNo.allMatches(self).lastOrNull?.group(1) ?? '') ?? 1;
    final digits = m.group(1)!.length;
    return [
      for (var i = 1; i <= min(last, 2000); i++)
        if (i != cur) sample.replaceRange(m.end - digits, m.end, '$i'),
    ];
  }

  // --------------------------------------------------------------- Nội dung

  static ChapterContent chapter(
    String html,
    String pageUrl, {
    String? selector,
    int minScore = 200,
  }) {
    final doc = hp.parse(html);
    final page = Uri.parse(pageUrl);
    final base = _base(doc, page);
    final part = _partUrl(doc, base, page);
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
      if (t.length < 200 && _chapText.hasMatch(t)) return t;
    }
    final raw = _norm(d.querySelector('title')?.text ?? '');
    for (final part in raw.split(RegExp(r'\s+[-|–]\s+'))) {
      if (_chapText.hasMatch(part)) return part.trim();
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
          _host(u) == _host(page) &&
          u != page.removeFragment() &&
          (_chapHref.hasMatch(u.toString()) || _sibling(u, page))) {
        return u.toString();
      }
    }
    // Nút bấm chuyển trang bằng JavaScript: onclick="location.href='...'".
    for (final e in d.querySelectorAll('[onclick]')) {
      if (!_nextText.hasMatch(_norm(e.text))) continue;
      final u = _resolve(base, RegExp('''location[^'"]*['"]([^'"]+)['"]''').firstMatch(e.attributes['onclick']!)?.group(1));
      if (u != null && _host(u) == _host(page) && u != page.removeFragment()) return u.toString();
    }
    return null;
  }

  /// Cùng thư mục, tên file có số: /book/12/345.html → /book/12/346.html.
  static bool _sibling(Uri a, Uri b) {
    String dir(Uri u) => u.path.substring(0, u.path.lastIndexOf('/') + 1);
    final name = a.path.substring(dir(a).length);
    return dir(a) == dir(b) && name.contains(RegExp(r'\d')) && !_indexPage.hasMatch(name);
  }

  /// Phần tiếp theo của cùng một chương: 345.html → 345_2.html.
  static String? _partUrl(Document d, Uri base, Uri page) {
    String stem(Uri u) => u.path
        .replaceFirst(RegExp(r'\.\w+$'), '')
        .replaceFirst(RegExp(r'[_-]\d{1,2}$'), '');
    for (final a in d.querySelectorAll('a[href]')) {
      if (!_nextPart.hasMatch(_norm(a.text)) && !_nextText.hasMatch(_norm(a.text))) continue;
      final u = _resolve(base, a.attributes['href']);
      if (u == null || u == page || _host(u) != _host(page)) continue;
      if (RegExp(r'[_-]\d{1,2}(?:\.\w+)?$').hasMatch(u.path) &&
          stem(u) == stem(page) &&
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
