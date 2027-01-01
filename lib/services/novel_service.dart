import 'dart:async';
import 'dart:collection';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../models.dart';
import 'chapter_list.dart';
import 'extractor.dart';
import 'page_fetcher.dart';

class DownloadState {
  bool running = true;
  bool stopRequested = false;

  /// Số chương đã tải thêm trong lượt này.
  int done = 0;
  String? error;

  /// Đang chờ gì: trang bận, mất mạng...
  String? note;

  /// Số chương được tải cùng lúc: tăng dần khi trang chịu được, giảm khi bị chặn.
  double lanes = 6;
  static const maxLanes = 24.0;
  Duration pace = Duration.zero;
  final _stop = Completer<void>();

  void stop() {
    stopRequested = true;
    if (!_stop.isCompleted) _stop.complete();
  }

  /// Nghỉ một lúc; bấm dừng thì thôi chờ ngay.
  Future<void> wait(Duration d) => d == Duration.zero ? Future.value() : Future.any([Future<void>.delayed(d), _stop.future]);
}

/// Vì sao một chương chưa lấy được.
enum _Miss { stopped, locked, unreadable, gone, blocked, offline }

/// Bóc tách và tải truyện từ web, lưu vào tủ truyện.
class NovelService extends ChangeNotifier {
  NovelService(
    this.db,
    this.fetcher, {
    this.delay = Duration.zero,
    this.backoff = const Duration(seconds: 5),
  });

  final LibraryDb db;
  final PageFetcher fetcher;

  /// Nghỉ giữa hai chương; chỉ dài ra khi trang nguồn báo quá tải.
  final Duration delay;

  /// Lần chờ đầu tiên khi trang bận; các lần sau chờ lâu gấp đôi.
  final Duration backoff;
  final _jobs = <int, DownloadState>{};
  final _tasks = <int, Future<void>>{};

  /// Báo giao diện vẽ lại. Tải nhanh thì gộp lại, mỗi giây chỉ báo vài lần.
  void ping() => _pinging ??= Timer(const Duration(milliseconds: 250), () {
    _pinging = null;
    notifyListeners();
  });
  Timer? _pinging;

  @override
  void dispose() {
    _pinging?.cancel();
    super.dispose();
  }

  DownloadState? state(int bookId) => _jobs[bookId];
  bool running(int bookId) => _jobs[bookId]?.running ?? false;
  Iterable<int> get active => _jobs.entries.where((e) => e.value.running).map((e) => e.key);

  /// Bóc tách mục lục; tự đi qua mọi trang mục lục còn lại.
  Future<NovelInfo> analyze(
    String url, {
    String? html,
    void Function(int page, int total)? onProgress,
  }) async {
    final first = html != null ? Extractor.novel(html, url) : await _novel(url);
    var toc = first;
    final visited = {Extractor.urlKey(url)};
    for (var hop = 0, at = first; hop < 2 && at.fullToc != null && visited.add(Extractor.urlKey(at.fullToc!)); hop++) {
      try {
        at = await _novel(at.fullToc!);
        if (at.chapters.length > toc.chapters.length) toc = at;
      } on FetchException {
        break; // không mở được mục lục đầy đủ thì dùng phần đang có
      }
      if (toc.chapters.length > 1) break;
    }
    if (toc.chapters.isEmpty) return first;
    final lists = <List<ChapterRef>>[];
    final queue = [...toc.morePages];
    final seen = {Extractor.urlKey(url), Extractor.urlKey(toc.sourceUrl), ...queue.map(Extractor.urlKey)};
    var top = queue.fold(1, (m, u) => max(m, Extractor.pageNumber(u) ?? 1));
    var empty = 0;
    for (var i = 0; i < queue.length && i < 3000 && empty < 3;) {
      onProgress?.call(i + 2, queue.length + 1);
      final group = queue.sublist(i, min(i + 6, queue.length));
      i += group.length;
      final pages = await Future.wait([
        for (final u in group)
          () async {
            try {
              return await _novel(u);
            } on FetchException {
              return null; // phần thiếu sẽ được lần theo nút "chương sau" khi tải
            }
          }(),
      ]);
      for (final n in pages) {
        empty = n == null || n.chapters.isEmpty ? empty + 1 : 0;
        if (n == null) {
          lists.add(const []);
          continue;
        }
        if (lists.length == toc.tocIndex) lists.add(toc.chapters);
        lists.add(n.chapters);
        // Thanh phân trang kiểu "1 2 3 …" chỉ lộ thêm trang khi đi tới cuối.
        for (final u in n.morePages) {
          final no = Extractor.pageNumber(u);
          if (no != null && no <= top || !seen.add(Extractor.urlKey(u))) continue;
          queue.add(u);
        }
      }
      top = queue.fold(top, (m, u) => max(m, Extractor.pageNumber(u) ?? 1));
    }
    if (lists.length <= toc.tocIndex) lists.add(toc.chapters);
    // Trang giới thiệu chỉ liệt kê vài chương: lấy những chương mục lục đầy đủ không có.
    if (toc != first) lists.add([for (final c in first.chapters) ChapterRef(c.title, c.url, side: true)]);
    final all = Extractor.mergeChapters(lists);
    return first.copyWith(chapters: all, listed: all.length, latest: first.latest ?? toc.latest);
  }

