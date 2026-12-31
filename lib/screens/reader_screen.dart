import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/content_service.dart';
import '../services/narration.dart';
import '../services/settings.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'book_screen.dart';
import 'names_screen.dart';
import 'player_screen.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.book, required this.chapters, required this.start});
  final Book book;
  final List<ChapterRow> chapters;
  final int start;
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> with WidgetsBindingObserver {
  final _scroll = ScrollController();
  Services? _s;
  late int _i = widget.start;
  late ReadMode _mode = widget.book.mode;
  ChapterText? _text;
  String? _partial;
  String? _error;
  Map<String, String> _names = const {};
  List<GlobalKey> _keys = const [];
  int _load = 0;

  // Đo thời gian đọc: chỉ tính khi màn đọc đang mở và người đọc còn thao tác.
  Timer? _clock;
  int _seconds = 0;
  DateTime _touched = DateTime.now();
  bool _front = true;

  Narration get _n => _s!.narration;
  bool get _narrating => _n.isReading(widget.book.id, _i) && _n.mode == _mode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_s != null) return;
    _s = AppScope.of(context);
    WidgetsBinding.instance.addObserver(this);
    _s!.settings.addListener(_refresh);
    _n.addListener(_follow);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      final idle = DateTime.now().difference(_touched).inSeconds > 180;
      if (_front && !idle && !_n.playing && _text != null) _seconds++;
      if (_seconds >= 20) _flush();
    });
    _open(_i, resume: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _front = state == AppLifecycleState.resumed;
    if (!_front) {
      _saveProgress();
      _flush();
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _s?.settings.removeListener(_refresh);
    _s?.narration.removeListener(_follow);
    _saveProgress();
    _flush();
    _scroll.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  void _flush() {
    if (_seconds == 0) return;
    _s!.db.logReading(seconds: _seconds);
    _seconds = 0;
  }

  /// Vị trí lưu theo tỉ lệ (0–1) để vẫn đúng khi đổi cỡ chữ hay bản dịch.
  void _saveProgress() {
    if (_text == null || !_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    _s!.db.saveProgress(widget.book.id, _i, max <= 0 ? 0 : (_scroll.offset / max).clamp(0, 1));
  }

  int _lastLine = -1;
  void _follow() {
    if (!mounted) return;
    if (_n.book?.id == widget.book.id && _n.playing && _n.chapter != _i && _n.chapter == _i + 1 && _n.mode == _mode) {
      _open(_n.chapter);
      return;
    }
    if (_narrating && _n.line != _lastLine && _n.line < _keys.length) {
      _lastLine = _n.line;
      final c = _keys[_n.line].currentContext;
      if (c != null && _n.playing) {
        Scrollable.ensureVisible(c, alignment: .35, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
      }
    }
    setState(() {});
  }

  Future<void> _open(int i, {bool resume = false, double? at}) async {
    if (i < 0 || i >= widget.chapters.length) return;
    final run = ++_load;
    final s = _s!;
    _touched = DateTime.now();
    setState(() {
      _i = i;
      _text = null;
      _partial = null;
      _error = null;
      _lastLine = -1;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    try {
      final book = resume ? (await s.db.book(widget.book.id) ?? widget.book) : widget.book;
      final t = await s.content.load(
        widget.book,
        widget.chapters[i],
        _mode,
        onText: (p) {
          if (mounted && run == _load) setState(() => _partial = p);
        },
      );
      final names = widget.book.isChinese ? await s.content.names(widget.book.id) : const <String, String>{};
      if (!mounted || run != _load) return;
      setState(() {
        _text = t;
        _names = names;
        _keys = List.generate(t.lines.length, (_) => GlobalKey());
      });
      final back = at ?? (resume && book.lastChapter == i ? book.lastOffset : 0.0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients || run != _load) return;
        final max = _scroll.position.maxScrollExtent;
        // Bản 1.0 lưu theo điểm ảnh, từ bản 2 lưu theo tỉ lệ.
        if (back > 0) _scroll.jumpTo((back <= 1 ? back * max : back).clamp(0, max));
        _saveProgress();
      });
    } catch (e) {
      if (mounted && run == _load) setState(() => _error = '$e');
    }
  }

  void _next() {
    _s!.db.logReading(chapters: 1);
    _open(_i + 1);
  }

  Future<void> _setMode(ReadMode m) async {
    if (m == _mode) return;
    final at = _scroll.hasClients && _scroll.position.maxScrollExtent > 0 ? _scroll.offset / _scroll.position.maxScrollExtent : 0.0;
    _mode = m;
    await _s!.db.setMode(widget.book.id, m);
    _s!.touch();
    await _open(_i, at: at);
  }

  void _listen([int line = 0]) => _n.start(widget.book, widget.chapters, _i, _mode, line: line);

  Future<void> _paragraphMenu(int k) async {
    HapticFeedback.selectionClick();
    final zh = widget.book.isChinese && _mode != ReadMode.original
        ? (await _s!.content.source(widget.chapters[_i])).split('\n').where((l) => l.trim().isNotEmpty).toList()
        : const <String>[];
    if (!mounted) return;
    final aligned = zh.length == _text!.lines.length ? zh[k].trim() : null;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (aligned != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: C.paper, borderRadius: BorderRadius.circular(20)),
                  child: SelectableText(aligned, style: const TextStyle(fontSize: 18, height: 1.6)),
                ),
              ListTile(
                leading: const Icon(Icons.headphones_rounded),
                title: const Text('Nghe từ đoạn này'),
                onTap: () {
                  Navigator.pop(c);
                  _listen(k);
                },
              ),
              if (widget.book.isChinese)
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('Thêm hoặc sửa tên riêng'),
                  onTap: () async {
                    Navigator.pop(c);
                    if (await editName(context, widget.book) && mounted && _mode == ReadMode.quick) {
                      final m = _scroll.position.maxScrollExtent;
                      await _open(_i, at: m > 0 ? _scroll.offset / m : 0);
                    }
                  },
                ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Chép đoạn văn'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: _text!.lines[k]));
                  Navigator.pop(c);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _retranslate() async {
    await _s!.db.saveTranslated(widget.chapters[_i].id, null, null);
    await _open(_i);
  }

  void _chapterSheet() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => ChapterList(
      count: widget.chapters.length,
      current: _i,
      title: _title,
      ready: (i) => widget.chapters[i].hasContent,
      onTap: (i) {
        Navigator.pop(c);
        _open(i);
      },
    ),
  );

  void _settingsSheet() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    barrierColor: Colors.black26,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ReaderSettingsSheet(
        settings: _s!.settings,
        mode: widget.book.isChinese ? _mode : null,
        onMode: (m) {
          Navigator.pop(c);
          _setMode(m);
        },
        onRetranslate: _mode == ReadMode.ai && _text != null
            ? () {
                Navigator.pop(c);
                _retranslate();
              }
            : null,
      ),
    ),
  );

  String _title(int i) => _mode == ReadMode.original ? widget.chapters[i].title : _s!.quick?.translate(widget.chapters[i].title, names: _names) ?? widget.chapters[i].title;

  @override
  Widget build(BuildContext context) {
    final st = _s!.settings;
    final p = st.paper;
    final wide = isWide(context);
    final pad = MediaQuery.paddingOf(context);
    final soft = p.fg.withValues(alpha: .72);
    final body = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: Container(
          margin: EdgeInsets.fromLTRB(wide ? 24 : 0, pad.top + (wide ? 20 : 0), wide ? 24 : 0, 0),
          decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.vertical(top: Radius.circular(wide ? 36 : 0))),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: Row(
                  children: [
                    IconButton(tooltip: 'Đóng', color: p.fg, onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                    Expanded(
                      child: Text(_s!.title(widget.book), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.fg, fontWeight: FontWeight.w600, fontSize: 15)),
                    ),
                    IconButton(tooltip: 'Danh sách chương', color: p.fg, onPressed: _chapterSheet, icon: const Icon(Icons.format_list_bulleted_rounded)),
                    IconButton(tooltip: 'Cỡ chữ và cách dịch', color: p.fg, onPressed: _settingsSheet, icon: const Icon(Icons.text_fields_rounded)),
                  ],
                ),
              ),
              Expanded(
                child: Listener(
                  onPointerDown: (_) => _touched = DateTime.now(),
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: EdgeInsets.fromLTRB(wide ? 56 : 24, 20, wide ? 56 : 24, 130 + pad.bottom),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _content(p, soft, st)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: p.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: wide ? p.bg : p.card,
        body: Stack(
          children: [
            body,
            Positioned(left: 0, right: 0, bottom: 16 + pad.bottom, child: Center(child: _bottomBar())),
            if (st.dim > 0) Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: st.dim)))),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(ReaderPaper p, Color soft, Settings st) {
    final t = _text;
    final head = [
      Text('${_i + 1}/${widget.chapters.length}', textAlign: TextAlign.center, style: TextStyle(color: soft, fontSize: 13)),
      const SizedBox(height: 8),
      Text(t?.title ?? _title(_i), textAlign: TextAlign.center, style: TextStyle(color: p.fg, fontSize: 24, height: 1.3, fontWeight: FontWeight.w700)),
      const SizedBox(height: 26),
    ];
    final style = TextStyle(fontFamily: st.font.family, fontSize: st.fontSize, height: st.lineHeight, color: p.fg);
    if (_error != null) {
      return [
        ...head,
        Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: p.fg, height: 1.5)),
        const SizedBox(height: 20),
        Center(
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton(style: FilledButton.styleFrom(backgroundColor: C.yellow, foregroundColor: C.ink), onPressed: () => _open(_i), child: const Text('Thử lại')),
              if (_mode == ReadMode.ai) FilledButton(onPressed: () => _setMode(ReadMode.quick), child: const Text('Dùng Dịch nhanh')),
            ],
          ),
        ),
      ];
    }
    if (t == null) {
      final part = _partial;
      return [
        ...head,
        if (part != null && part.isNotEmpty)
          for (final l in part.split('\n')) Padding(padding: EdgeInsets.only(bottom: st.fontSize * .8), child: Text(l, style: style)),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: p.fg)),
            const SizedBox(width: 12),
            Flexible(child: Text(_mode == ReadMode.ai && widget.book.isChinese ? 'AI đang dịch chương này…' : 'Đang mở chương…', style: TextStyle(color: soft))),
          ],
        ),
      ];
    }
    final reading = _narrating ? _n.line : -1;
    return [
      ...head,
      for (final (k, l) in t.lines.indexed)
        GestureDetector(
          key: _keys[k],
          onLongPress: () => _paragraphMenu(k),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: EdgeInsets.only(bottom: st.fontSize * .3),
            padding: EdgeInsets.symmetric(vertical: st.fontSize * .25),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: k == reading ? C.yellow.withValues(alpha: p.dark ? .24 : .4) : Colors.transparent),
            child: k == 0 ? _first(l, style, st) : Text(l, textAlign: st.justify ? TextAlign.justify : TextAlign.start, style: style),
          ),
        ),
      const SizedBox(height: 28),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(style: TextButton.styleFrom(foregroundColor: p.fg), onPressed: _i == 0 ? null : () => _open(_i - 1), child: const Text('Chương trước')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.yellow, foregroundColor: C.ink),
            onPressed: _i + 1 >= widget.chapters.length ? null : _next,
            child: Text(_i + 1 >= widget.chapters.length ? 'Đã hết truyện' : 'Chương sau'),
          ),
        ],
      ),
    ];
  }

  /// Đoạn mở chương: chữ đầu phóng to.
  Widget _first(String l, TextStyle style, Settings st) {
    final m = RegExp(r'^[\p{L}]', unicode: true).firstMatch(l);
    if (m == null) return Text(l, textAlign: st.justify ? TextAlign.justify : TextAlign.start, style: style);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: m[0], style: TextStyle(fontFamily: 'Literata', fontSize: st.fontSize * 2.5, height: 1, fontWeight: FontWeight.w700)),
          TextSpan(text: l.substring(m.end)),
        ],
      ),
      textAlign: st.justify ? TextAlign.justify : TextAlign.start,
      style: style,
    );
  }

  Widget _bottomBar() {
    final here = _narrating;
    return Material(
      color: C.ink,
      elevation: 8,
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            RoundButton(Icons.chevron_left_rounded, tooltip: 'Về chương trước', bg: C.ink2, onPressed: _i == 0 ? null : () => _open(_i - 1)),
            const SizedBox(width: 6),
            RoundButton(
              here && _n.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              tooltip: here && _n.playing ? 'Tạm dừng đọc' : 'Nghe chương này',
              bg: C.yellow,
              fg: C.ink,
              size: 56,
              onPressed: _text == null ? null : () => here ? _n.toggle() : _listen(),
            ),
            const SizedBox(width: 6),
            RoundButton(
              Icons.headphones_rounded,
              tooltip: 'Mở màn nghe',
              bg: C.ink2,
              onPressed: _text == null
                  ? null
                  : () {
                      if (!here) _listen();
                      push<void>(context, const PlayerScreen());
                    },
            ),
            const SizedBox(width: 6),
            RoundButton(Icons.chevron_right_rounded, tooltip: 'Sang chương sau', bg: C.ink2, onPressed: _i + 1 >= widget.chapters.length ? null : _next),
          ],
        ),
      ),
    );
  }
}

