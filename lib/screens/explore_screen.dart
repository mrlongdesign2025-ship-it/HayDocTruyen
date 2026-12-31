import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../services/file_import.dart';
import '../services/settings.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'browser_screen.dart';
import 'extract_screen.dart';
import 'library_screen.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key, required this.bookmarks});
  final List<(String url, String title)> bookmarks;
  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _q = TextEditingController();
  bool _importing = false;

  static const _sources = [
    ('Wikisource tiếng Việt', 'Văn học Việt Nam, bản quyền mở', 'https://vi.wikisource.org/wiki/Trang_Chính'),
    ('Wikisource tiếng Trung', 'Cổ văn, tiểu thuyết cổ điển', 'https://zh.wikisource.org/wiki/Wikisource:小說'),
    ('Project Gutenberg', 'Sách tiếng Trung hết bản quyền, có EPUB', 'https://www.gutenberg.org/browse/languages/zh'),
  ];

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _go(String input) {
    if (input.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    push<void>(context, BrowserScreen(start: input));
  }

  Future<void> _import() async {
    final s = AppScope.of(context);
    final files = await FilePicker.pickFiles();
    if (files.isEmpty || !mounted) return;
    setState(() => _importing = true);
    var ok = 0;
    final errors = <String>[];
    for (final f in files) {
      try {
        await s.db.addParsedBook(await FileImport.parse(f.name, await f.readAsBytes()));
        ok++;
      } catch (e) {
        errors.add('${f.name}: $e');
      }
    }
    s.touch();
    if (!mounted) return;
    setState(() => _importing = false);
    showMessage(context, [if (ok > 0) 'Đã thêm $ok truyện vào thư viện.', ...errors].join('\n'));
  }

  Future<void> _paste() async {
    final ctl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Tải truyện từ link'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…', fillColor: C.paper, helperText: 'Trang giới thiệu truyện hoặc một chương', helperMaxLines: 2),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Bóc tách')),
        ],
      ),
    );
    if (url == null || url.trim().isEmpty || !mounted) return;
    var u = url.trim();
    if (!u.contains('://')) u = 'https://$u';
    final uri = Uri.tryParse(u);
    if (uri == null || !uri.host.contains('.')) return showMessage(context, 'Link không hợp lệ.');
    await push<void>(context, ExtractScreen(url: u));
  }

  Widget _tool(IconData icon, String title, String body, VoidCallback? onTap, Color bg, Color fg) => Expanded(
    child: Material(
      color: bg,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: fg, size: 28),
              const SizedBox(height: 22),
              Text(title, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 3),
              Text(body, style: TextStyle(color: fg.withValues(alpha: .78), fontSize: 13, height: 1.35)),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _row(String title, String sub, VoidCallback onTap, {Widget? trailing, IconData icon = Icons.public_rounded}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        leading: Icon(icon, color: C.ink),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: trailing ?? chevron,
        onTap: onTap,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListView(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 16, bottom: 150),
      children: [
        const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Text('Khám phá', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: TextField(
            controller: _q,
            autocorrect: false,
            textInputAction: TextInputAction.search,
            onSubmitted: _go,
            decoration: InputDecoration(
              hintText: 'Tên truyện hoặc địa chỉ web',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: Padding(
                padding: const EdgeInsets.all(5),
                child: RoundButton(Icons.arrow_forward_rounded, tooltip: 'Tìm', size: 42, bg: C.yellow, fg: C.ink, onPressed: () => _go(_q.text)),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _tool(Icons.add_link_rounded, 'Dán link', 'Bóc tách truyện từ một trang web', _paste, C.yellow, C.ink),
                const SizedBox(width: 12),
                _tool(Icons.file_open_rounded, _importing ? 'Đang nhập…' : 'Nhập file', 'EPUB, TXT, HTML, ZIP', _importing ? null : _import, C.ink, Colors.white),
              ],
            ),
          ),
        ),
        const SectionTitle('Nguồn truyện dịch'),
        for (final x in StorySource.values)
          _row(
            x.label,
            s.settings.sources[x] == null ? 'Bấm để tìm và chọn đúng trang' : Uri.parse(s.settings.sources[x]!).host,
            () => push<void>(context, BrowserScreen(start: s.settings.sources[x] ?? x.search, source: x)),
            icon: Icons.menu_book_rounded,
            trailing: s.settings.sources[x] == null
                ? null
                : IconButton(tooltip: 'Đổi địa chỉ ${x.label}', icon: const Icon(Icons.edit_rounded, size: 20), onPressed: () => s.settings.setSource(x, null)),
          ),
        if (widget.bookmarks.isNotEmpty) ...[
          const SectionTitle('Trang đã đánh dấu'),
          for (final (url, title) in widget.bookmarks)
            _row(
              title,
              Uri.tryParse(url)?.host ?? url,
              () => _go(url),
              icon: Icons.bookmark_rounded,
              trailing: IconButton(
                tooltip: 'Bỏ đánh dấu',
                icon: const Icon(Icons.close_rounded),
                onPressed: () async {
                  await s.db.removeBookmark(url);
                  s.touch();
                },
              ),
            ),
        ],
        const SectionTitle('Nguồn sách mở'),
        for (final (name, sub, url) in _sources) _row(name, sub, () => _go(url)),
      ],
    );
  }
}