  // Bóc tách chạy ngoài luồng giao diện để cuộn không bị giật khi tải nhanh.
  static Future<NovelInfo> _parseNovel(String html, String url) => Isolate.run(() => Extractor.novel(html, url));
  static Future<ChapterContent> _parseChapter(String html, String url, String? selector, [int? minScore]) =>
      Isolate.run(() => minScore == null ? Extractor.chapter(html, url, selector: selector) : Extractor.chapter(html, url, selector: selector, minScore: minScore));

  /// Tải một trang mục lục, kiên nhẫn vài lần khi trang bận.
  Future<NovelInfo> _novel(String url) async {
    for (var i = 0; ; i++) {
      try {
        final read = <String, NovelInfo>{};
        final html = await fetcher.html(url, usable: (h) async => (read[h] = await _parseNovel(h, url)).chapters.isNotEmpty);
        return read[html]!;
      } on FetchException catch (e) {
        if (i >= 3 || e.kind == FetchFailure.gone || e.kind == FetchFailure.other) rethrow;
        final w = backoff * (1 << i);
        await Future<void>.delayed(e.retryAfter != null && e.retryAfter! > w ? e.retryAfter! : w);
      }
    }
  }

  Future<int> addNovel(NovelInfo n) async {
    final id = await db.upsertWebNovel(n);
    if (n.listed > 0) await db.setChecked(id, n.listed, n.latest ?? n.chapters.lastOrNull?.title);
    await _saveCover(id, n);
    notifyListeners();
    return id;
  }

  /// Tải ảnh bìa. Thiếu ảnh không ảnh hưởng việc đọc nên lỗi được bỏ qua.
  Future<void> _saveCover(int id, NovelInfo n) async {
    if (n.coverUrl == null) return;
    try {
      final (bytes, _) = await fetcher.file(n.coverUrl!, referer: n.sourceUrl);
      if (isImage(bytes)) await db.setCover(id, bytes);
    } on FetchException {
      return;
    }
  }

  /// Trang chặn tải ảnh thường trả về một trang HTML thay cho ảnh.
  static bool isImage(List<int> b) {
    bool at(int i, List<int> m) => b.length > i + m.length + 32 && [for (var k = 0; k < m.length; k++) b[i + k] == m[k]].every((x) => x);
    return at(0, const [0xFF, 0xD8, 0xFF]) || at(0, const [0x89, 0x50, 0x4E, 0x47]) || at(0, const [0x47, 0x49, 0x46, 0x38]) || at(0, const [0x42, 0x4D]) || at(8, const [0x57, 0x45, 0x42, 0x50]);
  }

  void stop(int bookId) {
    _jobs[bookId]?.stop();
    notifyListeners();
  }

  /// Dừng tải và chờ chương đang dở xong hẳn. true nếu trước đó đang tải.
  Future<bool> settle(int bookId) async {
    final was = running(bookId);
    stop(bookId);
    await _tasks[bookId];
    return was;
  }

  /// Xoá truyện; đang tải thì dừng trước.
  Future<void> remove(int bookId) async {
    await settle(bookId);
    await db.deleteBook(bookId);
    _jobs.remove(bookId);
    notifyListeners();
  }

  final _asked = <int>{};

