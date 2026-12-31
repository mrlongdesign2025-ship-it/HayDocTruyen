import 'dart:math';

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../services/narration.dart';
import '../ui/art.dart';
import '../ui/theme.dart';
import '../ui/voice_sheet.dart';
import '../ui/widgets.dart';
import 'book_screen.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  double? _drag;
  static const _soft = Color(0xFFD9D4B8);

  static String _t(Duration d) => '${d.inMinutes}:${'${d.inSeconds % 60}'.padLeft(2, '0')}';

  Future<void> _speed(Narration n) => showModalBottomSheet<void>(
    context: context,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in const [.75, 1.0, 1.25, 1.5, 1.75, 2.0])
              Pill(
                '${_num(r)}x',
                selected: n.settings.speechRate == r,
                onTap: () {
                  Navigator.pop(c);
                  n.setRate(r);
                },
              ),
          ],
        ),
      ),
    ),
  );

  static String _num(double r) => r == r.roundToDouble() ? '${r.round()}' : '$r';

  Future<void> _sleep(Narration n) => showModalBottomSheet<void>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (l, d, e) in const [
            ('Không hẹn giờ', null, false),
            ('Hết chương này', null, true),
            ('15 phút', Duration(minutes: 15), false),
            ('30 phút', Duration(minutes: 30), false),
            ('60 phút', Duration(minutes: 60), false),
          ])
            ListTile(
              title: Text(l),
              onTap: () {
                Navigator.pop(c);
                n.setSleep(d, chapterEnd: e);
              },
            ),
        ],
      ),
    ),
  );

  void _chapters(Services s, Narration n) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => ChapterList(
      count: n.chapters.length,
      current: n.chapter,
      title: (i) => s.translate(n.book!, n.chapters[i].title),
      ready: (i) => n.chapters[i].hasContent,
      onTap: (i) {
        Navigator.pop(c);
        n.goChapter(i);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final n = s.narration;
    return ListenableBuilder(
      listenable: Listenable.merge([n, s.settings, s.voices]),
      builder: (context, _) {
        final b = n.book;
        if (b == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(title: 'Chưa nghe truyện nào', body: 'Mở một truyện rồi bấm nút tai nghe.'),
          );
        }
        final wide = isWide(context);
        final total = n.duration, pos = n.position;
        final f = total.inSeconds == 0 ? 0.0 : pos.inSeconds / total.inSeconds;
        final sleeping = n.sleepAt != null || n.sleepAtChapterEnd;
        final cover = LayoutBuilder(
          builder: (_, c) {
            final h = min(c.maxHeight * .9, c.maxWidth * .92);
            return Center(
              child: Transform.rotate(
                angle: -.09,
                child: Container(
                  width: h * .72,
                  height: h,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 36, offset: Offset(12, 22))],
                  ),
                  child: BookCover(b, title: s.title(b), radius: 26),
                ),
              ),
            );
          },
        );
        final controls = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(n.text?.title ?? s.translate(b, n.chapters[n.chapter].title), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 26, height: 1.2, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              n.error ?? (n.loading ? 'Đang chuẩn bị chương…' : n.text?.lines.elementAtOrNull(n.line) ?? s.title(b)),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _soft, height: 1.45),
            ),
            const SizedBox(height: 14),
            Semantics(
              label: 'Vị trí trong chương',
              child: SliderTheme(
                data: const SliderThemeData(
                  activeTrackColor: C.yellow,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: C.yellow,
                  trackHeight: 6,
                  padding: EdgeInsets.symmetric(vertical: 10),
                ),
                child: Slider(
                  value: (_drag ?? f).clamp(0, 1),
                  onChanged: n.text == null ? null : (v) => setState(() => _drag = v),
                  onChangeEnd: (v) {
                    _drag = null;
                    n.seekFraction(v);
                  },
                ),
              ),
            ),
            Row(
              children: [
                Text(_t(pos), style: const TextStyle(color: _soft, fontSize: 13)),
                const Spacer(),
                Text('khoảng ${_t(total)}', style: const TextStyle(color: _soft, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 14),
            FittedBox(
              child: Row(
                spacing: 14,
                children: [
                  RoundButton(Icons.skip_previous_rounded, tooltip: 'Chương trước', bg: Colors.white12, size: 52, onPressed: n.chapter == 0 ? null : () => n.goChapter(n.chapter - 1)),
                  RoundButton(Icons.replay_10_rounded, tooltip: 'Lùi 10 giây', bg: Colors.white12, size: 52, onPressed: n.text == null ? null : () => n.skip(-10)),
                  RoundButton(n.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tooltip: n.playing ? 'Tạm dừng' : 'Nghe tiếp', bg: C.yellow, fg: C.ink, size: 78, onPressed: n.toggle),
                  RoundButton(Icons.forward_10_rounded, tooltip: 'Tới 10 giây', bg: Colors.white12, size: 52, onPressed: n.text == null ? null : () => n.skip(10)),
                  RoundButton(Icons.skip_next_rounded, tooltip: 'Chương sau', bg: Colors.white12, size: 52, onPressed: n.chapter + 1 >= n.chapters.length ? null : () => n.goChapter(n.chapter + 1)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(children: [_pill(s.voices.any ? 'Giọng đọc' : 'Tải giọng nữ', Icons.record_voice_over_rounded, false, () => showVoices(context))]),
            const SizedBox(height: 8),
            Row(
              children: [
                _pill('Tốc độ ${_num(s.settings.speechRate)}x', Icons.speed_rounded, false, () => _speed(n)),
                const SizedBox(width: 8),
                _pill(sleeping ? 'Đã hẹn giờ' : 'Hẹn giờ', Icons.bedtime_rounded, sleeping, () => _sleep(n)),
              ],
            ),
          ],
        );
        return Scaffold(
          backgroundColor: C.ink,
          body: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF7D7222), C.olive, C.ink], stops: [0, .42, .85]),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      children: [
                        RoundButton(Icons.keyboard_arrow_down_rounded, tooltip: 'Thu nhỏ', bg: Colors.black26, onPressed: () => Navigator.pop(context)),
                        Expanded(child: Text(s.title(b), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
                        RoundButton(Icons.format_list_bulleted_rounded, tooltip: 'Danh sách chương', bg: Colors.black26, onPressed: () => _chapters(s, n)),
                      ],
                    ),
                  ),
                  Expanded(
                    child: wide
                        ? Row(
                            children: [
                              Expanded(child: Padding(padding: const EdgeInsets.all(24), child: cover)),
                              Expanded(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(12, 12, 48, 24), child: controls))),
                            ],
                          )
                        : Column(
                            children: [
                              Expanded(child: cover),
                              Padding(padding: const EdgeInsets.fromLTRB(26, 12, 26, 20), child: controls),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _pill(String t, IconData i, bool on, VoidCallback f) => Expanded(
    child: FilledButton.icon(
      style: FilledButton.styleFrom(backgroundColor: on ? C.yellow : Colors.white12, foregroundColor: on ? C.ink : Colors.white, padding: const EdgeInsets.symmetric(horizontal: 10)),
      onPressed: f,
      icon: Icon(i, size: 18),
      label: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}
