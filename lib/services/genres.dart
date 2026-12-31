/// Gộp nhãn thể loại của các trang về một tên chung:
/// 玄幻小说, "Huyền ảo", "huyen huyen" → Huyền huyễn.
abstract final class Genres {
  static const none = 'Chưa phân loại';

  /// Tên hiển thị → các cách viết khác (không dấu) và chữ Hán.
  static const _table = {
    'Tiên hiệp': 'tu tien|tu chan|co dien tien hiep|仙侠|修真|修仙|古典仙侠|武侠仙侠|仙侠修真|武侠修真|洪荒',
    'Huyền huyễn': 'huyen ao|dong phuong huyen huyen|玄幻|玄幻奇幻|玄幻魔法|东方玄幻|奇幻玄幻|玄幻修真',
    'Kỳ huyễn': 'ky ao|di gioi|phep thuat|fantasy|奇幻|西方奇幻|魔幻|异世界|异界|西幻',
    'Kiếm hiệp': 'vo hiep|wuxia|武侠|传统武侠|武侠小说',
    'Đô thị': 'do thi sinh hoat|thanh thi|hien dai do thi|都市|都市生活|都市言情|都市小说|现代都市|都市异能',
    'Ngôn tình': 'romance|tinh cam|lang man|言情|言情小说|现代言情|现言|爱情|浪漫青春|恋爱|女生|女频|女生小说|婚恋|甜宠|甜文',
    'Cổ đại': 'co trang|co ngon|ngon tinh co dai|古代言情|古言|古代|古风|宫斗|宅斗|宫廷|宫斗宅斗|cung dau|gia dau|cung dinh',
    'Đam mỹ': 'boylove|bl|danmei|boy love|耽美|纯爱|纯爱小说|耽美同人',
    'Bách hợp': 'girl love|gl|bach hop tieu thuyet|百合|橘子',
    'Trọng sinh': 'song lai|重生',
    'Xuyên không': 'xuyen viet|xuyen nhanh|xuyen sach|穿越|快穿|穿书|穿越重生|穿越小说',
    'Hệ thống': 'he thong luu|系统|系统流',
    'Khoa huyễn': 'khoa hoc vien tuong|vien tuong|sci fi|scifi|khoa hoc|科幻|科幻小说|科幻灵异|科幻末世|未来|星际|tinh te|机甲',
    'Mạt thế': 'tan the|tan the mat the|末世|末日|末世危机',
    'Võng du': 'game|tro choi|game online|esports|e sports|网游|游戏|网游竞技|游戏竞技|电竞|网游小说|虚拟网游|游戏异界|竞技',
    'Thể thao': 'sports|体育|体育竞技|篮球|足球',
    'Lịch sử': 'da su|历史|历史军事|历史小说|架空历史|历史架空|军事历史',
    'Quân sự': 'quan doi|chien tranh|军事|军事小说|战争|军旅|谍战',
    'Linh dị': 'kinh di|ma|ma quai|truyen ma|horror|than quai|linh di than quai|灵异|恐怖|惊悚|恐怖灵异|悬疑灵异|灵异悬疑|诡异|鬼故事',
    'Trinh thám': 'huyen nghi|suy luan|pha an|mystery|悬疑|推理|侦探|悬疑推理|侦探推理|破案|刑侦|悬疑小说',
    'Vô hạn lưu': 'vo han|无限流|无限|诸天|诸天无限|chu thien|chu thien van gioi',
    'Đồng nhân': 'fanfic|fanfiction|dong nhan van|同人|同人小说|衍生同人|轻小说同人',
    'Light novel': 'lightnovel|ln|轻小说|二次元|日系轻小说|anime|manga',
    'Học đường': 'hoc sinh|thanh xuan|thanh xuan vuon truong|vuon truong|vườn trường|校园|青春|青春校园|校园青春|校园言情',
    'Hài hước': 'hai|comedy|vui ve|搞笑|幽默|轻松|爆笑|轻松搞笑',
    'Điền văn': 'lam ruong|trong trot|chung dien|种田|种田文|田园|经营',
    'Hào môn': 'tong tai|豪门|总裁|豪门总裁|总裁豪门|霸道总裁|霸总',
    'Sắc hiệp': 'sac|nguoi lon|18|h van|高h|h文|adult|smut',
    'Nữ cường': 'nu cuong|女强',
    'Ngược': 'nguoc tam|nguoc luyen|虐文|虐恋',
    'Hậu cung': 'harem|后宫',
    'Dị năng': 'sieu nang luc|异能|超能',
    'Mỹ thực': 'am thuc|nau an|美食',
    'Giải trí': 'showbiz|giai tri minh tinh|gioi giai tri|娱乐圈|娱乐|明星|娱乐明星',
    'Phương Tây': 'tay phuong|西方|欧美',
    'Đoản văn': 'truyen ngan|oneshot|短篇|短篇小说',
    'Truyện tranh': 'comic|webtoon|漫画',
    'Văn học': 'tieu thuyet|van hoc nuoc ngoai|van hoc viet nam|文学|名著|出版|经典文学',
    'Thơ': 'tho ca|诗歌|诗词',
    'Kỹ năng sống': 'self help|tam ly ky nang song|心理|励志',
  };

