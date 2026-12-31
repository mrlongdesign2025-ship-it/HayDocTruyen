import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../models.dart';
import 'extractor.dart';
import 'page_fetcher.dart';

class DownloadState {
  bool running = true;
  bool stopRequested = false;
  int done = 0;
  int total = 0;
  String? error;
}

/// Bóc tách và tải truyện từ web, lưu vào tủ truyện.
class NovelService extends ChangeNotifier {
  NovelService(
    this.db,
    this.fetcher, {
    this.delay = const Duration(milliseconds: 900),
  });

  final LibraryDb db;
  final PageFetcher fetcher;

  /// Nghỉ giữa hai chương để không làm quá tải trang nguồn.
  final Duration delay;
  final _jobs = <int, DownloadState>{};

  DownloadState? state(int bookId) => _jobs[bookId];

  /// Bóc tách mục lục; tự đi qua các trang mục lục còn lại.
  Future<NovelInfo> analyze(
    String url, {
    String? html,
    void Function(int page, int total)? onProgress,
  }) async {
    bool hasToc(String h) => Extractor.novel(h, url).chapters.isNotEmpty;
    final first = Extractor.novel(
      html ?? await fetcher.html(url, usable: hasToc),
      url,
    );
    if (first.chapters.isEmpty || first.morePages.isEmpty) return first;
    final lists = [first.chapters];
    final total = first.morePages.length + 1;
    for (var i = 0; i < first.morePages.length; i++) {
      onProgress?.call(i + 2, total);
      await Future<void>.delayed(delay * 0.4);
      final u = first.morePages[i];
      lists.add(Extractor.novel(await fetcher.html(u), u).chapters);
    }
    return first.copyWith(chapters: Extractor.mergeChapters(lists));
  }

  Future<int> addNovel(NovelInfo n) async {
    final id = await db.upsertWebNovel(n);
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
    _jobs[bookId]?.stopRequested = true;
    notifyListeners();
  }

  Future<ChapterContent> readChapter(String url, [String? selector]) async {
    ChapterContent read(String h) =>
        Extractor.chapter(h, url, selector: selector);
    final html = await fetcher.html(url, usable: (h) => read(h).isUsable);
    return joinParts(read(html), selector);
  }

  /// Ghép các trang của một chương bị trang nguồn cắt nhỏ.
  Future<ChapterContent> joinParts(ChapterContent first, [String? selector]) async {
    if (first.nextPart == null || !first.isUsable) return first;
    final text = [first.text];
    var next = first.nextUrl;
    var part = first.nextPart;
    final seen = <String>{};
    while (part != null && seen.add(part) && seen.length < 12) {
      await Future<void>.delayed(delay * 0.4);
      final at = part;
      // Trang cuối của chương có khi chỉ còn vài dòng.
      final c = Extractor.chapter(await fetcher.html(at), at, selector: selector, minScore: 1);
      if (c.text.isNotEmpty) text.add(c.text);
      part = c.nextPart;
      next = c.nextUrl;
    }
    return ChapterContent(title: first.title, text: text.join('\n'), nextUrl: next);
  }

  /// Chạy một tác vụ tải cho truyện, đảm bảo mỗi truyện chỉ có một tác vụ.
  Future<void> _run(
    int bookId,
    Future<void> Function(DownloadState s) body,
  ) async {
    if (_jobs[bookId]?.running ?? false) return;
    final s = _jobs[bookId] = DownloadState();
    notifyListeners();
    try {
      await body(s);
    } catch (e) {
      s.error = '$e';
    } finally {
      s.running = false;
      notifyListeners();
    }
  }

  /// Tải các chương còn thiếu. Gọi lại để tải tiếp sau khi dừng hoặc lỗi.
  Future<void> download(int bookId, {String? selector}) =>
      _run(bookId, (s) async {
        final rows = (await db.chapters(
          bookId,
          missing: true,
        )).where((c) => c.url != null).toList();
        s.total = rows.length;
        var bad = 0;
        for (final c in rows) {
          if (s.stopRequested) return;
          String? problem;
          try {
            final r = await readChapter(c.url!, selector);
            if (r.isUsable) {
              await db.saveContent(c.id, r.text);
              s.done++;
              bad = 0;
            } else {
              problem = r.looksLocked
                  ? 'Chương bị khoá hoặc cần đăng nhập trên trang nguồn'
                  : 'Không nhận ra nội dung chương';
            }
          } on FetchException catch (e) {
            problem = e.message;
          }
          if (problem != null) {
            s.error = '${c.title}: $problem';
            if (++bad >= 3) return; // lỗi liên tiếp thì dừng, không gọi dồn dập
          }
          notifyListeners();
          await Future<void>.delayed(delay);
        }
      });

  /// Truyện không có mục lục: bắt đầu từ một chương và lần theo "chương sau".
  Future<int> addFromChapter(
    String url,
    ChapterContent first,
    String title,
  ) async {
    final id = await db.upsertWebNovel(NovelInfo(title: title, sourceUrl: url));
    await db.appendChapter(id, first.title, url, first.text);
    try {
      await _saveCover(id, Extractor.novel(await fetcher.html(url), url));
    } on FetchException {
      // Trang chương không mở lại được thì dùng bìa vẽ sẵn.
    }
    notifyListeners();
    return id;
  }

  Future<void> followNext(int bookId, {int limit = 2000, String? selector}) =>
      _run(bookId, (s) async {
        final last = (await db.chapters(bookId)).lastOrNull?.url;
        if (last == null) return;
        var url = (await readChapter(last, selector)).nextUrl;
        while (url != null && !s.stopRequested && s.done < limit) {
          await Future<void>.delayed(delay);
          final r = await readChapter(url, selector);
          if (!r.isUsable) {
            s.error = r.looksLocked
                ? '${r.title}: chương bị khoá hoặc cần đăng nhập'
                : '${r.title}: không nhận ra nội dung chương';
            return;
          }
          if (!await db.appendChapter(bookId, r.title, url, r.text)) return;
          s.done++;
          notifyListeners();
          url = r.nextUrl;
        }
      });

  /// Kiểm tra chương mới rồi tải các chương còn thiếu.
  Future<void> refresh(Book b) async {
    final src = b.sourceUrl;
    if (src == null) return;
    final rows = await db.chapters(b.id);
    if (rows.isNotEmpty && rows.first.url == src) return followNext(b.id);
    final n = await analyze(src);
    if (b.coverPath == null) await _saveCover(b.id, n);
    // Chỉ lấy chương sau chương mới nhất đang có, để không chèn lẫn các chương
    // đầu mà người dùng đã chọn bỏ qua khi tải.
    final known = {for (final r in rows) r.url};
    final last = n.chapters.lastIndexWhere((c) => known.contains(c.url));
    await db.upsertWebNovel(n.copyWith(chapters: n.chapters.sublist(last + 1)));
    notifyListeners();
    await download(b.id);
  }
}
