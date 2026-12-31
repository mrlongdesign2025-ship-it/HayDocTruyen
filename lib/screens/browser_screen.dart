import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../services/browser_logic.dart';
import '../services/file_import.dart';
import '../services/page_fetcher.dart';
import '../services/settings.dart';
import '../services/web_translation.dart';
import '../translate/claude_translator.dart';
import '../translate/quick_translator.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'extract_screen.dart';

/// Trình duyệt trong app: tìm truyện, bóc tách trang đang mở, tải file truyện.
class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key, required this.start, this.source});

  /// Nguồn đang chờ người dùng xác nhận địa chỉ.
  final StorySource? source;

  /// Địa chỉ hoặc từ khoá tìm kiếm.
  final String start;

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

enum _Lang { off, quick, ai }

class _BrowserScreenState extends State<BrowserScreen> {
  final _address = TextEditingController();
  final _focus = FocusNode();
  InAppWebViewController? _web;
  double _progress = 0;
  bool _extracting = false;
  _Lang _lang = _Lang.off;
  bool _translating = false;
  bool _chinese = false;
  Timer? _later;
  String? _downloading;
  List<(String, String)> _bookmarks = const [];
  bool _started = false;

  static final _settings = InAppWebViewSettings(
    userAgent: mobileUserAgent,
    useShouldOverrideUrlLoading: true,
    useOnDownloadStart: true,
    supportMultipleWindows: false,
    javaScriptCanOpenWindowsAutomatically: false,
    mediaPlaybackRequiresUserGesture: true,
    allowFileAccess: false,
    allowContentAccess: false,
    // Không dùng contentBlockers: bản Android gửi thêm một HEAD cho mỗi tài nguyên.
    useShouldInterceptRequest: defaultTargetPlatform == TargetPlatform.android,
    contentBlockers: defaultTargetPlatform == TargetPlatform.iOS
        ? [
            for (final h in adHosts)
              ContentBlocker(
                trigger: ContentBlockerTrigger(urlFilter: '.*[./]${h.replaceAll('.', '\\.')}/.*'),
                action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
              ),
          ]
        : const [],
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _address.text = addressToUrl(widget.start) ?? '';
    _loadBookmarks();
  }