  /// Truyện tải từ bản cũ chưa có thể loại: mở lại trang giới thiệu một lần để lấy.
  Future<void> fillGenres() async {
    for (final b in await db.untagged()) {
      if (!_asked.add(b.id)) continue;
      try {
        final n = await _parseNovel(await fetcher.html(b.sourceUrl!), b.sourceUrl!);
        await db.setGenres(b.id, n.genres);
        if (n.genres.isNotEmpty) notifyListeners();
      } on FetchException catch (e) {
        if (e.kind == FetchFailure.gone) await db.setGenres(b.id, const []);
      }
    }
  }

  /// Bỏ bìa tự chọn, lấy lại bìa của trang nguồn nếu có.
  Future<void> restoreCover(Book b) async {
    await db.clearCover(b.id);
    final src = b.sourceUrl;
    if (src != null) {
      try {
        await _saveCover(b.id, await _parseNovel(await fetcher.html(src), src));
      } on FetchException {
        // Trang nguồn không mở được thì dùng bìa vẽ sẵn.
      }
    }
    notifyListeners();
  }

  /// Tải tiếp các truyện còn dở khi mở lại app.
  Future<void> resume() async {
    for (final b in await db.books()) {
      if (b.downloading && !running(b.id)) unawaited(download(b.id));
    }
  }

  Future<ChapterContent> readChapter(String url, [String? selector]) async {
    final read = <String, ChapterContent>{};
    final html = await fetcher.html(url, usable: (h) async => (read[h] = await _parseChapter(h, url, selector)).isUsable);
    return joinParts(read[html]!, selector);
  }

  /// Ghép các trang của một chương bị trang nguồn cắt nhỏ.
  Future<ChapterContent> joinParts(ChapterContent first, [String? selector]) async {
    if (first.nextPart == null || !first.isUsable) return first;
    final text = [first.text];
    var next = first.nextUrl;
    var part = first.nextPart;
    final seen = <String>{};
    while (part != null && seen.add(part) && seen.length < 12) {
      final at = part;
      // Trang cuối của chương có khi chỉ còn vài dòng.
      final c = await _parseChapter(await fetcher.html(at), at, selector, 1);
      if (c.text.isNotEmpty) text.add(c.text);
      part = c.nextPart;
      next = c.nextUrl;
    }
    return ChapterContent(title: first.title, text: text.join('\n'), nextUrl: next);
  }

  /// Chạy một tác vụ tải cho truyện, đảm bảo mỗi truyện chỉ có một tác vụ.
  Future<void> _run(int bookId, Future<void> Function(DownloadState s) body) {
    if (running(bookId)) return _tasks[bookId]!;
    final s = _jobs[bookId] = DownloadState()..pace = delay;
    notifyListeners();
    return _tasks[bookId] = () async {
      try {
        await body(s);
      } catch (e) {
        s.error = '$e';
      } finally {
        if (s.stopRequested) await db.setJob(bookId, running: false);
        s.running = false;
        s.note = null;
        notifyListeners();
      }
    }();
  }

  /// Tải tới khi hết truyện: các chương còn thiếu, chương trang không liệt kê ở
  /// giữa, rồi các chương sau chương cuối. Gọi lại để tải tiếp sau khi dừng.
  Future<void> download(int bookId, {String? selector}) => _run(bookId, (s) async {
    await db.setJob(bookId, running: true, selector: selector);
    final b = await db.book(bookId);
    if (b == null) return;
    final done = await _Crawl(this, s, b, selector ?? b.selector).all();
    if (done) await db.setJob(bookId, running: false);
  });

  /// Truyện không có mục lục: bắt đầu từ một chương và lần theo "chương sau".
  Future<int> addFromChapter(
    String url,
    ChapterContent first,
    String title,
  ) async {
    final id = await db.upsertWebNovel(NovelInfo(title: title, sourceUrl: url));
    await db.insertChapter(id, first.title, url, first.text, nextUrl: first.nextUrl);
    try {
      await _saveCover(id, Extractor.novel(await fetcher.html(url), url));
    } on FetchException {
      // Trang chương không mở lại được thì dùng bìa vẽ sẵn.
    }
    notifyListeners();
    return id;
  }

