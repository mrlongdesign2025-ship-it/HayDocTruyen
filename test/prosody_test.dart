import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/services/prosody.dart';

void main() {
  List<String> cut(String s) => [for (final p in Prosody.phrases(s)) p.text];

  test('đọc trọn câu, chỉ lấy hơi giữa câu khi câu dài', () {
    const s = 'Trời vẫn chưa sáng, Lục Thanh liền đeo gùi tre lên núi. Hắn đi rất chậm.';
    expect(cut(s), ['Trời vẫn chưa sáng, Lục Thanh liền đeo gùi tre lên núi. Hắn đi rất chậm.']);
    const long = 'Đêm qua đổ một trận mưa lớn, đường núi rất trơn, hắn đi rất chậm, trong lòng lại rất sốt ruột, bệnh của mẫu thân càng ngày càng nặng; hắn nhất định phải vào hôm nay tìm được loại thảo dược kia.';
    final p = cut(long);
    expect(p.length, 2);
    expect(p.join(' '), long);
    expect(p.first, endsWith(','));
    expect([for (final x in Prosody.phrases(long)) x.breath], [true, true]);
    expect(Prosody.phrases(s).first.breath, false);
  });

  test('nghỉ theo dấu câu, cuối đoạn dài hơn dấu phẩy', () {
    double pause(String s) => Prosody.phrases(s).last.pause;
    expect(pause('Hắn chậm rãi quay đầu nhìn lại…'), greaterThan(pause('Hắn chậm rãi quay đầu nhìn lại.')));
  });

  test('quát thì gấp và to hơn, thì thầm thì chậm và nhỏ hơn', () {
    final a = Prosody.phrases('“Cút ngay cho ta!” Hắn đứng dậy nhìn quanh một lượt.').first;
    final b = Prosody.phrases('Nàng khẽ thở dài một tiếng rồi quay lưng bước đi.').first;
    expect([a.speed > 1, a.gain > 1, b.speed < 1, b.gain < 1], everyElement(true));
    final c = Prosody.phrases('Nàng khẽ thở dài một tiếng rồi quay lưng bước đi.', feeling: false).first;
    expect([c.speed, c.gain], [1, 1]);
  });

  test('không mất chữ nào với đoạn dài không dấu câu', () {
    final s = List.filled(120, 'chữ').join(' ');
    expect(cut(s).join(' '), s);
    expect(cut(s).every((x) => x.length <= 260), true);
    expect(cut('… “”'), isEmpty);
  });

  group('âm thanh', () {
    const sr = 44100;
    Float32List tone(List<(double seconds, double amp)> parts) => Float32List.fromList([
      for (final (d, a) in parts)
        for (var i = 0; i < d * sr; i++) a * sin(2 * pi * 220 * i / sr),
    ]);
    double rms(Float32List a, double from, double to) {
      final x = a.sublist((from * sr).round(), (to * sr).round());
      return sqrt(x.fold<double>(0, (s, v) => s + v * v) / x.length);
    }

    test('câu to câu nhỏ ra cùng một độ to', () {
      final a = rms(Prosody.polish(tone([(1, .05)]), sr, pause: 0), .2, .8);
      final b = rms(Prosody.polish(tone([(1, .6)]), sr, pause: 0), .2, .8);
      expect(a, closeTo(b, .003));
      expect(a, closeTo(Prosody.target, .01));
    });

    test('trong một câu, chỗ chênh lớn được kéo lại gần nhau', () {
      final x = Prosody.polish(tone([(1.5, .3), (1.5, .1)]), sr, pause: 0);
      final ratio = rms(x, .3, 1) / rms(x, 2, 2.7);
      expect(ratio, inInclusiveRange(1.1, 2));
    });

    test('cắt tiếng bụp sau câu, không để nó làm cả câu nhỏ đi', () {
      final x = Prosody.polish(tone([(1.5, .1), (.2, 0), (.07, .95), (.1, 0)]), sr, pause: 0);
      expect(x.length / sr, closeTo(1.55, .06));
      expect(rms(x, .3, 1.2), closeTo(Prosody.target, .01));
      // Chữ cuối thật sự đứng sau một nhịp nghỉ thì vẫn giữ.
      final y = Prosody.polish(tone([(1.5, .1), (.2, 0), (.25, .1)]), sr, pause: 0);
      expect(y.length / sr, closeTo(1.95, .06));
    });

    test('bỏ lặng đầu cuối, rút lặng thừa, thêm đúng khoảng nghỉ, không vỡ tiếng', () {
      final x = Prosody.polish(tone([(.5, 0), (1, .9), (2, 0), (1, .9), (.7, 0)]), sr, pause: .5);
      expect(x.length / sr, closeTo(1 + .4 + 1 + .5, .15));
      expect(x.reduce((a, b) => max(a.abs(), b.abs())), lessThan(1));
      expect(x.sublist(x.length - sr ~/ 3).every((v) => v == 0), true);
      expect(Prosody.polish(Float32List(sr), sr, pause: .2).length, (.2 * sr).round());
      final b = Float32List(sr ~/ 4)..fillRange(0, sr ~/ 4, .01);
      final y = Prosody.polish(tone([(1, .3)]), sr, pause: 0, breath: b);
      expect(rms(y, 0, .24), closeTo(.01, .001));
      expect(rms(y, .6, 1), closeTo(Prosody.target, .01));
    });
  });
}
