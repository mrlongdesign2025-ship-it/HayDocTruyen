import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../models.dart';
import '../screens/player_screen.dart';
import '../services/narration.dart';
import 'art.dart';
import 'book_menu.dart';
import 'theme.dart';

void showMessage(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

Future<T?> push<T>(BuildContext c, Widget w) => Navigator.push<T>(c, MaterialPageRoute(builder: (_) => w));

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 12, 12),
    child: Row(
      children: [
        Expanded(child: Text(text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

/// Chip chọn một mục.
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.selected = false, this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    selected: selected,
    child: Material(
      color: selected ? C.ink : Colors.white,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 18, color: selected ? C.yellow : C.ink), const SizedBox(width: 8)],
              Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: selected ? Colors.white : C.ink)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Nút tròn đặc.
class RoundButton extends StatelessWidget {
  const RoundButton(this.icon, {super.key, required this.tooltip, this.onPressed, this.size = 48, this.bg = C.ink, this.fg = Colors.white});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final Color bg, fg;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    iconSize: size * .46,
    style: IconButton.styleFrom(
      backgroundColor: bg,
      foregroundColor: fg,
      disabledBackgroundColor: bg.withValues(alpha: .4),
      disabledForegroundColor: fg.withValues(alpha: .5),
      fixedSize: Size.square(size),
      padding: EdgeInsets.zero,
    ),
    icon: Icon(icon),
  );
}

/// Thanh điều hướng nổi: các viên tròn đen nối nhau, mục đang mở màu vàng.
class PillNav extends StatelessWidget {
  const PillNav({super.key, required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;
  static const items = [
    (Icons.home_rounded, 'Trang chủ'),
    (Icons.travel_explore_rounded, 'Khám phá'),
    (Icons.auto_stories_rounded, 'Thư viện'),
    (Icons.person_rounded, 'Cá nhân'),
  ];
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, (icon, label)) in items.indexed)
        Semantics(
          button: true,
          selected: i == index,
          label: label,
          onTap: () => onTap(i),
          excludeSemantics: true,
          child: Material(
            color: i == index ? C.yellow : C.ink,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            elevation: 6,
            shadowColor: Colors.black38,
            child: InkWell(
              onTap: () => onTap(i),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: SizedBox(
                  height: 60,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: i == index ? 22 : 18),
                    child: Row(
                      children: [
                        Icon(icon, color: i == index ? C.ink : Colors.white, size: 24),
                        if (i == index) ...[
                          const SizedBox(width: 8),
                          Text(label, textScaler: TextScaler.noScaling, style: const TextStyle(fontWeight: FontWeight.w700, color: C.ink)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Thẻ truyện trong lưới và hàng ngang.
class BookCard extends StatelessWidget {
  const BookCard(this.book, {super.key, required this.onTap, this.big = false});
  final Book book;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final running = s.novels.state(book.id)?.running ?? false;
    final title = s.title(book);
    return Semantics(
      button: true,
      label: '$title, ${book.total} chương',
      onTap: onTap,
      onLongPress: () => showBookMenu(context, book),
      onLongPressHint: 'sửa, cập nhật hoặc xoá',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showBookMenu(context, book);
        },
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox(
                width: double.infinity,
                child: BookCover(book, title: title, radius: big ? 28 : 20, showTitle: !big),
              ),
            ),
            const SizedBox(height: 10),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: big ? 17 : 14)),
            const SizedBox(height: 2),
            Text(
              running
                  ? 'Đang tải ${book.downloaded}/${book.total}'
                  : book.started
                  ? 'Chương ${book.lastChapter + 1}/${book.total}'
                  : '${book.total} chương',
              maxLines: 1,
              style: const TextStyle(color: C.muted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dải nhỏ phía trên thanh điều hướng khi đang nghe.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final Narration n = s.narration;
    return ListenableBuilder(
      listenable: n,
      builder: (context, _) {
        final b = n.book;
        if (b == null) return const SizedBox();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Material(
              color: C.ink,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              elevation: 6,
              child: InkWell(
                onTap: () => push<void>(context, const PlayerScreen()),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      SizedBox(width: 44, height: 48, child: BookCover(b, title: '', radius: 12, showTitle: false)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.title(b), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                            Text(n.error ?? n.text?.title ?? 'Đang chuẩn bị…', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFBDBBC4), fontSize: 12)),
                          ],
                        ),
                      ),
                      RoundButton(n.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tooltip: n.playing ? 'Tạm dừng' : 'Nghe tiếp', bg: C.yellow, fg: C.ink, size: 44, onPressed: n.toggle),
                      IconButton(tooltip: 'Tắt phần nghe', onPressed: n.stop, icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Trạng thái trống: nói rõ việc nên làm tiếp.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, required this.body, this.actions = const []});
  final String title, body;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(28), child: SizedBox(width: 180, height: 140, child: SceneArt(title))),
            const SizedBox(height: 20),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(body, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, height: 1.5)),
            const SizedBox(height: 20),
            Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: actions),
          ],
        ),
      ),
    ),
  );
}
