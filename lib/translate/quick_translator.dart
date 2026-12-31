import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'phrase_book.dart';
import 'world_names.dart';

/// Dịch nhanh Trung → Việt, chạy hoàn toàn trên máy: ghép cụm dài nhất theo từ
/// điển, đọc Hán Việt cho tên riêng, sắp lại vài cấu trúc câu cho thuận tiếng Việt.
class QuickTranslator {
  QuickTranslator._(this._words, this._own, this._cost, this._pos, this._hv, this._simp);

  final Map<String, String> _words;

  /// Từ đã soát tay: luôn dùng nghĩa trong app.
  final Set<String> _own;

  /// Kho cụm từ tải thêm; không có thì chỉ dùng từ điển trong app.
  PhraseBook? book;

  /// Tên quốc tế của phim, sách, bài hát, người nước ngoài.
  WorldNames? world;

  /// Độ hiếm (-10·ln tần suất) và từ loại, dùng để tách từ và sắp trật tự câu.
  final Map<String, int> _cost;
  final Map<String, String> _pos;
  final Map<String, String> _hv;
  final Map<String, String> _simp;

  static Future<QuickTranslator>? _shared;
  static Future<QuickTranslator> load() => _shared ??= () async {
    final b = await rootBundle.load('assets/dict/zhvi.tsv.gz');
    final bytes = Uint8List.sublistView(b), names = Uint8List.sublistView(await rootBundle.load('assets/dict/quocte.tsv.gz'));
    return Isolate.run(() => QuickTranslator.fromGzip(bytes)..world = WorldNames.fromGzip(names));
  }();

  factory QuickTranslator.fromGzip(List<int> bytes) {
    final words = <String, String>{};
    final own = <String>{};
    final cost = <String, int>{};
    final pos = <String, String>{};
    final hv = <String, String>{};
    final simp = <String, String>{};
    for (final l in const LineSplitter().convert(
      utf8.decode(gzip.decode(bytes)),
    )) {
      if (l.startsWith('#T ')) {
        final r = l.substring(3).runes.toList();
        for (var i = 0; i + 1 < r.length; i += 2) {
          simp[String.fromCharCode(r[i])] = String.fromCharCode(r[i + 1]);
        }
      } else if (l.startsWith('#H ')) {
        for (final e in l.substring(3).split(' ')) {
          final c = String.fromCharCode(e.runes.first);
          hv[c] = e.substring(c.length);
        }
      } else {
        final p = l.split('\t');
        words[p[0]] = p[1];
        cost[p[0]] = int.parse(p[2]);
        pos[p[0]] = p[3];
        if (p.length > 4) own.add(p[0]);
      }
    }
    return QuickTranslator._(words, own, cost, pos, hv, simp);
  }

  static const _maxWord = 10;
  static bool isHan(int c) => (c >= 0x3400 && c <= 0x9fff) || (c >= 0xf900 && c <= 0xfaff);

  /// Văn bản có phải tiếng Trung không (bỏ qua tiếng Nhật có kana).
  static bool looksChinese(String s) {
    var han = 0, letters = 0;
    for (final c in s.runes.take(4000)) {
      if (c >= 0x3040 && c <= 0x30ff) return false;
      if (isHan(c)) {
        han++;
      } else if (c > 0x40 && c < 0x2000) {
        letters++;
      }
    }
    return han > 0 && han * 2 > letters;
  }

  Map<String, String> get simplified => _simp;

