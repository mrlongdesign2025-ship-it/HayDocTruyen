import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/data/db.dart';
import 'package:truyen_reader/models.dart';
import 'package:truyen_reader/services/novel_service.dart';
import 'package:truyen_reader/services/page_fetcher.dart';

/// Trang truyện giả lập chạy trên máy, đi qua HTTP thật.
void main() {
  late HttpServer server;
  late Directory dir;
  late LibraryDb db;
  late NovelService svc;
  late String root;
  var locked = <int>{};
  var chapters = 12;
  var listed = <int>{}; // chỉ liệt kê các chương này trên trang truyện
  var rolling = false; // thanh phân trang chỉ lộ trang kế
  var nextLink = true;
  var gone = <int>{};
  int Function(int n, int hit) status = (_, _) => 200;
  final hits = <String, int>{};
  var latency = Duration.zero;
  var slow = <int, Duration>{}; // riêng các chương này trả lời chậm
  var now = 0, peak = 0;
  final body = 'Nội dung chương rất dài để thử nghiệm bộ bóc tách. ' * 8;

  String page(String path) {
    final m = RegExp(r'^/kiem-lai/chuong-(\d+)/$').firstMatch(path);
    if (m != null) {
      final n = int.parse(m[1]!);
      if (locked.contains(n)) {
        return '<h1>Chương $n</h1><div id="chapter-c">Vui lòng đăng nhập để đọc</div>';
      }
      return '<h1>Chương $n</h1><div id="chapter-c"><p>$body $n.</p></div>'
          '${n < chapters && nextLink ? '<a href="/kiem-lai/chuong-${n + 1}/">Chương sau</a>' : ''}';
    }
    if (listed.isNotEmpty) return '<h1>Kiếm Lai</h1><p>Thể loại: Tiên hiệp</p>${[for (final i in listed) '<a href="/kiem-lai/chuong-$i/">Chương $i</a>'].join()}';
    final p = int.parse(RegExp(r'trang-(\d+)').firstMatch(path)?[1] ?? '1');
    final from = (p - 1) * 5 + 1;
    return '<h1>Kiếm Lai</h1><p>Thể loại: Tiên hiệp</p><meta property="og:image" content="/bia.jpg">'
        '${[for (var i = from; i < from + 5 && i <= chapters; i++) '<a href="/kiem-lai/chuong-$i/">Chương $i</a>'].join()}'
        '<a href="/kiem-lai/trang-${rolling ? (p * 5 < chapters ? p + 1 : p) : (chapters / 5).ceil()}/">Cuối</a>';
  }

  setUp(() async {
    HttpOverrides.global = null;
    sqfliteFfiInit();
    locked = {};
    chapters = 12;
    listed = {};
    rolling = false;
    nextLink = true;
    gone = {};
    status = (_, _) => 200;
    latency = Duration.zero;
    slow = {};
    hits.clear();
    server = await HttpServer.bind('127.0.0.1', 0);
    root = 'http://127.0.0.1:${server.port}';
    server.listen((r) async {
      final p = r.uri.path;
      if (++now > peak) peak = now;
      final wait = slow[int.tryParse(RegExp(r'chuong-(\d+)').firstMatch(p)?[1] ?? '')] ?? latency;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      hits[p] = (hits[p] ?? 0) + 1;
      if (p == '/kiem-lai/chuong-3/' && hits[p] == 1) {
        r.response.statusCode = 503; // lỗi tạm thời, phải tự thử lại
      } else if (RegExp(r'chuong-(\d+)').firstMatch(p) case final m? when gone.contains(int.parse(m[1]!)) || int.parse(m[1]!) > chapters) {
        r.response.statusCode = 404;
      } else if (RegExp(r'chuong-(\d+)').firstMatch(p) case final m? when status(int.parse(m[1]!), hits[p]!) != 200) {
        r.response.statusCode = status(int.parse(m[1]!), hits[p]!);
      } else if (p == '/bia.jpg') {
        r.response.add([0xFF, 0xD8, 0xFF, ...List.filled(200, 1)]);
      } else {
        r.response.headers.contentType = ContentType.html;
        r.response.add(utf8.encode(page(p)));
      }
      now--;
      await r.response.close();
    });
    dir = await Directory.systemTemp.createTemp('lib');
    db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
    svc = NovelService(
      db,
      PageFetcher(
        cookies: (_) async => '',
        rendered: (_) async => throw const FetchException('không có WebView'),
        retryDelay: Duration.zero,
      ),
      delay: Duration.zero,
      backoff: Duration.zero,
    );
  });
  tearDown(() async {
    await db.close();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('bóc mục lục nhiều trang, tải, rồi cập nhật chương mới', () async {
    final n = await svc.analyze('$root/kiem-lai/');
    expect(n.chapters.length, 12);
    final id = await svc.addNovel(n);
    await svc.download(id);
    var b = (await db.book(id))!;
    expect([b.total, b.downloaded], [12, 12]);
    expect(b.coverPath, isNotNull);
    expect(svc.state(id)!.error, null);

    chapters = 14;
    await svc.refresh(b);
    b = (await db.books()).single;
    expect([b.total, b.downloaded], [14, 14]);
    expect((await db.chapters(id)).last.title, 'Chương 14');
    expect(hits['/kiem-lai/chuong-1/'], 1); // không tải lại chương cũ
  });

  test('gặp chương khoá thì dừng, mở khoá thì tải tiếp được', () async {
    locked = {for (var i = 5; i <= 12; i++) i};
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    await svc.download(id);
    expect((await db.book(id))!.downloaded, 4);
    expect(svc.state(id)!.error, contains('đăng nhập'));
    locked = {};
    await svc.download(id);
    expect((await db.book(id))!.downloaded, 12);
  });

  test('chương tải xong muộn không xoá mất lý do dừng', () async {
    chapters = 15;
    listed = {for (var i = 10; i <= 15; i++) i};
    locked = {for (var i = 11; i <= 15; i++) i};
    // Chương 10 về sau khi các chương khoá đã làm lượt tải phải dừng.
    latency = const Duration(milliseconds: 100);
    slow = {10: const Duration(milliseconds: 1500)};
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    await svc.download(id);
    expect((await db.book(id))!.downloaded, 1);
    expect(svc.state(id)!.error, contains('đăng nhập'));
  });

  test('đoạn trả phí dài: thôi dò sớm, không gõ cửa từng chương', () async {
    chapters = 300;
    locked = {for (var i = 5; i <= 300; i++) i};
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    await svc.download(id);
    expect((await db.book(id))!.downloaded, 4);
    expect(hits.keys.where((k) => k.contains('chuong-')).length, lessThan(25));
  });

  test('tải nhiều chương cùng lúc, chậm lại khi trang quá tải', () async {
    chapters = 400;
    latency = const Duration(milliseconds: 40);
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    peak = 0;
    final w = Stopwatch()..start();
    await svc.download(id);
    // ignore: avoid_print
    print('400 chương: ${w.elapsedMilliseconds} ms, cùng lúc $peak');
    expect((await db.book(id))!.downloaded, 400);
    expect(peak, greaterThan(12));
    expect(w.elapsedMilliseconds, lessThan(400 * 40 ~/ 4));
    await svc.remove(id);

    // Trang chỉ chịu được 5 yêu cầu cùng lúc.
    chapters = 150;
    peak = 0;
    status = (_, _) => now > 5 ? 429 : 200;
    final slow = NovelService(db, svc.fetcher, backoff: const Duration(milliseconds: 20));
    final b = await slow.addNovel(await slow.analyze('$root/kiem-lai/'));
    await slow.download(b);
    expect((await db.book(b))!.downloaded, 150);
    expect(slow.state(b)!.error, null);
  });

  test('lần theo nút chương sau, chạy tiếp không trùng', () async {
    final u = '$root/kiem-lai/chuong-1/';
    final id = await svc.addFromChapter(
      u,
      (await svc.readChapter(u)),
      'Kiếm Lai',
    );
    await svc.download(id);
    expect((await db.book(id))!.total, 12);
    chapters = 15;
    expect((await svc.refresh((await db.book(id))!)).added, 3);
    expect((await db.chapters(id)).last.title, 'Chương 15');
    expect((await svc.refresh((await db.book(id))!)).added, 0);
  });

  test(
    'chọn một khoảng chương rồi cập nhật không chèn chương cũ vào cuối',
    () async {
      final n = await svc.analyze('$root/kiem-lai/');
      final id = await svc.addNovel(
        n.copyWith(chapters: n.chapters.sublist(5, 10)),
      );
      await svc.refresh((await db.book(id))!);
      expect((await db.chapters(id)).map((c) => c.title), [
        for (var i = 6; i <= 12; i++) 'Chương $i',
      ]);
    },
  );

  Future<List<String>> grab() async {
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    await svc.download(id);
    final c = await db.chapters(id);
    expect(c.every((x) => x.hasContent), true);
    expect([for (final (i, x) in c.indexed) x.idx == i].every((x) => x), true);
    return [for (final x in c) x.title];
  }

  List<String> all(int n) => [for (var i = 1; i <= n; i++) 'Chương $i'];

  test('trang chỉ liệt kê 100 chương đầu và vài chương mới: lấp đủ ở giữa', () async {
    chapters = 260;
    listed = {for (var i = 1; i <= 100; i++) i, 248, 249, 250};
    expect(await grab(), all(260));
    expect(hits['/kiem-lai/chuong-50/'], 1);
  });

  test('mục lục chỉ có chương đầu, không có nút chương sau: đoán địa chỉ kế tiếp', () async {
    chapters = 30;
    listed = {1, 2};
    nextLink = false;
    expect(await grab(), all(30));
  });

  test('bị chặn vì tải nhanh thì chờ rồi tải tiếp, không bỏ chương nào', () async {
    chapters = 40;
    status = (n, hit) => n >= 20 && n < 26 && hit <= 2 ? 429 : 200;
    expect(await grab(), all(40));
  });

  test('phân trang kiểu 1 2 3 …: đi tới hết', () async {
    chapters = 63;
    rolling = true;
    expect((await svc.analyze('$root/kiem-lai/')).chapters.length, 63);
  });

  test('chương bị xoá trên trang nguồn: bỏ qua chương đó, tải các chương khác và báo rõ', () async {
    gone = {5};
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    await svc.download(id);
    final b = (await db.book(id))!;
    expect([b.downloaded, b.downloading], [11, false]);
    expect(svc.state(id)!.error, contains('Chương 5'));
  });

  test('chặn hẳn: dừng, ghi nhớ và tự tải tiếp khi mở lại app', () async {
    var blocked = true;
    status = (n, _) => blocked && n >= 7 ? 403 : 200;
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    await svc.download(id);
    expect([(await db.book(id))!.downloaded, (await db.book(id))!.downloading], [6, true]);
    expect(svc.state(id)!.error, contains('tự tải tiếp'));
    blocked = false;
    await svc.resume();
    await svc.download(id); // chờ lượt đang chạy
    expect([(await db.book(id))!.downloaded, (await db.book(id))!.downloading], [12, false]);
  });

  test('chọn khoảng chương thì dừng đúng chỗ; dừng tay và xoá khi đang tải', () async {
    final n = await svc.analyze('$root/kiem-lai/');
    final id = await svc.addNovel(n.copyWith(chapters: n.chapters.sublist(0, 4), untilEnd: false));
    await svc.download(id);
    expect((await db.book(id))!.total, 4);
    await db.deleteBook(id);

    chapters = 500;
    final big = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    final run = svc.download(big);
    while ((svc.state(big)?.done ?? 0) < 5) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    svc.stop(big);
    await run;
    expect((await db.book(big))!.downloading, false);
    unawaited(svc.download(big));
    await svc.remove(big);
    expect(await db.books(), isEmpty);
  });

  test('nâng cấp tủ truyện cũ giữ nguyên truyện', () async {
    final d = await databaseFactoryFfi.openDatabase('${dir.path}/cu/library.db', options: OpenDatabaseOptions(version: 2, onCreate: (d, _) async {
      await d.execute("CREATE TABLE books(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, author TEXT NOT NULL DEFAULT '', description TEXT NOT NULL DEFAULT '', cover_path TEXT, source_url TEXT, last_chapter INTEGER NOT NULL DEFAULT 0, last_offset REAL NOT NULL DEFAULT 0, touched_at INTEGER NOT NULL, genres TEXT NOT NULL DEFAULT '', saved INTEGER NOT NULL DEFAULT 0, lang TEXT NOT NULL DEFAULT 'vi', mode TEXT NOT NULL DEFAULT 'original')");
      await d.execute('CREATE TABLE chapters(id INTEGER PRIMARY KEY AUTOINCREMENT, book_id INTEGER NOT NULL, idx INTEGER NOT NULL, title TEXT NOT NULL, url TEXT, content TEXT, vi_title TEXT, vi_content TEXT, UNIQUE(book_id, idx))');
      await d.insert('books', {'title': 'Cũ', 'source_url': '$root/kiem-lai/', 'touched_at': 1});
      for (final (i, n) in [1, 2, 3, 9, 10].indexed) {
        await d.insert('chapters', {'book_id': 1, 'idx': i, 'title': 'Chương $n', 'url': '$root/kiem-lai/chuong-$n/', 'content': 'cũ $n'});
      }
    }));
    await d.close();
    final old = await LibraryDb.open('${dir.path}/cu', factory: databaseFactoryFfi);
    addTearDown(old.close);
    final sv = NovelService(old, svc.fetcher, delay: Duration.zero, backoff: Duration.zero);
    // Truyện bị thiếu chương 4 tới 8 từ bản trước: cập nhật là lấp đủ.
    expect((await sv.refresh((await old.books()).single)).added, 7);
    expect([for (final c in await old.chapters(1)) c.title], all(12));
  });

  test('tên, bìa, thể loại tự đặt không bị trang nguồn ghi đè; bỏ tự đặt thì trở về gốc', () async {
    final n = await svc.analyze('$root/kiem-lai/');
    final id = await svc.addNovel(n);
    Future<Book> now() async => (await db.book(id))!;
    final first = (await now()).coverPath!;
    final mine = [0xFF, 0xD8, 0xFF, ...List.filled(100, 7)];
    await db.setTitle(id, '  Kiếm Của Tôi ');
    await db.setCover(id, mine, own: true);
    await db.setGenres(id, ['Kiếm hiệp'], own: true);
    await svc.addNovel(NovelInfo(title: n.title, sourceUrl: n.sourceUrl, coverUrl: n.coverUrl, genres: const ['Khác hẳn'], chapters: n.chapters));
    var b = await now();
    expect((b.title, b.ownTitle), (n.title, 'Kiếm Của Tôi'));
    expect(b.genres, ['Kiếm hiệp']);
    expect(File(b.coverPath!).readAsBytesSync(), mine);
    expect(b.coverPath, isNot(first));
    expect(File(first).existsSync(), false);
    await db.setTitle(id, ' ');
    await svc.restoreCover(b);
    b = await now();
    expect((b.ownTitle, b.ownCover), (null, false));
    expect(File(b.coverPath!).readAsBytesSync(), isNot(mine));
  });

  test('truyện từ bản cũ tự lấy thể loại một lần', () async {
    final id = await db.upsertWebNovel(NovelInfo(title: 'Kiếm Lai', sourceUrl: '$root/kiem-lai/'));
    expect(await db.untagged(), isEmpty);
    await db.close();
    final raw = await databaseFactoryFfi.openDatabase('${dir.path}/library.db');
    await raw.update('books', {'tagged': 0, 'genres': ''});
    await raw.close();
    db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
    svc = NovelService(db, svc.fetcher, delay: Duration.zero, backoff: Duration.zero);
    expect((await db.untagged()).single.id, id);
    await svc.fillGenres();
    expect((await db.book(id))!.genres, ['Tiên hiệp']);
    expect(await db.untagged(), isEmpty);
  });

  test('thư mục app đổi chỗ (iPad cập nhật app) vẫn thấy bìa', () async {
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    await db.close();
    final moved = Directory('${dir.path}-moi');
    await Directory(dir.path).rename(moved.path);
    addTearDown(() => moved.delete(recursive: true));
    await Directory(dir.path).create();
    final again = await LibraryDb.open(moved.path, factory: databaseFactoryFfi);
    final c = (await again.book(id))!.coverPath!;
    expect(c, startsWith(moved.path));
    expect(File(c).existsSync(), true);
    await again.close();
    db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
  });

  test('xoá truyện xoá cả chương và bìa', () async {
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    final cover = File((await db.book(id))!.coverPath!);
    await db.deleteBook(id);
    expect(await db.books(), isEmpty);
    expect(await db.chapters(id), isEmpty);
    expect(cover.existsSync(), false);
  });
}
