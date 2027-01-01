import 'dart:math';

import '../models.dart';
import '../translate/quick_translator.dart';

/// Nhận ra tên chương, số chương và xếp thứ tự. Trang Trung viết rất nhiều kiểu:
/// 第十二章, 第１２话, 第一卷 第三章, "12、标题", 番外, 楔子…
abstract final class ChapterNames {
  static const _d = r'\d０-９零〇一二两兩三四五六七八九十百千万萬壹贰貳叁参肆伍陆陸柒捌玖拾佰仟廿卅';

  static final _vi = RegExp(
    r'^[^\p{L}\p{N}]*(?:(?:quyển|tập|vol(?:ume)?\.?)\s*[\divx]+\s*[-–:,.]?\s*)?'
    r'(?:chương|chuong|chapter|chap|ch\.|hồi|tiết)\s*(\d+(?:[.,]\d+)?)',
    caseSensitive: false,
    unicode: true,
  );
  static final _zh = RegExp('^[^。，！？；]{0,40}?第\\s*([$_d]+)\\s*[章回节節话話]', unicode: true);
  static final _zhLoose = RegExp('^[\\s\\[【(（《]*第\\s*([$_d]+)\\s*[集幕折篇]', unicode: true);

  /// "12、标题", "012 标题", "12章", "正文 12.标题": chỉ tin khi nằm giữa các chương khác.
  static final _plain = RegExp('^(?:正文)?[\\s\\[【(（]*([\\d０-９]{1,5})\\s*(?:[、.．:：,，\\]】)）\\-—_章回话節节]|\\s|\$|(?=[\u3400-\u9fff]))', unicode: true);
  static final _plainZh = RegExp('^(?:正文)?\\s*([零〇一二两三四五六七八九十百千万]+)\\s*[、.．:：\\s]', unicode: true);
  static final _tail = RegExp(r'^[\u3400-\u9fff\s]{1,20}?[（(\s]*([\d０-９]{1,5})[)）]?$', unicode: true);

  /// Chương không đánh số.
  static final _special = RegExp(r'^[\s\[【(（]*(?:正文\s*)?(?:序[章言幕]?(?:\s|[:：]|$)|楔子|引子|引言|前言|番外|外传|外傳|尾声|尾聲|后记|後記|终章|終章|大结局|大結局|最终章|完结|完結|上架感言|间章|間章|幕间|附录|特别篇)', unicode: true);

  /// Chữ chắc chắn là tên chương.
  static bool sure(String s) => _vi.hasMatch(s) || _zh.hasMatch(s) || _zhLoose.hasMatch(s);

  /// Giống tên chương, dùng khi link nằm trong danh sách chương.
  static bool likely(String s) => sure(s) || _special.hasMatch(s) || _plain.hasMatch(s) || _plainZh.hasMatch(s);

  static const _digit = {
    '兩': '两', '萬': '万', '壹': '一', '贰': '二', '貳': '二', '叁': '三', '参': '三', '肆': '四', '伍': '五', '陆': '六', '陸': '六', '柒': '七', '捌': '八', '玖': '九', '拾': '十', '佰': '百', '仟': '千', '廿': '二十', '卅': '三十', //
  };

  static double? _value(String? s) {
    if (s == null) return null;
    final t = s.split('').map((c) {
      final u = c.codeUnitAt(0);
      return u >= 0xFF10 && u <= 0xFF19 ? String.fromCharCode(u - 0xFEE0) : _digit[c] ?? c;
    }).join();
    return double.tryParse(t) ?? QuickTranslator.parseNumber(t)?.toDouble();
  }

  /// Số chương ghi trong tên; null nếu tên không có số.
  static double? number(String s) {
    final m = _vi.firstMatch(s)?[1];
    if (m != null) return double.tryParse(m.replaceAll(',', '.'));
    return _value((_zh.firstMatch(s) ?? _zhLoose.firstMatch(s) ?? _plain.firstMatch(s) ?? _plainZh.firstMatch(s) ?? _tail.firstMatch(s))?[1]);
  }

  /// Khoá so tên chương: bỏ dấu cách và dấu câu.
  static String key(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s\p{P}\p{S}]+', unicode: true), '');

