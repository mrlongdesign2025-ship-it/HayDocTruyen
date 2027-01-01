import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/db.dart';
import '../translate/claude_translator.dart';
import 'ad_block.dart';

enum ReaderPaper {
  white('Trắng', Color(0xFFF1F0F5), Color(0xFFFFFFFF), Color(0xFF1C1C1F)),
  ivory('Ngà', Color(0xFFE9DCC0), Color(0xFFFAF1DD), Color(0xFF3A2D1C)),
  clay('Đất nung', Color(0xFF8F5646), Color(0xFF9E6353), Color(0xFFFFF3EA)),
  night('Đêm', Color(0xFF0E0E10), Color(0xFF18181B), Color(0xFFC9C8C4)),
  mint('Bạc hà', Color(0xFFCFE0CB), Color(0xFFE6F1E1), Color(0xFF1F3325)),
  sky('Trời', Color(0xFFCBDAE8), Color(0xFFE4EEF7), Color(0xFF1B2B3A)),
  rose('Hồng', Color(0xFFEACFD3), Color(0xFFF9E6E8), Color(0xFF3D2126)),
  forest('Rừng', Color(0xFF12211B), Color(0xFF1B2E26), Color(0xFFD3E0D6)),
  grey('Xám', Color(0xFFCBCBCE), Color(0xFFE1E1E4), Color(0xFF222225)),
  black('Đen', Color(0xFF000000), Color(0xFF000000), Color(0xFFB9B8B4));

  const ReaderPaper(this.label, this.bg, this.card, this.fg);
  final String label;
  final Color bg, card, fg;
  bool get dark => const {clay, night, forest, black}.contains(this);
}

/// Kiểu chữ trong màn đọc, đều đủ dấu tiếng Việt.
enum ReaderFont {
  beVietnam('Be Vietnam', 'BeVietnamPro'),
  literata('Literata', 'Literata'),
  lora('Lora', 'Lora'),
  bitter('Bitter', 'Bitter'),
  nunito('Nunito', 'Nunito'),
  lexend('Lexend', 'Lexend');

  const ReaderFont(this.label, this.family);
  final String label, family;
}

/// Trang truyện người dùng hay lấy. Các trang này hay đổi tên miền và có nhiều
/// trang nhái, nên app không ghi cứng địa chỉ mà nhớ trang người dùng xác nhận.
enum StorySource {
  wikidich('Wikidich', 'wikidich truyện dịch'),
  sangtacviet('Sáng Tác Việt', 'sangtacviet'),
  metruyenchu('Mê Truyện Chữ', 'mê truyện chữ metruyenchu');

  const StorySource(this.label, this.search);
  final String label, search;
}

/// Nơi cất khoá API (Keystore trên Android, Keychain trên iPad).
abstract class SecretStore {
  Future<String?> read();
  Future<void> write(String? value);
}

class DeviceSecretStore implements SecretStore {
  static const _s = FlutterSecureStorage();
  static const _k = 'claude_api_key';
  @override
  Future<String?> read() => _s.read(key: _k);
  @override
  Future<void> write(String? v) => v == null ? _s.delete(key: _k) : _s.write(key: _k, value: v);
}

/// Mọi tuỳ chọn của người dùng, lưu trên máy.
class Settings extends ChangeNotifier {
  Settings(this._db, this._secret);
  final LibraryDb _db;
  final SecretStore _secret;

  double fontSize = 19;
  double lineHeight = 1.7;
  double dim = 0; // 0 = sáng nhất, tối đa 0.7
  bool justify = false;
  ReaderFont font = ReaderFont.beVietnam;
  ReaderPaper paper = ReaderPaper.white;
  int goalMinutes = 20;
  double speechRate = 1;

  /// Tên trong FemaleVoice, tên giọng của máy, hoặc rỗng là giọng mặc định.
  String voice = '';
  /// Lấy hơi và đổi giọng theo lời văn khi đọc bằng giọng đã tải.
  bool feeling = true;
  bool autoTranslateWeb = true;
  AiModel aiModel = AiModel.opus;

  /// Tên máy này hiện trên máy khác khi gửi và nhận truyện.
  String deviceName = '';
  void setDeviceName(String v) {
    deviceName = v.trim();
    _db.saveSetting('deviceName', deviceName);
    notifyListeners();
  }

  final sources = <StorySource, String>{};

  /// Trang mà người dùng tắt chặn quảng cáo.
  final _adSites = <String>{};
  bool adsAllowed(String host) => host.isNotEmpty && _adSites.contains(siteOf(host));
  void allowAds(String host, bool allow) {
    allow ? _adSites.add(siteOf(host)) : _adSites.remove(siteOf(host));
    _db.saveSetting('adSites', _adSites.join(' '));
    notifyListeners();
  }

  String? apiKey;
  bool get hasAi => (apiKey ?? '').isNotEmpty;

  Future<void> load() async {
    final m = await _db.settings();
    double n(String k, double d, double lo, double hi) => (double.tryParse(m[k] ?? '') ?? d).clamp(lo, hi).toDouble();
    fontSize = n('size', fontSize, 14, 34);
    lineHeight = n('height', lineHeight, 1.3, 2.3);
    dim = n('dim', dim, 0, 0.7);
    justify = m['justify'] == 'true';
    font = ReaderFont.values.asNameMap()[m['font']] ?? (m['serif'] == 'true' ? ReaderFont.literata : font);
    voice = m['voice'] ?? '';
    deviceName = m['deviceName'] ?? '';
    paper = ReaderPaper.values.asNameMap()[m['paper']] ??
        const {'light': ReaderPaper.white, 'sepia': ReaderPaper.ivory, 'dark': ReaderPaper.night}[m['paper']] ??
        paper;
    goalMinutes = n('goal', 20, 5, 180).round();
    speechRate = n('rate', 1, 0.5, 2);
    autoTranslateWeb = m['autoWeb'] != 'false';
    feeling = m['feeling'] != 'false';
    aiModel = AiModel.values.asNameMap()[m['ai']] ?? aiModel;
    _adSites.addAll((m['adSites'] ?? '').split(' ').where((s) => s.isNotEmpty));
    for (final x in StorySource.values) {
      final u = m['src_${x.name}'] ?? '';
      if (u.isNotEmpty) sources[x] = u;
    }
    try {
      apiKey = await _secret.read();
    } catch (_) {
      apiKey = null; // kho khoá bị hệ điều hành đặt lại: coi như chưa nhập
    }
  }

  void update(VoidCallback change) {
    change();
    notifyListeners();
    final v = {
      'size': '$fontSize', 'height': '$lineHeight', 'dim': '$dim', 'justify': '$justify', 'font': font.name, 'voice': voice, //
      'paper': paper.name, 'goal': '$goalMinutes', 'rate': '$speechRate', 'autoWeb': '$autoTranslateWeb', 'ai': aiModel.name, 'feeling': '$feeling',
    };
    v.forEach(_db.saveSetting);
  }

  void setSource(StorySource s, String? url) {
    url == null ? sources.remove(s) : sources[s] = url;
    _db.saveSetting('src_${s.name}', url ?? '');
    notifyListeners();
  }

  Future<void> setApiKey(String? key) async {
    final k = key?.trim();
    await _secret.write(k == null || k.isEmpty ? null : k);
    apiKey = k == null || k.isEmpty ? null : k;
    notifyListeners();
  }
}
