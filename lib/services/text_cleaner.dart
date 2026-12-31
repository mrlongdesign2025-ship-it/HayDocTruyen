import 'dart:math';

/// Gỡ mã quảng cáo và chữ của trình phát video lẫn vào truyện.
///
/// Trang web hay chèn mã bằng document.write; thẻ script bị đóng sớm nên phần
/// mã còn lại hiện ra như chữ thường. Chỉ gỡ khi có dấu hiệu chắc chắn là mã,
/// vì truyện cũng có ngoặc, số và chữ Anh (bảng thuộc tính, lời hệ thống...).
abstract final class TextCleaner {
  /// Chỗ bắt đầu của một đoạn mã.
  static final _start = RegExp(
    r'''\b(?:var|let|const)\s+[\w$]+\s*[=;,]'''
    r'''|!?\(?\s*\bfunction\s*[\w$]*\s*\([^)]*\)\s*\{'''
    r'''|\([\w$, ]*\)\s*=>\s*[{(\w]'''
    r'''|\(?\s*\badsbygoogle\s*[=.\[]'''
    r'''|\b(?:window|document|navigator|console|localStorage|sessionStorage|location|googletag|jQuery|pbjs|aclib|dataLayer|google|gtag|jwplayer|videojs|Hls|Clappr|Plyr|fluidPlayer|playerjs|Playerjs)(?:\.[\w$]+)*\s*[(=\[]'''
    r'''|\b[A-Za-z_$][\w$]*(?:\.[\w$]+)*\.(?:setup|play|pause|load|init|push|on|once|ready|src|muted?|volume|autoplay|appendChild|insertBefore|setAttribute|addEventListener|loadSource|attachMedia)\s*\('''
    r'''|\$\(\s*['"\w]'''
    r'''|\bnew\s+[A-Z][\w.]*\('''
    r'''|\b(?:setTimeout|setInterval|clearTimeout|eval|atob|fetch|requestAnimationFrame|gtag)\s*\('''
    r'''|\bif\s*\([^)]*\)\s*(?:\{|return\b)|\btry\s*\{|\}\s*(?:catch\s*\([^)]*\)|else|finally)\s*\{'''
    r'''|(?:^|(?<=[\s};]))(?:@media[^{]*|(?:video|iframe|body|div|span|img|a|ins)?[.#][A-Za-z][\w-]*(?:[\s,>]*[.#:]?[\w-]+)*)\s*\{(?=\s*(?:$|[\w-]+\s*:|[.#@]))''',
  );

  /// Dòng chỉ gồm dấu đóng của mã: "});", "');".
  static final _closers = RegExp(r'''^(?=.*[{}()\[\];])[\s{}()\[\];,'"]+$''');

  /// Dòng cấu hình trình phát nằm lẻ: autoplay: true,
  static final _option = RegExp(
    r'''^(?:["'][\w$-]+["']\s*:\s*.+|(?:autoplay|autostart|controls|muted?|loop|width|height|file|src|poster|image|preload|sources|tracks|aspectratio|playsinline|responsive|fluid|skin|advertising|tag|client)\s*:\s*(?:true|false|null|-?\d[\w.%]*|["'\[{].*))[,;]?$''',
  );

  /// Đồng hồ của trình phát: 0:00 / 1:30
  static final _clock = RegExp(r'^-?\d{1,2}:\d{2}(?::\d{2})?\s*/\s*-?\d{1,2}:\d{2}(?::\d{2})?$');

  static final _comment = RegExp(r'/\*.*?\*/|<!--.*?-->|//\s*<!\[CDATA\[|//\s*\]\]>|<!\[CDATA\[|\]\]>');

  /// Khối thẻ hiện thành chữ: bỏ cả phần bên trong.
  static const _boxes = 'script|style|noscript|iframe|video|audio|object|ins|svg|button';
  static final _box = RegExp('<(?:$_boxes)\\b[^>]*>.*?</(?:$_boxes)\\s*>', caseSensitive: false);
  static final _openBox = RegExp('<(?:$_boxes)\\b[^>]*>?', caseSensitive: false);
  static final _closeBox = RegExp('</(?:$_boxes)\\s*>', caseSensitive: false);
  static final _tag = RegExp(
    r'''</?(?:a|b|i|u|p|br|hr|em|strong|span|div|img|font|center|source|embed|param|track|link|meta|input|form|label|li|ul|ol|h[1-6]|table|tr|td|section|figure|picture)(?:\s+[\w:-]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+))?)*\s*/?>''',
    caseSensitive: false,
  );
  static final _shortcode = RegExp(r'\[(video|audio|embed|player|playlist|ads?|quangcao|adrotate)\b[^\]]*\](?:.*?\[/\1\])?', caseSensitive: false);

