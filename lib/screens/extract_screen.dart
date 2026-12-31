import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/extractor.dart';
import '../services/page_fetcher.dart' show mobileUserAgent;
import '../translate/quick_translator.dart';
import '../ui/theme.dart';
import 'book_screen.dart';

/// Xem trước kết quả bóc tách một trang web trước khi tải.
class ExtractScreen extends StatefulWidget {
  const ExtractScreen({super.key, required this.url, this.html});
  final String url;

  /// HTML lấy sẵn từ trình duyệt trong app (đã chạy JavaScript).
  final String? html;

  @override
  State<ExtractScreen> createState() => _ExtractScreenState();
}

class _ExtractScreenState extends State<ExtractScreen> {
  final _title = TextEditingController();
  final _selector = TextEditingController();
  NovelInfo? _novel;
  ChapterContent? _single;
  RangeValues? _range;
  String? _error;
  String _status = 'Đang đọc trang…';
  bool _busy = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _analyze();
  }

  @override
  void dispose() {
    _title.dispose();
    _selector.dispose();
    super.dispose();
  }

  Future<void> _analyze() async {
    final svc = AppScope.of(context).novels;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final html = widget.html;
      final one = html != null
          ? Extractor.chapter(html, widget.url, selector: _selector.text)
          : null;
      // Trang chương: có nội dung dài và có nút chương sau.
      if (one != null && _isChapter(one)) {
        _useSingle(one);
        return;
      }
      final n = await svc.analyze(
        widget.url,
        html: html,
        onProgress: (p, t) {
          if (mounted) {
            setState(() => _status = 'Đang đọc mục lục, trang $p/$t…');
          }
        },
      );
      if (!mounted) return;
      if (n.chapters.length >= 2) {
        _novel = n;
        _title.text = n.title;
        _range = RangeValues(1, n.chapters.length.toDouble());
      } else {
        final c = one ?? await svc.readChapter(widget.url, _selector.text);
        if (c.isUsable) {
          _useSingle(c);
        } else {
          _error = c.looksLocked
              ? 'Trang yêu cầu đăng nhập hoặc mua chương. Hãy đăng nhập trong trình duyệt của app rồi thử lại.'
              : 'Không tìm thấy mục lục hay nội dung chương trên trang này.';
        }
      }
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _isChapter(ChapterContent c) =>
      c.isUsable && c.nextUrl != null && Extractor.isChapterLabel(c.title);

  void _useSingle(ChapterContent c) {
    _single = c;
    if (_title.text.isEmpty) _title.text = _titleFromUrl();
  }

  String _titleFromUrl() {
    final seg = Uri.parse(widget.url).pathSegments
        .where(
          (s) => s.isNotEmpty && !RegExp(r'(chuong|chapter|chap)').hasMatch(s),
        )
        .lastOrNull;
    return (seg ?? Uri.parse(widget.url).host).replaceAll('-', ' ');
  }

  Future<void> _save() async {
    final scope = AppScope.of(context);
    final nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _status = 'Đang thêm vào thư viện…';
    });
    final sel = _selector.text.trim().isEmpty ? null : _selector.text.trim();
    final title = _title.text.trim().isEmpty
        ? 'Truyện chưa đặt tên'
        : _title.text.trim();
    int id;
    try {
      final n = _novel;
      if (n != null) {
        final r = _range!;
        id = await scope.novels.addNovel(
          n.copyWith(
            title: title,
            chapters: n.chapters.sublist(r.start.round() - 1, r.end.round()),
            // Chọn tới mục cuối nghĩa là muốn tải hết, kể cả chương chưa liệt kê.
            untilEnd: r.end.round() == n.chapters.length,
          ),
        );
        scope.novels.download(id, selector: sel);
      } else {
        id = await scope.novels.addFromChapter(widget.url, _single!, title);
        scope.novels.download(id, selector: sel);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
      return;
    }
    nav.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => BookScreen(bookId: id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_busy && _error == null;
    return Scaffold(
      appBar: AppBar(title: const Text('Bóc tách truyện')),
      body: _busy
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(_status),
                ],
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(padding: const EdgeInsets.all(20), children: _content()),
              ),
            ),
      bottomNavigationBar: ready
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.download),
                  label: Text(
                    _novel != null
                        ? _range!.start == 1 && _range!.end.round() == _novel!.chapters.length
                              ? 'Tải hết truyện'
                              : 'Tải ${(_range!.end - _range!.start).round() + 1} chương'
                        : 'Tải từ chương này trở đi',
                  ),
                ),
              ),
            )
          : null,
    );
  }

  /// Truyện tiếng Trung: kèm bản dịch để biết mình sắp tải gì.
  String _vi(String s, {bool name = false}) {
    final q = AppScope.of(context).quick;
    if (q == null || !QuickTranslator.looksChinese(s)) return s;
    return name ? q.hanViet(s) : q.translate(s);
  }

  List<Widget> _content() {
    final t = Theme.of(context).textTheme;
    final n = _novel;
    if (_error != null) {
      return [
        Text(_error!, style: t.titleMedium),
        const SizedBox(height: 16),
        ..._advanced(),
        const SizedBox(height: 12),
        FilledButton(onPressed: _analyze, child: const Text('Thử lại')),
      ];
    }
    return [
      const Text('Tên truyện', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      TextField(
        controller: _title,
      ),
      const SizedBox(height: 12),
      if (n != null) ...[
        if (n.coverUrl != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(
                  n.coverUrl!,
                  headers: {'User-Agent': mobileUserAgent, 'Referer': widget.url},
                  height: 180,
                  semanticLabel: 'Ảnh bìa',
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        if (n.author.isNotEmpty) Text('Tác giả: ${_vi(n.author, name: true)}'),
        Text('Tìm thấy ${n.chapters.length} chương trong mục lục'),
        const Text('Nếu trang chỉ liệt kê một phần, app tự lần theo nút chương sau tới khi hết truyện.', style: TextStyle(color: C.muted, fontSize: 13)),
        if (_vi(n.title, name: true) != n.title) Text('Truyện tiếng Trung: ${_vi(n.title, name: true)}. Tải xong là đọc bằng tiếng Việt, không cần mạng.', style: const TextStyle(color: C.muted)),
        if (QuickTranslator.looksChinese(n.title) && AppScope.of(context).phrases?.ready == false)
          const Text('Muốn dịch sát hơn, hãy thêm Từ điển VietPhrase trong tab Cá nhân.', style: TextStyle(color: C.muted, fontSize: 13)),
        if (n.chapters.length > 1) ...[
          const SizedBox(height: 16),
          Text(
            'Tải từ mục ${_range!.start.round()} đến ${_range!.end.round()}',
          ),
          RangeSlider(
            min: 1,
            max: n.chapters.length.toDouble(),
            values: _range!,
            labels: RangeLabels(
              '${_range!.start.round()}',
              '${_range!.end.round()}',
            ),
            onChanged: (v) => setState(() => _range = v),
          ),
          Text(_vi(n.chapters[_range!.start.round() - 1].title), style: t.bodySmall),
          Text(_vi(n.chapters[_range!.end.round() - 1].title), style: t.bodySmall),
        ],
        if (n.description.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(_vi(n.description), maxLines: 8, overflow: TextOverflow.ellipsis),
        ],
      ] else ...[
        Text(_vi(_single!.title), style: t.titleMedium),
        const SizedBox(height: 8),
        Text(_vi(_single!.text.length > 600 ? _single!.text.substring(0, 600) : _single!.text), maxLines: 10, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 8),
        Text(
          'App sẽ lần theo nút "Chương sau" để tải tiếp.',
          style: t.bodySmall,
        ),
      ],
      const SizedBox(height: 8),
      ..._advanced(),
    ];
  }

  List<Widget> _advanced() => [
    ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Nâng cao'),
      children: [
        TextField(
          controller: _selector,
          decoration: const InputDecoration(
            labelText: 'CSS selector của khối nội dung',
            hintText: '#chapter-content',
            helperText: 'Chỉ cần điền khi app lấy sai nội dung chương',
          ),
        ),
        const SizedBox(height: 12),
      ],
    ),
  ];
}
