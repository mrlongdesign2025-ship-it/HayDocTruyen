// Chạy trên máy Windows của GitHub: trình duyệt ẩn, SQLite và phần phát âm thanh.
// Không nằm trong test/ vì cần một cửa sổ Windows thật.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages, uri_does_not_exist
import 'package:integration_test/integration_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/data/db.dart';
import 'package:truyen_reader/services/neural_speaker.dart';
import 'package:truyen_reader/services/novel_service.dart';
import 'package:truyen_reader/services/page_fetcher.dart';
import 'package:truyen_reader/services/web_env.dart';

void main() {
  // ignore: undefined_identifier
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('hdt');
    expect(await prepareWebView('${dir.path}/web'), true, reason: 'máy không có WebView2');
  });

  // Trang chặn tải trực tiếp (403) và dựng nội dung bằng JavaScript: phải qua trình duyệt ẩn.
  testWidgets('tải và cập nhật truyện qua trình duyệt ẩn', (t) async {
    await t.runAsync(() async {
      var count = 5;
      final server = await HttpServer.bind('127.0.0.1', 0);
      final root = 'http://127.0.0.1:${server.port}';
      server.listen((r) async {
        final browser = r.headers.value('sec-fetch-mode') != null || (r.headers.value('accept') ?? '').contains('text/html');
        r.response.headers.contentType = ContentType.html;
        if (!browser) {
          r.response.statusCode = 403;
        } else {
          final n = int.tryParse(RegExp(r'(\d+)\.html').firstMatch(r.uri.path)?[1] ?? '');
          final html = n == null
              ? '<h1>傲世丹神</h1><dl>${[for (var i = 1; i <= count; i++) '<dd><a href="/book/12/$i.html">${i == 3 ? '完本感言' : '第$i章 風起'}</a></dd>'].join()}</dl>'
              : '<h1>第$n章 風起</h1><div id="content">${'他緩緩睜開了眼睛，體內的靈氣頓時湧動起來。' * 12}</div>';
          r.response.add(utf8.encode('<meta charset="utf-8"><body><script>document.body.innerHTML=${jsonEncode(html)}</script></body>'));
        }
        await r.response.close();
      });
      sqfliteFfiInit();
      final db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
      final svc = NovelService(db, PageFetcher(retryDelay: Duration.zero), backoff: Duration.zero);
      final id = await svc.addNovel(await svc.analyze('$root/book/12/'));
      await svc.download(id);
      expect((await db.book(id))!.downloaded, 5);
      count = 8;
      final r = await svc.refresh((await db.book(id))!);
      expect([r.added, r.listed], [3, 8]);
      await db.close();
      await server.close(force: true);
    });
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('mở trang thật', (t) async {
    await t.runAsync(() async {
      try {
        final w = Stopwatch()..start();
        final h = await PageFetcher().html('https://uukanshu.cc/book/27493/', usable: (h) => h.contains('chapterlist'));
        printOnFailure(h.substring(0, 200));
        // ignore: avoid_print
        print('TRANG THẬT: ${h.contains('chapterlist') ? 'đọc được' : 'bị chặn'} ${h.length} ký tự, ${w.elapsedMilliseconds} ms');
      } catch (e) {
        // ignore: avoid_print
        print('TRANG THẬT: $e');
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('phát một tệp âm thanh', (t) async {
    await t.runAsync(() async {
      const rate = 16000, n = rate ~/ 2;
      final b = BytesBuilder()
        ..add(ascii.encode('RIFF'))
        ..add((ByteData(4)..setUint32(0, 36 + n * 2, Endian.little)).buffer.asUint8List())
        ..add(ascii.encode('WAVEfmt '))
        ..add((ByteData(20)..setUint32(0, 16, Endian.little)..setUint16(4, 1, Endian.little)..setUint16(6, 1, Endian.little)..setUint32(8, rate, Endian.little)..setUint32(12, rate * 2, Endian.little)..setUint16(16, 2, Endian.little)..setUint16(18, 16, Endian.little)).buffer.asUint8List())
        ..add(ascii.encode('data'))
        ..add((ByteData(4)..setUint32(0, n * 2, Endian.little)).buffer.asUint8List())
        ..add(Uint8List(n * 2));
      final f = File('${dir.path}\\a.wav')..writeAsBytesSync(b.takeBytes());
      try {
        final w = Stopwatch()..start();
        await DeviceAudioOut().play(f.path, 1.25).timeout(const Duration(seconds: 20));
        // ignore: avoid_print
        print('ÂM THANH: phát xong sau ${w.elapsedMilliseconds} ms');
      } catch (e) {
        // ignore: avoid_print
        print('ÂM THANH: $e'); // máy GitHub có thể không có loa
      }
    });
  }, timeout: const Timeout(Duration(minutes: 1)));
}
