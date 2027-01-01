import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/app_scope.dart';
import 'package:truyen_reader/data/db.dart';
import 'package:truyen_reader/main.dart';
import 'package:truyen_reader/models.dart';
import 'package:truyen_reader/screens/edit_book_screen.dart';
import 'package:truyen_reader/screens/extract_screen.dart';
import 'package:truyen_reader/services/content_service.dart';
import 'package:truyen_reader/services/page_fetcher.dart';
import 'package:truyen_reader/services/phrase_store.dart';
import 'package:truyen_reader/services/settings.dart';
import 'package:truyen_reader/services/starter.dart';
import 'package:truyen_reader/services/voices.dart';
import 'package:truyen_reader/translate/quick_translator.dart';

import 'narration_test.dart' show FakeSpeaker, MemorySecret;

/// Chạy qua các màn hình chính ở cỡ điện thoại và iPad.
/// Đặt SHOTS=thư_mục và --update-goldens để lưu ảnh chụp.
void main() {
  final shots = Platform.environment['SHOTS'];
  final q = QuickTranslator.fromGzip(File('assets/dict/zhvi.tsv.gz').readAsBytesSync());

  setUpAll(() async {
    sqfliteFfiInit();
    Future<void> font(String family, List<String> paths) async {
      final l = FontLoader(family);
      for (final p in paths) {
        l.addFont(File(p).readAsBytes().then(ByteData.sublistView));
      }
      await l.load();
    }

    final sdk = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    await font('BeVietnamPro', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/BeVietnamPro-$w.ttf']);
    await font('Literata', ['assets/fonts/Literata.ttf']);
    for (final f in ['Lora', 'Bitter', 'Nunito', 'Lexend']) {
      await font(f, ['assets/fonts/$f.ttf']);
    }
    await font('MaterialIcons', ['$sdk/MaterialIcons-Regular.otf']);
  });

  for (final (device, size, dpr) in const [
    ('phone', Size(1080, 2340), 2.625),
    ('small', Size(720, 1280), 2.0),
    ('ipad', Size(1640, 2360), 2.0),
    ('ipad-ngang', Size(2360, 1640), 2.0),
  ]) {
    testWidgets('đi hết các màn hình trên $device', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = dpr;
      addTearDown(t.view.reset);

      late Directory dir;
      late LibraryDb db;
      late Services s;
      await t.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('ui');
        db = await LibraryDb.open(dir.path, factory: databaseFactoryFfiNoIsolate);
        await addStarterBooks(db);
        await db.addParsedBook(ParsedBook(
          title: 'Truyện Kiều',
          author: 'Nguyễn Du',
          genres: const ['Thơ', 'Cổ điển'],
          description: 'Mười lăm năm lưu lạc của Vương Thuý Kiều. ' * 6,
          chapters: [for (var i = 1; i <= 20; i++) ParsedChapter('Chương $i', '${'Trăm năm trong cõi người ta, chữ tài chữ mệnh khéo là ghét nhau. ' * 3}\n' * 12)],
        ));
        for (var d = 0; d < 3; d++) {
          await db.logReading(seconds: 720, chapters: 2, at: DateTime.now().subtract(Duration(days: d)));
        }
        final st = Settings(db, MemorySecret());
        await st.load();
        s = Services(
          db: db,
          fetcher: PageFetcher(cookies: (_) async => '', rendered: (_) async => throw const FetchException('x')),
          settings: st,
          speaker: FakeSpeaker()..block = true,
          phrases: PhraseStore('${dir.path}/cumtu.hdtp'),
          voices: VoiceStore('${dir.path}/giong'),
          content: (n) => ContentService(db, n, st, quick: () async => q),
        );
        await s.warmUp();
      });

      Future<void> wait() async {
        for (var i = 0; i < 6; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await t.pump(const Duration(milliseconds: 200));
        }
        expect(t.takeException(), null);
      }

      var n = 0;
      Future<void> shot(String name) async {
        n++;
        if (shots == null) return;
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('$shots/$device-$n-$name.png'));
      }

      Future<void> tab(String label) async {
        await t.tap(find.bySemanticsLabel(label).last);
        await wait();
      }

      final sem = t.ensureSemantics();
      await t.pumpWidget(ReaderApp(services: s));
      await t.runAsync(() => precacheImage(const AssetImage('assets/logo.png'), t.element(find.byType(MaterialApp))));
      await wait();
      expect(find.text('Truyện Kiều'), findsWidgets);
      expect(find.text('3 ngày'), findsOneWidget);
      await shot('trang-chu');
      await t.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await wait();
      await shot('trang-chu-duoi');
      await tab('Khám phá');
      await shot('kham-pha');
      expect(find.text('Wikidich'), findsOneWidget);
      await tab('Cá nhân');
      await shot('ca-nhan');
      await t.dragUntilVisible(find.text('Giọng đọc'), find.byType(Scrollable).last, const Offset(0, -150));
      await wait();
      await t.tap(find.text('Giọng đọc'));
      await wait();
      expect(find.text('Tải 22 MB'), findsOneWidget);
      expect(find.text('Tải 110 MB'), findsOneWidget);
      expect(find.text('Đọc truyền cảm'), findsOneWidget);
      await shot('giong-doc');
      await t.tapAt(const Offset(30, 30));
      await wait();
      await tab('Thư viện');
      await shot('thu-vien');

      // Nhấn giữ: truyện web cập nhật được, truyện từ file thì không; xoá phải hỏi lại.
      await t.runAsync(() => s.novels.addNovel(const NovelInfo(title: 'Kiếm Lai', sourceUrl: 'https://a.vn/kiem-lai/', chapters: [ChapterRef('Chương 1', 'https://a.vn/kiem-lai/1')])));
      await wait();
      await t.longPress(find.bySemanticsLabel(RegExp('^Kiếm Lai')).first);
      await wait();
      expect(find.text('So với trang nguồn, tải mọi chương còn thiếu'), findsOneWidget);
      expect(find.text('Còn 1 chương chưa tải'), findsOneWidget);
      await shot('nhan-giu');
      await t.tap(find.text('Xoá truyện'));
      await wait();
      await t.tap(find.text('Giữ lại'));
      await wait();
      expect(find.bySemanticsLabel(RegExp('^Kiếm Lai')), findsOneWidget);
      // Thông tin truyện có link nguồn và số chương để đối chiếu.
      final kiem = (await t.runAsync(() => s.db.books()))!.firstWhere((b) => b.title == 'Kiếm Lai');
      await t.runAsync(() => s.db.setChecked(kiem.id, 1250, 'Chương 1250: Trở về'));
      await t.tap(find.bySemanticsLabel(RegExp('^Kiếm Lai')).first);
      await wait();
      await t.ensureVisible(find.text('Đổi link'));
      await wait();
      expect(find.text('https://a.vn/kiem-lai/'), findsOneWidget);
      expect(find.textContaining('Trang nguồn: 1250 chương. Trong máy: 0/1 chương.'), findsOneWidget);
      await shot('link-nguon');
      await t.tap(find.text('Đổi link'));
      await wait();
      await t.enterText(find.byType(TextField).last, 'khong phai link');
      await t.tap(find.text('Lưu và kiểm tra'));
      await wait();
      expect(find.textContaining('Link phải bắt đầu bằng'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await wait();
      await t.ensureVisible(find.byTooltip('Quay lại'));
      await t.tap(find.byTooltip('Quay lại'));
      await wait();
      await t.longPress(find.bySemanticsLabel(RegExp('^Kiếm Lai')).first);
      await wait();
      await t.tap(find.text('Xoá truyện'));
      await wait();
      await t.tap(find.widgetWithText(FilledButton, 'Xoá truyện'));
      await wait();
      expect(find.bySemanticsLabel(RegExp('^Kiếm Lai')), findsNothing);
      await t.longPress(find.bySemanticsLabel(RegExp('^Truyện Kiều')).first);
      await wait();
      expect(find.textContaining('không có nguồn để cập nhật'), findsOneWidget);
      await t.tapAt(const Offset(30, 30));
      await wait();

      // Sửa tên, bìa, thể loại; trang chủ tự xếp lại theo nhãn.
      final kieu = (await t.runAsync(() => db.books()))!.firstWhere((b) => b.title == 'Truyện Kiều');
      await t.longPress(find.bySemanticsLabel(RegExp('^Truyện Kiều')).first);
      await wait();
      await t.tap(find.text('Sửa tên, bìa, thể loại'));
      await wait();
      await shot('sua-truyen');
      await t.enterText(find.byType(TextField).first, 'Đoạn Trường Tân Thanh');
      await t.dragUntilVisible(find.text('Ngôn tình'), find.byType(ListView).last, const Offset(0, -120));
      await wait();
      await t.tap(find.text('Ngôn tình'));
      await wait();
      await t.tap(find.text('Lưu'));
      await wait();
      expect(find.bySemanticsLabel(RegExp('^Đoạn Trường Tân Thanh')), findsOneWidget);
      final edited = (await t.runAsync(() => db.book(kieu.id)))!;
      expect((edited.title, edited.ownTitle), ('Truyện Kiều', 'Đoạn Trường Tân Thanh'));
      expect(edited.genres, containsAll(['Thơ', 'Ngôn tình']));
      await tab('Trang chủ');
      await t.dragUntilVisible(find.textContaining('Ngôn tình · 1'), find.byType(Scrollable).first, const Offset(0, -200));
      await wait();
      await t.ensureVisible(find.textContaining('Ngôn tình · 1'));
      await wait();
      await shot('the-loai');
      await t.tap(find.textContaining('Ngôn tình · 1'));
      await wait();
      await shot('the-loai-chon');
      await tab('Thư viện');
      await t.runAsync(() => db.setTitle(kieu.id, null));
      s.touch();
      await wait();

      // Truyện Trung: dịch nhanh, đổi về bản gốc, nghe.
      await t.ensureVisible(find.bySemanticsLabel(RegExp('^Thanh Thạch Sơn Hạ')).first);
      await wait();
      await t.tap(find.bySemanticsLabel(RegExp('^Thanh Thạch Sơn Hạ')).first);
      await wait();
      await shot('truyen');
      await t.ensureVisible(find.text('Đọc truyện'));
      await wait();
      await t.tap(find.text('Đọc truyện'));
      await wait();
      expect(find.textContaining('Lục Thanh'), findsWidgets);
      await shot('doc-dich');
      await t.longPress(find.textContaining('Lục Thanh').first);
      await wait();
      expect(find.textContaining('陆青'), findsOneWidget);
      await shot('doan-goc');
      await t.tapAt(const Offset(30, 30));
      await wait();
      await t.tap(find.byTooltip('Cỡ chữ và cách dịch'));
      await wait();
      await t.tap(find.bySemanticsLabel('Nền Đất nung'));
      await wait();
      await t.tap(find.text('Lora'));
      await wait();
      expect(s.settings.font, ReaderFont.lora);
      expect(s.settings.paper, ReaderPaper.clay);
      await shot('cai-dat-doc');
      await t.tap(find.text('Bản gốc'));
      await wait();
      expect(find.textContaining('陆青'), findsWidgets);
      expect((await t.runAsync(() => db.books()))!.firstWhere((b) => b.isChinese).mode, ReadMode.original);
      await t.tap(find.byTooltip('Cỡ chữ và cách dịch'));
      await wait();
      await t.tap(find.text('Dịch nhanh'));
      await wait();
      await t.tap(find.byTooltip('Mở màn nghe'));
      await wait();
      expect(s.narration.playing, true);
      await shot('nghe');
      await t.tap(find.byTooltip('Tới 10 giây'));
      await wait();
      expect(s.narration.line, greaterThan(0));
      await t.tap(find.byTooltip('Thu nhỏ'));
      await wait();
      await shot('doc-khi-nghe');
      await t.tap(find.byTooltip('Tạm dừng đọc'));
      await wait();
      expect(s.narration.playing, false);
      await t.tap(find.byTooltip('Đóng'));
      await wait();
      await t.tap(find.byTooltip('Quay lại'));
      await wait();
      await shot('mini-player');
      await t.tap(find.byTooltip('Tắt phần nghe'));
      await wait();

      // Truyện Việt: cuộn, sang chương, lưu tiến độ.
      await t.tap(find.bySemanticsLabel(RegExp('^Truyện Kiều')).first);
      await wait();
      await t.ensureVisible(find.text('Đọc truyện'));
      await wait();
      await t.tap(find.text('Đọc truyện'));
      await wait();
      await t.drag(find.byType(SingleChildScrollView).last, const Offset(0, -300));
      await wait();
      await t.tap(find.byTooltip('Sang chương sau'));
      await wait();
      expect(find.text('2/20'), findsOneWidget);
      await t.tap(find.byTooltip('Đóng'));
      await wait();
      expect(find.text('Đọc tiếp chương 2'), findsOneWidget);
      await shot('truyen-viet');
      await t.tap(find.byTooltip('Danh sách chương'));
      await wait();
      await shot('muc-luc');
      await t.tapAt(const Offset(30, 30));
      await wait();
      await t.tap(find.byTooltip('Quay lại'));
      await wait();

      final page = '<h1>青云剑</h1><p>作者：王小明</p>${[for (var i = 1; i <= 42; i++) '<a href="/mau/$i.html">第$i章 风起</a>'].join()}';
      final ctx = t.element(find.byType(HomeShell));
      Navigator.push(ctx, MaterialPageRoute<void>(builder: (_) => ExtractScreen(url: 'https://a.vn/mau/', html: page)));
      await wait();
      expect(find.textContaining('Tải hết truyện'), findsOneWidget);
      expect(find.textContaining('42'), findsWidgets);
      await shot('boc-tach');

      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await db.close();
        await dir.delete(recursive: true);
      });
      sem.dispose();
    });
  }

  testWidgets('chọn ảnh làm bìa: thu nhỏ, lưu, ảnh hỏng thì báo', (t) async {
    late Directory dir;
    late LibraryDb db;
    late Services s;
    late Uint8List photo;
    await t.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('bia');
      db = await LibraryDb.open(dir.path, factory: databaseFactoryFfiNoIsolate);
      await db.addParsedBook(const ParsedBook(title: 'Kiếm Lai', chapters: [ParsedChapter('1', 'a')]));
      final st = Settings(db, MemorySecret());
      await st.load();
      s = Services(db: db, fetcher: PageFetcher(cookies: (_) async => '', rendered: (_) async => throw const FetchException('x')), settings: st, speaker: FakeSpeaker(), voices: VoiceStore('${dir.path}/giong'));
      final r = ui.PictureRecorder();
      Canvas(r).drawColor(Colors.red, BlendMode.src);
      final im = await r.endRecording().toImage(2000, 3000);
      photo = Uint8List.sublistView((await im.toByteData(format: ui.ImageByteFormat.png))!);
    });
    final book = (await t.runAsync(() => db.books()))!.single;
    Uint8List? next = Uint8List.fromList(List.filled(500, 60));
    Future<void> wait() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    await t.pumpWidget(AppScope(services: s, child: MaterialApp(home: EditBookScreen(book: book, pick: () async => next))));
    await t.tap(find.text('Chọn ảnh'));
    await wait();
    expect(find.textContaining('Không mở được ảnh này'), findsOneWidget);
    next = photo;
    await t.tap(find.text('Chọn ảnh'));
    await wait();
    expect(find.bySemanticsLabel('Bìa mới'), findsOneWidget);
    await t.tap(find.text('Lưu'));
    await wait();
    final saved = (await t.runAsync(() => db.book(book.id)))!;
    expect(saved.ownCover, true);
    expect(saved.ownTitle, null);
    await t.runAsync(() async {
      final c = await ui.instantiateImageCodec(await File(saved.coverPath!).readAsBytes());
      expect((await c.getNextFrame()).image.height, 1200);
      await db.close();
      await dir.delete(recursive: true);
    });
    expect(t.takeException(), null);
  });
}
