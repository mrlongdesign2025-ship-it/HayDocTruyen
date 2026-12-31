import 'dart:convert';
import 'dart:typed_data';

/// Kho cụm từ Trung → Việt cỡ lớn, giữ trong một khối nhớ liền: hơn nửa triệu
/// cụm mà chỉ tốn chừng dung lượng tệp, điện thoại yếu vẫn nạp được.
///
/// Khối nhớ: 'HDTP' + số ô + số cụm (int32) · bảng băm (int32 mỗi ô, 0 là trống)
/// · các cụm: độ dài khoá, loại, độ dài nghĩa (byte), khoá (2 byte mỗi chữ), nghĩa UTF-8.
class PhraseBook {
  PhraseBook(this._b)
      : _d = ByteData.sublistView(_b),
        _slots = ByteData.sublistView(_b).getInt32(4, Endian.little) {
    if (_b.length < 12 || ascii.decode(_b.sublist(0, 4), allowInvalid: true) != 'HDTP') {
      throw const FormatException('Tệp từ điển cụm từ bị hỏng.');
    }
  }
  final Uint8List _b;
  final ByteData _d;
  final int _slots;

  static const maxWord = 9;
  int get length => _d.getInt32(8, Endian.little);

  static int _hash(String s, int from, int to) {
    var h = 0x811c9dc5;
    for (var i = from; i < to; i++) {
      h = ((h ^ s.codeUnitAt(i)) * 0x01000193) & 0xffffffff;
      h ^= h >> 15;
    }
    return h;
  }

  /// Vị trí của cụm s[from..to] trong khối nhớ, 0 nếu không có.
  int find(String s, int from, int to) {
    final n = to - from;
    for (var i = _hash(s, from, to) % _slots;; i = i + 1 == _slots ? 0 : i + 1) {
      final at = _d.getInt32(12 + 4 * i, Endian.little);
      if (at == 0) return 0;
      if (_b[at] != n) continue;
      var k = 0;
      while (k < n && _d.getUint16(at + 3 + 2 * k, Endian.little) == s.codeUnitAt(from + k)) {
        k++;
      }
      if (k == n) return at;
    }
  }

  bool isName(int at) => _b[at + 1] == 1;
  String value(int at) {
    final v = at + 3 + 2 * _b[at];
    return utf8.decode(Uint8List.sublistView(_b, v, v + _b[at + 2]));
  }

  String? operator [](String w) {
    final at = find(w, 0, w.length);
    return at == 0 ? null : value(at);
  }

  static final _han = RegExp(r'^[\u3400-\u9fff]{2,9}$');
  static final _split = RegExp(r'[/|¦;]');
  static final _badValue = RegExp(r'[\u3400-\u9fff=<>{}\[\]\\]');

  /// Dựng từ các tệp dạng "chữ Hán=nghĩa". Cụm có nhiều nghĩa lấy nghĩa đầu.
  static Uint8List build({required String phrases, required String names, required String Function(String) simplify}) {
    final all = <String, (String, bool)>{};
    void read(String text, bool name) {
      for (final l in const LineSplitter().convert(text)) {
        final e = l.indexOf('=');
        if (e < 2 || e > 10) continue;
        final raw = l.substring(l.codeUnitAt(0) == 0xfeff ? 1 : 0, e).trim();
        if (!_han.hasMatch(raw)) continue;
        final v = l.substring(e + 1).split(_split).map((x) => x.trim()).firstWhere((x) => x.isNotEmpty, orElse: () => '');
        if (v.isEmpty || v.length > 80 || _badValue.hasMatch(v)) continue;
        final k = simplify(raw);
        // Khoá giản thể gốc được ưu tiên hơn khoá phồn thể đổi sang.
        if (k != raw && all.containsKey(k)) continue;
        if (name && all.containsKey(k)) continue;
        all[k] = (v, name);
      }
    }

    read(phrases, false);
    read(names, true);
    final slots = all.length * 2 + 1;
    final table = Int32List(slots);
    final out = BytesBuilder(copy: false);
    var at = 12 + 4 * slots;
    for (final e in all.entries) {
      final k = e.key, v = utf8.encode(e.value.$1);
      if (v.length > 255) continue;
      final r = Uint8List(3 + 2 * k.length + v.length);
      r[0] = k.length;
      r[1] = e.value.$2 ? 1 : 0;
      r[2] = v.length;
      for (var i = 0; i < k.length; i++) {
        r[3 + 2 * i] = k.codeUnitAt(i) & 0xff;
        r[4 + 2 * i] = k.codeUnitAt(i) >> 8;
      }
      r.setRange(3 + 2 * k.length, r.length, v);
      out.add(r);
      var i = _hash(k, 0, k.length) % slots;
      while (table[i] != 0) {
        i = i + 1 == slots ? 0 : i + 1;
      }
      table[i] = at;
      at += r.length;
    }
    final b = Uint8List(at);
    final d = ByteData.sublistView(b);
    b.setRange(0, 4, ascii.encode('HDTP'));
    d.setInt32(4, slots, Endian.little);
    d.setInt32(8, all.length, Endian.little);
    for (var i = 0; i < slots; i++) {
      d.setInt32(12 + 4 * i, table[i], Endian.little);
    }
    b.setRange(12 + 4 * slots, at, out.takeBytes());
    return b;
  }
}