  @override
  void dispose() {
    _later?.cancel();
    _address.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadBookmarks() async {
    final b = await AppScope.of(context).db.bookmarks();
    if (mounted) setState(() => _bookmarks = b);
  }

  void _open(String input) {
    final url = addressToUrl(input);
    if (url == null) return;
    _focus.unfocus();
    _web?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  Future<void> _back() async {
    final nav = Navigator.of(context);
    if (await (_web?.canGoBack() ?? Future.value(false))) {
      await _web!.goBack();
    } else {
      nav.pop();
    }
  }

  void _loaded(WebUri? u) {
    _urlChanged(u);
    _later?.cancel();
    _checkLanguage();
    // Nhiều trang nạp thêm nội dung bằng JavaScript sau khi mở.
    _later = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) _checkLanguage();
    });
  }

  Future<void> _checkLanguage() async {
    final t = await _web?.evaluateJavascript(source: 'document.body ? document.body.innerText.slice(0, 3000) : ""');
    if (!mounted || t is! String) return;
    final zh = QuickTranslator.looksChinese(t);
    if (_lang == _Lang.off) setState(() => _chinese = zh);
    if (_lang != _Lang.off) {
      await _translatePage();
    } else if (zh && AppScope.of(context).settings.autoTranslateWeb) {
      await _setLang(_Lang.quick);
    }
  }

  Future<void> _setLang(_Lang l) async {
    final had = _lang != _Lang.off;
    setState(() => _lang = l);
    if (had) await _web?.evaluateJavascript(source: WebTranslation.restore);
    if (l != _Lang.off) await _translatePage();
  }

  Future<void> _translatePage() async {
    final web = _web;
    if (web == null || _translating) return;
    final s = AppScope.of(context);
    final mode = _lang;
    setState(() => _translating = true);
    try {
      final raw = await web.evaluateJavascript(source: WebTranslation.collect);
      if (raw is! String) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final from = j['from'] as int;
      final items = (j['items'] as List).cast<String>();
      if (items.isEmpty) return;
      final q = await s.content.quick();
      final names = q.guessNames(items.join('\n'));
      Future<void> put(int at, List<String?> out) => web.evaluateJavascript(source: WebTranslation.apply(at, jsonEncode(out)));
      // Dịch nhanh hiện ngay; bản AI thay dần lên sau.
      await put(from, [for (final t in items) WebTranslation.keepSpace(t, q.translate(t, names: names))]);
      if (mode != _Lang.ai) return;
      final ai = ClaudeTranslator(apiKey: s.settings.apiKey!, model: s.settings.aiModel);
      var i = 0;
      while (i < items.length && mounted && _lang == _Lang.ai) {
        var k = i, size = 0;
        while (k < items.length && (k == i || size + items[k].length < 2500) && k - i < 120) {
          size += items[k++].length;
        }
        final part = items.sublist(i, k);
        final out = await ai.segments(part);
        if (!mounted || _lang != _Lang.ai) return;
        await put(from + i, [for (final (x, t) in out.indexed) t == null ? null : WebTranslation.keepSpace(part[x], t)]);
        i = k;
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Không dịch hết trang: $e');
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }

  void _langMenu() => showModalBottomSheet<void>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (l, t, d) in const [
            (_Lang.quick, 'Dịch nhanh', 'Trên máy, miễn phí'),
            (_Lang.ai, 'Dịch AI', 'Mượt và sát nghĩa hơn, dùng khoá API của bạn'),
            (_Lang.off, 'Xem bản gốc', 'Không dịch trang này'),
          ])
            ListTile(
              title: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(d),
              trailing: l == _lang ? const Icon(Icons.check_rounded) : null,
              onTap: () {
                Navigator.pop(c);
                if (l == _Lang.ai && !AppScope.of(context).settings.hasAi) {
                  showMessage(context, 'Chưa có khoá API cho Dịch AI. Thêm khoá trong tab Cá nhân.');
                } else {
                  _setLang(l);
                }
              },
            ),
        ],
      ),
    ),
  );

  Future<void> _extract() async {
    final web = _web;
    if (web == null || _extracting) return;
    setState(() => _extracting = true);
    try {
      final url = (await web.getUrl())?.toString();
      final html = await web.evaluateJavascript(source: WebTranslation.originalHtml);
      if (!mounted) return;
      if (url == null || html is! String) {
        showMessage(context, 'Trang chưa tải xong, hãy thử lại.');
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ExtractScreen(url: url, html: html),
        ),
      );
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  Future<void> _download(DownloadStartRequest r) async {
    final scope = AppScope.of(context);
    final scheme = r.url.scheme;
    if (scheme != 'http' && scheme != 'https') {
      showMessage(context, 'Không tải được kiểu link này.');
      return;
    }
    if (_downloading != null) {
      showMessage(context, 'Đang tải một file khác, hãy chờ xong.');
      return;
    }
    if (r.contentLength > FileImport.maxBytes) {
      showMessage(context, 'File quá lớn.');
      return;
    }
    final name = downloadName(r.url.toString(), disposition: r.contentDisposition, suggested: r.suggestedFilename);
    setState(() => _downloading = name);
    String message;
    try {
      final (bytes, disposition) = await scope.fetcher.file(r.url.toString(), referer: (await _web?.getUrl())?.toString());
      final book = await FileImport.parse(downloadName(r.url.toString(), disposition: disposition, suggested: name), bytes);
      await scope.db.addParsedBook(book);
      scope.touch();
      message = 'Đã thêm "${book.title}" (${book.chapters.length} chương) vào thư viện.';
    } catch (e) {
      message = 'Không thêm được $name: $e';
    }
    if (!mounted) return;
    setState(() => _downloading = null);
    showMessage(context, message);
  }

  Future<NavigationActionPolicy> _navigate(NavigationAction a) async {
    final u = a.request.url;
    if (u == null) return NavigationActionPolicy.CANCEL;
    if (const {'http', 'https', 'about', 'data', 'blob'}.contains(u.scheme)) {
      return NavigationActionPolicy.ALLOW;
    }
    // Link mở app khác chỉ chạy khi chính người dùng bấm.
    if (const {'mailto', 'tel'}.contains(u.scheme) && (a.hasGesture ?? false)) {
      await launchUrl(u);
    }
    return NavigationActionPolicy.CANCEL;
  }

  Future<void> _toggleBookmark() async {
    final db = AppScope.of(context).db;
    final url = (await _web?.getUrl())?.toString();
    if (url == null) return;
    final has = _bookmarks.any((b) => b.$1 == url);
    if (has) {
      await db.removeBookmark(url);
    } else {
      final title = (await _web?.getTitle())?.trim() ?? '';
      await db.addBookmark(url, title.isEmpty ? url : title);
    }
    await _loadBookmarks();
    if (mounted) AppScope.of(context).touch();
  }

  void _urlChanged(WebUri? u) {
    if (u != null && !_focus.hasFocus) {
      _address.text = u.toString() == 'about:blank' ? '' : u.toString();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final saved = _bookmarks.any((b) => b.$1 == _address.text);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          leading: IconButton(tooltip: 'Đóng trình duyệt', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop()),
          title: TextField(
            controller: _address,
            focusNode: _focus,
            autocorrect: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: _open,
            onTap: () => _address.selection = TextSelection(baseOffset: 0, extentOffset: _address.text.length),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Tìm truyện hoặc nhập địa chỉ',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
          ),
          actions: [
            IconButton(tooltip: saved ? 'Bỏ đánh dấu' : 'Đánh dấu trang', onPressed: _toggleBookmark, icon: Icon(saved ? Icons.star : Icons.star_border)),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: _progress > 0 && _progress < 1 ? LinearProgressIndicator(value: _progress, minHeight: 3) : const SizedBox(height: 3),
          ),
        ),
        body: Column(
          children: [
            if (_askSource) _sourceBar(),
            Expanded(child: _page()),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: C.yellow,
          foregroundColor: C.ink,
          shape: const StadiumBorder(),
          onPressed: _extracting ? null : _extract,
          icon: const Icon(Icons.auto_stories_rounded),
          label: const Text('Bóc tách', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        bottomNavigationBar: SafeArea(
          child: SizedBox(
            height: 56,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                IconButton(tooltip: 'Quay lại', onPressed: _back, icon: const Icon(Icons.arrow_back_rounded)),
                IconButton(tooltip: 'Tiến tới', onPressed: () => _web?.goForward(), icon: const Icon(Icons.arrow_forward_rounded)),
                IconButton(tooltip: 'Tải lại trang', onPressed: () => _web?.reload(), icon: const Icon(Icons.refresh_rounded)),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    backgroundColor: _lang == _Lang.off ? Colors.white : C.ink,
                    foregroundColor: _lang == _Lang.off ? C.ink : Colors.white,
                    side: _chinese && _lang == _Lang.off ? const BorderSide(color: C.ink) : null,
                  ),
                  onPressed: _langMenu,
                  icon: _translating
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.translate_rounded, size: 18),
                  label: Text(switch (_lang) {
                    _Lang.off => 'Dịch trang',
                    _Lang.quick => 'Dịch nhanh',
                    _Lang.ai => 'Dịch AI',
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool get _askSource {
    final x = widget.source, u = Uri.tryParse(_address.text);
    if (x == null || u == null || !u.host.contains('.') || AppScope.of(context).settings.sources[x] != null) return false;
    return !RegExp(r'(^|\.)google\.').hasMatch(u.host);
  }

  Widget _sourceBar() => Material(
    color: C.yellow,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text('Đây có đúng là ${widget.source!.label}?', style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () {
              AppScope.of(context).settings.setSource(widget.source!, Uri.parse(_address.text).origin);
              setState(() {});
              showMessage(context, 'Đã nhớ địa chỉ. Mở trang một truyện rồi bấm Bóc tách.');
            },
            child: const Text('Dùng trang này'),
          ),
        ],
      ),
    ),
  );

  Widget _page() => Stack(
    children: [
      InAppWebView(
        initialSettings: _settings,
        initialUrlRequest: URLRequest(url: WebUri(addressToUrl(widget.start) ?? 'about:blank')),
        onWebViewCreated: (c) => _web = c,
        onProgressChanged: (_, p) => setState(() => _progress = p / 100),
        onUpdateVisitedHistory: (_, u, _) => _urlChanged(u),
        onLoadStop: (_, u) => _loaded(u),
        shouldOverrideUrlLoading: (_, a) => _navigate(a),
        onDownloadStartRequest: (_, r) => _download(r),
        shouldInterceptRequest: (_, r) async =>
            isAdHost(r.url.host) ? WebResourceResponse(contentType: 'text/plain', statusCode: 403, reasonPhrase: 'Blocked', data: Uint8List(0)) : null,
        onPermissionRequest: (_, r) async => PermissionResponse(resources: r.resources, action: PermissionResponseAction.DENY),
        onGeolocationPermissionsShowPrompt: (_, origin) async => GeolocationPermissionShowPromptResponse(origin: origin, allow: false, retain: false),
      ),
      if (_downloading != null)
        Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: ListTile(
              dense: true,
              leading: const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              title: Text('Đang tải $_downloading', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ),
    ],
  );
}
