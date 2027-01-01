import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models.dart';
import '../services/chapter_list.dart';
import '../services/extractor.dart';
import '../translate/quick_translator.dart';

/// Tủ truyện offline (SQLite).
class LibraryDb {
  LibraryDb(this._db, this._coverDir);
  final Database _db;
  final String _coverDir;

  static Future<LibraryDb> open(String dir, {DatabaseFactory? factory}) async {
    final covers = Directory(p.join(dir, 'covers'));
    await covers.create(recursive: true);
    final db = await (factory ?? databaseFactory).openDatabase(
      p.join(dir, 'library.db'),
      options: OpenDatabaseOptions(
        version: 5,
        onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
        onUpgrade: (d, from, _) async {
          if (from < 2) await _v2(d);
          if (from < 3) await _v3(d);
          if (from < 4) await _v4(d);
          if (from < 5) await _v5(d);
        },
        onCreate: (d, _) async {
          await d.execute(
            '''CREATE TABLE books(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL, author TEXT NOT NULL DEFAULT '',
            description TEXT NOT NULL DEFAULT '', cover_path TEXT,
            source_url TEXT, last_chapter INTEGER NOT NULL DEFAULT 0,
            last_offset REAL NOT NULL DEFAULT 0, touched_at INTEGER NOT NULL)''',
          );
          await d.execute('''CREATE TABLE chapters(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            book_id INTEGER NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            idx INTEGER NOT NULL, title TEXT NOT NULL, url TEXT, content TEXT,
            UNIQUE(book_id, idx))''');
          await d.execute('''CREATE TABLE bookmarks(
            url TEXT PRIMARY KEY, title TEXT NOT NULL)''');
          await d.execute(
            'CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT NOT NULL)',
          );
          await _v2(d);
          await _v3(d);
          await _v4(d);
          await _v5(d);
        },
      ),
    );
    // iPad đổi thư mục của app sau mỗi lần cập nhật: trỏ lại bìa về thư mục hiện tại.
    for (final r in await db.query('books', columns: ['id', 'cover_path'], where: 'cover_path IS NOT NULL')) {
      final old = r['cover_path'] as String, now = p.join(covers.path, p.basename(old));
      if (old != now) await db.update('books', {'cover_path': now}, where: 'id=?', whereArgs: [r['id']]);
    }
    return LibraryDb(db, covers.path);
  }

  static Future<void> _v2(Database d) async {
    for (final c in [
      "genres TEXT NOT NULL DEFAULT ''",
      'saved INTEGER NOT NULL DEFAULT 0',
      "lang TEXT NOT NULL DEFAULT 'vi'",
      "mode TEXT NOT NULL DEFAULT 'original'",
    ]) {
      await d.execute('ALTER TABLE books ADD COLUMN $c');
    }
    await d.execute('ALTER TABLE chapters ADD COLUMN vi_title TEXT');
    await d.execute('ALTER TABLE chapters ADD COLUMN vi_content TEXT');
    await d.execute('''CREATE TABLE names(
      book_id INTEGER NOT NULL REFERENCES books(id) ON DELETE CASCADE,
      zh TEXT NOT NULL, vi TEXT NOT NULL, PRIMARY KEY(book_id, zh))''');
    await d.execute('''CREATE TABLE reading_log(
      day TEXT PRIMARY KEY, seconds INTEGER NOT NULL DEFAULT 0,
      chapters INTEGER NOT NULL DEFAULT 0)''');
  }

  static Future<void> _v3(Database d) async {
    for (final c in ['until_end INTEGER NOT NULL DEFAULT 1', 'job INTEGER NOT NULL DEFAULT 0', 'selector TEXT']) {
      await d.execute('ALTER TABLE books ADD COLUMN $c');
    }
    await d.execute('ALTER TABLE chapters ADD COLUMN next_url TEXT');
  }