  String simplify(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      final c = String.fromCharCode(r);
      // "着/著", "乾/干" dễ nhầm nhưng dạng giản thể vẫn cho nghĩa đúng ở đa số câu.
      b.write(_simp[c] ?? c);
    }
    return b.toString();
  }

  /// Đọc Hán Việt, viết hoa từng chữ: 林动 → Lâm Động.
  String hanViet(String zh, {bool name = true}) => simplify(zh)
      .split('')
      .map((c) => _hv[c] ?? c)
      .map((w) => name && w.isNotEmpty ? _cap(w) : w)
      .join(' ');

  static String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  // --------------------------------------------------------------- Tên riêng

  static const _surnames =
      '赵钱孙李周吴郑王冯陈褚卫蒋沈韩杨朱秦许何吕张孔曹严华金魏陶姜戚谢邹喻柏窦章云苏潘葛范彭郎鲁韦马苗凤方俞任袁柳'
      '唐罗薛雷贺倪汤殷毕郝安常乐于傅齐康伍余元顾孟黄穆萧尹姚邵汪毛狄米贝明戴谈宋庞熊纪舒屈项祝董梁杜阮蓝闵季贾路娄'
      '江童颜郭梅盛林钟徐邱骆高夏蔡田樊胡凌霍万柯卢莫房裘丁宣邓洪包诸左石崔吉龚程邢裴陆荣翁段侯宁甄封储靳焦巴牧隗'
      '车侯全班仰秋仲伊宫仇栾祖武符刘景詹龙叶幸司黎印白怀蒲从索赖卓蔺屠蒙池乔胥闻莘党谭贡逄姬申扶堵冉郦桑桂牛寿边扈燕'
      '尚农温别庄晏柴瞿阎连习容向古易慎戈廖庾步都耿满弘匡国文寇广禄阙东欧利蔚越夔隆师巩聂晁勾敖融冷辛阚简饶空曾关相查荆红游楚帝夜墨君风花'
      '费皮岑滕罗凤计伏成解应宗经干缪虞支昝管单洪裘羿於惠曲富乌井邴牟隗山谷弓仉督归海微生岳帅缑亢况后有琴言福宋宰洛顾凉霄凌裴詹戚佟覃甘班臧练卜战原燕鹿元步雁阳喻时';
  static const _doubleSurnames = {
    '欧阳', '司马', '上官', '诸葛', '东方', '皇甫', '尉迟', '公孙', '慕容', '令狐', //
    '宇文', '长孙', '司徒', '司空', '南宫', '独孤', '夏侯', '轩辕', '百里', '端木', '西门',
  };
  static const _afterName = '道说笑问喝怒冷叹点摇看望想站坐走心眼脸手身的也却便就又在是和与，。！？、；：”“微轻淡皱忽突不';
  static const _notInName = '的了是在不有这那就也都和与说道着过吗呢吧啊之其他她它我你们个一二三四五六七八九十上下来去';

  /// Đoán tên nhân vật: họ + 1–2 chữ, lặp lại nhiều lần và không phải từ thường.
  Map<String, String> guessNames(String text, {int min = 3}) {
    final s = simplify(text);
    final count = <String, int>{};
    final good = <String, int>{};
    for (var i = 0; i < s.length - 1; i++) {
      final two = s.substring(i, i + 2);
      final d = _doubleSurnames.contains(two) ? 2 : (_surnames.contains(s[i]) ? 1 : 0);
      if (d == 0) continue;
      if (i > 0 && isHan(s.codeUnitAt(i - 1))) {
        // Nằm giữa một từ đã biết (ví dụ 森林中) thì không phải tên.
        final prev = s.substring(i - 1, i + 1);
        if (_words.containsKey(prev)) continue;
      }
      for (var n = 1; n <= 2; n++) {
        final e = i + d + n;
        if (e > s.length) break;
        final w = s.substring(i, e);
        if (!w.runes.every(isHan)) break;
        if (w.substring(d).split('').any(_notInName.contains)) break;
        if (_words.containsKey(w)) continue;
        count[w] = (count[w] ?? 0) + 1;
        if (e == s.length ||
            _afterName.contains(s[e]) ||
            !isHan(s.codeUnitAt(e)) ||
            (e + 2 <= s.length && (_cost[s.substring(e, e + 2)] ?? 999) < 135)) {
          good[w] = (good[w] ?? 0) + 1;
        }
      }
    }
    final out = <String, String>{};
    final keys = count.keys.where((k) => count[k]! >= min && (good[k] ?? 0) * 2 >= count[k]!).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final k in keys) {
      // "林动说" → giữ "林动": bỏ dạng dài nếu dạng ngắn phổ biến hơn hẳn.
      final short = k.substring(0, k.length - 1);
      if (count.containsKey(short) && count[short]! > count[k]! * 1.6 && (good[short] ?? 0) >= min) continue;
      if (out.keys.any((o) => o.startsWith(k) && count[o]! * 1.6 >= count[k]!)) continue;
      out[k] = hanViet(k);
    }
    return out;
  }

  // --------------------------------------------------------------- Dịch

  static const _punct = {
    '，': ',', '。': '.', '！': '!', '？': '?', '；': ';', '：': ':', '、': ',', //
    '“': '“', '”': '”', '「': '“', '」': '”', '『': '‘', '』': '’', '（': '(', '）': ')',
    '《': '«', '》': '»', '…': '…', '—': '—', '　': ' ', '【': '[', '】': ']', '～': '~', '·': ' ',
  };
  static const _digits = {
    '零': 0, '〇': 0, '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9, //
  };
  static const _units = {'十': 10, '百': 100, '千': 1000, '万': 10000, '亿': 100000000};
  static const _classifiers = {
    '个': '', '场': 'trận', '次': 'lần', '天': 'ngày', '年': 'năm', '步': 'bước', '口': 'ngụm', '杯': 'chén', '碗': 'bát', '封': 'phong', '位': 'vị', '名': 'tên', '把': 'thanh', '条': 'con', '只': 'con', '群': 'đám', '道': 'đạo', //
    '种': 'loại', '座': 'tòa', '股': 'cỗ', '片': 'mảnh', '声': 'tiếng', '句': 'câu', '块': 'khối', '本': 'quyển',
    '张': 'tấm', '件': 'kiện', '颗': 'viên', '枚': 'viên', '柄': 'thanh', '头': 'đầu', '匹': 'con', '滴': 'giọt',
    '两': 'lượng', '层': 'tầng', '间': 'gian', '家': 'nhà', '双': 'đôi', '对': 'đôi', '阵': 'trận', '团': 'đoàn', '根': 'cây', '株': 'gốc',
  };
  static const _pronouns = {'我', '你', '他', '她', '它', '我们', '你们', '他们', '她们', '自己', '您', '众人', '大家'};
  static const _adverbs = {'很', '非常', '极', '极其', '极为', '十分', '最', '更', '更加', '太', '无比', '如此'};
  static const _placeVi = {
    '上': 'trên', '下': 'dưới', '里': 'trong', '中': 'trong', '内': 'trong', '外': 'ngoài', '前': 'trước', '后': 'sau', '旁': 'bên', '边': 'bên', '里面': 'trong', '旁边': 'bên cạnh', '身旁': 'bên cạnh', '身后': 'phía sau', '对面': 'đối diện', '上面': 'trên', '下面': 'dưới', '之中': 'trong', '之上': 'trên', '之下': 'dưới',
  };
  static final _place = _placeVi.keys.toSet();

  static int? parseNumber(String s) {
    if (s.isEmpty) return null;
    final d = int.tryParse(s);
    if (d != null) return d;
    if (s.split('').every(_digits.containsKey)) {
      return s.length == 1 ? _digits[s] : int.parse(s.split('').map((c) => _digits[c]).join());
    }
    var total = 0, section = 0, n = 0;
    for (final c in s.split('')) {
      if (_digits.containsKey(c)) {
        n = _digits[c]!;
      } else if (_units.containsKey(c)) {
        final u = _units[c]!;
        if (u >= 10000) {
          total += (section + n) * u;
          section = 0;
        } else {
          section += (n == 0 ? 1 : n) * u;
        }
        n = 0;
      } else {
        return null;
      }
    }
    return total + section + n;
  }

  static const _vnDigit = ['không', 'một', 'hai', 'ba', 'bốn', 'năm', 'sáu', 'bảy', 'tám', 'chín', 'mười'];
  static String _sayNumber(String zh) {
    if (zh.length > 1 && _units.containsKey(zh) == false && zh.split('').every((c) => c == '百' || c == '千' || c == '万')) {
      return zh.split('').map((c) => const {'百': 'trăm', '千': 'ngàn', '万': 'vạn'}[c]).join(' ');
    }
    const lone = {'百': 'trăm', '千': 'ngàn', '万': 'vạn', '亿': 'ức'};
    if (lone.containsKey(zh)) return lone[zh]!;
    final n = parseNumber(zh);
    if (n == null) return zh;
    if (n <= 10) return _vnDigit[n];
    // 三千万 → 30 triệu, 十五万 → 150 ngàn.
    for (final (u, name) in const [(1000000000, 'tỷ'), (1000000, 'triệu'), (1000, 'ngàn')]) {
      if (n < u) continue;
      if (n % u == 0) return n ~/ u <= 10 ? '${_vnDigit[n ~/ u]} $name' : '${n ~/ u} $name';
      if (n >= 1000000 && n % (u ~/ 10) == 0) return '${n ~/ u},${n % u ~/ (u ~/ 10)} $name';
      break;
    }
    return '$n';
  }

  String translate(String text, {Map<String, String> names = const {}}) {
    if (!text.runes.any(isHan)) return text;
    final nm = {for (final e in names.entries) simplify(e.key): e.value};
    final longest = nm.keys.fold(_maxWord, (m, k) => k.length > m ? k.length : m);
    final found = <String, String>{};
    final s = world?.joinDotted(simplify(text), found) ?? simplify(text);
    // Tên người dùng tự đặt luôn thắng.
    final all = found.isEmpty ? nm : {...found, ...nm};
    final most = found.keys.fold(longest, (m, k) => k.length > m ? k.length : m);
    return s.split('\n').map((l) => _line(l, all, most)).join('\n');
  }

  String _line(String s, Map<String, String> names, int longest) {
    final heading = RegExp(r'^\s*第\s*([\d零〇一二两三四五六七八九十百千万]+)\s*([章回节卷集])[\s:：、.]*(.*)$').firstMatch(s);
    if (heading != null) {
      final n = parseNumber(heading[1]!) ?? heading[1];
      final kind = heading[2] == '卷' ? 'Quyển' : (heading[2] == '回' ? 'Hồi' : 'Chương');
      final rest = _line(heading[3]!, names, longest);
      return rest.isEmpty ? '$kind $n' : '$kind $n: $rest';
    }
    return _join(_order(_tokens(s, names, longest)));
  }

  /// Tách câu thành từ sao cho tổng độ hiếm nhỏ nhất (Viterbi), ưu tiên tên riêng.
  List<_Tok> _tokens(String s, Map<String, String> names, int longest) {
    final out = <_Tok>[];
    var i = 0;
    while (i < s.length) {
      if (isHan(s.codeUnitAt(i))) {
        var j = i;
        while (j < s.length && isHan(s.codeUnitAt(j))) {
          j++;
        }
        _segment(s.substring(i, j), names, longest, out);
        i = j;
        continue;
      }
      // Tác phẩm nước ngoài giữ tên quốc tế; tác phẩm Trung dịch như thường.
      if (s[i] == '《') {
        final e = s.indexOf('》', i);
        final title = e > i + 1 && e - i < 50 ? s.substring(i + 1, e) : '';
        final w = title.isEmpty || names.containsKey(title) ? null : world?.work(title);
        if (w != null) {
          out.addAll([const _Tok('《', '«', '.'), _Tok(title, w, 'N'), const _Tok('》', '»', '.')]);
          i = e + 1;
          continue;
        }
      }
      if (_punct.containsKey(s[i])) {
        out.add(_Tok(s[i], _punct[s[i]]!, '.'));
        i++;
        continue;
      }
      var j = i;
      while (j < s.length && !isHan(s.codeUnitAt(j)) && !_punct.containsKey(s[j])) {
        j++;
      }
      final raw = s.substring(i, j);
      out.add(_Tok(raw, raw, RegExp(r'^\d+$').hasMatch(raw.trim()) ? 'm' : (RegExp(r'\w').hasMatch(raw) ? 'x' : '.')));
      i = j;
    }
    return out;
  }

  void _segment(String s, Map<String, String> names, int longest, List<_Tok> out) {
    final n = s.length;
    final best = List<int>.filled(n + 1, 1 << 30)..[0] = 0;
    final from = List<int>.filled(n + 1, 0);
    final kind = List<String>.filled(n + 1, '');
    for (var i = 0; i < n; i++) {
      void step(int len, int cost, String k) {
        final c = best[i] + cost;
        if (c < best[i + len]) {
          best[i + len] = c;
          from[i + len] = i;
          kind[i + len] = k;
        }
      }

      step(1, _cost[s[i]] ?? 200, '');
      var d = i;
      while (d < n && (_digits.containsKey(s[d]) || _units.containsKey(s[d]))) {
        d++;
      }
      // 一万两: 两 sau hàng chục trở lên là lượng bạc, không phải số hai.
      if (d - i > 1 && s[d - 1] == '两') d--;
      if (d > i) step(d - i, 60, 'm');
      if (s[i] == '第' && i + 1 < n) {
        d = i + 1;
        while (d < n && (_digits.containsKey(s[d]) || _units.containsKey(s[d]))) {
          d++;
        }
        if (d > i + 1) step(d - i, 80, 'o');
      }
      for (var k = 2; k <= longest && i + k <= n; k++) {
        final w = s.substring(i, i + k);
        if (names.containsKey(w)) step(k, 0, 'N');
        if (world?.name(w) != null) step(k, 20 * k, 'W');
        final c = _cost[w];
        if (c != null) step(k, c, '');
        final at = book?.find(s, i, i + k) ?? 0;
        if (at != 0) {
          // Cụm càng dài càng đáng tin; tên riêng ngắn dễ trùng nên phải trả giá theo độ dài.
          final p = book!.isName(at) ? 60 + 30 * k : 100 + 10 * k;
          if (c == null || p < c) step(k, p, book!.isName(at) ? 'B' : 'b');
        }
      }
      if (names.containsKey(s[i])) step(1, 0, 'N');
    }
    final cut = <int>[];
    for (var e = n; e > 0; e = from[e]) {
      cut.add(e);
    }
    for (final e in cut.reversed) {
      final w = s.substring(from[e], e);
      out.add(switch (kind[e]) {
        'N' => _Tok(w, names[w]!, 'N'),
        'W' => _Tok(w, world!.name(w)!, 'N'),
        'B' => _Tok(w, book![w]!, 'N'),
        'm' => _Tok(w, _sayNumber(w), 'm'),
        'o' => _Tok(w, 'thứ ${_sayNumber(w.substring(1)).replaceFirst(RegExp(r'^một$'), 'nhất').replaceFirst(RegExp(r'^bốn$'), 'tư')}', 'o'),
        _ => _Tok(w, _mean(w), _tag(w)),
      });
    }
  }

  String? _phrase(String w) => w.length < 2 || book == null ? null : book![w];
  String _mean(String w) => (_own.contains(w) ? _words[w] : null) ?? _phrase(w) ?? _words[w] ?? _hv[w] ?? w;

  String _tag(String w) {
    if (_people.contains(w)) return 'P';
    if (_pronouns.contains(w)) return 'r';
    if (_hereThere.contains(w) || w.length > 1 && _place.contains(w[w.length - 1]) && 'nsf'.contains(_pos[w] ?? 'x')) return 's';
    if (_adjectives.contains(w)) return 'a';
    if (_realms.contains(w)) return 'n';
    final p = _pos[w];
    if (p != null || w.length < 3) return p ?? 'x';
    if (_inClause.hasMatch(w)) return 'x';
    // Cụm lạ: đoán theo từ đứng cuối, trừ khi mở đầu bằng động từ hay hư từ.
    for (var i = 1; i < w.length; i++) {
      final t = _pos[w.substring(i)];
      if (t == null) continue;
      final head = _pos[w.substring(0, i)] ?? 'x';
      return t.startsWith('n') && !'vpdcru'.contains(head[0]) ? 'n' : (head[0] == 'v' ? 'v' : 'x');
    }
    return 'x';
  }

  /// Cụm có hư từ là một mệnh đề (红着脸), không phải danh từ.
  static final _inClause = RegExp('[着了过得地不没把被是有在就也都]');
  static const _adjectives = {
    '强大', '恐怖', '可怕', '厉害', '奇怪', '神秘', '古老', '美丽', '漂亮', '年轻', '巨大', '黑色', '白色', '红色', '金色', '青色', //
    '苍老', '温暖', '真正', '其他', '所有', '冰冷', '锋利', '普通', '大', '新', '旧', '冷', '热', '黑', '白', '红',
  };
  /// Danh từ chỉ tính chất: 传染性的病 → bệnh có tính lây nhiễm, không phải "của".
  static final _quality = RegExp(r'[性般样式级色型类状系头]$|^(?:原本|原来|当时|以前|之前|平时|现在|刚才)$');
  static const _hereThere = {'这里', '那里', '此地', '此处', '手中', '心中', '眼中', '脑海中', '体内', '身上', '脸上', '家里', '空中', '天空中', '村口', '门口', '路边', '身边', '眼前', '面前'};
  static const _people = {
    '人', '男人', '女人', '少年', '少女', '老人', '老者', '孩子', '青年', '父亲', '母亲', '朋友', '兄弟', '敌人', '弟子', '师父', //
    '师兄', '师弟', '师姐', '师妹', '长老', '哥哥', '姐姐', '弟弟', '妹妹', '儿子', '女儿', '妻子', '丈夫', '师尊', '前辈', '公子',
    '小姐', '姑娘', '少爷', '皇帝', '宗主', '掌门', '家主', '城主', '国王', '王爷', '夫人', '强者', '高手', '天才',
  };
  static const _realms = {'练气', '炼气', '筑基', '金丹', '元婴', '化神', '炼虚', '合体', '大乘', '渡劫'};

  static bool _noun(_Tok t) => t.tag == 'P' || t.tag == 'vn' || t.tag == 'l' && t.zh.length == 2 || t.tag.startsWith('n');
  static bool _adj(_Tok t) => const {'a', 'b', 'z'}.contains(t.tag);
  static bool _verb(_Tok t) => t.tag == 'v';
  static bool _stop(_Tok t) => t.tag == '.' || t.tag == 'c';

  /// Danh từ + bổ nghĩa thành một cụm.
  static _Tok _np(Iterable<_Tok> parts, String zh, [String tag = 'n']) =>
      _Tok(zh, parts.map((t) => t.vi).where((v) => v.isNotEmpty).join(' '), tag);

  List<_Tok> _order(List<_Tok> t) {
    bool at(int i, String zh) => i >= 0 && i < t.length && t[i].zh == zh;
    void merge(int from, int to, List<_Tok> parts, [String tag = 'n']) =>
        t.replaceRange(from, to, [_np(parts, t.sublist(from, to).map((x) => x.zh).join(), tag)]);

    // Trợ từ sau động từ, lượng từ, từ láy "看了看".
    var quote = false;
    for (var i = 0; i < t.length; i++) {
      final z = t[i].zh;
      if (z == '“' || z == '「') quote = true;
      if (z == '”' || z == '」') quote = false;
      final prev = i > 0 ? t[i - 1] : null, end = i + 1 == t.length || t[i + 1].tag == '.';
      if (i > 0 && i + 1 < t.length && z == '了' && t[i + 1].zh == prev!.zh) {
        merge(i - 1, i + 2, [const _Tok('', 'khẽ', 'd'), prev], 'v');
        i--;
        continue;
      }
      final afterWord = prev != null && prev.tag != '.';
      final v = switch (z) {
        '上' when i + 1 < t.length && t[i + 1].zh == '了' => 'lên',
        '下' when i + 1 < t.length && t[i + 1].zh == '了' =>
          t.sublist(i).take(5).any((x) => x.zh.contains('雨') || x.zh.contains('雪')) ? 'đổ' : 'xuống',
        '进去' || '进来' when prev != null && (_verb(prev) || prev.zh == '了') => 'vào',
        '出去' || '出来' when prev != null && (_verb(prev) || prev.zh == '了') => 'ra',
        '在' when !end && t[i + 1].tag == 't' => 'vào',
        '便是' when !end && _verb(t[i + 1]) => '',
        '就' when afterWord && !end => '',
        '可' when !afterWord && !end => 'nhưng',
        '了' => end && quote ? 'rồi' : '',
        '着' when afterWord => '',
        '地' when afterWord && !_noun(prev) => '',
        '得' when afterWord && (_verb(prev) || _adj(prev)) => '',
        '得' => 'phải',
        '过' when afterWord && _verb(prev) => 'qua',
        '吗' => 'sao',
        '呢' => end && quote ? 'đây' : '',
        '吧' => 'đi',
        '啊' || '呀' || '哇' => 'a',
        '们' => '',
        _ => null,
      };
      if (v != null) t[i] = _Tok(z, v, const {'上', '下', '进去', '进来', '出去', '出来', '在'}.contains(z) ? 'v' : 'u');
      // 打了个电话: sau động từ, 个 là "một".
      if (z == '个' && prev != null && (prev.zh == '了' || _verb(prev))) t[i] = _Tok(z, 'một', 'm');
      final counted = prev != null && (prev.tag == 'm' || const {'几', '每', '某', '这', '那', '数', '半', '哪'}.contains(prev.zh));
      if (counted && _classifiers.containsKey(z) && !(end && prev.zh.startsWith(RegExp('[这那]')) && z == '家')) {
        t[i] = _Tok(z, _classifiers[z]!, 'q');
      }
    }
    for (var i = 0; i < t.length; i++) {
      if (t[i].zh == '之' && i > 0 && i + 1 < t.length && _noun(t[i + 1])) t[i] = const _Tok('的', '', 'u');
    }
    t.removeWhere((x) => x.vi.isEmpty && x.tag == 'u' && x.zh != '的');

    // Tính từ + danh từ, danh từ + danh từ: 黑色身影 → thân ảnh màu đen.
    for (var i = t.length - 2; i >= 0; i--) {
      final a = t[i], b = t[i + 1];
      if (!_noun(b) || at(i + 1, '的')) continue;
      if (_adj(a) && !(i > 0 && (t[i - 1].tag == 'd' || a.zh.length == 1 && _verb(t[i - 1]))) && !const {'真正', '其他', '所有', '全部', '老', '小'}.contains(a.zh)) {
        merge(i, i + 2, [b, a], b.tag);
      } else if (a.tag == 'n' && (b.tag == 'n' || b.tag == 'P') && a.zh.length > 1 && b.zh.length > 1) {
        merge(i, i + 2, [b, a], b.tag);
      }
    }
    // Danh từ + phương vị: 山洞里 → trong sơn động.
    for (var i = 1; i < t.length; i++) {
      if (_place.contains(t[i].zh) && t[i].tag != 'v' && (_noun(t[i - 1]) || t[i - 1].tag == 'ns')) {
        var from = i - 1;
        if (from > 1 && t[from - 1].tag == 'q' && t[from - 2].tag == 'm') {
          from -= 2;
        } else if (from > 0 && t[from - 1].tag == 'm') {
          from--;
        }
        String? dem;
        if (from > 0 && t[from - 1].tag == 'q' && t[from - 1].zh.length == 1) from--;
        if (from > 0 && const {'这', '那'}.contains(t[from - 1].zh)) dem = t[--from].zh == '这' ? 'này' : 'kia';
        merge(from, i + 1, [
          _Tok(t[i].zh, _placeVi[t[i].zh]!, 'f'),
          ...t.sublist(dem == null ? from : from + 1, i),
          if (dem != null) _Tok('', dem, 'r'),
        ], 's');
        i = from;
      } else if (const {'之后', '后', '以后', '之前', '前'}.contains(t[i].zh) && (t[i - 1].tag == 't' || t[i - 1].tag == 'q' || const {'天', '年', '日', '月'}.contains(t[i - 1].zh))) {
        final from = i > 1 && (t[i - 2].tag == 'm' || t[i - 2].zh == '几') ? i - 2 : i - 1;
        final after = t[i].zh.contains('后');
        final time = t.sublist(from, i);
        merge(from, i + 1, after ? [const _Tok('', 'sau', 'f'), ...time] : [...time, const _Tok('', 'trước', 'f')], 't');
        i = from;
      }
    }
    // 这/那 (+ lượng từ) + danh từ: 那个声音 → giọng nói kia.
    for (var i = 0; i + 1 < t.length; i++) {
      final d = const {'这': 'này', '此': 'này', '这个': 'này', '这位': 'này', '那': 'kia', '那个': 'kia', '那位': 'kia'}[t[i].zh];
      final some = const {'这种': 'này', '那种': 'kia', '这些': 'này', '那些': 'kia'}[t[i].zh];
      if (some != null && _noun(t[i + 1])) {
        merge(i, i + 2, [_Tok('', t[i].zh.endsWith('种') ? 'loại' : 'những', 'q'), t[i + 1], _Tok('', some, 'r')], t[i + 1].tag);
      }
      if (d == null) continue;
      var k = i + 1;
      final q = t[k].tag == 'q' && k + 1 < t.length ? t[k++] : null;
      if (_noun(t[k]) || t[k].zh.length > 1 && _verb(t[k]) && (q != null || t[i].zh.length > 1)) merge(i, k + 1, [?q, t[k], _Tok('', d, 'r')], _verb(t[k]) ? 'n' : t[k].tag);
    }
    // Còn đứng một mình: 这是 → đây là, 这个听起来 → cái này nghe.
    for (var i = 0; i < t.length; i++) {
      final z = t[i].zh;
      if (!const {'这', '那', '这个', '那个'}.contains(z) || t[i].tag != 'r') continue;
      final be = i + 1 < t.length && t[i + 1].zh.startsWith('是');
      if (z.length > 1) {
        t[i] = _Tok(z, z == '这个' ? 'cái này' : 'cái kia', 'r');
      } else if (be) {
        t[i] = _Tok(z, z == '这' ? 'đây' : 'đó', 'r');
      }
    }
    // A 的 B: đảo về trật tự tiếng Việt.
    for (var i = 1; i < t.length; i++) {
      if (t[i].zh != '的') continue;
      // 我的一根手指: danh từ đi kèm số và lượng từ.
      if (i + 3 < t.length && t[i + 1].tag == 'm' && t[i + 2].tag == 'q' && _noun(t[i + 3])) {
        merge(i + 1, i + 4, t.sublist(i + 1, i + 4), t[i + 3].tag);
      }
      if (i + 1 >= t.length || t[i + 1].tag == '.' || !(_noun(t[i + 1]) || t[i + 1].tag == 's' || t[i + 1].tag == 'x' || t[i + 1].zh == '时候' || const {'r', 'N'}.contains(t[i - 1].tag) && t[i + 1].zh.length > 1 && !_adj(t[i + 1]))) {
        t[i] = const _Tok('的', '', 'u');
        continue;
      }
      final b = t[i + 1];
      var from = i - 1;
      final a = t[from];
      String? link;
      if (a.zh != '' && (a.tag == 'r' || a.tag == 'P' || a.tag == 'N' || a.tag == 'nr' || a.tag == 'nt' || a.tag == 'ns')) {
        link = 'của';
      } else if (_adj(a) || a.tag == 'i') {
        while (from > 0 && (_adj(t[from - 1]) || t[from - 1].tag == 'd' && _adverbs.contains(t[from - 1].zh))) {
          from--;
        }
      } else if (a.tag == 's' && from > 0 && (_verb(t[from - 1]) && b.tag == 'P' || t[from - 1].zh == '在')) {
        from = _clause(t, from);
      } else if (_noun(a)) {
        link = a.tag == 'P' ? 'của' : null;
        // 他说话的声音, 走进门的人: bổ ngữ của động từ, lấy cả mệnh đề.
        if (from > 0 && _verb(t[from - 1]) && b.tag == 'P') {
          from = _clause(t, from);
          link = null;
        } else if (link == null && !const {'境界', '级别', '颜色', '时代', '时期'}.contains(a.zh)) {
          link = b.zh.length > 1 && !_quality.hasMatch(a.zh) ? 'của' : null;
        }
      } else if (_verb(a) || a.tag == 'u' || a.tag == 'o' || a.tag == 'm') {
        from = _clause(t, from);
      } else if (a.tag == '.') {
        t[i] = const _Tok('的', '', 'u');
        continue;
      }
      // 你现在的实力 → thực lực hiện tại của ngươi.
      if (a.tag == 't' && from > 0 && _pronouns.contains(t[from - 1].zh)) {
        merge(from - 1, i + 2, [b, a.zh == '现在' ? const _Tok('', 'hiện tại', 't') : a, const _Tok('', 'của', 'u'), t[from - 1]], b.tag);
        i = from;
        continue;
      }
      merge(from, i + 2, [b, if (link != null) _Tok('', link, 'u'), ...t.sublist(from, i)], b.zh == '时候' ? 't' : b.tag);
      i = from;
    }
    // Số thứ tự đứng sau danh từ: 第一个人 → người đầu tiên.
    for (var i = 0; i + 1 < t.length; i++) {
      final first = const {'第一个', '最后一个', '最后', '第一'}.contains(t[i].zh);
      if (!first && t[i].tag != 'o') continue;
      final k = t[i + 1].tag == 'q' && i + 2 < t.length ? i + 2 : i + 1;
      if (_noun(t[k])) merge(i, k + 1, [t[k], _Tok('', t[i].zh.startsWith('最后') ? 'cuối cùng' : t[i].vi, 'o')], t[k].tag);
    }
    for (var i = 0; i + 1 < t.length; i++) {
      if (t[i].zh == '一道' && RegExp('影|声|门').hasMatch(t[i + 1].zh)) t[i] = const _Tok('一道', 'một', 'm');
    }
    // Danh từ đã ghép xong: lại gộp phương vị (他的手上 → trên tay của hắn).
    for (var i = 1; i < t.length; i++) {
      if (_place.contains(t[i].zh) && !const {'s', 'v'}.contains(t[i].tag) && _noun(t[i - 1])) {
        merge(i - 1, i + 1, [_Tok('', _placeVi[t[i].zh]!, 'f'), t[i - 1]], 's');
        i--;
      }
    }
    return t;
  }

  /// Lùi về đầu mệnh đề làm bổ nghĩa cho danh từ.
  static int _clause(List<_Tok> t, int from) {
    var i = from;
    while (i > 0 && from - i < 7) {
      final p = t[i - 1];
      if (_stop(p) || p.tag == 'q' || p.tag == 'm' || p.tag == '的' || const {'是', '有', '没有', '就是', '把', '将', '那', '这', '就', '却', '也', '都', '便'}.contains(p.zh)) break;
      // Đại từ hay danh từ chỉ người là chủ ngữ của mệnh đề: gộp rồi dừng.
      i--;
      if (p.tag == 'r' || p.tag == 'N' || p.tag == 'P') break;
    }
    return i;
  }

  static String _join(List<_Tok> toks) {
    final b = StringBuffer();
    var cap = true;
    for (final t in toks) {
      var v = t.vi;
      if (v.isEmpty) continue;
      if (t.tag == '.') {
        final open = '“‘(«['.contains(v);
        if (open && b.isNotEmpty && !b.toString().endsWith(' ')) b.write(' ');
        b.write(v);
        if (open || '.!?…:'.contains(v.trim().isEmpty ? '-' : v.trim()[0])) cap = true;
        continue;
      }
      if (cap) v = _cap(v);
      cap = false;
      final s = b.toString();
      if (s.isNotEmpty && !RegExp(r'[\s“‘(«\[]$').hasMatch(s)) b.write(' ');
      b.write(v);
    }
    return b.toString().replaceAll(RegExp(' +'), ' ').trim();
  }
}

class _Tok {
  const _Tok(this.zh, this.vi, this.tag);
  final String zh, vi;

  /// Từ loại kiểu jieba: n danh từ, v động từ, a tính từ, d phó từ, r đại từ, s nơi chốn,
  /// m số, q lượng từ; thêm P người, N tên riêng, o số thứ tự, '.' dấu câu.
  final String tag;
}
