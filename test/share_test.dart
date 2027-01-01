import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/app_scope.dart';
import 'package:truyen_reader/data/db.dart';
import 'package:truyen_reader/models.dart';
import 'package:truyen_reader/screens/share_screen.dart';
import 'package:truyen_reader/services/chapter_list.dart';
import 'package:truyen_reader/services/extractor.dart';
import 'package:truyen_reader/services/page_fetcher.dart';
import 'package:truyen_reader/services/settings.dart';
import 'package:truyen_reader/services/share.dart';
import 'package:truyen_reader/services/voices.dart';
import 'package:truyen_reader/ui/theme.dart';

import 'narration_test.dart' show FakeSpeaker, MemorySecret;

/// Ảnh PNG 1x1.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

ParsedBook _fileBook(int n, {String title = 'Truyện Kiều'}) => ParsedBook(
  title: title,
  author: 'Nguyễn Du',
  genres: const ['Thơ'],
  chapters: [for (var i = 1; i <= n; i++) ParsedChapter('Chương $i', 'Nội dung chương $i.\nDòng hai "có ngoặc".')],
);

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late LibraryDb a, b;

  Future<LibraryDb> open(String name) async {
    final d = await Directory('${dir.path}/$name').create();
    return LibraryDb.open(d.path, factory: databaseFactoryFfiNoIsolate);
  }

  Future<void> up() async {
    HttpOverrides.global = null; // khung test chặn mạng; ở đây cần mạng thật trong máy
    dir = await Directory.systemTemp.createTemp('gui');
    a = await open('a');
    b = await open('b');
  }

  Future<void> down() async {
    await a.close();
    await b.close();
    await dir.delete(recursive: true);
  }

  /// Chuyển thẳng qua tệp, không qua mạng.
  Future<SharedResult> pass(LibraryDb from, int id, LibraryDb to, {int first = 0, int last = 9999}) async {
    final (book, ids) = (await from.shareBook(id, from: first, to: last))!;
    final f = File('${dir.path}/goi-${DateTime.now().microsecondsSinceEpoch}.gz');
    await Share.pack(book, from.shareTexts(ids)).pipe(f.openWrite());
    return Share.unpack(to, f);
  }

  Future<List<String>> titles(LibraryDb db, int id) async => [for (final c in await db.chapters(id)) c.title];

  group('thứ tự khi ghép đoạn', () {
    List<String> merged(List<String> mine, List<String> got) {
      SharedRef ref(String s) => SharedRef('Chương $s', null, 5);
      return [
        for (final (i, j) in SliceMerge.order(mine.map(ref).toList(), got.map(ref).toList(), urlKey: Extractor.urlKey)) i == null ? '+${got[j!]}' : j == null ? mine[i] : '=${mine[i]}',
      ];
    }

    test('nối sau, chèn trước, lấp giữa', () {
      expect(merged(['1', '2'], ['3', '4']), ['1', '2', '+3', '+4']);
      expect(merged(['3', '4'], ['1', '2']), ['+1', '+2', '3', '4']);
      expect(merged(['1', '2', '5', '6'], ['3', '4']), ['1', '2', '+3', '+4', '5', '6']);
      expect(merged(['1', '3', '5'], ['2', '3', '4']), ['1', '+2', '=3', '+4', '5']);
      expect(merged(['1', '2', '4'], ['1', '3', '5']), ['=1', '2', '+3', '4', '+5']);
      expect(merged(['1', '2'], ['1', '2']), ['=1', '=2']);
      expect(merged([], ['1', '2']), ['+1', '+2']);
    });

    test('chương không đánh số đi theo chương đứng trước nó', () {
      SharedRef r(String s) => SharedRef(s, null, 5);
      final mine = ['Chương 1', 'Chương 2'].map(r).toList(), got = ['Chương 1', 'Ngoại truyện', 'Chương 2'].map(r).toList();
      expect(SliceMerge.order(mine, got, urlKey: Extractor.urlKey), [(0, 0), (null, 1), (1, 2)]);
    });

    test('hai chương trùng tên trong file không bị gộp làm một', () {
      const x = SharedRef('Mở đầu', null, 10), y = SharedRef('Mở đầu', null, 20);
      expect(SliceMerge.order([x, y], [x, y], urlKey: Extractor.urlKey), [(0, 0), (1, 1)]);
      expect(SliceMerge.order([x], [y], urlKey: Extractor.urlKey), [(0, null), (null, 0)]);
    });
  });

  group('đóng gói và ghi vào tủ', () {
    setUp(up);
    tearDown(down);

    test('gửi cả truyện: đủ nội dung, tên, bìa, tên riêng và chỗ đang đọc', () async {
      final id = await a.addParsedBook(_fileBook(5));
      await a.setTitle(id, 'Đoạn Trường');
      await a.setGenres(id, ['Cổ điển'], own: true);
      await a.setCover(id, _png, own: true);
      await a.setName(id, '陆青', 'Lục Thanh');
      await a.saveProgress(id, 3, .4);
      final ch = (await a.chapters(id))[1];
      await a.saveTranslated(ch.id, 'Chương hai', 'Bản dịch AI');

      final r = await pass(a, id, b);
      expect((r.isNew, r.added), (true, 5));
      final got = (await b.book(r.bookId))!;
      expect((got.title, got.ownTitle, got.author, got.genres.single), ('Truyện Kiều', 'Đoạn Trường', 'Nguyễn Du', 'Cổ điển'));
      expect((got.lastChapter, got.lastOffset), (3, .4));
      expect((got.total, got.downloaded, got.ownCover), (5, 5, true));
      expect(await File(got.coverPath!).readAsBytes(), _png);
      expect(await b.names(r.bookId), {'陆青': 'Lục Thanh'});
      final chapters = await b.chapters(r.bookId);
      expect(await b.content(chapters[4].id), 'Nội dung chương 5.\nDòng hai "có ngoặc".');
      expect(await b.translated(chapters[1].id), ('Chương hai', 'Bản dịch AI'));
      // Máy gửi không đổi gì.
      expect((await a.book(id))!.total, 5);
    });

    test('gửi từng đoạn rồi ghép lại đúng thứ tự, gửi lại không trùng, giữ chỗ đang đọc', () async {
      final id = await a.addParsedBook(_fileBook(10));
      final r = await pass(a, id, b, first: 4, last: 6);
      expect(await titles(b, r.bookId), ['Chương 5', 'Chương 6', 'Chương 7']);
      expect((await b.book(r.bookId))!.lastChapter, 0);
      await b.saveProgress(r.bookId, 1, .5); // đang đọc chương 6
      await b.setTitle(r.bookId, 'Tên tôi đặt');

      final r2 = await pass(a, id, b, first: 0, last: 2);
      expect((r2.bookId, r2.isNew, r2.added), (r.bookId, false, 3));
      final r3 = await pass(a, id, b);
      expect((r3.isNew, r3.added, r3.filled), (false, 4, 0));
      expect(await titles(b, r.bookId), [for (var i = 1; i <= 10; i++) 'Chương $i']);
      final got = (await b.book(r.bookId))!;
      expect((got.lastChapter, got.lastOffset, got.ownTitle), (5, .5, 'Tên tôi đặt'));
      for (final (i, c) in (await b.chapters(r.bookId)).indexed) {
        expect(await b.content(c.id), startsWith('Nội dung chương ${i + 1}.'));
      }
      expect((await pass(a, id, b)).added, 0);
      // Gửi ngược về máy cũ cũng nhận ra cùng truyện.
      expect((await pass(b, r.bookId, a)).bookId, id);
      expect((await a.books()).length, 1);
    });

    test('truyện web: nhận ra theo trang nguồn, điền chương còn thiếu, không đè chương đã có', () async {
      NovelInfo info(int n) => NovelInfo(title: 'Kiếm Lai', sourceUrl: 'https://a.vn/kiem-lai/', chapters: [for (var i = 1; i <= n; i++) ChapterRef('Chương $i', 'https://a.vn/kiem-lai/$i')]);
      final ia = await a.upsertWebNovel(info(4)), ib = await b.upsertWebNovel(info(3));
      for (final c in (await a.chapters(ia)).take(3)) {
        await a.saveContent(c.id, 'máy A ${c.title}', null);
      }
      await b.saveContent((await b.chapters(ib))[0].id, 'máy B', null);
      final r = await pass(a, ia, b);
      expect((r.bookId, r.isNew, r.added, r.filled), (ib, false, 1, 2));
      final rows = await b.chapters(ib);
      expect([for (final c in rows) await b.content(c.id)], ['máy B', 'máy A Chương 2', 'máy A Chương 3', null]);
      expect(rows[3].url, 'https://a.vn/kiem-lai/4');
    });

    test('tách đoạn đầu thì máy nhận không tự coi là tới hết truyện', () async {
      final id = await a.upsertWebNovel(const NovelInfo(title: 'K', sourceUrl: 'https://a.vn/k/', chapters: [ChapterRef('Chương 1', 'https://a.vn/k/1'), ChapterRef('Chương 2', 'https://a.vn/k/2')]));
      await a.setJob(id, untilEnd: true);
      expect((await a.shareBook(id, from: 0, to: 0))!.$1.untilEnd, false);
      expect((await a.shareBook(id, from: 0, to: 1))!.$1.untilEnd, true);
    });

    test('gói hỏng, thiếu hoặc bịa thì không ghi gì vào tủ', () async {
      final id = await a.addParsedBook(_fileBook(3));
      final (book, ids) = (await a.shareBook(id, from: 0, to: 2))!;
      final good = await Share.pack(book, a.shareTexts(ids)).expand((x) => x).toList();
      final f = File('${dir.path}/x.gz');
      Future<void> bad(List<int> bytes) async {
        await f.writeAsBytes(bytes);
        await expectLater(Share.unpack(b, f), throwsA(anything));
        expect(await b.books(), isEmpty);
      }

      await bad(good.sublist(0, good.length ~/ 2));
      await bad(const []);
      await bad(utf8.encode('không phải gzip'));
      await bad(gzip.encode(utf8.encode('{"v":1}\n')));
      await bad(gzip.encode(utf8.encode('${jsonEncode(book)}\n{"end":0}\n'))); // mục lục có chương mà không kèm nội dung
      await bad(gzip.encode(utf8.encode('${jsonEncode(book)}\n[99,"x",null,null,null]\n{"end":1}\n')));
      await bad(gzip.encode(utf8.encode('${jsonEncode({...book.toJson(), 'v': 99})}\n')));
      await f.writeAsBytes(good);
      expect((await Share.unpack(b, f)).added, 3);
    });

    test('địa chỉ lạ trong gói bị bỏ', () {
      expect(SharedBook.link('https://a.vn/1'), 'https://a.vn/1');
      for (final x in ['file:///etc/passwd', 'javascript:alert(1)', 'content://x', 'http://', null]) {
        expect(SharedBook.link(x), null);
      }
    });
  });

  test('chỉ nhận địa chỉ trong mạng nhà', () {
    for (final x in ['192.168.1.5', '10.0.0.2', '172.20.10.3', '169.254.1.1', '127.0.0.1', '100.64.1.1']) {
      expect(Share.isLocal(x), true, reason: x);
    }
    for (final x in ['8.8.8.8', '172.32.0.1', '192.169.1.1', 'a.vn', '', '1.2.3', '::1']) {
      expect(Share.isLocal(x), false, reason: x);
    }
  });

  group('truyền qua mạng', () {
    late ShareReceiver r;
    late ShareSender s;
    setUp(() async {
      await up();
      r = ShareReceiver(b, name: 'iPad', port: 0, patience: const Duration(seconds: 2));
      s = ShareSender(a, name: 'Điện thoại', hosts: () async => const []);
      await r.start();
    });
    tearDown(() async {
      r.dispose();
      s.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await down();
    });

    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 400 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ok(), true, reason: 'gửi: ${s.phase} ${s.error}, nhận: ${r.phase} ${r.error}');
    }

    Future<SharePeer> connect() async {
      expect(await s.add('127.0.0.1:${r.boundPort}'), null);
      return s.peers.single;
    }

    test('hỏi trước, hiện cùng mã, gửi nhiều truyện', () async {
      final x = await a.addParsedBook(_fileBook(60)), y = await a.addParsedBook(_fileBook(4, title: 'Lục Vân Tiên'));
      final p = await connect();
      expect(p.name, 'iPad');
      final sending = s.send(p, [SharePick(x, 'Truyện Kiều', 10, 49), SharePick(y, 'Lục Vân Tiên', 0, 3)]);
      await until(() => r.phase == ReceivePhase.asking);
      expect(await b.books(), isEmpty);
      expect((r.offer!.code, r.offer!.from), (s.code, 'Điện thoại'));
      expect([for (final o in r.offer!.books) (o.title, o.chapters)], [('Truyện Kiều', 40), ('Lục Vân Tiên', 4)]);
      r.answer(true);
      await sending;
      expect((s.phase, s.error), (SendPhase.done, null));
      await until(() => r.phase == ReceivePhase.done);
      expect(r.error, null);
      expect(r.saved.map((e) => e.result.added), [40, 4]);
      expect({for (final o in await b.books()) o.title: o.downloaded}, {'Truyện Kiều': 40, 'Lục Vân Tiên': 4});
      // Nhận tiếp lượt khác mà không cần mở lại màn hình.
      r.again();
      expect(r.phase, ReceivePhase.waiting);
    });

    test('từ chối thì không có gì được gửi, gửi lại được', () async {
      final x = await a.addParsedBook(_fileBook(3));
      final p = await connect();
      final first = s.send(p, [SharePick(x, 'K', 0, 2)]);
      await until(() => r.phase == ReceivePhase.asking);
      r.answer(false);
      await first;
      expect((s.phase, s.error), (SendPhase.failed, 'Máy nhận không đồng ý nhận truyện.'));
      expect((r.phase, (await b.books()).length), (ReceivePhase.waiting, 0));
      final second = s.send(p, [SharePick(x, 'K', 0, 2)]);
      await until(() => r.phase == ReceivePhase.asking);
      r.answer(true);
      await second;
      expect(s.phase, SendPhase.done);
    });

    test('người gửi dừng lúc đang chờ thì máy nhận thôi hỏi', () async {
      final x = await a.addParsedBook(_fileBook(3));
      final sending = s.send(await connect(), [SharePick(x, 'K', 0, 2)]);
      await until(() => r.phase == ReceivePhase.asking);
      s.cancel();
      await sending;
      expect((s.phase, s.error), (SendPhase.failed, 'Đã dừng gửi.'));
      await until(() => r.phase == ReceivePhase.waiting);
    });

    test('chưa được đồng ý hoặc không có mã thì không đẩy truyện vào được', () async {
      final c = HttpClient();
      Future<int> post(String path, {Map<String, String> headers = const {}}) async {
        final q = await c.post('127.0.0.1', r.boundPort, path);
        headers.forEach(q.headers.set);
        q.write('x');
        final res = await q.close();
        await res.drain<void>();
        return res.statusCode;
      }

      expect(await post('/hdt/offer'), 403); // trang web trong trình duyệt không có tiêu đề này
      expect(await post('/hdt/book', headers: {Share.header: '1'}), 403);
      expect(await post('/hdt/book', headers: {Share.header: '1', Share.token: 'null'}), 403);
      expect(await post('/hdt/done', headers: {Share.header: '1'}), 403);
      expect(await post('/hdt/offer', headers: {Share.header: '1'}), 400);
      expect(r.phase, ReceivePhase.waiting);
      c.close(force: true);
      expect(await b.books(), isEmpty);
    });

    test('máy gửi biến mất sau khi được đồng ý: máy nhận tự báo và nhận lượt sau được', () async {
      final c = HttpClient();
      final q = await c.post('127.0.0.1', r.boundPort, '/hdt/offer');
      q.headers.set(Share.header, '1');
      q.write(jsonEncode(const ShareOffer(id: '1', from: 'X', code: '1234', books: [(title: 'K', chapters: 1)])));
      final res = q.close();
      await until(() => r.phase == ReceivePhase.asking);
      r.answer(true);
      await (await res).drain<void>();
      c.close(force: true);
      await until(() => r.phase == ReceivePhase.done);
      expect(r.error, 'Mất kết nối với máy gửi.');
    });

    test('máy nhận đóng màn hình giữa chừng: máy gửi báo lỗi, không treo', () async {
      final x = await a.addParsedBook(_fileBook(3));
      final r2 = ShareReceiver(b, name: 'Khác', port: 0);
      await r2.start();
      await s.add('127.0.0.1:${r2.boundPort}');
      final sending = s.send(s.peers.single, [SharePick(x, 'K', 0, 2)]);
      await until(() => r2.phase == ReceivePhase.asking);
      r2.dispose();
      await sending;
      expect(s.phase, SendPhase.failed);
      expect(s.error, isNotNull);
    });

    test('nhập sai địa chỉ thì báo rõ', () async {
      expect(await s.add('8.8.8.8'), contains('Nhập đúng địa chỉ'));
      expect(await s.add('abc'), contains('Nhập đúng địa chỉ'));
      expect(await s.add('127.0.0.1:1'), contains('Không kết nối được'));
    });

    test('tự tìm thấy máy đang chờ ở cổng mặc định và bỏ máy đã đóng', () async {
      final r2 = ShareReceiver(b, name: 'Máy tính');
      await r2.start();
      final s2 = ShareSender(a, name: 'x', hosts: () async => const ['127.0.0.1', '127.0.0.9']);
      unawaited(s2.scan());
      await until(() => s2.peers.any((p) => p.name == 'Máy tính'));
      r2.dispose();
      for (var i = 0; i < 1000 && s2.peers.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(s2.peers, isEmpty);
      s2.dispose();
    });
  });

  for (final (device, size, dpr) in const [('phone', Size(1080, 2340), 2.625), ('small', Size(720, 1280), 2.0), ('ipad', Size(1640, 2360), 2.0)]) {
    testWidgets('màn gửi và nhận trên $device', (t) async {
      final shots = Platform.environment['SHOTS'];
      t.view.physicalSize = size;
      t.view.devicePixelRatio = dpr;
      addTearDown(t.view.reset);
      late Services sa, sb;
      late int id;
      Future<Services> services(LibraryDb db, String name) async {
        final st = Settings(db, MemorySecret());
        await st.load();
        st.setDeviceName(name);
        return Services(db: db, fetcher: PageFetcher(cookies: (_) async => '', rendered: (_) async => throw const FetchException('x')), settings: st, speaker: FakeSpeaker(), voices: VoiceStore('${dir.path}/giong'));
      }

      await t.runAsync(() async {
        await up();
        Future<void> font(String family, List<String> paths) async {
          final l = FontLoader(family);
          for (final p in paths) {
            l.addFont(File(p).readAsBytes().then((b) => b.buffer.asByteData()));
          }
          await l.load();
        }

        await font('BeVietnamPro', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/BeVietnamPro-$w.ttf']);
        await font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
        id = await a.addParsedBook(_fileBook(20));
        await a.addParsedBook(_fileBook(3, title: 'Lục Vân Tiên'));
        sa = await services(a, 'Điện thoại của tôi');
        sb = await services(b, 'iPad phòng khách');
      });
      Future<void> wait([int n = 6]) async {
        for (var i = 0; i < n; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await t.pump(const Duration(milliseconds: 200));
        }
        expect(t.takeException(), null);
      }

      var n = 0;
      Future<void> shot(String name) async {
        n++;
        if (shots != null) await expectLater(find.byType(MaterialApp), matchesGoldenFile('$shots/gui-$device-$n-$name.png'));
      }

      Widget app(Services s, Widget home) => AppScope(key: ObjectKey(s), services: s, child: MaterialApp(debugShowCheckedModeBanner: false, theme: appTheme(), home: home));
      Finder button(String text) => find.ancestor(of: find.text(text), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));

      // Phía gửi: chọn sẵn truyện, tách một đoạn.
      await t.pumpWidget(app(sa, SendScreen(bookId: id, hosts: () async => const [])));
      await wait();
      expect(find.text('Gửi cả truyện'), findsOneWidget);
      expect(find.text('Tìm máy nhận · 1 truyện, 20 chương'), findsOneWidget);
      await t.tap(find.text('Tách đoạn'));
      await wait();
      await t.enterText(find.byType(TextField).first, '15');
      await t.enterText(find.byType(TextField).last, '30');
      await wait();
      expect(find.textContaining('Nhập số từ 1 tới 20'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '18');
      await wait();
      await shot('tach-doan');
      await t.ensureVisible(button('Chọn 4 chương'));
      await t.tap(button('Chọn 4 chương'));
      await wait();
      expect(find.text('Gửi chương 15 tới 18'), findsOneWidget);
      await shot('chon-truyen');

      // Một máy nhận thật chạy cạnh bên.
      late ShareReceiver r;
      await t.runAsync(() async {
        r = ShareReceiver(b, name: 'iPad phòng khách', port: 0);
        await r.start();
      });
      await t.tap(find.textContaining('Tìm máy nhận'));
      await wait();
      await t.tap(find.text('Nhập địa chỉ máy nhận'));
      await wait();
      await t.enterText(find.byType(TextField).last, '127.0.0.1:${r.boundPort}');
      await t.tap(find.text('Kết nối'));
      await wait(12);
      expect(find.text('iPad phòng khách'), findsOneWidget);
      await shot('chon-may');
      await t.tap(find.text('iPad phòng khách'));
      await wait(12);
      expect(find.text('Chờ iPad phòng khách đồng ý'), findsOneWidget);
      expect(find.text(r.offer!.code), findsOneWidget);
      await shot('cho-dong-y');
      r.answer(true);
      await wait(20);
      expect(find.text('Đã gửi 1 truyện sang iPad phòng khách'), findsOneWidget);
      await shot('gui-xong');
      await t.runAsync(() async {
        expect((await b.books()).single.downloaded, 4);
        r.dispose();
      });
      await t.pumpWidget(const SizedBox());
      await wait();

      // Phía nhận: màn hình thật, máy gửi chạy cạnh bên.
      await t.pumpWidget(app(sb, const ReceiveScreen(port: 0)));
      await wait(12);
      expect(find.text('Đang chờ máy gửi'), findsOneWidget);
      expect(find.text('iPad phòng khách'), findsOneWidget);
      await shot('cho-nhan');
      final screen = t.widgetList<ListenableBuilder>(find.byType(ListenableBuilder)).map((w) => w.listenable).whereType<ShareReceiver>().single;
      late ShareSender s;
      // Máy chủ nằm trong đồng hồ giả của khung test nên phải vừa chờ vừa bơm khung hình.
      await t.runAsync(() async {
        s = ShareSender(a, name: 'Điện thoại của tôi', hosts: () async => const []);
        s.add('127.0.0.1:${screen.boundPort}').ignore();
      });
      await wait(12);
      await t.runAsync(() async => s.send(s.peers.single, [SharePick(id, 'Truyện Kiều', 0, 19)]).ignore());
      await wait(12);
      expect(find.text('Điện thoại của tôi muốn gửi 1 truyện'), findsOneWidget);
      expect(find.text(s.code!), findsOneWidget);
      await shot('hoi-nhan');
      await t.tap(button('Nhận'));
      await wait(24);
      expect(find.text('Đã nhận 1 truyện'), findsOneWidget);
      expect(find.text('Ghép vào truyện đang có, thêm 16 chương'), findsOneWidget);
      await shot('nhan-xong');
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        s.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect((await b.books()).single.downloaded, 20);
        await down();
      });
    });
  }
}