  /// Tên, bìa, thể loại người dùng tự đặt; tagged: đã hỏi trang nguồn về thể loại.
  static Future<void> _v4(Database d) async {
    for (final c in ['own_title TEXT', 'own_cover INTEGER NOT NULL DEFAULT 0', 'own_genres INTEGER NOT NULL DEFAULT 0', 'tagged INTEGER NOT NULL DEFAULT 0']) {
      await d.execute('ALTER TABLE books ADD COLUMN $c');
    }
  }

  /// Lần kiểm tra gần nhất: trang nguồn có bao nhiêu chương, chương mới nhất là gì.
  static Future<void> _v5(Database d) async {
    for (final c in ['listed INTEGER NOT NULL DEFAULT 0', 'latest TEXT', 'checked_at INTEGER NOT NULL DEFAULT 0']) {
      await d.execute('ALTER TABLE books ADD COLUMN $c');
    }
  }

  Future<void> setChecked(int id, int listed, String? latest) =>
      _db.update('books', {'listed': listed, 'latest': latest, 'checked_at': _now}, where: 'id=?', whereArgs: [id]);

  /// Đổi địa chỉ trang nguồn khi web chuyển nhà.
  Future<void> setSource(int id, String url) => _db.update('books', {'source_url': url, 'listed': 0, 'latest': null, 'checked_at': 0}, where: 'id=?', whereArgs: [id]);

  Future<void> close() => _db.close();
  int get _now => DateTime.now().millisecondsSinceEpoch;

  static const _bookSelect = '''SELECT b.*,
    (SELECT COUNT(*) FROM chapters c WHERE c.book_id=b.id) AS total,
    (SELECT COUNT(*) FROM chapters c WHERE c.book_id=b.id AND c.content IS NOT NULL) AS downloaded
    FROM books b''';

  Future<List<Book>> books() async => (await _db.rawQuery(
    '$_bookSelect ORDER BY b.touched_at DESC, b.id DESC',
  )).map(Book.fromRow).toList();

  Future<Book?> book(int id) async {
    final r = await _db.rawQuery('$_bookSelect WHERE b.id=?', [id]);
    return r.isEmpty ? null : Book.fromRow(r.first);
  }

  /// Thêm truyện web. Nếu đã có (cùng nguồn) thì chỉ thêm các chương mới.
  Future<int> upsertWebNovel(NovelInfo n) => _db.transaction((t) async {
    final found = await t.query(
      'books',
      columns: ['id'],
      where: 'source_url=?',
      whereArgs: [n.sourceUrl],
    );
    if (found.isNotEmpty) {
      final id = found.first['id'] as int;
      if (n.genres.isNotEmpty) await t.update('books', {'genres': n.genres.join('|'), 'tagged': 1}, where: 'id=? AND own_genres=0', whereArgs: [id]);
      await _merge(t, id, n.chapters, keepStart: false);
      return id;
    }
    final id = await t.insert('books', {
      'title': n.title,
      'author': n.author,
      'description': n.description,
      'source_url': n.sourceUrl,
      'genres': n.genres.join('|'),
      'tagged': 1,
      'until_end': n.untilEnd ? 1 : 0,
      ..._lang('${n.title} ${n.chapters.take(20).map((c) => c.title).join(' ')}'),
      'touched_at': _now,
    });
    await _merge(t, id, n.chapters, keepStart: false);
    return id;
  });

  /// Ghép mục lục mới vào truyện: thêm chương thiếu ở mọi vị trí, sửa thứ tự, cập
  /// nhật địa chỉ đã đổi. Trả về số chương thêm; null nếu mục lục không khớp truyện.
  Future<int?> mergeToc(int id, List<ChapterRef> toc) => _db.transaction((t) => _merge(t, id, toc, keepStart: true));

