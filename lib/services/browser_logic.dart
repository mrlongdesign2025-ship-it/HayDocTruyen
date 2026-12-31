import 'package:path/path.dart' as p;

/// Máy chủ quảng cáo/popup bị chặn trong trình duyệt của app.
const adHosts = [
  'doubleclick.net',
  'googlesyndication.com',
  'googleadservices.com',
  'adservice.google.com',
  'adnxs.com',
  'popads.net',
  'popcash.net',
  'propellerads.com',
  'exoclick.com',
  'juicyads.com',
  'adsterra.com',
  'onclickads.net',
  'mgid.com',
  'taboola.com',
  'outbrain.com',
  'admicro.vn',
  'adtima.vn',
  'eclick.vn',
  'ambientplatform.vn',
  'innity.com',
];

bool isAdHost(String host) =>
    adHosts.any((h) => host == h || host.endsWith('.$h'));

/// Chuyển chữ gõ ở thanh địa chỉ thành URL, hoặc thành trang tìm kiếm.
String? addressToUrl(String input) {
  final s = input.trim();
  if (s.isEmpty) return null;
  if (RegExp(r'^https?://', caseSensitive: false).hasMatch(s)) return s;
  if (RegExp(
    r'^[\w-]+(\.[\w-]+)*\.[a-z]{2,}(:\d+)?([/?#]\S*)?$',
    caseSensitive: false,
  ).hasMatch(s)) {
    return 'https://$s';
  }
  return 'https://www.google.com/search?q=${Uri.encodeQueryComponent(s)}';
}

String _decode(String s) {
  try {
    return Uri.decodeComponent(s);
  } on ArgumentError {
    return s;
  } on FormatException {
    return s;
  }
}

/// Tên file tải về, đã bỏ mọi phần đường dẫn.
String downloadName(String url, {String? disposition, String? suggested}) {
  final d = disposition ?? '';
  final star = RegExp(
    r"filename\*\s*=\s*[\w-]*'[^']*'([^;]+)",
    caseSensitive: false,
  ).firstMatch(d);
  final plain = RegExp(
    r'filename\s*=\s*"?([^";]+)',
    caseSensitive: false,
  ).firstMatch(d);
  final segs = Uri.parse(url).pathSegments.where((s) => s.isNotEmpty);
  final raw = star != null
      ? _decode(star[1]!.trim())
      : plain?[1]?.trim() ?? suggested ?? segs.lastOrNull ?? 'truyen';
  final name = p.basename(raw.replaceAll('\\', '/')).trim();
  return name.isEmpty ? 'truyen' : name;
}
