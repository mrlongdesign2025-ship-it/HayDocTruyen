import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart' show gbk;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

class FetchException implements Exception {
  final String message;
  const FetchException(this.message);
  @override
  String toString() => message;
}

/// UA giống trình duyệt trong app để phiên đăng nhập/cookie dùng chung được.
const mobileUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

typedef CookieReader = Future<String> Function(Uri url);
typedef RenderedLoader = Future<String> Function(String url);

class PageFetcher {
  PageFetcher({
    http.Client? client,
    CookieReader? cookies,
    RenderedLoader? rendered,
    this.retryDelay = const Duration(seconds: 2),
  }) : _client = client ?? http.Client(),
       _cookies = cookies ?? webViewCookies,
       _rendered = rendered ?? _loadWithWebView;

  final http.Client _client;
  final CookieReader _cookies;
  final RenderedLoader _rendered;
  final Duration retryDelay;
  final _needsWebView = <String>{};

  /// Tải HTML. Nếu bản tải trực tiếp không dùng được ([usable] trả về false,
  /// thường do trang dựng nội dung bằng JavaScript) thì tải lại bằng WebView.
  Future<String> html(String url, {bool Function(String html)? usable}) async {
    final uri = Uri.parse(url);
    bool good(String h) => usable == null || usable(h);
    if (_needsWebView.contains(uri.host)) return _rendered(url);

    String? direct;
    FetchException? failure;
    try {
      final r = await _get(uri);
      direct = decodeHtml(r.bodyBytes, r.headers['content-type']);
      if (good(direct)) return direct;
    } on FetchException catch (e) {
      failure = e;
    }
    final rendered = await _tryRendered(url);
    if (rendered != null && good(rendered)) {
      _needsWebView.add(uri.host);
      return rendered;
    }
    // Cả hai cách đều không đạt: trả bản có được để nơi gọi báo lý do cụ thể.
    return direct ?? rendered ?? (throw failure!);
  }

  Future<String?> _tryRendered(String url) async {
    try {
      return await _rendered(url);
    } on FetchException {
      return null;
    }
  }

  Future<http.Response> _get(Uri uri, {String? referer}) async {
    Object? last;
    for (var i = 0; i < 3; i++) {
      Duration wait = retryDelay * (i + 1);
      try {
        final cookie = await _cookies(uri);
        final r = await _client
            .get(
              uri,
              headers: {
                'User-Agent': mobileUserAgent,
                'Accept-Language': 'vi,en;q=0.8',
                if (cookie.isNotEmpty) 'Cookie': cookie,
                'Referer': ?referer,
              },
            )
            .timeout(const Duration(seconds: 30));
        if (r.statusCode == 200) return r;
        last = 'HTTP ${r.statusCode}';
        if (r.statusCode != 429 && r.statusCode < 500) break;
        final after = int.tryParse(r.headers['retry-after'] ?? '');
        if (after != null) wait = Duration(seconds: after.clamp(1, 60));
      } on TimeoutException {
        last = 'quá thời gian chờ';
      } on http.ClientException catch (e) {
        last = e.message;
      }
      if (i < 2) await Future<void>.delayed(wait);
    }
    throw FetchException('Không tải được ${uri.host} ($last)');
  }

  Future<(Uint8List bytes, String? disposition)> file(
    String url, {
    String? referer,
  }) async {
    final r = await _get(Uri.parse(url), referer: referer);
    return (r.bodyBytes, r.headers['content-disposition']);
  }

  static String decodeHtml(Uint8List b, String? contentType) {
    final head = latin1.decode(b.sublist(0, b.length.clamp(0, 2048)));
    final cs = RegExp(
      r'''charset=["']?\s*([\w-]+)''',
      caseSensitive: false,
    ).firstMatch('${contentType ?? ''} $head')?.group(1)?.toLowerCase();
    if (const {'gbk', 'gb2312', 'gb18030', 'x-gbk'}.contains(cs)) {
      return gbk.decode(b, allowMalformed: true);
    }
    if (cs == 'iso-8859-1' || cs == 'windows-1252') {
      try {
        return utf8.decode(b); // nhiều trang khai báo sai charset
      } on FormatException {
        return latin1.decode(b);
      }
    }
    return utf8.decode(b, allowMalformed: true);
  }

  static Future<String> webViewCookies(Uri url) async {
    final c = await CookieManager.instance().getCookies(url: WebUri.uri(url));
    return c.map((e) => '${e.name}=${e.value}').join('; ');
  }

  static Future<String> _loadWithWebView(String url) async {
    final done = Completer<void>();
    final view = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSettings: InAppWebViewSettings(
        userAgent: mobileUserAgent,
        blockNetworkImage: true,
        mediaPlaybackRequiresUserGesture: true,
      ),
      onLoadStop: (_, _) {
        if (!done.isCompleted) done.complete();
      },
    );
    try {
      await view.run();
      await done.future.timeout(const Duration(seconds: 40));
      // Chờ JavaScript dựng xong: nội dung chữ ngừng thay đổi.
      var last = -1;
      for (var i = 0; i < 12; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final v = await view.webViewController?.evaluateJavascript(
          source: 'document.body ? document.body.innerText.length : 0',
        );
        final n = v is num ? v.toInt() : 0;
        if (n > 200 && n == last) break;
        last = n;
      }
      final html = await view.webViewController?.evaluateJavascript(
        source: 'document.documentElement.outerHTML',
      );
      if (html is! String || html.isEmpty) {
        throw const FetchException('Trang không trả về nội dung.');
      }
      return html;
    } on TimeoutException {
      throw const FetchException('Trang tải quá lâu.');
    } finally {
      await view.dispose();
    }
  }
}