  static Future<int?> _merge(Transaction t, int id, List<ChapterRef> toc, {required bool keepStart}) async {
    final rows = _rows(await t.rawQuery(_chapterSelect(''), [id]));
    final seen = <String>{};
    final m = TocMerge.of(rows, [for (final c in toc) if (seen.add(Extractor.urlKey(c.url))) c], urlKey: Extractor.urlKey, keepStart: keepStart);
    if (!m.matched) return null;
    final reading = (await t.query('books', columns: ['last_chapter'], where: 'id=?', whereArgs: [id])).first['last_chapter'] as int;
    final b = t.batch();
    var moved = false;
    for (final (i, (row, _)) in m.order.indexed) {
      if (row != null && row.idx != i) moved = true;
    }
    // Đi vòng qua số âm để không đụng ràng buộc thứ tự duy nhất.
    if (moved) b.rawUpdate('UPDATE chapters SET idx=-idx-1 WHERE book_id=?', [id]);
    for (final (i, (row, ref)) in m.order.indexed) {
      if (row == null) {
        b.insert('chapters', {'book_id': id, 'idx': i, 'title': ref!.title, 'url': ref.url});
        continue;
      }
      final url = ref != null && Extractor.urlKey(row.url ?? '') != Extractor.urlKey(ref.url) ? ref.url : null;
      if (moved || url != null) {
        b.update('chapters', {'idx': i, if (url != null) ...{'url': url, 'next_url': null}}, where: 'id=?', whereArgs: [row.id]);
      }
      if (row.idx == reading && i != reading) b.update('books', {'last_chapter': i}, where: 'id=?', whereArgs: [id]);
    }
    await b.commit(noResult: true);
    return m.added;
  }

  static Map<String, Object> _lang(String sample) => QuickTranslator.looksChinese(sample)
      ? {'lang': 'zh', 'mode': ReadMode.quick.name}
      : const {};

  Future<void> setMode(int id, ReadMode m) =>
      _db.update('books', {'mode': m.name}, where: 'id=?', whereArgs: [id]);

  /// Ghi nhớ việc đang tải để mở lại app thì tải tiếp.
  Future<void> setJob(int id, {bool? running, bool? untilEnd, String? selector}) => _db.update(
    'books',
    {
      if (running != null) 'job': running ? 1 : 0,
      if (untilEnd != null) 'until_end': untilEnd ? 1 : 0,
      'selector': ?selector,
      'touched_at': _now,
    },
    where: 'id=?',
    whereArgs: [id],
  );

  Future<void> setSaved(int id, bool v) =>
      _db.update('books', {'saved': v ? 1 : 0}, where: 'id=?', whereArgs: [id]);

  Future<Map<String, String>> names(int bookId) async => {
    for (final r in await _db.query('names', where: 'book_id=?', whereArgs: [bookId], orderBy: 'zh'))
      r['zh'] as String: r['vi'] as String,
  };

  Future<void> setName(int bookId, String zh, String? vi) => vi == null
      ? _db.delete('names', where: 'book_id=? AND zh=?', whereArgs: [bookId, zh])
      : _db.insert('names', {
          'book_id': bookId,
          'zh': zh,
          'vi': vi,
        }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<(String title, String text)?> translated(int chapterId) async {
    final r = await _db.query(
      'chapters',
      columns: ['title', 'vi_title', 'vi_content'],
      where: 'id=? AND vi_content IS NOT NULL',
      whereArgs: [chapterId],
    );
    if (r.isEmpty) return null;
    return ((r.first['vi_title'] ?? r.first['title']) as String, r.first['vi_content'] as String);
  }

  Future<void> saveTranslated(int chapterId, String? title, String? text) => _db.update(
    'chapters',
    {'vi_title': title, 'vi_content': text},
    where: 'id=?',
    whereArgs: [chapterId],
  );

  static String _day(DateTime d) =>
      '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Future<void> logReading({int seconds = 0, int chapters = 0, DateTime? at}) => _db.rawInsert(
    '''INSERT INTO reading_log(day, seconds, chapters) VALUES(?,?,?)
       ON CONFLICT(day) DO UPDATE SET
       seconds = seconds + excluded.seconds, chapters = chapters + excluded.chapters''',
    [_day(at ?? DateTime.now()), seconds, chapters],
  );