  /// So mục lục trên trang nguồn với máy: thêm chương còn thiếu ở mọi vị trí, rồi tải
  /// hết các chương chưa có nội dung và dò tiếp sau chương cuối.
  Future<UpdateResult> refresh(Book b) async {
    final src = b.sourceUrl;
    if (src == null) return UpdateResult(have: b.downloaded, total: b.total);
    if (running(b.id)) await _tasks[b.id];
    final before = await db.book(b.id) ?? b;
    await db.setJob(b.id, untilEnd: true);
    String? trouble;
    NovelInfo? n;
    try {
      n = await _readToc(b, src);
    } on FetchException catch (e) {
      trouble = 'Không mở được mục lục: ${e.message}.'; // vẫn tải nốt phần đã biết
    }
    if (n != null && n.chapters.isNotEmpty) {
      if (b.coverPath == null) await _saveCover(b.id, n);
      if (await db.mergeToc(b.id, n.chapters) == null) {
        trouble = 'Mục lục ở link nguồn không khớp với truyện trong máy.';
        n = null;
      } else {
        await db.setChecked(b.id, n.chapters.length, n.latest ?? n.chapters.last.title);
      }
    } else if (n != null) {
      trouble = 'Không thấy danh sách chương ở link nguồn.';
      n = null;
    }
    notifyListeners();
    await download(b.id);
    final now = await db.book(b.id) ?? before;
    final added = now.total - before.total;
    return UpdateResult(
      added: added,
      filled: max(0, now.downloaded - before.downloaded - added),
      have: now.downloaded,
      total: now.total,
      listed: n?.chapters.length ?? 0,
      latest: n == null ? null : n.latest ?? n.chapters.last.title,
      trouble: trouble,
    );
  }

  /// Mục lục của truyện; truyện thêm từ một chương thì đi theo nút "về mục lục".
  Future<NovelInfo?> _readToc(Book b, String src) async {
    final first = (await db.chapters(b.id)).firstOrNull;
    if (first == null || Extractor.urlKey(first.url ?? '') != Extractor.urlKey(src)) return analyze(src);
    final page = await fetcher.html(src);
    final toc = await Isolate.run(() => Extractor.tocLink(page, src));
    return toc == null ? null : analyze(toc);
  }

  /// Đổi link nguồn khi trang web chuyển địa chỉ.
  Future<void> setSource(Book b, String url) async {
    await db.setSource(b.id, url);
    notifyListeners();
  }
}

/// Kết quả một lần cập nhật truyện.
class UpdateResult {
  const UpdateResult({this.added = 0, this.filled = 0, this.have = 0, this.total = 0, this.listed = 0, this.latest, this.trouble});

  /// Chương mới thêm vào truyện; chương đã có trong danh sách mà giờ mới tải được.
  final int added, filled;
  final int have, total;

  /// Số chương và chương mới nhất trên trang nguồn; 0 nếu không đọc được mục lục.
  final int listed;
  final String? latest;
  final String? trouble;

  /// Câu báo cho người dùng. [error]: lý do lượt tải phải dừng, nếu có.
  String message({String? error, String Function(String)? translate}) {
    final left = total - have;
    return [
      if (added > 0) 'Đã thêm $added chương mới.',
      if (filled > 0) 'Đã tải nốt $filled chương còn thiếu.',
      if (left > 0) 'Còn $left chương chưa tải được.',
      if (left > 0 && error != null || added + filled == 0 && left == 0 && error != null) error,
      ?trouble,
      if (added + filled == 0 && left == 0 && trouble == null && error == null)
        listed > 0 ? 'Đã đủ: trang nguồn có $listed chương, trong máy có $have.${latest == null ? '' : ' Mới nhất: ${translate?.call(latest!) ?? latest}.'}' : 'Chưa thấy chương nào sau chương cuối.',
    ].join(' ');
  }
}

/// Một lượt tải của một truyện.
class _Crawl {
  _Crawl(this.svc, this.s, this.book, this.selector);
  final NovelService svc;
  final DownloadState s;
  final Book book;
  final String? selector;
  LibraryDb get db => svc.db;

  /// Chương vừa mở trong lượt này: đã biết chắc có chương kế hay không.
  final _fresh = <int>{};
  int _locked = 0, _odd = 0, _gone = 0;

  static const _maxWait = Duration(minutes: 5);
  void _say(String? note) {
    s.note = note;
    svc.ping();
  }