  static final _mediaUrl = RegExp(r'''(?:https?:)?//\S+?\.(?:mp4|m3u8|webm|mpd|ts|mp3|js|vast|xml)\b\S*''', caseSensitive: false);
  static final _onlyUrl = RegExp(r'^(?:https?:)?//\S+$', caseSensitive: false);
  static final _blob = RegExp(r'(?=[^\s]*\d)[A-Za-z0-9+/=_%&?.:#~-]{80,}');

  /// Nút bấm và thông báo của trình phát, có khi dính liền nhau trên một dòng.
  static final _player = RegExp(
    r'''video player is loading\.?|this is a modal window\.?|beginning of dialog window\.?|end of dialog window\.?|escape will cancel and close the window\.?|'''
    r'''no compatible source was found for this media\.?|the media could not be loaded[^.]*\.?|(?:your|this) browser does(?: not|n't) support[^.]*\.?|trình duyệt[^.]{0,40}không hỗ trợ[^.]*(?:video|âm thanh|audio|html5|iframe|phát)[^.]*\.?|'''
    r'''playback rate|captions settings, opens captions settings dialog|play video|video player|pause video|replay video|play|pause|unmute|mute|replay|current time|duration|remaining time|stream type|seek to live(?:, currently behind live)?|currently (?:behind|playing) live|live|loaded|progress|chapters|descriptions(?: off, selected)?|captions(?: off, selected)?|subtitles(?: off, selected)?|audio track|picture-in-picture|full-?screen|exit full-?screen|volume|settings|quality|auto|'''
    r'''close modal dialog|close player|close ad|skip ads?(?: in)?|ad will end in|video will (?:resume|start|play)(?: in| after)?(?: ads?)?|advertisements?|ads? by \w+|sponsored|click to (?:play|unmute)|tap to unmute|powered by \w+|watch (?:the )?video|now playing|up next|share|'''
    r'''bỏ qua(?: quảng cáo)?(?: sau)?|quảng cáo(?: sẽ)?(?: (?:kết thúc|đóng|tắt) sau)?|video quảng cáo|tắt quảng cáo|đóng quảng cáo|đóng video|phát video|xem video|tạm dừng|tắt tiếng|bật tiếng|toàn màn hình|thoát toàn màn hình|trình phát video|đang tải video|video đang (?:tải|phát)|thời lượng|tốc độ phát|chất lượng|phụ đề|xem lại|giây|'''
    r'''播放视频|视频加载中|正在播放|跳过广告|关闭广告|广告|全屏|静音''',
    caseSensitive: false,
    unicode: true,
  );
  static final _unit = RegExp(r'(?<!\p{L})(?:s|x|sec|seconds?)(?!\p{L})', caseSensitive: false, unicode: true);
  static final _codeMark = RegExp(r'[({=\[;]');
  static final _letters = RegExp(r'\p{L}', unicode: true);

  /// Chữ có dấu tiếng Việt hoặc chữ Hán: dấu hiệu của lời văn.
  static final _vi = RegExp(r'[àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ\u4e00-\u9fff]', caseSensitive: false);
  static final _quoted = RegExp(r'''"[^"]*"|'[^']*'|`[^`]*`''');

  /// Ký tự mà mọi đoạn mã, thẻ, link đều phải có. Lời văn hiếm khi có nên hầu
  /// hết các dòng được bỏ qua ngay.
  static final _hint = RegExp(r'[<>{}()\[\]=;/]|:.*[,\d"\x27]|\S{80}');
  static final _long = RegExp(r'\S{80}');

  static bool _prose(String s) {
    final t = s.replaceAll(_quoted, '');
    return !RegExp(r'[{}=;]').hasMatch(t) && _vi.allMatches(t).length >= 4;
  }

