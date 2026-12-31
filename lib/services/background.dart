import 'dart:async';

import 'package:flutter/services.dart';

import '../data/db.dart';
import 'novel_service.dart';

/// Giữ việc tải chạy tiếp khi tắt màn hình: Android dùng dịch vụ có thông báo,
/// iPad giữ màn hình sáng và xin thêm thời gian khi chuyển app.
class BackgroundDownloads {
  BackgroundDownloads(this.novels, this.db) {
    novels.addListener(_changed);
  }
  final NovelService novels;
  final LibraryDb db;
  static const _ch = MethodChannel('haydoctruyen/tai');

  bool _on = false, _asked = false, _busy = false;
  DateTime _last = DateTime(0);

  void dispose() => novels.removeListener(_changed);

  Future<void> _changed() async {
    if (_busy) return;
    final ids = novels.active.toList();
    if (ids.isEmpty && !_on) return;
    // Thông báo chỉ cần cập nhật mỗi giây.
    if (ids.isNotEmpty && _on && DateTime.now().difference(_last).inMilliseconds < 1000) return;
    _busy = true;
    _last = DateTime.now();
    try {
      if (ids.isEmpty) {
        _on = false;
        await _ch.invokeMethod<void>('hide');
        return;
      }
      if (!_asked) {
        _asked = true;
        await _ch.invokeMethod<void>('ask');
      }
      final b = await db.book(ids.first);
      if (b == null) return;
      final note = novels.state(b.id)?.note;
      _on = await _ch.invokeMethod<bool>('show', {
            'title': ids.length > 1 ? 'Đang tải ${ids.length} truyện' : 'Đang tải ${b.title}',
            'text': note ?? '${b.downloaded}/${b.total} chương',
            'done': b.downloaded,
            'total': b.total,
          }) ??
          false;
    } on MissingPluginException {
      dispose(); // nền tảng không hỗ trợ: việc tải vẫn chạy khi app mở
    } on PlatformException {
      _on = false;
    } finally {
      _busy = false;
      // Việc tải xong đúng lúc đang cập nhật thì phải tắt thông báo.
      if (_on && novels.active.isEmpty) unawaited(_changed());
    }
  }
}