  Future<List<DayLog>> readingLog() async => (await _db.query('reading_log', orderBy: 'day DESC', limit: 400))
      .map((r) => DayLog(DateTime.parse(r['day'] as String), r['seconds'] as int, r['chapters'] as int))
      .toList();

  Future<int> addParsedBook(ParsedBook n) async {
    final id = await _db.transaction((t) async {
      final id = await t.insert('books', {
        'title': n.title,
        'author': n.author,
        'description': n.description,
        'genres': n.genres.join('|'),
        ..._lang(n.chapters.map((c) => c.text).firstWhere((t) => t.length > 60, orElse: () => n.title)),
        'touched_at': _now,
      });
      final b = t.batch();
      for (var i = 0; i < n.chapters.length; i++) {
        b.insert('chapters', {
          'book_id': id,
          'idx': i,
          'title': n.chapters[i].title,
          'content': n.chapters[i].text,
        });
      }
      await b.commit(noResult: true);
      return id;
    });
    if (n.cover != null) await setCover(id, n.cover!);
    return id;
  }

  /// Lưu bìa. Bìa từ trang nguồn ([own] = false) không bao giờ đè bìa người dùng chọn.
  Future<void> setCover(int id, List<int> bytes, {bool own = false}) async {
    final b = await book(id);
    if (b == null || b.ownCover && !own) return;
    // Mỗi lần một tên file mới, để màn hình không hiện lại ảnh cũ trong bộ nhớ đệm.
    final f = File(p.join(_coverDir, '$id-${DateTime.now().microsecondsSinceEpoch}.img'));
    await f.writeAsBytes(bytes, flush: true);
    await _db.update('books', {'cover_path': f.path, 'own_cover': own ? 1 : 0}, where: 'id=?', whereArgs: [id]);
    await _dropCovers(id, keep: f.path);
  }

  /// Bỏ bìa đang dùng, trở về bìa vẽ sẵn.
  Future<void> clearCover(int id) async {
    await _db.update('books', {'cover_path': null, 'own_cover': 0}, where: 'id=?', whereArgs: [id]);
    await _dropCovers(id);
  }

  Future<void> _dropCovers(int id, {String? keep}) async {
    await for (final f in Directory(_coverDir).list()) {
      final n = p.basename(f.path);
      if (f is File && f.path != keep && (n == '$id.img' || n.startsWith('$id-'))) await f.delete();
    }
  }

  /// Đặt tên riêng; null hoặc rỗng là dùng lại tên gốc.
  Future<void> setTitle(int id, String? title) =>
      _db.update('books', {'own_title': (title ?? '').trim().isEmpty ? null : title!.trim()}, where: 'id=?', whereArgs: [id]);

  /// Thể loại từ trang nguồn không đè thể loại người dùng tự chọn.
  Future<void> setGenres(int id, List<String> genres, {bool own = false}) => _db.update(
    'books',
    {'genres': genres.join('|'), 'tagged': 1, if (own) 'own_genres': 1},
    where: own ? 'id=?' : 'id=? AND own_genres=0',
    whereArgs: [id],
  );

  /// Truyện web tải từ bản cũ, chưa có thể loại và chưa hỏi lại trang nguồn.
  Future<List<Book>> untagged() async =>
      (await _db.rawQuery("$_bookSelect WHERE b.tagged=0 AND b.genres='' AND b.source_url IS NOT NULL ORDER BY b.touched_at DESC")).map(Book.fromRow).toList();

  Future<void> deleteBook(int id) async {
    await _db.delete('chapters', where: 'book_id=?', whereArgs: [id]);
    await _db.delete('names', where: 'book_id=?', whereArgs: [id]);
    await _db.delete('books', where: 'id=?', whereArgs: [id]);
    await _dropCovers(id);
  }