  /// true: xong hẳn hoặc không thể đi tiếp; false: nên tự tải tiếp lần sau.
  Future<bool> all() async {
    for (var round = 0; round < 3; round++) {
      final before = s.done;
      final end = await _listed() ?? await _gaps() ?? await _tail();
      if (end != null) return end;
      final left = (await db.chapters(book.id, missing: true)).where((c) => c.url != null).toList();
      if (left.isEmpty) {
        s.error = null;
        return true;
      }
      s.error = 'Còn ${left.length} chương trang nguồn không mở được, đầu tiên là ${left.first.title}. Bấm Tải tiếp để thử lại.';
      if (round > 0 && s.done == before) break;
      await s.wait(svc.backoff * 2);
    }
    return true;
  }

  /// Các chương đã biết địa chỉ nhưng chưa có nội dung: tải nhiều chương cùng lúc.
  Future<bool?> _listed() async {
    final todo = Queue.of((await db.chapters(book.id, missing: true)).where((c) => c.url != null));
    final open = <Future<void>>{};
    _end = null;
    _ended = false;
    Future<void> one(ChapterRow c) async {
      final (r, miss) = await _fetch(c.url!);
      if (r != null && miss == null) {
        await db.saveContent(c.id, r.text, r.nextUrl);
        _got(c.id);
      } else if (!_ended) {
        final end = await _missed(miss!, c.title);
        if (end != null && !_ended) {
          _ended = true;
          _end = end;
        }
      }
      await s.wait(s.pace);
    }

    while (!_ended && (todo.isNotEmpty || open.isNotEmpty)) {
      while (todo.isNotEmpty && open.length < s.lanes.floor()) {
        late final Future<void> f;
        f = one(todo.removeFirst()).whenComplete(() => open.remove(f));
        open.add(f);
      }
      await Future.any(open);
    }
    await Future.wait(open.toList());
    return _end;
  }

  /// Kết quả của lượt tải song song khi có chương buộc phải dừng cả lượt.
  bool _ended = false;
  bool? _end;

  /// Mục lục nhảy số (100 rồi tới 990): lần theo nút "chương sau" để lấp chỗ thiếu.
  Future<bool?> _gaps() async {
    final rows = await db.chapters(book.id);
    final known = {for (final r in rows) if (r.url != null) Extractor.urlKey(r.url!)};
    var odd = 0;
    for (var i = 0; i + 1 < rows.length; i++) {
      final a = rows[i], b = rows[i + 1];
      if (a.url == null || b.url == null || !a.hasContent) continue;
      final na = Extractor.chapterNumber(a.title, a.url!), nb = Extractor.chapterNumber(b.title, b.url!);
      final jump = na != null && nb != null && nb > na + 1;
      // Chương không đánh số: nút "chương sau" trỏ tới một chương chưa có trong máy.
      final next = a.nextUrl;
      final hole = (na == null || nb == null) && next != null && odd < 3 && !known.contains(Extractor.urlKey(next));
      if (!jump && !hole) continue;
      final had = s.done;
      final end = await _follow(a.id, before: jump ? nb : null, until: b);
      if (end != null) return end;
      // Trang dùng hai kiểu địa chỉ cho một chương: thôi dò kiểu này.
      if (hole && s.done == had) odd++;
    }
    return null;
  }

  /// Các chương sau chương cuối cùng trong mục lục.
  Future<bool?> _tail() async {
    if (!((await db.book(book.id))?.untilEnd ?? false)) return null;
    final last = (await db.chapters(book.id)).lastOrNull;
    if (last == null || last.url == null || !last.hasContent) return null;
    return _follow(last.id);
  }