  static String clean(String text) {
    final out = <String>[];
    var depth = 0, since = 0;
    String? box; // đang ở trong khối thẻ mở mà chưa thấy thẻ đóng
    for (final raw in text.split('\n')) {
      var l = raw;
      if (depth > 0 || box != null) {
        // Gặp lời văn hoặc mã quá dài thì coi như đã hết mã, để không nuốt truyện.
        if (_prose(l) && !_closeBox.hasMatch(l) || ++since > 80) {
          depth = 0;
          box = null;
        } else if (box != null) {
          final end = _closeBox.firstMatch(l);
          if (end == null) continue;
          box = null;
          l = l.substring(end.end);
        } else {
          final (at, d) = _skip(l, 0, depth);
          depth = d;
          l = l.substring(at);
        }
      }
      if (l == raw && !_hint.hasMatch(l)) {
        if (!_isPlayer(l)) out.add(l);
        continue;
      }
      final tags = l.contains('<');
      if (tags) l = l.replaceAll(_box, ' ');
      if (l.contains('[')) l = l.replaceAll(_shortcode, ' ');
      l = l.replaceAll(_comment, ' ');
      final open = tags ? _openBox.firstMatch(l) : null;
      if (open != null) {
        // Thẻ mở không có thẻ đóng trên dòng này: phần sau là ruột của khối.
        final rest = l.substring(open.end);
        if (!_prose(rest)) {
          box = 'x';
          since = 0;
          l = l.substring(0, open.start);
        } else {
          l = l.replaceAll(_openBox, ' ');
        }
      }
      if (tags) l = l.replaceAll(_closeBox, ' ').replaceAll(_tag, ' ');
      for (var from = 0, n = 0; n < 200 && _codeMark.hasMatch(l); n++) {
        final m = _start.allMatches(l, min(from, l.length)).firstOrNull;
        if (m == null) break;
        final (at, d) = _skip(l, m.start, 0);
        final tail = l.substring(m.end, max(m.end, at));
        // Không thấy điểm kết mà phía sau toàn lời văn: chỉ là chữ giống mã.
        if (at == l.length && _prose(tail)) {
          from = m.end;
          continue;
        }
        l = '${l.substring(0, m.start)} ${l.substring(at)}';
        from = m.start;
        if (d > 0) {
          depth = d;
          since = 0;
          break;
        }
      }
      if (l != raw) l = l.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (l.isEmpty || l != raw && !_letters.hasMatch(l)) {
        if (raw.trim().isEmpty) out.add(raw);
        continue;
      }
      if (_clock.hasMatch(l) || _closers.hasMatch(l) || _option.hasMatch(l) || _onlyUrl.hasMatch(l)) continue;
      var bare = l.contains('//') ? l.replaceAll(_mediaUrl, ' ') : l;
      if (_long.hasMatch(bare)) bare = bare.replaceAll(_blob, ' ');
      if (bare != l) {
        if (!_letters.hasMatch(bare)) continue;
        l = bare.replaceAll(RegExp(r'\s+'), ' ').trim();
      }
      if (_isPlayer(l)) continue;
      out.add(l);
    }
    return out.join('\n');
  }

  /// Cả dòng chỉ là chữ của trình phát.
  static bool _isPlayer(String l) {
    if (l.length > 600) return false;
    // Cả dòng phải là chữ của trình phát, nên chữ đầu tiên đã phải khớp.
    final first = l.indexOf(_letters);
    if (first < 0 || _player.matchAsPrefix(l, first) == null && !(_unit.matchAsPrefix(l, first) != null && _player.hasMatch(l))) return false;
    // Lời thoại ngắn trùng chữ thì có dấu câu hoặc dấu ngoặc: "Quảng cáo?"
    if (RegExp(r'[“”"«»?!…]').hasMatch(l)) return false;
    // Câu văn cụt: "Tạm dừng." hay lời thoại gạch đầu dòng.
    if (RegExp(r'^[-–—]|[.,]$').hasMatch(l) && _vi.hasMatch(l) && !l.toLowerCase().contains('trình duyệt')) return false;
    final rest = l.replaceAll(_player, ' ').replaceAll(_unit, ' ');
    return !_letters.hasMatch(rest);
  }

  /// Đi hết câu lệnh bắt đầu ở [i]. Trả về vị trí kết thúc và số ngoặc còn mở.
  static (int, int) _skip(String s, int i, int depth) {
    String? quote;
    final opened = depth > 0;
    for (var k = i; k < s.length; k++) {
      final c = s[k];
      if (quote != null) {
        if (c == r'\') {
          k++;
        } else if (c == quote) {
          quote = null;
        }
        continue;
      }
      switch (c) {
        case '"' || "'" || '`':
          // Dấu nháy lẻ (I'm, 5') không mở chuỗi nếu phía sau không có dấu đóng.
          if (s.indexOf(c, k + 1) > 0) quote = c;
        case '{' || '(' || '[':
          depth++;
        case '}' || ')' || ']':
          depth--;
          if (depth <= 0 && (c == '}' || opened)) {
            // Ăn nốt đuôi lệnh: })(); hoặc });
            final m = RegExp(r'''^(?:\s*[)\];,]|\s*\((?:window|document|jQuery|[\w$, ]*)\))*''').firstMatch(s.substring(k + 1))!;
            final end = k + 1 + m.end;
            // }).catch(...) hay } else { còn là mã.
            if (RegExp(r'^\s*(?:\.\w+\s*\(|(?:else|catch|finally)\b)').hasMatch(s.substring(end))) {
              depth = 0;
              k = end - 1;
              continue;
            }
            return (end, 0);
          }
          if (depth < 0) depth = 0;
        case ';':
          if (depth == 0) return (k + 1, 0);
        case ' ' when depth == 0:
          // Lệnh không có dấu chấm phẩy, rồi tới lời văn: dừng trước lời văn.
          final before = s.substring(i, k).trimRight();
          if (before.endsWith(')') && !RegExp(r'^\s*[.=|&?+{(\[,]').hasMatch(s.substring(k))) return (k, 0);
      }
    }
    return (s.length, depth);
  }
}
