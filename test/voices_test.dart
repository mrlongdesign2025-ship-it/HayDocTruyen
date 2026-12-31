import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:truyen_reader/services/neural_speaker.dart';
import 'package:truyen_reader/services/voices.dart';

class FileOut implements AudioOut {
  final sizes = <int>[];
  final speeds = <double>[];
  Directory? keep;
  @override
  Future<void> play(String path, double speed) async {
    speeds.add(speed);
    sizes.add(File(path).lengthSync());
    if (keep != null) File(path).copySync('${keep!.path}/${sizes.length}.wav');
  }

  @override
  Future<void> stop() async {}
}

/// Đặt VOICES=thư mục có sẵn các tệp giọng để thử cài và đọc bằng mô hình thật.
void main() {
  final real = Platform.environment['VOICES'];
  late Directory d;
  setUp(() => d = Directory.systemTemp.createTempSync('giong'));
  tearDown(() => d.deleteSync(recursive: true));

  test('đọc số và bỏ ký hiệu', () {
    for (final (a, b) in const [
      ('Hắn đợi 300 năm.', 'Hắn đợi ba trăm năm.'),
      ('21 người, 15 ngựa, 105 xe', 'hai mươi mốt người, mười lăm ngựa, một trăm lẻ năm xe'),
      ('1.250.000 đồng', 'một triệu hai trăm năm mươi nghìn đồng'),
      ('1005', 'một nghìn không trăm lẻ năm'),
      ('3,5%', 'ba phẩy năm phần trăm'),
      ('phòng 007', 'phòng không không bảy'),
      ('“Muốn.”', 'Muốn.'),
      ('Hắn… đi rồi…', 'Hắn, đi rồi.'),
      ('CHƯƠNG MƯỜI', 'chương mười'),
    ]) {
      expect(NeuralSpeaker.readable(a), b);
    }
  });

  test('giải nén đúng tệp, từ chối tệp hỏng', () async {
    final a = Archive()
      ..add(ArchiveFile.string('goi/tokens.txt', 'a 1'))
      ..add(ArchiveFile.string('goi/espeak-ng-data/vi_dict', 'x'));
    final f = File('${d.path}/goi.tar.bz2')..writeAsBytesSync(BZip2Encoder().encode(TarEncoder().encode(a)));
    await VoiceStore.unpack([(f.path, '${sha256.convert(f.readAsBytesSync())}')], '${d.path}/ra');
    expect(File('${d.path}/ra/tokens.txt').readAsStringSync(), 'a 1');
    expect(File('${d.path}/ra/ok').existsSync(), true);
    expect(File('${d.path}/ra/vi_dict').existsSync(), false);
    expect(VoiceStore.unpack([(f.path, 'sai')], '${d.path}/ra2'), throwsFormatException);
  });

  test('mất mạng: báo lỗi, giữ phần đã tải và tải tiếp từ đó', () async {
    final ranges = <String?>[];
    final s = VoiceStore(
      d.path,
      client: MockClient.streaming((q, _) async {
        ranges.add(q.headers['Range']);
        return http.StreamedResponse(Stream.value(List.filled(1000, 7)), q.headers['Range'] == null ? 200 : 206);
      }),
    );
    expect(await s.install(VoicePack.vais), false);
    expect(s.error(VoicePack.vais), contains('tải tiếp'));
    expect(await s.install(VoicePack.vais), false);
    expect(ranges, [null, 'bytes=1000-']);
    expect(s.installed(VoicePack.vais), false);
  });

  test('bộ giọng cũ chỉ hiện khi còn trên máy', () {
    final s = VoiceStore(d.path);
    expect(s.offered, [VoicePack.korva, VoicePack.vais]);
    File('${d.path}/supertonic/ok').createSync(recursive: true);
    expect(s.offered, contains(VoicePack.supertonic));
  });

  for (final v in VoicePack.values) {
    test('cài và đọc thật: ${v.name}', skip: real == null, timeout: const Timeout(Duration(minutes: 3)), () async {
      final s = VoiceStore(
        d.path,
        client: MockClient.streaming((q, _) async {
          final f = File('$real/${q.url.pathSegments.last}');
          return http.StreamedResponse(f.openRead(), 200, contentLength: f.lengthSync());
        }),
      );
      final w = Stopwatch()..start();
      expect(await s.install(v), true, reason: s.error(v));
      final cai = w.elapsedMilliseconds;
      expect(s.installed(v), true);
      final keep = Directory('$real/ra-${v.name}')..createSync();
      final out = FileOut()..keep = keep;
      final sp = NeuralSpeaker(s, out, '${d.path}/tam', asset: (p) async => ByteData.sublistView(File(p).readAsBytesSync()));
      for (final voice in FemaleVoice.values.where((x) => x.pack == v)) {
        sp.voice = voice;
        await sp.configure('vi-VN', 1);
        w.reset();
        await sp.speak('Trời vẫn chưa sáng, Lục Thanh liền đeo gùi tre lên núi. Hắn đã đợi 300 năm.');
        // ignore: avoid_print
        print('${voice.name}: cài $cai ms, đọc ${w.elapsedMilliseconds} ms, ${out.sizes.last} byte');
        expect(out.sizes.last, greaterThan(50000));
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(Directory('${d.path}/tam').listSync(), isEmpty);
      await s.remove(v);
      expect(s.installed(v), false);
    });
  }
}
