import 'dart:math';
import 'dart:typed_data';

/// Một hơi đọc: phần chữ đưa vào mô hình và cách đọc nó.
class Phrase {
  const Phrase(this.text, {this.pause = .35, this.speed = 1, this.gain = 1, this.breath = false});
  final String text;

  /// Khoảng nghỉ sau hơi này, tính bằng giây ở tốc độ 1x.
  final double pause;

  /// Nhanh hơn 1 khi gấp gáp, chậm hơn 1 khi trầm lắng.
  final double speed;
  final double gain;

  /// Lấy hơi trước khi đọc.
  final bool breath;

  @override
  bool operator ==(Object other) =>
      other is Phrase && other.text == text && other.pause == pause && other.speed == speed && other.gain == gain && other.breath == breath;
  @override
  int get hashCode => Object.hash(text, pause, speed, gain, breath);
}

/// Ngắt nghỉ, lấy hơi và lên xuống giọng theo câu chữ của truyện.
abstract final class Prosody {
  static final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _loud = RegExp(r'(?<![\p{L}])(quát|hét|gào|gầm|thét|rống|la lớn|hô lớn|hô to|kêu lớn|quát lớn|giận dữ|tức giận|phẫn nộ|vội vàng|hốt hoảng|hoảng hốt)(?![\p{L}])', unicode: true, caseSensitive: false);
  static final _soft = RegExp(r'(?<![\p{L}])(thì thầm|thì thào|thầm thì|nói nhỏ|nói khẽ|khẽ nói|lẩm bẩm|thở dài|nghẹn ngào|nức nở|dịu dàng|nhẹ giọng|buồn bã|đau lòng|rơi lệ|nước mắt)(?![\p{L}])', unicode: true, caseSensitive: false);

  /// Một hơi dài nhất: khoảng 40 âm tiết, dài hơn thì mô hình hay nuốt chữ.
  static const _max = 170, _min = 18;

  /// Chia đoạn văn thành từng hơi, chỉ ngắt ở dấu câu.
  static List<Phrase> phrases(String s, {bool feeling = true}) {
    final out = <Phrase>[];
    for (final m in RegExp(r'[^.!?…。！？]+[.!?…。！？”"’»)]*\s*|[.!?…。！？”"’»)]+\s*').allMatches(s)) {
      final sentence = m[0]!.trim();
      if (!_word.hasMatch(sentence)) continue;
      final parts = _breaths(sentence);
      for (final (i, p) in parts.indexed) {
        final last = i == parts.length - 1;
        // Câu cụt như "Ừ." ghép vào câu trước cho liền mạch, trừ khi câu trước đã dài.
        if (last && parts.length == 1 && out.isNotEmpty && p.length < _min && out.last.text.length + p.length < 90) {
          final o = out.removeLast();
          out.add(Phrase('${o.text} $p', pause: _pause(p, true), speed: o.speed, gain: o.gain, breath: o.breath));
          continue;
        }
        var speed = 1.0, gain = 1.0;
        if (feeling) {
          final shout = RegExp(r'!["”’»)]*$').hasMatch(sentence);
          if (_soft.hasMatch(sentence) && !shout) {
            (speed, gain) = (.95, .86);
          } else if (_loud.hasMatch(sentence) || shout) {
            (speed, gain) = (1.05, 1.1);
          }
        }
        // Người đọc lấy hơi trước câu dài và ở chỗ ngắt giữa câu dài.
        final breath = feeling && (parts.length > 1 || p.length >= 95);
        out.add(Phrase(p, pause: _pause(p, last), speed: speed, gain: gain, breath: breath));
      }
    }
    return out;
  }

  static double _pause(String p, bool last) {
    final t = p.replaceFirst(RegExp(r'["”’»)\s]+$'), '');
    if (t.endsWith('…') || t.endsWith('..')) return .75;
    if (t.endsWith('!') || t.endsWith('?')) return .5;
    if (last) return .45;
    if (t.endsWith(';') || t.endsWith(':')) return .32;
    return .2;
  }

  /// Câu dài thì lấy hơi ở dấu phẩy gần giữa, tránh để lại mẩu quá ngắn.
  static List<String> _breaths(String s) {
    if (s.length <= _max) return [s];
    final cuts = [
      for (final m in RegExp(r'[,;:，；：–—]["”’»)]*\s+').allMatches(s))
        if (m.end >= 30 && s.length - m.end >= 30) m.end,
    ];
    int at;
    if (cuts.isNotEmpty) {
      final mid = s.length / 2;
      cuts.sort((a, b) => (a - mid).abs().compareTo((b - mid).abs()));
      at = cuts.first;
    } else {
      if (s.length <= 260) return [s];
      // Không có dấu câu nào: ngắt ở khoảng trắng gần giữa.
      at = s.indexOf(' ', s.length ~/ 2) + 1;
      if (at <= 0) at = s.length ~/ 2;
    }
    return [..._breaths(s.substring(0, at).trim()), ..._breaths(s.substring(at).trim())];
  }

  // ---------------------------------------------------------------- âm thanh

  static const _frame = .01;

  /// Độ to chung cho mọi câu (RMS của phần có tiếng).
  static const target = .11;

