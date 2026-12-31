import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/genres.dart';
import '../services/stats.dart';
import '../ui/art.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'book_screen.dart';
import 'reader_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.books, required this.stats, required this.onTab});
  final List<Book> books;
  final ReadingStats stats;
  final ValueChanged<int> onTab;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _genre;

  void _open(Book b) => push<void>(context, BookScreen(bookId: b.id));

  Future<void> _continue() async {
    final b = widget.books.where((b) => b.started && b.total > 0).firstOrNull ?? widget.books.where((b) => b.total > 0).firstOrNull;
    if (b == null) return widget.onTab(1);
    final c = await AppScope.of(context).db.chapters(b.id);
    if (!mounted || c.isEmpty) return;
    await push<void>(context, ReaderScreen(book: b, chapters: c, start: b.lastChapter.clamp(0, c.length - 1)));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final wide = isWide(context);
    final books = widget.books;
    final authors = <String, Book>{for (final b in books.reversed) if (b.author.isNotEmpty) s.hanViet(b, b.author): b};
    // Mỗi truyện nằm ở kệ của nhãn đầu tiên; bấm một nhãn thì hiện mọi truyện có nhãn đó.
    final tags = {for (final b in books) b.id: s.genres(b)};
    final count = <String, int>{}, shelves = <String, List<Book>>{};
    for (final b in books) {
      final g = tags[b.id]!.isEmpty ? const [Genres.none] : tags[b.id]!;
      for (final x in g) {
        count[x] = (count[x] ?? 0) + 1;
      }
      (shelves[g.first] ??= []).add(b);
    }
    // Nhãn nhiều truyện đứng trước, "Chưa phân loại" luôn ở cuối.
    int order(String a, String b) => a == Genres.none ? 1 : (b == Genres.none ? -1 : count[b]! != count[a]! ? count[b]! - count[a]! : a.compareTo(b));
    final genres = count.keys.toList()..sort(order);
    final genre = genres.contains(_genre) ? _genre : null;
    bool has(Book b) => genre == Genres.none ? tags[b.id]!.isEmpty : tags[b.id]!.contains(genre);
    final h = wide ? 380.0 : 330.0;
    return ListView(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 12, bottom: 150),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.asset('assets/logo.png', width: 42, height: 42)),
              const SizedBox(width: 12),
              const Expanded(child: Text('HayDocTruyen', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
              Semantics(
                label: 'Chuỗi đọc ${widget.stats.streak} ngày',
                excludeSemantics: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: const ShapeDecoration(color: Colors.white, shape: StadiumBorder()),
                  child: Row(
                    children: [
                      const Icon(Icons.local_fire_department_rounded, color: Color(0xFFE8602C), size: 20),
                      const SizedBox(width: 5),
                      Text('${widget.stats.streak} ngày', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _ProgressCard(widget.stats, s.settings.goalMinutes, _continue, wide: wide)),
        if (books.isEmpty) ...[
          const SizedBox(height: 20),
          EmptyState(
            title: 'Chưa có truyện nào',
            body: 'Tìm truyện trên web rồi bóc tách về máy, hoặc nhập file có sẵn.',
            actions: [FilledButton(onPressed: () => widget.onTab(1), child: const Text('Tìm truyện'))],
          ),
        ] else ...[
          SectionTitle('Đọc gần đây', action: 'Tất cả', onAction: () => widget.onTab(2)),
          SizedBox(
            height: h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: books.length.clamp(0, 10),
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (_, i) => SizedBox(width: h * .68, child: BookCard(books[i], big: true, onTap: () => _open(books[i]))),
            ),
          ),
          if (authors.isNotEmpty) ...[
            const SectionTitle('Tác giả'),
            SizedBox(
              height: 112,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final e in authors.entries.toList().reversed)
                    Semantics(
                      button: true,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _open(e.value),
                        child: SizedBox(
                          width: 92,
                          child: Column(
                            children: [
                              AuthorAvatar(e.key, size: 68),
                              const SizedBox(height: 8),
                              Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SectionTitle('Thể loại'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              spacing: 8,
              children: [
                Pill('Tất cả', selected: genre == null, onTap: () => setState(() => _genre = null)),
                for (final g in genres) Pill('$g · ${count[g]}', selected: genre == g, onTap: () => setState(() => _genre = g)),
              ],
            ),
          ),
          if (genre != null) ...[
            const SizedBox(height: 18),
            BookGrid(books.where(has).toList(), onOpen: _open),
          ] else
            for (final g in shelves.keys.toList()..sort(order)) ...[
              SectionTitle(g, action: shelves[g]!.length > 2 ? 'Xem hết' : null, onAction: () => setState(() => _genre = g)),
              SizedBox(
                height: wide ? 270 : 236,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: shelves[g]!.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (_, i) => SizedBox(width: wide ? 150 : 130, child: BookCard(shelves[g]![i], onTap: () => _open(shelves[g]![i]))),
                ),
              ),
            ],
        ],
      ],
    );
  }
}

class BookGrid extends StatelessWidget {
  const BookGrid(this.books, {super.key, required this.onOpen});
  final List<Book> books;
  final ValueChanged<Book> onOpen;
  @override
  Widget build(BuildContext context) => GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: isWide(context) ? 200 : 180,
      mainAxisSpacing: 20,
      crossAxisSpacing: 16,
      childAspectRatio: .58,
    ),
    itemCount: books.length,
    itemBuilder: (_, i) => BookCard(books[i], onTap: () => onOpen(books[i])),
  );
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard(this.st, this.goal, this.onTap, {required this.wide});
  final ReadingStats st;
  final int goal;
  final VoidCallback onTap;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    Widget stat(String n, String label) => Expanded(
      child: Column(
        children: [
          Text(n, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: Colors.white, height: 1.1)),
          const SizedBox(height: 4),
          Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: Color(0xFFE4DFC2))),
        ],
      ),
    );
    final done = st.todayMinutes >= goal;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 22, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7A7020), C.olive, C.ink]),
      ),
      child: Column(
        children: [
          Row(children: [stat('${st.todayMinutes}', 'phút hôm nay'), stat('${st.weekMinutes}', 'phút tuần này'), stat('${st.weekChapters}', 'chương tuần này')]),
          const SizedBox(height: 20),
          Material(
            color: Colors.white,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 7, 7, 7),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(done ? 'Đã đạt mục tiêu hôm nay' : 'Mục tiêu hôm nay', style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: LinearProgressIndicator(value: (st.todayMinutes / goal).clamp(0, 1).toDouble(), minHeight: 6),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text('${st.todayMinutes}/$goal phút', style: const TextStyle(fontSize: 12, color: C.muted)),
                              const SizedBox(width: 12),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const CircleAvatar(radius: 23, backgroundColor: C.yellow, child: Icon(Icons.arrow_forward_rounded, color: C.ink, semanticLabel: 'Đọc tiếp')),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
