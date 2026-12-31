import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _twoPart = {'com', 'net', 'org', 'edu', 'gov', 'co', 'ac', 'info'};

/// Tên miền chính: m.truyen.com.vn → truyen.com.vn.
String siteOf(String host) {
  final p = host.toLowerCase().split('.');
  if (p.length < 3) return p.join('.');
  final n = p.last.length == 2 && _twoPart.contains(p[p.length - 2]) ? 3 : 2;
  return p.sublist(p.length - n).join('.');
}

/// Cùng một trang; trang truyện hay đổi đuôi (.vn, .com, .live) vẫn tính là một.
bool sameSite(String a, String b) {
  final x = siteOf(a), y = siteOf(b);
  if (x == y) return true;
  final n = x.split('.').first;
  return n.length > 4 && n == y.split('.').first;
}

final _search = RegExp(r'(^|\.)(google|bing|duckduckgo|baidu|yahoo|coccoc|sogou|so)\.[a-z.]+$');
bool isSearchHost(String host) => _search.hasMatch(host);

enum NavVerdict {
  allow,

  /// Máy chủ quảng cáo: bỏ, không hỏi.
  drop,

  /// Trang tự nhảy sang web khác: dừng lại và cho người dùng chọn.
  ask,
}

/// Bộ lọc quảng cáo từ ABPVN và EasyList (assets/adblock/rules.json.gz).
class AdBlock {
  AdBlock(this._hosts, this.core, Iterable<String> paths, this._css) {
    for (final p in paths) {
      final i = p.indexOf('/');
      (_paths[p.substring(0, i)] ??= []).add(p.substring(i));
    }
  }

  factory AdBlock.fromGzip(List<int> z) {
    final j = jsonDecode(utf8.decode(gzip.decode(z))) as Map<String, dynamic>;
    return AdBlock(
      (j['hosts'] as List).cast<String>().toSet(),
      (j['core'] as List).cast<String>(),
      (j['paths'] as List).cast<String>(),
      {for (final e in (j['css'] as Map<String, dynamic>).entries) e.key: (e.value as List).cast<String>()},
    );
  }

  static final empty = AdBlock(const {}, const [], const [], const {});
  static Future<AdBlock>? _shared;

  static Future<AdBlock> load() => _shared ??= () async {
    try {
      final b = await rootBundle.load('assets/adblock/rules.json.gz');
      return await compute(AdBlock.fromGzip, Uint8List.sublistView(b));
    } catch (e) {
      debugPrint('Không nạp được bộ lọc quảng cáo: $e');
      return empty;
    }
  }();

  final Set<String> _hosts;

  /// Phần gọn cho iPad: hệ thống phải dịch lại danh sách mỗi lần mở trình duyệt.
  final List<String> core;
  final _paths = <String, List<String>>{};
  final Map<String, List<String>> _css;

  int get length => _hosts.length;

  static Iterable<String> _parents(String host) sync* {
    var h = host.toLowerCase();
    while (h.contains('.')) {
      yield h;
      h = h.substring(h.indexOf('.') + 1);
    }
  }

  bool isAdHost(String host) => _parents(host).any(_hosts.contains);

  /// Có chặn tài nguyên này không; [page] là trang đang mở, không bao giờ tự chặn chính nó.
  bool blocks(Uri u, {String? page}) {
    if (isAdHost(u.host) && (page == null || !sameSite(u.host, page))) return true;
    if (_paths.isEmpty) return false;
    return _parents(u.host).any((h) => _paths[h]?.any(u.path.startsWith) ?? false);
  }

  /// Các bộ chọn CSS cần ẩn trên trang này.
  List<String> hidden(String host) => [...?_css[''], for (final h in _parents(host)) ...?_css[h]];

  /// Khung chính của [page] muốn sang [to] mà không phải do app mở.
  NavVerdict judge(Uri to, {required String page, required bool opening}) {
    if (to.scheme != 'http' && to.scheme != 'https') return NavVerdict.allow;
    if (page.isNotEmpty && sameSite(to.host, page)) return NavVerdict.allow;
    if (isAdHost(to.host)) return NavVerdict.drop;
    if (opening || page.isEmpty || isSearchHost(page)) return NavVerdict.allow;
    return NavVerdict.ask;
  }
}
