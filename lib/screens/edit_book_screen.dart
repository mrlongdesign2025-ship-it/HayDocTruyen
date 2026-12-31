import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/genres.dart';
import '../ui/art.dart';
import '../ui/widgets.dart';

/// Thu ảnh về cỡ bìa. Ném lỗi nếu dữ liệu không phải ảnh máy mở được.
Future<Uint8List> coverBytes(Uint8List raw) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(raw);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (w, h) {
      final k = w > h ? 1200 / w : 1200 / h;
      return k >= 1 ? const ui.TargetImageSize() : ui.TargetImageSize(width: (w * k).round(), height: (h * k).round());
    },
  );
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return Uint8List.sublistView(png!);
}

/// Sửa tên, ảnh bìa và thể loại của một truyện.
class EditBookScreen extends StatefulWidget {
  const EditBookScreen({super.key, required this.book, this.pick});
  final Book book;

  /// Cách lấy ảnh; mặc định mở kho ảnh của máy.
  final Future<Uint8List?> Function()? pick;
  @override
  State<EditBookScreen> createState() => _EditBookScreenState();
}

class _EditBookScreenState extends State<EditBookScreen> {
  late final Services _s = AppScope.of(context);
  late final _title = TextEditingController(text: _s.title(widget.book));
  final _other = TextEditingController();
  late final List<String> _before = _s.genres(widget.book);
  late final _genres = {..._before};
  Uint8List? _cover;
  bool _restore = false, _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _other.dispose();
    super.dispose();
  }

  static Future<Uint8List?> _gallery() async => await (await FilePicker.pickFiles(type: FileType.image)).firstOrNull?.readAsBytes();

  Future<void> _pick() async {
    try {
      final raw = await (widget.pick ?? _gallery)();
      if (raw == null) return;
      final c = await coverBytes(raw);
      if (mounted) {
        setState(() {
          _cover = c;
          _restore = false;
        });
      }
    } catch (_) {
      if (mounted) showMessage(context, 'Không mở được ảnh này. Hãy thử ảnh JPG hoặc PNG khác.');
    }
  }

  void _add() {
    final g = Genres.tidy(_other.text.split(RegExp('[,;|]')));
    if (g.isEmpty) return;
    _other.clear();
    setState(() => _genres.addAll(g));
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    _add();
    final b = widget.book, t = _title.text.trim();
    // Giữ nguyên tên đang hiện thì không coi là tên tự đặt.
    if (t != _s.title(b)) await _s.db.setTitle(b.id, t == _s.hanViet(b, b.title) ? null : t);
    if (_genres.length != _before.length || !_genres.containsAll(_before)) await _s.db.setGenres(b.id, _genres.toList(), own: true);
    if (_cover != null) await _s.db.setCover(b.id, _cover!, own: true);
    if (_restore) await _s.novels.restoreCover(b);
    final now = await _s.db.book(b.id);
    if (now != null) _s.narration.renew(now);
    _s.touch();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.book;
    final source = _s.hanViet(b, b.title);
    final drawn = _restore ? b.withoutCover() : b;
    const label = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
    final cover = SizedBox(
      width: 132,
      height: 190,
      child: _cover != null
          ? ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.memory(_cover!, fit: BoxFit.cover, semanticLabel: 'Bìa mới'))
          : ValueListenableBuilder(valueListenable: _title, builder: (_, v, _) => BookCover(drawn, title: v.text)),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Sửa thông tin truyện')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 32 + MediaQuery.paddingOf(context).bottom),
            children: [
              Row(
                children: [
                  cover,
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Ảnh bìa', style: label),
                        const SizedBox(height: 12),
                        FilledButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.image_outlined), label: const Text('Chọn ảnh')),
                        if (_cover != null || b.coverPath != null && !_restore)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                    _restore = _cover == null || b.ownCover;
                                    _cover = null;
                                  }),
                            child: Text(b.sourceUrl == null ? 'Dùng bìa vẽ sẵn' : 'Dùng bìa gốc'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              const Text('Tên truyện', style: label),
              const SizedBox(height: 10),
              TextField(controller: _title, maxLines: null, textInputAction: TextInputAction.done, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: source)),
              ValueListenableBuilder(
                valueListenable: _title,
                builder: (_, v, _) => v.text.trim() == source
                    ? const SizedBox(height: 8)
                    : Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => _title.text = source, child: Text('Dùng lại tên gốc: $source', maxLines: 2, overflow: TextOverflow.ellipsis))),
              ),
              const SizedBox(height: 18),
              const Text('Thể loại', style: label),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in {..._before, ..._genres, ...Genres.names}) Pill(g, selected: _genres.contains(g), onTap: () => setState(() => _genres.contains(g) ? _genres.remove(g) : _genres.add(g))),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _other,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(),
                decoration: InputDecoration(hintText: 'Thêm thể loại khác', suffixIcon: IconButton(onPressed: _add, tooltip: 'Thêm thể loại', icon: const Icon(Icons.add_rounded))),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SizedBox(width: double.infinity, height: 54, child: FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Đang lưu…' : 'Lưu'))),
          ),
        ),
      ),
    );
  }
}
