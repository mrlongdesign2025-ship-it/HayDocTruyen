import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/data/db.dart';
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
  final hits = <String, int>{};
  final body = 'Nội dung chương rất dài để thử nghiệm bộ bóc tách. ' * 8;

  String page(String path) {
    final m = RegExp(r'^/kiem-lai/chuong-(\d+)/$').firstMatch(path);
    if (m != null) {
      final n = int.parse(m[1]!);
      if (locked.contains(n)) {
        return '<h1>Chương $n</h1><div id="chapter-c">Vui lòng đăng nhập để đọc</div>';
      }
      return '<h1>Chương $n</h1><div id="chapter-c"><p>$body $n.</p></div>'
          '${n < chapters ? '<a href="/kiem-lai/chuong-${n + 1}/">Chương sau</a>' : ''}';
    }
    final p = int.parse(RegExp(r'trang-(\d+)').firstMatch(path)?[1] ?? '1');
    final from = (p - 1) * 5 + 1;
    return '<h1>Kiếm Lai</h1><meta property="og:image" content="/bia.jpg">'
        '${[for (var i = from; i < from + 5 && i <= chapters; i++) '<a href="/kiem-lai/chuong-$i/">Chương $i</a>'].join()}'
        '<a href="/kiem-lai/trang-${(chapters / 5).ceil()}/">Cuối</a>';
  }

  setUp(() async {
    HttpOverrides.global = null;
    sqfliteFfiInit();
    locked = {};
    chapters = 12;
    hits.clear();
    server = await HttpServer.bind('127.0.0.1', 0);
    root = 'http://127.0.0.1:${server.port}';
    server.listen((r) async {
      final p = r.uri.path;
      hits[p] = (hits[p] ?? 0) + 1;
      if (p == '/kiem-lai/chuong-3/' && hits[p] == 1) {
        r.response.statusCode = 503; // lỗi tạm thời, phải tự thử lại
      } else if (p == '/bia.jpg') {
        r.response.add([0xFF, 0xD8, 0xFF, ...List.filled(200, 1)]);
      } else {
        r.response.headers.contentType = ContentType.html;
        r.response.add(utf8.encode(page(p)));
      }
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
    expect(hits.containsKey('/kiem-lai/chuong-8/'), false);
    locked = {};
    await svc.download(id);
    expect((await db.book(id))!.downloaded, 12);
  });

  test('lần theo nút chương sau, chạy tiếp không trùng', () async {
    final u = '$root/kiem-lai/chuong-1/';
    final id = await svc.addFromChapter(
      u,
      (await svc.readChapter(u)),
      'Kiếm Lai',
    );
    await svc.followNext(id, limit: 4);
    expect((await db.book(id))!.total, 5);
    await svc.refresh((await db.book(id))!);
    expect((await db.book(id))!.total, 12);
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

  test('xoá truyện xoá cả chương và bìa', () async {
    final id = await svc.addNovel(await svc.analyze('$root/kiem-lai/'));
    final cover = File((await db.book(id))!.coverPath!);
    await db.deleteBook(id);
    expect(await db.books(), isEmpty);
    expect(await db.chapters(id), isEmpty);
    expect(cover.existsSync(), false);
  });
}
