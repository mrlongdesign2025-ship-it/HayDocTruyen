import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/data/db.dart';
import 'package:truyen_reader/models.dart';
import 'package:truyen_reader/services/background.dart';
import 'package:truyen_reader/services/novel_service.dart';
import 'package:truyen_reader/services/page_fetcher.dart';

void main() {
  test('hiện thông báo khi đang tải và tắt khi xong', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('haydoctruyen/tai'), (c) async {
      calls.add(c);
      return c.method == 'show' ? true : null;
    });
    final dir = Directory.systemTemp.createTempSync('nen');
    final db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
    final svc = NovelService(
      db,
      PageFetcher(
        cookies: (_) async => '',
        rendered: (_) async => throw const FetchException('x'),
        client: MockClient((q) async {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          return http.Response.bytes(utf8.encode('<h1>Chương</h1><div class="chapter-content">${'<p>Hắn chậm rãi đi trên con đường núi quanh co giữa đêm mưa.</p>' * 20}</div>'), 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }),
      ),
      backoff: Duration.zero,
    );
    BackgroundDownloads(svc, db);
    final id = await svc.addNovel(NovelInfo(title: 'Kiếm Lai', sourceUrl: 'https://a.vn/k/', untilEnd: false, chapters: [for (var i = 1; i <= 90; i++) ChapterRef('Chương $i', 'https://a.vn/k/$i')]));
    await svc.download(id);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await db.book(id))!.downloaded, 90);
    expect(calls.map((c) => c.method).toList(), containsAllInOrder(['ask', 'show', 'hide']));
    expect(calls.last.method, 'hide');
    expect((calls.firstWhere((c) => c.method == 'show').arguments as Map)['title'], 'Đang tải Kiếm Lai');
    await db.close();
    dir.deleteSync(recursive: true);
  });
}
