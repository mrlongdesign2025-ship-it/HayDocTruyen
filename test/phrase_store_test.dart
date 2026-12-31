import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:truyen_reader/services/phrase_store.dart';
import 'package:truyen_reader/translate/phrase_book.dart';
import 'package:truyen_reader/translate/quick_translator.dart';

void main() {
  QuickTranslator fresh() => QuickTranslator.fromGzip(File('assets/dict/zhvi.tsv.gz').readAsBytesSync());
  final filler = [for (var i = 0; i < 80; i++) '甲${String.fromCharCode(0x4e00 + i * 7)}乙=thử $i'].join('\n');
  final phrases = '\ufeff半个时辰=nửa canh giờ\n寒芒=hàn mang/ánh lạnh\n吃瓜群众=quần chúng hóng chuyện\n的=\nabc=xyz\n$filler\n';
  const names = '蕭炎=Tiêu Viêm\n费渡=Phí Độ\n';
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('cumtu'));
  tearDown(() => dir.deleteSync(recursive: true));

  (String, int, String) entry(String name, String text) {
    final b = utf8.encode(text);
    return ('https://x.test/$name', b.length, sha256.convert(b).toString());
  }

  PhraseStore store({String? serve, Future<ByteData?> Function()? bundled}) => PhraseStore(
    '${dir.path}/a/cumtu.hdtp',
    bundled: bundled,
    files: [entry('vp', phrases), entry('ten', names)],
    client: MockClient((r) async => http.Response.bytes(utf8.encode(r.url.path == '/vp' ? serve ?? phrases : names), 200)),
  );

  test('kho cụm từ: tra được, lấy nghĩa đầu, đổi khoá phồn thể', () {
    final q = fresh();
    final b = PhraseBook(PhraseBook.build(phrases: phrases, names: names, simplify: q.simplify));
    expect(b['半个时辰'], 'nửa canh giờ');
    expect(b['寒芒'], 'hàn mang');
    expect(b['萧炎'], 'Tiêu Viêm');
    expect(b.isName(b.find('费渡', 0, 2)), true);
    expect(b['不有这个词'], null);
    expect(b.length, 85);
    expect(() => PhraseBook(Uint8List.fromList(List.filled(40, 1))), throwsFormatException);
  });

  test('tải, dùng ngay, còn sau khi mở lại, bỏ được', () async {
    final q = fresh();
    final before = q.translate('费渡等了半个时辰。');
    final s = store();
    await s.attach(q);
    expect(s.ready, false);
    expect(await s.download(), true, reason: s.error);
    expect(q.translate('费渡等了半个时辰。'), 'Phí Độ chờ nửa canh giờ.');
    final q2 = fresh(), s2 = store();
    await s2.attach(q2);
    expect(s2.count, 85);
    await s2.remove();
    expect(s2.ready, false);
    expect(q2.translate('费渡等了半个时辰。'), before);
  });

  test('tệp tải về sai thì báo lỗi và không đụng từ điển đang dùng', () async {
    final s = store(serve: phrases.replaceFirst('nửa', 'xxx'));
    await s.attach(fresh());
    expect(await s.download(), false);
    expect(s.error, contains('không đúng'));
    expect(s.own, false);
  });

  test('nhập từ tệp và kho đóng kèm', () async {
    final q = fresh();
    final packed = gzip.encode(PhraseBook.build(phrases: phrases, names: names, simplify: q.simplify));
    final s = store(bundled: () async => ByteData.sublistView(Uint8List.fromList(packed)));
    await s.attach(q);
    expect(s.count, 85);
    expect(s.own, false);
    final mine = [for (var i = 0; i < 60; i++) '丙${String.fromCharCode(0x4e00 + i * 7)}丁=riêng $i'].join('\n');
    expect(await s.import(Uint8List.fromList(utf8.encode('$mine\n半个时辰=một giờ'))), true);
    expect(s.count, 61);
    expect(q.translate('半个时辰'), 'Một giờ');
    await s.remove();
    expect(s.count, 85);
    expect(await s.import(Uint8List.fromList(utf8.encode('không phải từ điển'))), false);
    expect(s.count, 85);
    expect(await s.import(Uint8List.fromList(packed)), true);
  });

  test('nhập tệp nén và kho đóng kèm khi kho giữ kết nối mạng thật', () async {
    final q = fresh();
    final packed = Uint8List.fromList(gzip.encode(PhraseBook.build(phrases: phrases, names: names, simplify: q.simplify)));
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) => r.response
      ..statusCode = 404
      ..close());
    final s = PhraseStore('${dir.path}/that.hdtp', bundled: () async => ByteData.sublistView(packed), files: [('http://127.0.0.1:${server.port}/x', 1, '')]);
    s.addListener(() => s.count);
    await s.attach(q);
    expect(s.count, 85);
    expect(await s.download(), false);
    expect(await s.import(packed), true, reason: s.error);
    expect(s.own, true);
    await s.attach(fresh());
    expect(s.count, 85);
    await server.close(force: true);
  });
}
