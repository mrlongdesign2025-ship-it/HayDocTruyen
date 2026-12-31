import 'dart:convert';
import 'dart:io';

/// Tên quốc tế của tác phẩm và người nước ngoài (Wikidata, CC0).
/// Tác phẩm gốc Trung không có ở đây nên vẫn được dịch sang tiếng Việt.
class WorldNames {
  WorldNames._(this._works, this._names, this._parts);

  /// Mỗi dòng: chữ Hán (giản thể, bỏ dấu ·), tên quốc tế, loại.
  /// w: tác phẩm, chỉ dùng trong 《》; n: tên dùng ở mọi chỗ; p: một phần của tên có dấu ·.
  factory WorldNames.fromGzip(List<int> z) {
    final works = <String, String>{}, names = <String, String>{}, parts = <String, String>{};
    for (final l in const LineSplitter().convert(utf8.decode(gzip.decode(z)))) {
      final p = l.split('\t');
      for (final c in p[2].split('')) {
        (c == 'w' ? works : (c == 'n' ? names : parts))[p[0]] = p[1];
      }
    }
    return WorldNames._(works, names, parts);
  }

  final Map<String, String> _works, _names, _parts;
  int get length => _works.length + _names.length;

  static final _marks = RegExp(r'[\s·・•‧．:：,，!！?？\-—~～、]');
  static String key(String s) => s.replaceAll(_marks, '');

  String? name(String w) => _names[w];

  /// Tên tác phẩm trong 《》.
  String? work(String title) {
    final k = key(title);
    return _works[k] ?? _names[k];
  }

  static final _dotted = RegExp(r'[\u3400-\u9fff]+(?:[·・•‧．][\u3400-\u9fff]+)+');
  static final _dot = RegExp('[·・•‧．]');

  /// Ghép tên có dấu chấm giữa thành một cụm: 泰勒·斯威夫特 → 泰勒斯威夫特 = Taylor Swift.
  /// Tên tìm được ghi vào [found].
  String joinDotted(String s, Map<String, String> found) {
    if (!s.contains(_dot)) return s;
    return s.replaceAllMapped(_dotted, (m) {
      final p = m[0]!.split(_dot);
      final first = p.first, last = p.last;
      final middle = p.sublist(1, p.length - 1);
      String put(int a, int b, String vi) {
        final k = '${first.substring(a)}${middle.join()}${last.substring(0, b)}';
        found[k] = vi;
        return '${first.substring(0, a)}$k${last.substring(b)}';
      }

      final a0 = first.length > 8 ? first.length - 8 : 0, b0 = last.length > 8 ? 8 : last.length;
      for (var a = a0; a < first.length; a++) {
        for (var b = b0; b > 0; b--) {
          final n = _names['${first.substring(a)}${middle.join()}${last.substring(0, b)}'];
          if (n != null) return put(a, b, n);
        }
      }
      // Người không có trong danh sách: ghép từ các phần tên quen thuộc.
      if (!middle.every(_parts.containsKey)) return m[0]!;
      var a = a0, b = b0;
      while (a < first.length && !_parts.containsKey(first.substring(a))) {
        a++;
      }
      while (b > 0 && !_parts.containsKey(last.substring(0, b))) {
        b--;
      }
      if (a == first.length || b == 0) return m[0]!;
      return put(a, b, [first.substring(a), ...middle, last.substring(0, b)].map((x) => _parts[x]!).join(' '));
    });
  }
}