  /// Làm đều tiếng của một hơi: bỏ lặng đầu cuối, rút lặng thừa bên trong,
  /// kéo chỗ nhỏ lên chỗ to xuống, rồi thêm khoảng nghỉ ở cuối.
  static Float32List polish(Float32List a, int rate, {double pause = .35, double gain = 1, Float32List? breath}) {
    final n = max(1, (rate * _frame).round());
    final frames = a.length ~/ n;
    final tail = (pause * rate).round();
    if (frames == 0) return Float32List(tail);
    final level = Float64List(frames);
    for (var i = 0; i < frames; i++) {
      var e = 0.0;
      for (var k = i * n; k < (i + 1) * n; k++) {
        e += a[k] * a[k];
      }
      level[i] = sqrt(e / n);
    }
    // Mức to đại diện: bỏ qua vài khung chói nhất để một tiếng nổ không đánh lừa.
    final top = (Float64List.fromList(level)..sort())[(frames * .93).floor()];
    if (top < 1e-4) return Float32List(tail);
    final floor = max(top * .025, 4e-4);
    var from = 0, to = frames - 1;
    while (from < to && level[from] < floor) {
      from++;
    }
    while (to > from && level[to] < floor) {
      to--;
    }
    to = _withoutBurst(level, from, to, floor, top);
    from = max(0, from - 3);
    to = min(frames - 1, to + 6);

    // Độ to quanh từng thời điểm, chỉ tính lúc có tiếng để không kéo tạp âm lên.
    final voiced = top * .12;
    var sum = 0.0, count = 0;
    for (var i = from; i <= to; i++) {
      if (level[i] >= voiced) {
        sum += level[i] * level[i];
        count++;
      }
    }
    final whole = sqrt(sum / max(1, count));
    const reach = 35; // 0,35 giây mỗi bên: cỡ một hai chữ
    final g = Float64List(frames);
    var e = 0.0, c = 0, l = from, r = from;
    for (var i = from; i <= to; i++) {
      while (r <= to && r <= i + reach) {
        if (level[r] >= voiced) {
          e += level[r] * level[r];
          c++;
        }
        r++;
      }
      while (l < i - reach) {
        if (level[l] >= voiced) {
          e -= level[l] * level[l];
          c--;
        }
        l++;
      }
      final near = c > 4 ? sqrt(max(e, 0) / c) : whole;
      // Bù khoảng 60% độ chênh: đều tiếng mà vẫn còn nhấn nhá.
      final even = pow(whole / max(near, whole * .2), .6).toDouble();
      g[i] = target * gain / whole * even.clamp(.6, 1.9);
    }

    // Lặng bên trong dài quá 0,4 giây thì rút còn khoảng đó.
    const keep = 38;
    final spans = <(int, int)>[];
    var start = from, quiet = 0;
    for (var i = from; i <= to; i++) {
      if (level[i] < floor) {
        quiet++;
        continue;
      }
      if (quiet > keep + 5) {
        spans.add((start, i - quiet + keep ~/ 2));
        start = i - keep ~/ 2;
      }
      quiet = 0;
    }
    spans.add((start, to + 1));

    final size = spans.fold(0, (s, x) => s + (x.$2 - x.$1) * n);
    // Hơi thở nằm ngay trước tiếng, cách một nhịp rất ngắn.
    final gap = breath == null ? 0 : (.04 * rate).round();
    final out = Float32List((breath?.length ?? 0) + gap + size + tail);
    var o = 0;
    if (breath != null) {
      out.setAll(0, breath);
      o = breath.length + gap;
    }
    final fade = n ~/ 2;
    for (final (x, y) in spans) {
      final len = (y - x) * n;
      for (var k = 0; k < len; k++) {
        final p = x * n + k, i = p ~/ n;
        // Nội suy hệ số giữa hai khung để không nghe tiếng gợn.
        final f = (p % n) / n, v = g[i] + (g[min(i + 1, to)] - g[i]) * f;
        final edge = min(1.0, min(k, len - 1 - k) / fade);
        out[o++] = _limit(a[p] * v * edge);
      }
    }
    return out;
  }

  /// Mô hình đôi khi phát một tiếng "bụp" sau khi đã đọc xong và im lặng.
  /// Tiếng đó ngắn hơn một âm tiết, hoặc ngắn mà to vọt lên; trả về khung cuối đã bỏ nó.
  static int _withoutBurst(Float64List level, int from, int to, double floor, double top) {
    var i = to;
    while (i > from && level[i] >= floor) {
      i--;
    }
    var gap = i;
    while (gap > from && level[gap] < floor) {
      gap--;
    }
    final long = to - i, quiet = i - gap;
    if (gap <= from || quiet < 5 || long > 35) return to;
    var peak = 0.0;
    for (var k = i + 1; k <= to; k++) {
      peak = max(peak, level[k]);
    }
    return long <= 13 || peak > top * 1.6 ? gap : to;
  }

  /// Chặn đỉnh êm, không để vỡ tiếng.
  static double _limit(double x) {
    final m = x.abs();
    if (m <= .7) return x;
    final y = .7 + .28 * (1 - exp(-(m - .7) / .28));
    return x < 0 ? -y : y;
  }
}
