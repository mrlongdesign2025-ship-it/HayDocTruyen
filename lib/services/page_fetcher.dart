import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show IOException;
import 'dart:typed_data';

import 'package:charset/charset.dart' show gbk;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

import 'ad_block.dart';
import 'ad_web.dart';
import 'web_env.dart';

/// Vì sao không tải được: quyết định nên chờ, bỏ qua hay báo lỗi.
enum FetchFailure { network, busy, gone, other }

class FetchException implements Exception {
  final String message;
  final FetchFailure kind;
  final Duration? retryAfter;

  /// Trang nói rõ là đang gọi quá nhanh (429): mở bằng cách khác cũng vô ích.
  final bool limited;
  const FetchException(this.message, [this.kind = FetchFailure.other, this.retryAfter, this.limited = false]);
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
  Future<String> html(String url, {FutureOr<bool> Function(String html)? usable}) async {
    final uri = Uri.parse(url);
    FutureOr<bool> good(String h) => usable == null ? true : usable(h);
    if (_needsWebView.contains(uri.host)) {
      final r = await _tryRendered(url);
      if (r != null && await good(r)) return r;
    }

    String? direct;
    FetchException? failure;
    try {
      final r = await _get(uri);
      direct = decodeHtml(r.bodyBytes, r.headers['content-type']);
      if (await good(direct)) return direct;
    } on FetchException catch (e) {
      if (e.limited) rethrow;
      failure = e;
    }
    final rendered = await _tryRendered(url);
    if (rendered != null && await good(rendered)) {
      _needsWebView.add(uri.host);
      return rendered;
    }
    // Trang đang chặn hoặc mất mạng: báo đúng lý do để nơi gọi chờ rồi thử lại.
    if (failure != null && failure.kind != FetchFailure.other) throw failure;
    // Cả hai cách đều không đạt: trả bản có được để nơi gọi báo lý do cụ thể.
    return direct ?? rendered ?? (throw failure!);
  }

  /// Mỗi trang dựng bằng WebView rất tốn bộ nhớ nên chỉ mở vài trang cùng lúc.
  static const _views = 3;
  int _open = 0;
  final _waiting = Queue<Completer<void>>();

  Future<String?> _tryRendered(String url) async {
    if (_open >= _views) {
      final c = Completer<void>();
      _waiting.add(c);
      await c.future; // nhận lại chỗ của trang vừa xong
    } else {
      _open++;
    }
    try {
      return await _rendered(url);
    } on FetchException {
      return null;
    } finally {
      _waiting.isEmpty ? _open-- : _waiting.removeFirst().complete();
    }
  }

  Future<http.Response> _get(Uri uri, {String? referer}) async {
    Object? last;
    var kind = FetchFailure.other;
    Duration? after;
    var limited = false;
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
        kind = switch (r.statusCode) {
          404 || 410 => FetchFailure.gone,
          403 || 408 || 429 || >= 500 => FetchFailure.busy,
          _ => FetchFailure.other,
        };
        limited = r.statusCode == 429;
        final sec = int.tryParse(r.headers['retry-after'] ?? '');
        if (sec != null) after = Duration(seconds: sec.clamp(1, 600));
        // Bị chặn vì gọi nhanh thì gọi lại ngay chỉ làm bị chặn lâu hơn.
        if (r.statusCode < 500 || (sec ?? 0) > 10) break;
        if (after != null) wait = after;
      } on TimeoutException {
        last = 'quá thời gian chờ';
        kind = FetchFailure.network;
      } on http.ClientException catch (e) {
        last = e.message;
        kind = FetchFailure.network;
      } on IOException catch (_) {
        last = 'lỗi kết nối';
        kind = FetchFailure.network;
      }
      if (i < 2) await Future<void>.delayed(wait);
    }
    throw FetchException('Không tải được ${uri.host} ($last)', kind, after, limited);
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
    final c = await CookieManager.instance(webViewEnvironment: webEnvironment).getCookies(url: WebUri.uri(url));
    return c.map((e) => '${e.name}=${e.value}').join('; ');
  }

  static Future<String> _loadWithWebView(String url) async {
    final done = Completer<void>();
    final ads = await AdBlock.load();
    final page = Uri.parse(url).host;
    final view = HeadlessInAppWebView(
      webViewEnvironment: webEnvironment,
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSettings: InAppWebViewSettings(
        userAgent: mobileUserAgent,
        blockNetworkImage: true,
        mediaPlaybackRequiresUserGesture: true,
        useShouldOverrideUrlLoading: true,
        useShouldInterceptRequest: defaultTargetPlatform == TargetPlatform.android,
        contentBlockers: adContentBlockers(ads),
      ),
      shouldInterceptRequest: (_, r) async => !(r.isForMainFrame ?? false) && ads.blocks(r.url, page: page) ? blockedResponse() : null,
      // Tải xong rồi mà trang còn tự nhảy sang web khác thì bỏ, kẻo lấy nhầm nội dung quảng cáo.
      shouldOverrideUrlLoading: (_, a) async {
        final u = a.request.url;
        final ok = u != null && ads.judge(u, page: page, opening: !done.isCompleted) == NavVerdict.allow;
        return ok || !a.isForMainFrame ? NavigationActionPolicy.ALLOW : NavigationActionPolicy.CANCEL;
      },
      onLoadStop: (_, _) {
        if (!done.isCompleted) done.complete();
      },
    );
    try {
      await view.run();
      await done.future.timeout(const Duration(seconds: 40));
      // Chờ JavaScript dựng xong: nội dung chữ ngừng thay đổi.
      var last = -1;
      for (var i = 0; i < 24; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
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
