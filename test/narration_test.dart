import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/app_scope.dart';
import 'package:truyen_reader/data/db.dart';
import 'package:truyen_reader/models.dart';
import 'package:truyen_reader/services/content_service.dart';
import 'package:truyen_reader/services/narration.dart';
import 'package:truyen_reader/services/page_fetcher.dart';
import 'package:truyen_reader/services/settings.dart';
import 'package:truyen_reader/services/voices.dart';
import 'package:truyen_reader/services/stats.dart';
import 'package:truyen_reader/translate/quick_translator.dart';

class FakeSpeaker extends Speaker {
  final said = <String>[];
  bool block = false;
  Completer<void>? hold;
  String lang = '';
  double rate = 0;
  @override
  Future<void> configure(String l, double r) async {
    lang = l;
    rate = r;
  }

  @override
  Future<void> speak(String t) async {
    said.add(t);
    if (block) return (hold = Completer()).future;
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<void> stop() async {
    hold?.complete();
    hold = null;
  }
}

class MemorySecret implements SecretStore {
  String? v;
  @override
  Future<String?> read() async => v;
  @override
  Future<void> write(String? x) async => v = x;
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late LibraryDb db;
  late FakeSpeaker sp;
  late Services s;
  final q = QuickTranslator.fromGzip(File('assets/dict/zhvi.tsv.gz').readAsBytesSync());

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('na');
    db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
    sp = FakeSpeaker();
    final st = Settings(db, MemorySecret());
    s = Services(
      db: db,
      fetcher: PageFetcher(cookies: (_) async => '', rendered: (_) async => throw const FetchException('x')),
      settings: st,
      voices: VoiceStore('${dir.path}/giong'), speaker: sp,
      content: (n) => ContentService(db, n, st, quick: () async => q),
    );
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<(Book, List<ChapterRow>)> add(List<ParsedChapter> c) async {
    final id = await db.addParsedBook(ParsedBook(title: 'T', chapters: c));
    return ((await db.book(id))!, await db.chapters(id));
  }

  test('đọc hết chương rồi tự sang chương sau, lưu tiến độ', () async {
    final (b, c) = await add(const [ParsedChapter('Chương 1', 'Một.\nHai.'), ParsedChapter('Chương 2', 'Ba.')]);
    await s.narration.start(b, c, 0, ReadMode.original);
    expect(sp.said, ['Chương 1', 'Một.', 'Hai.', 'Chương 2', 'Ba.']);
    expect(sp.lang, 'vi-VN');
    expect(s.narration.playing, false);
    expect((await db.book(b.id))!.lastChapter, 1);
    expect((await db.readingLog()).single.chapters, 2);
  });

  test('tạm dừng giữa chừng rồi đọc tiếp đúng đoạn; hẹn giờ hết chương', () async {
    final (b, c) = await add(const [ParsedChapter('C1', 'Một.\nHai.\nBa.'), ParsedChapter('C2', 'Bốn.')]);
    sp.block = true;
    unawaited(s.narration.start(b, c, 0, ReadMode.original, line: 1));
    while (sp.said.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await s.narration.pause();
    sp.block = false;
    expect([s.narration.line, sp.said], [1, ['Hai.']]);
    s.narration.setSleep(null, chapterEnd: true);
    await s.narration.play();
    expect(sp.said, ['Hai.', 'Hai.', 'Ba.']);
    expect(s.narration.playing, false);
  });

  test('truyện Trung đọc bản dịch bằng giọng Việt, bản gốc bằng giọng Trung', () async {
    final (b, c) = await add([ParsedChapter('第一章 风', '他缓缓睁开了眼睛。' * 10)]);
    expect(b.isChinese, true);
    await s.narration.start(b, c, 0, ReadMode.quick);
    expect(sp.said.first, 'Chương 1: Gió');
    expect(sp.lang, 'vi-VN');
    await s.narration.start(b, c, 0, ReadMode.original);
    expect(sp.lang, 'zh-CN');
  });

  test('chưa có khoá API thì báo rõ', () async {
    final (b, c) = await add([ParsedChapter('第一章 风', '他缓缓睁开了眼睛。' * 10)]);
    await s.narration.start(b, c, 0, ReadMode.ai);
    expect(s.narration.error, contains('khoá API'));
  });

  test('chia câu', () {
    expect(Narration.sentences('“……”'), isEmpty);
    expect(Narration.sentences('Một. Hai! Ba?').join(' '), 'Một. Hai! Ba?');
    expect(Narration.sentences('Câu dài. ' * 200).every((x) => x.length <= 300), true);
  });

  test('chuỗi ngày đọc', () {
    final now = DateTime(2026, 12, 31, 20); // thứ Năm
    DayLog d(int day, [int sec = 600]) => DayLog(DateTime(2026, 12, day), sec, 1);
    var r = ReadingStats.from([d(30), d(29), d(28), d(26)], now);
    expect([r.streak, r.todayMinutes, r.weekMinutes, r.weekChapters], [3, 0, 30, 3]);
    expect(r.week, [true, true, true, false, false, false, false]);
    r = ReadingStats.from([d(31), d(30)], now);
    expect([r.streak, r.todayMinutes], [2, 10]);
  });
}
