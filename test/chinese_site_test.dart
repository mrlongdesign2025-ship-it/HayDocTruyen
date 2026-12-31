import 'dart:io';
import 'dart:typed_data';

import 'package:charset/charset.dart' show gbk;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/data/db.dart';
import 'package:truyen_reader/models.dart';
import 'package:truyen_reader/services/content_service.dart';
import 'package:truyen_reader/services/extractor.dart';
import 'package:truyen_reader/services/file_import.dart';
import 'package:truyen_reader/services/novel_service.dart';
import 'package:truyen_reader/services/page_fetcher.dart';
import 'package:truyen_reader/services/settings.dart';
import 'package:truyen_reader/translate/quick_translator.dart';

class _NoSecret implements SecretStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String? value) async {}
}

void main() {
  sqfliteFfiInit();
  final body = '他缓缓睁开了眼睛，体内的灵气顿时涌动起来。' * 6;

  String page(String p) {
    final m = RegExp(r'^/book/12/(\d+)(?:_(\d))?\.html$').firstMatch(p);
    if (m != null) {
      final id = int.parse(m[1]!), part = int.parse(m[2] ?? '1');
      final n = id - 100;
      final next = part == 1
          ? '<a href="${id}_2.html">下一页</a>'
          : (n < 12 ? '<a href="${id + 1}.html">下一章</a>' : '<a href="/book/12/">返回目录</a>');
      return '<meta charset="gbk"><h1>第$n章 风起</h1><div id="content">　　$body<br><br>第$part页<br>天才一秒记住本站地址</div>'
          '<a href="${id - 1}.html">上一章</a>$next';
    }
    final two = p.contains('index_2');
    const zh = ['', '一', '二', '三', '四', '五', '六', '七', '八', '九', '十', '十一', '十二'];
    return '<meta charset="gbk"><meta property="og:novel:category" content="玄幻小说"><h1>青云剑</h1>'
        '<p>作者：王小明 状态：连载</p>'
        '<select><option value="/book/12/index_1.html">第1-6章</option><option value="/book/12/index_2.html">第7-12章</option></select>'
        '<dl><dd><a href="/book/12/112.html">第十二章 风起</a></dd></dl>'
        '<dl>${[for (var i = two ? 7 : 1; i <= (two ? 12 : 6); i++) '<dd><a href="/book/12/${100 + i}.html">第${zh[i]}章 风起</a></dd>'].join()}</dl>';
  }

  test('trang GBK, mục lục <select>, chương chia hai trang', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) async {
      r.response.headers.set('content-type', 'text/html');
      r.response.add(gbk.encode(page(r.uri.path)));
      await r.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('zh');
    final db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
    final svc = NovelService(
      db,
      PageFetcher(cookies: (_) async => '', rendered: (_) async => throw const FetchException('x')),
      delay: Duration.zero,
    );
    final n = await svc.analyze('http://127.0.0.1:${server.port}/book/12/');
    expect([n.title, n.author, n.genres], ['青云剑', '王小明', ['玄幻小说']]);
    expect(n.chapters.map((c) => c.url.split('/').last), [for (var i = 101; i <= 112; i++) '$i.html']);

    final id = await svc.addNovel(n);
    final b = (await db.book(id))!;
    expect([b.lang, b.mode], ['zh', ReadMode.quick]);
    await svc.download(id);
    final text = (await db.content((await db.chapters(id)).first.id))!;
    expect(text, contains('第1页'));
    expect(text, contains('第2页'));
    expect(text, isNot(contains('天才一秒')));

    final u = 'http://127.0.0.1:${server.port}/book/12/108.html';
    final chain = await svc.addFromChapter(u, await svc.readChapter(u), 'x');
    await svc.download(chain);
    expect((await db.chapters(chain)).map((c) => c.title), [for (var i = 8; i <= 12; i++) '第$i章 风起']);

    // Mất mạng: mọi chương đã tải vẫn mở ra tiếng Việt, bản gốc còn nguyên.
    await server.close(force: true);
    final q = QuickTranslator.fromGzip(File('assets/dict/zhvi.tsv.gz').readAsBytesSync());
    final content = ContentService(db, svc, Settings(db, _NoSecret()), quick: () async => q);
    final w = Stopwatch()..start();
    for (final c in await db.chapters(id)) {
      final t = await content.load(b, c, b.mode);
      expect(t.speech, 'vi-VN');
      expect('${t.title} ${t.lines.join()}'.runes.any(QuickTranslator.isHan), false, reason: t.lines.first);
      expect(t.title, startsWith('Chương '));
      expect(t.lines.join(), contains('mở mắt'));
      expect((await content.load(b, c, ReadMode.original)).title, startsWith('第'));
    }
    expect(w.elapsedMilliseconds, lessThan(3000));
    await db.close();
    await dir.delete(recursive: true);
  });

  test('TXT tiếng Trung mã GBK', () {
    final r = FileImport.parseSync('a.txt', Uint8List.fromList(gbk.encode('第一章 起\n$body\n第二章 落\n$body')));
    expect(r.chapters.map((c) => c.title), ['第一章 起', '第二章 落']);
    expect(r.chapters.first.text, body);
  });

  test('chuong-1 → chuong-2 là chương sau, không phải trang tiếp', () {
    final c = Extractor.chapter(
      '<h1>Chương 1</h1><div id="chapter-c">${'Một đoạn văn dài. ' * 30}</div><a href="/t/chuong-2/">Tiếp</a><a href="/t/chuong-2.html">Sau</a>',
      'https://a.vn/t/chuong-1/',
    );
    expect(c.nextPart, null);
    expect(c.nextUrl, 'https://a.vn/t/chuong-2/');
  });

  test('nâng cấp dữ liệu từ bản 1 giữ nguyên tủ truyện', () async {
    final dir = await Directory.systemTemp.createTemp('up');
    final old = await databaseFactoryFfi.openDatabase('${dir.path}/library.db',
        options: OpenDatabaseOptions(version: 1, onCreate: (d, _) async {
          await d.execute("CREATE TABLE books(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, author TEXT NOT NULL DEFAULT '', description TEXT NOT NULL DEFAULT '', cover_path TEXT, source_url TEXT, last_chapter INTEGER NOT NULL DEFAULT 0, last_offset REAL NOT NULL DEFAULT 0, touched_at INTEGER NOT NULL)");
          await d.execute('CREATE TABLE chapters(id INTEGER PRIMARY KEY AUTOINCREMENT, book_id INTEGER NOT NULL REFERENCES books(id) ON DELETE CASCADE, idx INTEGER NOT NULL, title TEXT NOT NULL, url TEXT, content TEXT, UNIQUE(book_id, idx))');
          await d.execute('CREATE TABLE bookmarks(url TEXT PRIMARY KEY, title TEXT NOT NULL)');
          await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT NOT NULL)');
          await d.insert('books', {'title': 'Cũ', 'touched_at': 1, 'last_chapter': 3});
        }));
    await old.close();
    final db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
    final b = (await db.books()).single;
    expect([b.title, b.lastChapter, b.saved, b.lang], ['Cũ', 3, false, 'vi']);
    await db.logReading(seconds: 60, chapters: 1);
    await db.logReading(seconds: 30);
    expect((await db.readingLog()).single.seconds, 90);
    await db.close();
    await dir.delete(recursive: true);
  });
}
