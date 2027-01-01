import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/novel_service.dart';
import '../ui/art.dart';
import '../ui/book_menu.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'browser_screen.dart';
import 'edit_book_screen.dart';
import 'names_screen.dart';
import 'player_screen.dart';
import 'reader_screen.dart';
import 'share_screen.dart';

class BookScreen extends StatefulWidget {
  const BookScreen({super.key, required this.bookId});
  final int bookId;
  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  Book? _book;
  List<ChapterRow> _chapters = const [];
  Map<String, String> _names = const {};
  Listenable? _source;
  bool _more = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_source != null) return;
    final s = AppScope.of(context);
    _source = Listenable.merge([s.novels, s.changed])..addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _source?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    final b = await s.db.book(widget.bookId);
    final c = await s.db.chapters(widget.bookId);
    final n = b != null && b.isChinese ? await s.content.names(b.id) : const <String, String>{};
    if (!mounted || b == null) return;
    setState(() {
      _book = b;
      _chapters = c;
      _names = n;
    });
  }

  Future<void> _read(int i) async {
    await push<void>(context, ReaderScreen(book: _book!, chapters: _chapters, start: i));
    if (!mounted) return;
    AppScope.of(context).touch();
  }

  Future<void> _listen(int i) async {
    final n = AppScope.of(context).narration;
    if (!n.isReading(widget.bookId, i)) {
      n.start(_book!, _chapters, i, _book!.mode);
    } else if (!n.playing) {
      n.play();
    }
    await push<void>(context, const PlayerScreen());
    if (mounted) await _load();
  }

  Future<void> _delete() async {
    final nav = Navigator.of(context);
    if (await deleteBook(context, _book!)) nav.pop();
  }

  void _chapterSheet() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => ChapterList(
      count: _chapters.length,
      current: _book!.started ? _book!.lastChapter : -1,
      title: (i) => AppScope.of(context).translate(_book!, _chapters[i].title, _names),
      ready: (i) => _chapters[i].hasContent,
      onTap: (i) {
        Navigator.pop(c);
        _read(i);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final b = _book;
    if (b == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final s = AppScope.of(context);
    final p = paletteOf(b.title);
    final size = MediaQuery.sizeOf(context);
    final wide = isWide(context);
    final top = MediaQuery.paddingOf(context).top;
    final st = s.novels.state(b.id);
    final running = st?.running ?? false;
    final hero = Hero(
      tag: 'art${b.id}',
      child: b.coverPath == null ? SceneArt(b.title) : BookCover(b, title: '', radius: 0),
    );

    final glass = Colors.black.withValues(alpha: .32);
    final bar = Padding(
      padding: EdgeInsets.fromLTRB(12, top + 8, 12, 0),
      child: Row(
        children: [
          RoundButton(Icons.arrow_back_rounded, tooltip: 'Quay lại', bg: glass, onPressed: () => Navigator.pop(context)),
          const Spacer(),
          RoundButton(
            b.saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            tooltip: b.saved ? 'Bỏ yêu thích' : 'Yêu thích',
            bg: glass,
            fg: b.saved ? C.yellow : Colors.white,
            onPressed: () async {
              await s.db.setSaved(b.id, !b.saved);
              s.touch();
            },
          ),
          const SizedBox(width: 8),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Thêm lựa chọn',
            icon: const Icon(Icons.more_horiz_rounded, color: Colors.white),
            style: IconButton.styleFrom(backgroundColor: glass, fixedSize: const Size.square(48)),
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              PopupMenuItem(value: () => push<void>(context, EditBookScreen(book: _book!)), child: const Text('Sửa tên, bìa, thể loại')),
              if (b.sourceUrl != null && !running) PopupMenuItem(value: () => updateBook(context, _book!), child: const Text('Cập nhật chương mới')),
              if (b.total > 0) PopupMenuItem(value: () => push<void>(context, SendScreen(bookId: b.id)), child: const Text('Gửi sang máy khác')),
              if (b.isChinese)
                PopupMenuItem(
                  value: () => push<void>(context, NamesScreen(book: b)).then((_) => _load()),
                  child: const Text('Bảng tên riêng'),
                ),
              PopupMenuItem(value: _delete, child: const Text('Xoá truyện')),
            ],
          ),
        ],
      ),
    );

    final info = _info(b, s, st, running);
    if (wide) {
      return Scaffold(
        backgroundColor: p.ground,
        body: Stack(
          children: [
            Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [hero, _fade(p.ground, Alignment.centerLeft, Alignment.centerRight)],
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: Center(
                    child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(20, top + 72, 48, 48), child: info),
                  ),
                ),
              ],
            ),
            bar,
          ],
        ),
      );
    }
    final art = size.height * .52;
    return Scaffold(
      backgroundColor: p.ground,
      body: Stack(
        children: [
          SingleChildScrollView(
            child: Stack(
              children: [
                SizedBox(
                  height: art,
                  width: size.width,
                  child: Stack(fit: StackFit.expand, children: [hero, _fade(p.ground, Alignment.topCenter, Alignment.bottomCenter)]),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(24, art - 90, 24, 32 + MediaQuery.paddingOf(context).bottom),
                  child: ConstrainedBox(constraints: BoxConstraints(minHeight: size.height - art + 58), child: info),
                ),
              ],
            ),
          ),
          bar,
        ],
      ),
    );
  }

  Widget _fade(Color ground, Alignment a, Alignment z) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: a, end: z, colors: [ground.withValues(alpha: 0), ground.withValues(alpha: 0), ground.withValues(alpha: .86), ground], stops: const [0, .45, .85, 1]),
      ),
    ),
  );

  Widget _info(Book b, Services s, DownloadState? st, bool running) {
    const soft = Color(0xD9FFFFFF);
    final last = _chapters.isEmpty ? 0 : b.lastChapter.clamp(0, _chapters.length - 1);
    final desc = s.translate(b, b.description, _names);
    final author = s.hanViet(b, b.author);
    Widget stat(IconData i, String v, String l) => Expanded(
      child: Column(
        children: [
          Icon(i, color: Colors.white, size: 22),
          const SizedBox(height: 6),
          Text(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
          Text(l, style: const TextStyle(color: soft, fontSize: 12)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.title(b), maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 34, height: 1.12, fontWeight: FontWeight.w700)),
                  if (author.isNotEmpty) ...[const SizedBox(height: 8), Text(author, style: const TextStyle(color: soft, fontSize: 15))],
                ],
              ),
            ),
            const SizedBox(width: 12),
            RoundButton(Icons.headphones_rounded, tooltip: 'Nghe truyện', size: 62, onPressed: _chapters.isEmpty ? null : () => _listen(last)),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (b.isChinese) _chip('Tiếng Trung · ${b.mode.label}'),
            for (final g in s.genres(b)) _chip(g),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            stat(Icons.menu_book_rounded, '${b.total}', 'chương'),
            stat(Icons.download_done_rounded, '${b.downloaded}', 'đã tải'),
            stat(Icons.timelapse_rounded, '${(b.progress * 100).round()}%', 'đã đọc'),
          ],
        ),
        if (desc.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(desc, maxLines: _more ? null : 3, overflow: _more ? null : TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, height: 1.6, fontSize: 15)),
          if (desc.length > 130)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white, padding: EdgeInsets.zero),
              onPressed: () => setState(() => _more = !_more),
              child: Text(_more ? 'Thu gọn' : 'Xem thêm', style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
        if (running || !b.complete || st?.error != null) ...[const SizedBox(height: 20), _downloads(b, s, st, running)],
        if (b.sourceUrl != null) ...[const SizedBox(height: 20), _sourceCard(b, s, running)],
        const SizedBox(height: 26),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: C.yellow, foregroundColor: C.ink, minimumSize: const Size(0, 58)),
                onPressed: _chapters.isEmpty ? null : () => _read(last),
                child: Text(b.started ? 'Đọc tiếp chương ${last + 1}' : 'Đọc truyện'),
              ),
            ),
            const SizedBox(width: 10),
            RoundButton(Icons.format_list_bulleted_rounded, tooltip: 'Danh sách chương', size: 58, onPressed: _chapters.isEmpty ? null : _chapterSheet),
          ],
        ),
      ],
    );
  }

  Widget _chip(String t) => t.isEmpty
      ? const SizedBox()
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: ShapeDecoration(color: Colors.black.withValues(alpha: .35), shape: const StadiumBorder()),
          child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500)),
        );

  /// Link nguồn để mở trang gốc và đối chiếu số chương bằng mắt.
  Widget _sourceCard(Book b, Services s, bool running) {
    final url = b.sourceUrl!;
    final last = _chapters.where((c) => c.url != null).lastOrNull;
    final at = b.checkedAt;
    String two(int n) => '$n'.padLeft(2, '0');
    const soft = TextStyle(color: Color(0xD9FFFFFF), fontSize: 13, height: 1.5);
    Widget act(IconData i, String t, VoidCallback? f) => TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: C.yellow, disabledForegroundColor: Colors.white38, padding: const EdgeInsets.symmetric(horizontal: 8)),
      onPressed: f,
      icon: Icon(i, size: 18),
      label: Text(t),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .28), borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Link nguồn', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          SelectableText(url, minLines: 1, maxLines: 3, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4)),
          const SizedBox(height: 8),
          Text(
            [
              if (at == null) 'Bấm Kiểm tra để so số chương với trang nguồn.' else 'Trang nguồn: ${b.listed} chương. Trong máy: ${b.downloaded}/${b.total} chương.',
              if (b.latest != null) 'Mới nhất trên trang: ${s.translate(b, b.latest!, _names)}',
              if (at != null) 'Kiểm tra lúc ${two(at.hour)}:${two(at.minute)} ngày ${two(at.day)}/${two(at.month)}',
            ].join('\n'),
            style: soft,
          ),
          Wrap(
            children: [
              act(Icons.sync_rounded, 'Kiểm tra', running ? null : () => updateBook(context, b)),
              act(Icons.open_in_browser_rounded, 'Mở trang', () => push<void>(context, BrowserScreen(start: url))),
              if (last != null) act(Icons.last_page_rounded, 'Chương cuối', () => push<void>(context, BrowserScreen(start: last.url!))),
              act(Icons.copy_rounded, 'Sao chép', () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (mounted) showMessage(context, 'Đã sao chép link.');
              }),
              act(Icons.launch_rounded, 'Mở ngoài app', () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
              act(Icons.edit_rounded, 'Đổi link', running ? null : () => _changeSource(b, s)),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _changeSource(Book b, Services s) async {
    final text = TextEditingController(text: b.sourceUrl);
    final url = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Đổi link nguồn'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Dùng khi web đổi địa chỉ. Dán link trang mục lục của đúng truyện này, các chương đã tải vẫn được giữ.'),
            const SizedBox(height: 14),
            TextField(controller: text, keyboardType: TextInputType.url, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Link trang truyện')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, text.text.trim()), child: const Text('Lưu và kiểm tra')),
        ],
      ),
    );
    if (url == null || url == b.sourceUrl || !mounted) return;
    if (!RegExp(r'^https?://[^/\s]+\.[^/\s]+', caseSensitive: false).hasMatch(url)) return showMessage(context, 'Link phải bắt đầu bằng http:// hoặc https://.');
    await s.novels.setSource(b, url);
    final now = await s.db.book(b.id);
    if (now != null && mounted) await updateBook(context, now);
  }

  Widget _downloads(Book b, Services s, DownloadState? st, bool running) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .28), borderRadius: BorderRadius.circular(22)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                running ? 'Đã tải ${b.downloaded}/${b.total} chương' : b.complete ? 'Đã tải ${b.total} chương' : 'Còn ${b.total - b.downloaded} chương chưa tải',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: C.yellow),
              onPressed: running ? () => s.novels.stop(b.id) : () => s.novels.download(b.id),
              child: Text(running ? 'Dừng tải' : 'Tải tiếp'),
            ),
          ],
        ),
        ClipRRect(borderRadius: BorderRadius.circular(9), child: LinearProgressIndicator(value: b.total == 0 ? null : b.downloaded / b.total, minHeight: 6, backgroundColor: Colors.white24)),
        if (running && st?.note != null) ...[const SizedBox(height: 10), Text(st!.note!, style: const TextStyle(color: Colors.white, fontSize: 13))],
        if (st?.error != null) ...[const SizedBox(height: 10), Text(st!.error!, style: const TextStyle(color: Colors.white, fontSize: 13))],
      ],
    ),
  );
}

