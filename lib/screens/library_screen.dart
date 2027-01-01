import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'book_screen.dart';
import 'home_screen.dart';
import 'share_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.books, required this.onTab});
  final List<Book> books;
  final ValueChanged<int> onTab;
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _filter = 0;
  String _query = '';
  static const _filters = ['Tất cả', 'Đang đọc', 'Yêu thích', 'Tiếng Trung', 'Đã tải đủ'];

  bool _match(Book b) {
    final ok = switch (_filter) {
      1 => b.started && b.progress < 1,
      2 => b.saved,
      3 => b.isChinese,
      4 => b.complete,
      _ => true,
    };
    if (!ok || _query.isEmpty) return ok;
    final s = AppScope.of(context);
    return '${b.title} ${b.author} ${s.title(b)} ${s.hanViet(b, b.title)} ${s.hanViet(b, b.author)} ${s.genres(b).join(' ')}'.toLowerCase().contains(_query);
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.books.where(_match).toList();
    return ListView(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 16, bottom: 150),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              const Expanded(child: Text('Thư viện', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700))),
              RoundButton(Icons.wifi_tethering_rounded, tooltip: 'Gửi và nhận truyện', onPressed: () => showShareMenu(context)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: TextField(
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Tìm trong thư viện'),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            spacing: 8,
            children: [for (final (i, f) in _filters.indexed) Pill(f, selected: i == _filter, onTap: () => setState(() => _filter = i))],
          ),
        ),
        if (widget.books.isEmpty)
          const SizedBox(height: 20)
        else
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 14),
            child: Text('Nhấn giữ một truyện để gửi sang máy khác, sửa tên, đổi bìa, cập nhật chương mới hoặc xoá.', style: TextStyle(color: C.muted, fontSize: 13)),
          ),
        if (list.isEmpty)
          EmptyState(
            title: widget.books.isEmpty ? 'Thư viện đang trống' : 'Không có truyện phù hợp',
            body: widget.books.isEmpty ? 'Truyện tải về và file nhập vào sẽ nằm ở đây.' : 'Thử đổi bộ lọc hoặc từ khoá.',
            actions: [if (widget.books.isEmpty) FilledButton(onPressed: () => widget.onTab(1), child: const Text('Thêm truyện'))],
          )
        else
          BookGrid(list, onOpen: (b) => push<void>(context, BookScreen(bookId: b.id))),
      ],
    );
  }
}

const chevron = Icon(Icons.chevron_right_rounded, color: C.muted);
