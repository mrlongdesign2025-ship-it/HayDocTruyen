import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Windows cần một thư mục riêng cho trình duyệt trong app (cookie, đăng nhập).
/// Android và iPad tự lo nên luôn là null.
WebViewEnvironment? webEnvironment;

/// Chuẩn bị trình duyệt trên Windows. false nếu máy chưa có WebView2.
Future<bool> prepareWebView(String folder) async {
  if (await WebViewEnvironment.getAvailableVersion() == null) return false;
  webEnvironment = await WebViewEnvironment.create(settings: WebViewEnvironmentSettings(userDataFolder: folder));
  return true;
}