/// Danh sách chương trong bảng kéo lên, tự cuộn tới chương đang đọc.
class ChapterList extends StatefulWidget {
  const ChapterList({super.key, required this.count, required this.current, required this.title, required this.ready, required this.onTap});
  final int count, current;
  final String Function(int) title;
  final bool Function(int) ready;
  final ValueChanged<int> onTap;
  @override
  State<ChapterList> createState() => _ChapterListState();
}

class _ChapterListState extends State<ChapterList> {
  static const _h = 58.0;
  late final _ctl = ScrollController(initialScrollOffset: ((widget.current - 2) * _h).clamp(0, double.infinity));
  bool _reverse = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .72,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 12, 8),
          child: Row(
            children: [
              Expanded(child: Text('${widget.count} chương', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
              IconButton(
                tooltip: 'Đảo thứ tự',
                icon: const Icon(Icons.swap_vert_rounded),
                onPressed: () {
                  setState(() => _reverse = !_reverse);
                  _ctl.jumpTo(0);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _ctl,
            itemExtent: _h,
            itemCount: widget.count,
            itemBuilder: (_, k) {
              final i = _reverse ? widget.count - 1 - k : k;
              final on = i == widget.current;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                child: Material(
                  color: on ? C.yellow : Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    dense: true,
                    title: Text(widget.title(i), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: C.ink, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
                    trailing: widget.ready(i) ? null : const Icon(Icons.cloud_download_outlined, size: 18, color: C.muted, semanticLabel: 'Chưa tải'),
                    onTap: () => widget.onTap(i),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