  /// Lần theo nút chương sau, chèn chương mới ngay sau [chapterId], tới khi gặp chương đã có.
  Future<bool?> _follow(int chapterId, {double? before, ChapterRow? until}) async {
    final rows = await db.chapters(book.id);
    // Cùng một chương có khi mở được bằng hai địa chỉ: so cả tên đầy đủ.
    final names = {for (final r in rows) if (_fullName(r.title)) ChapterNames.key(r.title)};
    final stop = until == null ? null : ChapterNames.key(until.title);
    final known = {for (final r in rows) if (r.url != null) Extractor.urlKey(r.url!)};
    var at = rows.firstWhere((r) => r.id == chapterId);
    // Địa chỉ đánh số đều thì mở trước vài chương; nút "chương sau" vẫn là thứ quyết định.
    final ahead = <String, Future<ChapterContent?>>{};
    var streak = 0;
    while (!s.stopRequested) {
      var next = at.nextUrl;
      if (next == null && !_fresh.contains(at.id)) {
        // Lúc tải trước đây chưa có chương kế: mở lại để xem bây giờ có chưa.
        final (r, miss) = await _fetch(at.url!);
        if (r == null || miss != null) return miss == _Miss.gone || miss == _Miss.unreadable ? null : _missed(miss!, at.title);
        _fresh.add(at.id);
        next = r.nextUrl;
        if (next != null) await db.saveContent(at.id, r.text, next);
        await s.wait(s.pace);
      }
      final number = Extractor.chapterNumber(at.title, at.url!);
      ChapterContent? got;
      if (next == null) {
        next = Extractor.guessNext(at.url!);
        if (next == null || known.contains(Extractor.urlKey(next))) return null;
        got = await _guess(next, number);
        if (got == null) return null;
      } else {
        if (known.contains(Extractor.urlKey(next))) return null;
        final early = await ahead.remove(next);
        final (r, miss) = early != null ? (early, null) : await _fetch(next);
        if (miss == _Miss.gone) return null;
        if (r == null || miss != null) return await _missed(miss!, r?.title ?? 'Chương sau ${at.title}', hard: true);
        got = r;
      }
      final name = ChapterNames.key(got.title);
      if (name == stop || names.contains(name)) return null;
      final n = Extractor.chapterNumber(got.title, next);
      if (before != null && n != null && (n >= before || (number != null && n <= number))) return null;
      final row = await db.insertChapter(book.id, got.title, next, got.text, after: at.idx, nextUrl: got.nextUrl);
      if (row == null) return null;
      known.add(Extractor.urlKey(next));
      streak = Extractor.guessNext(at.url!) == next ? streak + 1 : 0;
      if (streak >= 2) {
        String? u = next;
        for (var i = 0; i < min(s.lanes.floor(), 8); i++) {
          u = Extractor.guessNext(u!);
          if (u == null || known.contains(Extractor.urlKey(u))) break;
          ahead[u] ??= _peek(u);
        }
      }
      at = row;
      _got(row.id);
      await s.wait(s.pace);
    }
    return true;
  }

  /// Tên có cả số lẫn chữ: "第三章" trơ trọi thì mỗi quyển đều có một chương như vậy.
  static bool _fullName(String t) => ChapterNames.number(t) != null && ChapterNames.key(t).length >= 5 && RegExp(r'[章回节節话話:：\d]\s*[^\s\d].*$').hasMatch(t);

  Future<ChapterContent?> _peek(String url) async {
    try {
      final r = await svc.readChapter(url, selector);
      return r.isUsable ? r : null;
    } catch (_) {
      return null; // chưa chắc có chương này; tới lượt sẽ mở lại đàng hoàng
    }
  }

  /// Trang không có nút chương sau: thử địa chỉ có số kế tiếp, chỉ nhận khi
  /// trang mở ra đúng là chương đó.
  Future<ChapterContent?> _guess(String url, double? number) async {
    if (number == null) return null;
    try {
      final r = await svc.readChapter(url, selector);
      return r.isUsable && Extractor.chapterNumber(r.title, '') == number + 1 ? r : null;
    } on FetchException {
      return null;
    }
  }

  void _got(int id) {
    _fresh.add(id);
    _locked = _odd = _gone = 0;
    s
      ..done += 1
      ..note = null;
    // Lượt tải đã phải dừng thì giữ lý do: chương mở dở từ trước vẫn có thể xong muộn.
    if (!_ended) s.error = null;
    _fails = 0;
    // Trang chịu được thì tăng số chương tải cùng lúc và rút ngắn quãng nghỉ.
    s.lanes = min(s.lanes + (_slowed ? .1 : .5), DownloadState.maxLanes);
    final p = s.pace * .8;
    s.pace = p > svc.delay && p > const Duration(milliseconds: 80) ? p : svc.delay;
    svc.ping();
  }

  /// Số lần liên tiếp trang bận hoặc mất mạng, tính chung cho mọi chương đang tải.
  int _fails = 0, _flying = 0;
  bool _slowed = false;
  DateTime _eased = DateTime(0);
  Future<void>? _hold;

