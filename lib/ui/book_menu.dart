import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../screens/edit_book_screen.dart';
import '../screens/share_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Nhấn giữ một truyện: sửa thông tin, cập nhật chương mới, dừng hoặc tải tiếp, xoá.
Future<void> showBookMenu(BuildContext context, Book book) {
  final s = AppScope.of(context);
  final running = s.novels.running(book.id);
  final web = book.sourceUrl != null;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) {
      Widget item(IconData icon, String title, String? sub, VoidCallback? onTap, {Color color = C.ink}) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 2),
        enabled: onTap != null,
        leading: Icon(icon, color: onTap == null ? C.muted : color),
        title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: onTap == null ? C.muted : color)),
        subtitle: sub == null ? null : Text(sub),
        onTap: onTap == null
            ? null
            : () {
                Navigator.pop(c);
                onTap();
              },
      );
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
                child: Text(s.title(book), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ),
              if (running)
                item(Icons.pause_circle_outline_rounded, 'Dừng tải', 'Đã có ${book.downloaded}/${book.total} chương', () => s.novels.stop(book.id))
              else ...[
                if (web && !book.complete)
                  item(Icons.download_rounded, 'Tải tiếp', 'Còn ${book.total - book.downloaded} chương chưa tải', () => s.novels.download(book.id)),
                item(
                  Icons.sync_rounded,
                  'Cập nhật chương mới',
                  web ? 'So với trang nguồn, tải mọi chương còn thiếu' : 'Truyện nhập từ file nên không có nguồn để cập nhật',
                  web ? () => updateBook(context, book) : null,
                ),
              ],
              if (book.total > 0) item(Icons.wifi_tethering_rounded, 'Gửi sang máy khác', 'Cả truyện hoặc tách một đoạn chương, qua Wi-Fi', () => push<void>(context, SendScreen(bookId: book.id))),
              item(Icons.edit_outlined, 'Sửa tên, bìa, thể loại', null, () => push<void>(context, EditBookScreen(book: book))),
              item(book.saved ? Icons.favorite_rounded : Icons.favorite_border_rounded, book.saved ? 'Bỏ yêu thích' : 'Yêu thích', null, () async {
                await s.db.setSaved(book.id, !book.saved);
                s.touch();
              }),
              item(Icons.delete_outline_rounded, 'Xoá truyện', null, () => deleteBook(context, book), color: const Color(0xFFB3261E)),
            ],
          ),
        ),
      );
    },
  );
}

/// So với trang nguồn rồi tải mọi chương còn thiếu, báo rõ được bao nhiêu chương.
Future<void> updateBook(BuildContext context, Book book) async {
  final s = AppScope.of(context);
  showMessage(context, 'Đang tìm chương mới của ${s.title(book)}…');
  String text;
  try {
    final n = await s.novels.refresh(book);
    final error = s.novels.state(book.id)?.error;
    text = n.message(error: error, translate: (t) => s.translate(book, t));
  } catch (e) {
    text = '$e';
  }
  if (context.mounted) showMessage(context, text);
}

/// Hỏi lại rồi xoá hẳn truyện khỏi máy. true khi đã xoá.
Future<bool> deleteBook(BuildContext context, Book book) async {
  final s = AppScope.of(context);
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Xoá truyện?'),
      content: Text('"${s.title(book)}" cùng các chương đã tải và bản dịch sẽ bị xoá khỏi máy.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Giữ lại')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xoá truyện')),
      ],
    ),
  );
  if (yes != true) return false;
  if (s.narration.book?.id == book.id) await s.narration.stop();
  await s.novels.remove(book.id);
  s.content.forget(book.id);
  s.touch();
  return true;
}