  /// Độ dài dãy tăng dài nhất, chia cho số phần tử: 1 là đã đúng thứ tự.
  static double rising(Iterable<double?> nums) {
    final tails = <double>[];
    var n = 0;
    for (final x in nums) {
      if (x == null) continue;
      n++;
      var lo = 0, hi = tails.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        tails[mid] < x ? lo = mid + 1 : hi = mid;
      }
      lo == tails.length ? tails.add(x) : tails[lo] = x;
    }
    return n == 0 ? 1 : tails.length / n;
  }

  /// Xếp chương trong danh sách chính, rồi nối các chương chỉ thấy ở khối "mới nhất".
  static List<ChapterRef> arrange(List<(double?, ChapterRef)> items) {
    final main = [for (final e in items) if (!e.$2.side) e], side = [for (final e in items) if (e.$2.side) e];
    final known = {for (final e in main) e.$2.url};
    final extra = [for (final e in side) if (!known.contains(e.$2.url)) e];
    // Khối mới nhất luôn xếp chương mới trước.
    if (extra.length > 1) {
      final up = rising(extra.map((e) => e.$1)), down = rising(extra.reversed.map((e) => e.$1));
      if (extra.every((e) => e.$1 == null) || down > up) {
        return [..._order(main), for (final e in extra.reversed) e.$2];
      }
    }
    return [..._order(main), for (final e in extra) e.$2];
  }

  static List<ChapterRef> _order(List<(double?, ChapterRef)> items) {
    // Vài chương mới nhất nằm trên đầu mà không có tiêu đề riêng: đưa về cuối.
    for (var k = min(30, items.length ~/ 2); k > 0; k--) {
      final lead = items.take(k).map((e) => e.$1), rest = items.skip(k).map((e) => e.$1);
      if (lead.contains(null) || items[k].$1 == null) continue;
      final top = rest.whereType<double>().fold(0.0, max);
      if (lead.every((n) => n! > top) && rising(rest) >= .97 && items[k].$1! < top) {
        final head = items.take(k).toList()..sort((a, b) => a.$1!.compareTo(b.$1!));
        return [..._order(items.sublist(k)), for (final e in head) e.$2];
      }
    }
    final nums = [for (final e in items) e.$1];
    final refs = [for (final e in items) e.$2];
    // Trang xếp đúng (hoặc ngược hẳn) thì giữ theo trang: số gõ nhầm không làm chương chạy lung tung.
    final up = rising(nums), down = rising(nums.reversed);
    if (up >= .97) return down > up ? refs.reversed.toList() : refs;
    if (down >= .97) return refs.reversed.toList();
    final known = nums.whereType<double>().toList();
    if (known.toSet().length >= items.length * .95) {
      // Chương không số đi theo chương đứng trước nó.
      var last = double.negativeInfinity;
      final key = [for (final n in nums) last = n ?? last];
      final idx = List.generate(items.length, (i) => i)
        ..sort((a, b) {
          final c = key[a].compareTo(key[b]);
          return c != 0 ? c : a.compareTo(b);
        });
      return [for (final i in idx) refs[i]];
    }
    // Đánh số lại theo quyển: giữ thứ tự trang, đảo lại nếu trang xếp giảm dần.
    var rise = 0, fall = 0;
    for (var i = 1; i < known.length; i++) {
      if (known[i] > known[i - 1]) rise++;
      if (known[i] < known[i - 1]) fall++;
    }
    return fall > rise ? refs.reversed.toList() : refs;
  }
}

/// Ghép mục lục vừa đọc từ trang nguồn với các chương đang có trong máy.
class TocMerge {
  /// Thứ tự mới: (chương đang có, mục trong mục lục); một trong hai có thể null.
  final List<(ChapterRow?, ChapterRef?)> order;
  final int added;

  /// Mục lục đúng là của truyện này.
  final bool matched;
  const TocMerge._(this.order, this.added, this.matched);

