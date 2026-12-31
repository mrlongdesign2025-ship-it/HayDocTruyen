import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../translate/quick_translator.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// Hộp sửa một tên riêng. Trả về true nếu đã lưu.
Future<bool> editName(BuildContext context, Book b, {String zh = '', String vi = ''}) async {
  final s = AppScope.of(context);
  final a = TextEditingController(text: zh), z = TextEditingController(text: vi);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(vi.isEmpty ? 'Thêm tên riêng' : 'Sửa cách gọi'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          TextField(
            controller: a,
            readOnly: vi.isNotEmpty,
            decoration: const InputDecoration(labelText: 'Chữ Hán trong truyện', fillColor: C.paper),
            onChanged: (v) {
              final q = s.quick;
              if (q != null) z.text = v.trim().isEmpty ? '' : q.hanViet(v.trim());
            },
          ),
          TextField(controller: z, decoration: const InputDecoration(labelText: 'Gọi trong tiếng Việt', fillColor: C.paper)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu tên')),
      ],
    ),
  );
  if (ok != true) return false;
  final k = a.text.trim(), v = z.text.trim();
  if (k.isEmpty || v.isEmpty || !k.runes.any(QuickTranslator.isHan)) {
    if (context.mounted) showMessage(context, 'Cần nhập chữ Hán và cách gọi tiếng Việt.');
    return false;
  }
  await s.content.setName(b.id, s.quick?.simplify(k) ?? k, v);
  return true;
}

class NamesScreen extends StatefulWidget {
  const NamesScreen({super.key, required this.book});
  final Book book;
  @override
  State<NamesScreen> createState() => _NamesScreenState();
}

class _NamesScreenState extends State<NamesScreen> {
  Map<String, String>? _names;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_names == null) _load();
  }

  Future<void> _load() async {
    final n = await AppScope.of(context).content.names(widget.book.id);
    if (mounted) setState(() => _names = {...n});
  }

  @override
  Widget build(BuildContext context) {
    final n = _names;
    return Scaffold(
      appBar: AppBar(title: const Text('Bảng tên riêng')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: C.yellow,
        foregroundColor: C.ink,
        shape: const StadiumBorder(),
        onPressed: () async {
          if (await editName(context, widget.book)) await _load();
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Thêm tên'),
      ),
      body: n == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(4, 4, 4, 16),
                      child: Text('Tên trong bảng được dùng cho cả truyện, ở Dịch nhanh lẫn Dịch AI. Chương đã dịch AI trước đó giữ nguyên cho tới khi dịch lại.', style: TextStyle(color: C.muted, height: 1.5)),
                    ),
                    if (n.isEmpty) const EmptyState(title: 'Chưa có tên nào', body: 'App tự nhận tên nhân vật khi có vài chương đã tải. Bạn cũng có thể tự thêm.'),
                    for (final e in n.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            title: Text(e.value, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text(e.key),
                            trailing: IconButton(
                              tooltip: 'Xoá tên này',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () async {
                                await AppScope.of(context).content.setName(widget.book.id, e.key, null);
                                await _load();
                              },
                            ),
                            onTap: () async {
                              if (await editName(context, widget.book, zh: e.key, vi: e.value)) await _load();
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
