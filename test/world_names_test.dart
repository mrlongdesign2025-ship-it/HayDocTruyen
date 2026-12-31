import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/translate/quick_translator.dart';
import 'package:truyen_reader/translate/world_names.dart';

void main() {
  WorldNames w(String s) => WorldNames.fromGzip(gzip.encode(utf8.encode(s)));
  final q = QuickTranslator.fromGzip(File('assets/dict/zhvi.tsv.gz').readAsBytesSync());

  group('luật ghép tên', () {
    setUp(() => q.world = w('爱情故事\tLove Story\tw\n泰勒斯威夫特\tTaylor Swift\tn\n约翰\tJohn\tpn\n史密斯\tSmith\tp\n哈利波特\tHarry Potter\twn\n泰勒\tTyler\tp'));

    test('tác phẩm nước ngoài trong 《》 giữ tên quốc tế, ngoài ngoặc thì dịch', () {
      expect(q.translate('《爱情故事》'), '«Love Story»');
      expect(q.translate('这是一个爱情故事。'), isNot(contains('Love Story')));
      expect(q.translate('《哈利·波特》'), '«Harry Potter»');
    });
    test('tác phẩm Trung vẫn dịch sang tiếng Việt', () {
      expect(q.translate('《红楼梦》'), '«Hồng Lâu Mộng»');
    });
    test('tên có dấu chấm giữa, dính chữ hai đầu', () {
      expect(q.translate('他和泰勒·斯威夫特说话。'), contains('Taylor Swift'));
      expect(q.translate('约翰·史密斯先生来了。'), contains('John Smith'));
      expect(q.translate('約翰·史密斯'), 'John Smith');
      expect(q.translate('约翰来了。'), startsWith('John '));
    });
    test('phần tên lạ thì để cách cũ; tên người dùng đặt luôn thắng', () {
      expect(q.translate('约翰·青山'), isNot(contains('John null')));
      expect(q.translate('《爱情故事》', names: {'爱情故事': 'Chuyện Tình'}), contains('Chuyện Tình'));
      expect(q.translate('泰勒·斯威夫特', names: {'泰勒斯威夫特': 'Tay Lơ'}), 'Tay Lơ');
    });
  });

  test('dữ liệu đóng kèm', () {
    q.world = WorldNames.fromGzip(File('assets/dict/quocte.tsv.gz').readAsBytesSync());
    expect(q.world!.length, greaterThan(20000));
    for (final (zh, en) in const [
      ('泰坦尼克号', 'Titanic'), ('盗梦空间', 'Inception'), ('权力的游戏', 'Game of Thrones'), ('百年孤独', 'One Hundred Years of Solitude'), ('海贼王', 'One Piece'), ('蜘蛛侠', 'Spider-Man'), ('肖申克的救赎', 'The Shawshank Redemption'), ('蝙蝠侠', 'Batman'), ('千与千寻', 'Spirited Away'), ('使命召唤', 'Call of Duty'), ('傲慢与偏见', 'Pride and Prejudice'), //
    ]) {
      expect(q.translate('《$zh》'), '«$en»', reason: zh);
    }
    for (final zh in ['红楼梦', '西游记', '三国演义', '水浒传', '三体', '斗破苍穹', '射雕英雄传', '琅琊榜', '甄嬛传', '还珠格格', '孙子兵法', '道德经', '英雄', '甜蜜蜜', '功夫', '花木兰', '青花瓷', '爱情故事']) {
      expect(q.world!.work(zh), null, reason: zh);
    }
    // Lời nói thường không bị hiểu nhầm thành tên phim.
    for (final s in ['你就是个大独裁者。', '你还记得我吗？', '她系着白丝带。', '真正的英雄。']) {
      expect(q.translate(s), isNot(matches(RegExp('Dictator|Remember|Ribbon|Hero'))), reason: s);
    }
    expect(q.translate('迈克尔·杰克逊'), 'Michael Jackson');
    expect(q.translate('莱昂纳多·迪卡普里奥'), 'Leonardo DiCaprio');
  });
}