  static String _chapterSelect(String where) => 'SELECT id, idx, title, url, next_url, content IS NOT NULL AS ok FROM chapters WHERE book_id=? $where ORDER BY idx';

  static List<ChapterRow> _rows(List<Map<String, Object?>> r) => [
    for (final x in r) ChapterRow(x['id'] as int, x['idx'] as int, x['title'] as String, x['url'] as String?, x['ok'] == 1, x['next_url'] as String?),
  ];

  Future<List<ChapterRow>> chapters(int bookId, {bool missing = false}) async => _rows(await _db.rawQuery(_chapterSelect(missing ? 'AND content IS NULL' : ''), [bookId]));

  Future<String?> content(int chapterId) async {
    final r = await _db.query(
      'chapters',
      columns: ['content'],
      where: 'id=?',
      whereArgs: [chapterId],
    );
    return r.isEmpty ? null : r.first['content'] as String?;
  }

  Future<void> saveContent(int chapterId, String text, [String? nextUrl]) => _db.update(
    'chapters',
    {'content': text, 'next_url': ?nextUrl},
    where: 'id=?',
    whereArgs: [chapterId],
  );

  /// Chèn một chương vào ngay sau vị trí [after]; null là nối vào cuối.
  /// Trả về null nếu truyện đã bị xoá hoặc đã có chương với địa chỉ này.
  Future<ChapterRow?> insertChapter(int bookId, String title, String url, String text, {int? after, String? nextUrl}) =>
      _db.transaction((t) async {
        final rows = await t.query('chapters', columns: ['idx', 'url'], where: 'book_id=?', whereArgs: [bookId], orderBy: 'idx');
        final key = Extractor.urlKey(url);
        if (rows.any((r) => r['url'] != null && Extractor.urlKey(r['url'] as String) == key)) return null;
        if ((await t.query('books', columns: ['id'], where: 'id=?', whereArgs: [bookId])).isEmpty) return null;
        final end = rows.isEmpty ? 0 : (rows.last['idx'] as int) + 1;
        final at = after == null ? end : after + 1;
        if (at < end) {
          // Đi vòng qua số âm để không đụng ràng buộc thứ tự duy nhất.
          await t.rawUpdate('UPDATE chapters SET idx=-idx-2 WHERE book_id=? AND idx>=?', [bookId, at]);
          await t.rawUpdate('UPDATE chapters SET idx=-idx-1 WHERE book_id=? AND idx<0', [bookId]);
          await t.rawUpdate('UPDATE books SET last_chapter=last_chapter+1 WHERE id=? AND last_chapter>=?', [bookId, at]);
        }
        final id = await t.insert('chapters', {'book_id': bookId, 'idx': at, 'title': title, 'url': url, 'content': text, 'next_url': nextUrl});
        return ChapterRow(id, at, title, url, true, nextUrl);
      });

  Future<void> saveProgress(int bookId, int idx, double offset) => _db.update(
    'books',
    {'last_chapter': idx, 'last_offset': offset, 'touched_at': _now},
    where: 'id=?',
    whereArgs: [bookId],
  );

  Future<List<(String url, String title)>> bookmarks() async =>
      (await _db.query(
        'bookmarks',
        orderBy: 'title COLLATE NOCASE',
      )).map((r) => (r['url'] as String, r['title'] as String)).toList();

  Future<void> addBookmark(String url, String title) => _db.insert(
    'bookmarks',
    {'url': url, 'title': title},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> removeBookmark(String url) =>
      _db.delete('bookmarks', where: 'url=?', whereArgs: [url]);

  Future<Map<String, String>> settings() async => {
    for (final r in await _db.query('settings'))
      r['k'] as String: r['v'] as String,
  };

  Future<void> saveSetting(String k, String v) => _db.insert('settings', {
    'k': k,
    'v': v,
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}