  /// Nhãn trạng thái hay mục chung của trang, không phải thể loại.
  static final _junk = {
    for (final s in 'full|hoan thanh|da hoan thanh|hoan|dang ra|con tiep|dang cap nhat|tam ngung|truyen full|truyen hot|hot|moi|truyen moi|de cu|convert|dich|truyen dich|truyen chu|truyen|truyen convert|sang tac|nguyen sang|trang chu|home|tat ca|the loai|khac|vip|mien phi|nam sinh|nu sinh|nam|nu|chua ro|updating|ongoing|completed|'
        '连载|连载中|完结|已完结|完本|全本|完成|其他|其它|其他类型|其他小说|首页|小说|网络小说|原创|vip小说|免费|男生|男频|全部|全部小说|书库|排行榜|未知|综合'.split('|')) s,
  };

  static final _byKey = {
    for (final e in _table.entries)
      for (final a in [e.key, ...e.value.split('|')]) key(a): e.key,
  };

  static const _marks = {
    'a': 'àáảãạăằắẳẵặâầấẩẫậ', 'e': 'èéẻẽẹêềếểễệ', 'i': 'ìíỉĩị', 'o': 'òóỏõọôồốổỗộơờớởỡợ', 'u': 'ùúủũụưừứửữự', 'y': 'ỳýỷỹỵ', 'd': 'đ', //
  };
  static final _plain = {for (final e in _marks.entries) for (final c in e.value.split('')) c: e.key};
  static const _trad = {
    '愛': '爱', '俠': '侠', '歷': '历', '軍': '军', '遊': '游', '戲': '戏', '懸': '悬', '靈': '灵', '異': '异', '輕': '轻', '說': '说', '網': '网', '純': '纯', '總': '总', '門': '门', '豪': '豪', '無': '无', '係': '系', '統': '统', '園': '园', '種': '种', '虛': '虚', '擬': '拟', '競': '竞', '穿': '穿', '現': '现', '東': '东', '連': '连', '載': '载', '結': '结', '後': '后', '宮': '宫', '強': '强', '樂': '乐', '詭': '诡', '驚': '惊', '偵': '侦', '諸': '诸', '畫': '画', '經': '经', '數': '数', //
  };

  /// Dạng so khớp: chữ thường, bỏ dấu tiếng Việt, chữ Hán giản thể.
  static String key(String s) => s
      .toLowerCase()
      .split('')
      .map((c) => _plain[c] ?? _trad[c] ?? c)
      .join()
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp(r'[^a-z0-9\u3400-\u9fff]+'), ' ')
      .replaceAll(RegExp(r'^(?:truyen|the loai) (?=\S)'), '')
      .trim();

  static String? _find(String raw) {
    final k = key(raw);
    return _byKey[k] ?? _byKey[k.replaceFirst(RegExp(r'(?:小说|类|文|频道)$'), '')];
  }

  /// Nhãn này có chắc là một thể loại truyện không.
  static bool known(String raw) => _find(raw) != null;
  static bool junk(String raw) => _junk.contains(key(raw)) || key(raw).isEmpty || RegExp(r'^\d+$').hasMatch(key(raw)) && key(raw) != '18';

  /// Danh sách thể loại đã gộp; nhãn lạ thì dịch bằng [translate] và viết hoa chữ đầu.
  static List<String> tidy(Iterable<String> raw, {String Function(String)? translate}) {
    final out = <String, String>{};
    for (final r in raw) {
      if (r.trim().isEmpty) continue;
      var g = _find(r);
      if (g == null) {
        if (junk(r)) continue;
        final t = (translate?.call(r) ?? r).trim();
        if (t.isEmpty) continue;
        g = _find(t) ?? t[0].toUpperCase() + t.substring(1);
      }
      out.putIfAbsent(key(g), () => g!);
    }
    return out.values.toList();
  }

  static final names = _table.keys.toList();
}
