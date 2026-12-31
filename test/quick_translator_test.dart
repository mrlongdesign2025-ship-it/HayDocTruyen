import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/translate/quick_translator.dart';

void main() {
  final q = QuickTranslator.fromGzip(File('assets/dict/zhvi.tsv.gz').readAsBytesSync());
  const names = {'林动': 'Lâm Động', '青云宗': 'Thanh Vân Tông'};

  void check(String zh, String vi) =>
      test(zh, () => expect(q.translate(zh, names: names), vi));

  check('第一百二十三章 神秘的洞府', 'Chương 123: Động phủ thần bí');
  check('林动看着他的眼睛，冷冷道：“你是谁？”',
      'Lâm Động nhìn đôi mắt của hắn, lạnh lùng nói: “Ngươi là ai?”');
  check('“師兄，你終於突破了！”她高興地說道。',
      '“Sư huynh, ngươi cuối cùng đột phá rồi!” Nàng vui mừng nói.');
  check('这个人的实力非常强大，至少是金丹境界的强者。',
      'Thực lực của người này vô cùng cường đại, ít nhất là cường giả cảnh giới kim đan.');
  check('三天之后，他来到了青云宗的大殿前。',
      'Sau ba ngày, hắn đi tới trước đại điện của Thanh Vân Tông.');
  check('少年站在山谷里，手中握着一把古老的长剑。',
      'Thiếu niên đứng ở trong thung lũng, trong tay nắm một thanh trường kiếm cổ lão.');
  check('他缓缓睁开了眼睛，体内的灵气顿时涌动起来。',
      'Hắn chậm rãi mở mắt, linh khí trong cơ thể lập tức cuộn trào lên.');
  check('你现在的实力，连我的一根手指都打不过。', 'Thực lực hiện tại của ngươi, ngay cả một cây ngón tay của ta đều đánh không lại.');
  check('三年前，就是这个人杀死了他的师父。', 'Ba năm trước, chính là người này giết chết sư phụ của hắn.');
  check('窗外的风越来越大。', 'Gió ngoài cửa sổ càng ngày càng lớn.');
  check('你是第一个走进这里的人。', 'Ngươi là người đi vào nơi này đầu tiên.');
  check('天还没有亮，他就上了山。', 'Trời vẫn chưa sáng, hắn lên núi.');
  check('他背着竹篓上了山。', 'Hắn đeo gùi tre lên núi.');
  check('Xin chào', 'Xin chào');

  test('tiếng lóng dịch theo ý, không dịch từng chữ', () {
    expect(q.translate('吃瓜群众'), 'Quần chúng hóng chuyện');
    expect(q.translate('这波操作太秀了，简直是降维打击。'), 'Pha xử lý này quá đỉnh rồi, thực sự là đòn nghiền ép đẳng cấp.');
    expect(q.translate('水军'), isNot(contains('seeding')));
  });

  test('số lớn đọc gọn', () {
    expect(q.translate('三千万'), '30 triệu');
    expect(q.translate('十五万'), '150 ngàn');
    expect(q.translate('一百二十万'), '1,2 triệu');
    expect(q.translate('一千零二十三'), '1023');
  });

  test('không còn sót chữ Hán', () {
    final r = q.translate('天空中忽然出现了一道巨大的黑色身影，恐怖的气息瞬间笼罩了整座城市。\n那只妖兽被他一剑杀死了。');
    expect(r.runes.any(QuickTranslator.isHan), false, reason: r);
    expect(r, contains('khí tức khủng bố trong nháy mắt bao phủ cả tòa thành thị'));
  });

  test('đoán tên nhân vật theo ngữ cảnh', () {
    final t = '林动看着前方。萧炎说：“走吧。”林动点头。萧炎笑了。森林中很静，林动心里不安，萧炎却很高兴。欧阳锋道：来。欧阳锋站着，欧阳锋笑。';
    expect(q.guessNames(t), {'林动': 'Lâm Động', '萧炎': 'Tiêu Viêm', '欧阳锋': 'Âu Dương Phong'});
  });

  test('số và nhận diện ngôn ngữ', () {
    expect(QuickTranslator.parseNumber('一千零二十'), 1020);
    expect(QuickTranslator.parseNumber('二〇二四'), 2024);
    expect(QuickTranslator.looksChinese('第一章 他来了'), true);
    expect(QuickTranslator.looksChinese('Chương 1: Hắn đã đến 他'), false);
    expect(QuickTranslator.looksChinese('これは日本語です'), false);
  });

  test('tốc độ: một chương 6.000 chữ', () {
    final s = '他缓缓睁开了眼睛，体内的灵气顿时涌动起来。' * 280;
    final w = Stopwatch()..start();
    q.translate(s, names: names);
    expect(w.elapsedMilliseconds, lessThan(3000));
  });
}