  /// Mở một chương; trang bận hay mất mạng thì chờ rồi thử lại chứ không bỏ qua.
  Future<(ChapterContent?, _Miss?)> _fetch(String url) async {
    var odd = 0, mine = 0;
    final from = s.done;
    while (!s.stopRequested && !_ended) {
      final hold = _hold;
      if (hold != null) {
        await hold;
        continue;
      }
      if (_flying >= s.lanes.floor()) {
        await s.wait(const Duration(milliseconds: 20)); // vừa giảm số chương tải cùng lúc
        continue;
      }
      final began = DateTime.now();
      _flying++;
      try {
        final ChapterContent r;
        try {
          r = await svc.readChapter(url, selector);
        } finally {
          _flying--;
        }
        if (r.isUsable) return (r, null);
        // Trang chặn tạm thời hay giả dạng trang trống: xem lại một lần nữa.
        if (odd++ > 0) return (r, r.looksLocked ? _Miss.locked : _Miss.unreadable);
        await s.wait(svc.backoff);
      } on FetchException catch (e) {
        if (e.kind == FetchFailure.gone) return (null, _Miss.gone);
        if (e.kind == FetchFailure.other) {
          if (odd++ > 0) return (null, _Miss.unreadable);
          await s.wait(svc.backoff);
          continue;
        }
        final offline = e.kind == FetchFailure.network;
        // Các chương khác vẫn tải được mà riêng chương này hỏng mãi thì để lại vòng sau.
        if (++mine >= 6 && s.done > from) return (null, _Miss.unreadable);
        // Nhiều chương cùng báo bận một lúc thì chỉ tính là một lần.
        if (began.isBefore(_eased)) continue;
        _eased = DateTime.now();
        if (++_fails > (offline ? 60 : 12)) return (null, offline ? _Miss.offline : _Miss.blocked);
        var w = svc.backoff * (1 << min(_fails - 1, 8));
        final cap = offline ? const Duration(minutes: 1) : _maxWait;
        if (w > cap) w = cap;
        if (e.retryAfter != null && e.retryAfter! > w) w = e.retryAfter!;
        if (!offline) {
          _slowed = true;
          if (s.lanes < 2) {
            final p = s.pace * 1.6 + const Duration(milliseconds: 300) * (svc.backoff == Duration.zero ? 0 : 1);
            s.pace = p < const Duration(seconds: 8) ? p : const Duration(seconds: 8);
          }
          s.lanes = max(1, s.lanes / 2);
        }
        final sec = w.inSeconds;
        _say(offline ? 'Mất kết nối, đang chờ mạng để tải tiếp.' : 'Trang nguồn đang bận, tự tải tiếp sau ${sec < 60 ? '$sec giây' : '${(sec / 60).round()} phút'}.');
        await (_hold = s.wait(w));
        _hold = null;
      }
    }
    return (null, _Miss.stopped);
  }

  /// Ghi nhận chương lấy không được. null: đi tiếp chương khác.
  Future<bool?> _missed(_Miss m, String title, {bool hard = false}) async {
    switch (m) {
      case _Miss.stopped:
        return true;
      case _Miss.offline:
        s.error = 'Mất mạng quá lâu. App sẽ tự tải tiếp khi bạn mở lại.';
        return false;
      case _Miss.blocked:
        s.error = 'Trang nguồn đang chặn vì tải nhiều. App sẽ tự tải tiếp khi bạn mở lại sau ít phút.';
        return false;
      case _Miss.locked:
        s.lanes = 1; // có thể tới đoạn trả phí: dò từng chương
        s.error = '$title: chương bị khoá hoặc cần đăng nhập trên trang nguồn.';
        svc.ping();
        return hard || ++_locked >= 3 ? true : null;
      case _Miss.gone:
        return ++_gone >= 20 ? true : null;
      case _Miss.unreadable:
        s.error = '$title: không nhận ra nội dung chương.';
        if (hard) return true;
        if (++_odd >= 8) return false;
        if (_odd > 1) {
          _say('Trang trả về nội dung lạ, đang chờ rồi thử tiếp.');
          await s.wait(svc.backoff * (1 << min(_odd, 6)));
        }
        return null;
    }
  }
}