  /// [keepStart]: người dùng có thể đã chọn bỏ các chương đầu, nên không chèn lại chúng.
  static TocMerge of(List<ChapterRow> rows, List<ChapterRef> toc, {required String Function(String) urlKey, bool keepStart = true}) {
    final at = <int, int>{}; // vị trí trong mục lục → vị trí trong máy
    final free = {for (var i = 0; i < rows.length; i++) i};
    void match(Object? Function(ChapterRow) a, Object? Function(ChapterRef) b, {bool unique = true}) {
      final mine = <Object, int>{}, theirs = <Object, int>{};
      final twice = <Object>{};
      for (final i in free) {
        final k = a(rows[i]);
        if (k != null && mine.containsKey(k)) twice.add(k);
        if (k != null) mine[k] ??= i;
      }
      for (var j = 0; j < toc.length; j++) {
        if (at.containsKey(j)) continue;
        final k = b(toc[j]);
        if (k != null && theirs.containsKey(k)) twice.add(k);
        if (k != null) theirs[k] ??= j;
      }
      for (final e in theirs.entries) {
        final i = mine[e.key];
        if (i == null || unique && twice.contains(e.key)) continue;
        at[e.value] = i;
        free.remove(i);
      }
    }

    match((r) => r.url == null ? null : urlKey(r.url!), (c) => urlKey(c.url), unique: false);
    Object? name(String s) {
      final k = ChapterNames.key(s);
      return k.length < 3 || RegExp(r'^(?:第?[^a-zà-ỹ]{1,5}章|chương\d*)$').hasMatch(k) && ChapterNames.number(s) == null ? null : k;
    }

    match((r) => name(r.title), (c) => name(c.title));
    // Trang đổi cả địa chỉ lẫn cách ghi tên: so theo số chương.
    if (at.length * 2 < rows.length) match((r) => ChapterNames.number(r.title), (c) => ChapterNames.number(c.title));
    if (at.isEmpty && rows.isNotEmpty) return TocMerge._([for (final r in rows) (r, null)], 0, false);

    var from = rows.isEmpty || !keepStart ? 0 : at.keys.reduce(min);
    // Lời mở đầu không đánh số đứng ngay trước chương 1 không phải là phần người dùng bỏ qua.
    if (from > 0 && from <= 5 && (ChapterNames.number(toc[from].title) ?? 9) <= 1 && toc.take(from).every((c) => ChapterNames.number(c.title) == null)) from = 0;

    final back = {for (final e in at.entries) e.value: e.key};
    // Chương chỉ có trong máy đi theo chương đứng ngay trước nó.
    final follow = <int, List<ChapterRow>>{};
    var anchor = -1;
    for (var i = 0; i < rows.length; i++) {
      final j = back[i];
      j == null ? (follow[anchor] ??= []).add(rows[i]) : anchor = j;
    }
    final order = <(ChapterRow?, ChapterRef?)>[for (final r in follow[-1] ?? const <ChapterRow>[]) (r, null)];
    var added = 0;
    for (var j = from; j < toc.length; j++) {
      final i = at[j];
      if (i == null) added++;
      order.add((i == null ? null : rows[i], toc[j]));
      for (final r in follow[j] ?? const <ChapterRow>[]) {
        order.add((r, null));
      }
    }
    return TocMerge._(order, added, true);
  }
}

/// Ghép một đoạn chương nhận từ máy khác vào truyện đang có.
abstract final class SliceMerge {
  /// Thứ tự mới: (vị trí trong máy, vị trí trong đoạn nhận); một trong hai có thể null.
  static List<(int?, int?)> order(List<SharedRef> mine, List<SharedRef> got, {required String Function(String) urlKey}) {
    // Chương web nhận ra bằng địa chỉ; chương từ file bằng tên và số chữ.
    final byUrl = <String, int>{}, byName = <String, List<int>>{};
    for (final (i, c) in mine.indexed) {
      c.url == null ? (byName[c.title] ??= []).add(i) : byUrl.putIfAbsent(urlKey(c.url!), () => i);
    }
    final at = <int, int>{}; // vị trí trong đoạn nhận → vị trí trong máy
    for (final (j, c) in got.indexed) {
      final int? i;
      if (c.url != null) {
        i = byUrl.remove(urlKey(c.url!));
      } else {
        final same = byName[c.title];
        i = same?.where((i) => mine[i].length == null || mine[i].length == c.length).firstOrNull;
        same?.remove(i);
      }
      if (i != null) at[j] = i;
    }

    final out = <(int?, int?)>[for (var i = 0; i < mine.length; i++) (i, null)];
    final paired = at.values.toSet();
    final back = {for (final e in at.entries) e.value: e.key};
    final number = [for (final c in mine) ChapterNames.number(c.title)];
    int? prev; // vị trí trong [out] của chương vừa xếp
    for (final (j, c) in got.indexed) {
      if (at[j] case final i?) {
        bool here((int?, int?) e) => e.$1 == i;
        final near = out.indexWhere(here, prev ?? 0);
        prev = near < 0 ? out.indexWhere(here) : near;
        continue;
      }
      final n = ChapterNames.number(c.title);
      bool before((int?, int?) e) => e.$1 != null && !paired.contains(e.$1) && n != null && number[e.$1!] != null && number[e.$1!]! < n;
      int to;
      if (prev != null) {
        to = prev + 1;
        // Chương chỉ có trong máy mà số nhỏ hơn thì đứng trước.
        while (to < out.length && before(out[to])) {
          to++;
        }
      } else {
        // Chưa có mốc: đứng trước chương có số lớn hơn, hoặc trước chương kế tiếp cả hai máy cùng có.
        to = out.indexWhere((e) => e.$1 != null && (back[e.$1] != null && back[e.$1]! > j || n != null && number[e.$1!] != null && number[e.$1!]! > n));
        if (to < 0) to = out.length;
      }
      out.insert(to, (null, j));
      prev = to;
    }
    return [for (final (i, j) in out) (i, j ?? back[i])];
  }
}