class ReaderSettingsSheet extends StatelessWidget {
  const ReaderSettingsSheet({super.key, required this.settings, this.mode, this.onMode, this.onRetranslate});
  final Settings settings;
  final ReadMode? mode;
  final ValueChanged<ReadMode>? onMode;
  final VoidCallback? onRetranslate;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) {
      final s = settings;
      Widget toggle(IconData i, String tip, bool on, VoidCallback f) => RoundButton(i, tooltip: tip, bg: on ? C.yellow : C.paper, fg: C.ink, onPressed: f);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (mode != null) ...[
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: const ShapeDecoration(color: C.paper, shape: StadiumBorder()),
                  child: Row(
                    children: [
                      for (final m in ReadMode.values)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: m == mode,
                            child: Material(
                              color: m == mode ? C.ink : Colors.transparent,
                              shape: const StadiumBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => onMode?.call(m),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  child: Text(m.label, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600, color: m == mode ? Colors.white : C.ink)),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (onRetranslate != null) TextButton(onPressed: onRetranslate, child: const Text('Dịch lại chương này')),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  const Icon(Icons.brightness_low_rounded, color: C.muted),
                  Expanded(
                    child: Slider(
                      value: 1 - s.dim,
                      min: .3,
                      semanticFormatterCallback: (v) => 'Độ sáng ${(v * 100).round()}%',
                      onChanged: (v) => s.update(() => s.dim = (1 - v).clamp(0, .7)),
                    ),
                  ),
                  const Icon(Icons.brightness_high_rounded),
                ],
              ),
              const SizedBox(height: 10),
              const Text('Màu nền', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              for (final row in [ReaderPaper.values.take(5), ReaderPaper.values.skip(5)])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [for (final p in row) Expanded(child: _swatch(s, p))]),
                ),
              const SizedBox(height: 8),
              const Text('Kiểu chữ', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final f in ReaderFont.values)
                    ChoiceChip(
                      label: Text(f.label, style: TextStyle(fontFamily: f.family, fontSize: 16, color: C.ink)),
                      selected: f == s.font,
                      showCheckmark: false,
                      selectedColor: C.yellow,
                      backgroundColor: C.paper,
                      side: BorderSide.none,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      onSelected: (_) => s.update(() => s.font = f),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  RoundButton(Icons.remove_rounded, tooltip: 'Chữ nhỏ hơn', bg: C.paper, fg: C.ink, onPressed: s.fontSize <= 14 ? null : () => s.update(() => s.fontSize--)),
                  SizedBox(width: 48, child: Text('${s.fontSize.round()}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                  RoundButton(Icons.add_rounded, tooltip: 'Chữ to hơn', bg: C.paper, fg: C.ink, onPressed: s.fontSize >= 34 ? null : () => s.update(() => s.fontSize++)),
                  const Spacer(),
                  toggle(
                    Icons.format_line_spacing_rounded,
                    'Đổi khoảng cách dòng, đang là ${s.lineHeight.toStringAsFixed(1)}',
                    false,
                    () => s.update(() => s.lineHeight = switch (s.lineHeight) { < 1.6 => 1.7, < 1.9 => 2.0, _ => 1.5 }),
                  ),
                  const SizedBox(width: 6),
                  toggle(Icons.format_align_justify_rounded, 'Căn đều hai bên', s.justify, () => s.update(() => s.justify = !s.justify)),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  static Widget _swatch(Settings s, ReaderPaper p) {
    void pick() => s.update(() => s.paper = p);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Semantics(
        button: true,
        selected: p == s.paper,
        label: 'Nền ${p.label}',
        onTap: pick,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: pick,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p == s.paper ? C.yellow : const Color(0xFFDDDBE2), width: p == s.paper ? 4 : 1),
            ),
            child: FittedBox(child: Text(p.label, style: TextStyle(color: p.fg, fontSize: 13, fontWeight: FontWeight.w600))),
          ),
        ),
      ),
    );
  }
}
