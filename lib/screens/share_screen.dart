import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/share.dart';
import '../ui/art.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

const _bold = TextStyle(fontWeight: FontWeight.w700);
const _soft = TextStyle(color: C.muted, height: 1.45);

/// Chọn gửi hay nhận.
Future<void> showShareMenu(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  builder: (c) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(padding: EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text('Chuyển truyện qua Wi-Fi', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        for (final (icon, title, sub, screen) in const [
          (Icons.upload_rounded, 'Gửi truyện', 'Chọn truyện, cả bộ hoặc một đoạn chương', SendScreen()),
          (Icons.download_rounded, 'Nhận truyện', 'Mở màn này trên máy nhận trước', ReceiveScreen()),
        ])
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            leading: Icon(icon, color: C.ink),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(sub),
            onTap: () {
              Navigator.pop(c);
              push<void>(context, screen);
            },
          ),
        const SizedBox(height: 12),
      ],
    ),
  ),
);

/// Tên máy này; lần đầu tự đặt theo loại máy, kèm hai số để phân biệt hai máy giống nhau.
String deviceName(BuildContext context) {
  final st = AppScope.of(context).settings;
  if (st.deviceName.isEmpty) {
    final tablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    final kind = Platform.isIOS
        ? (tablet ? 'iPad' : 'iPhone')
        : Platform.isAndroid
        ? (tablet ? 'Máy tính bảng' : 'Điện thoại')
        : 'Máy tính';
    // Để sau khung hình này: đổi cài đặt lúc đang dựng giao diện là không được phép.
    final name = '$kind ${10 + Random().nextInt(90)}';
    st.deviceName = name;
    WidgetsBinding.instance.addPostFrameCallback((_) => st.setDeviceName(name));
  }
  return st.deviceName;
}

Future<String?> _ask(BuildContext context, {required String title, required String hint, String text = '', String ok = 'Lưu', TextInputType? keyboard}) {
  final ctl = TextEditingController(text: text);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctl,
        autofocus: true,
        maxLength: 40,
        keyboardType: keyboard,
        decoration: InputDecoration(hintText: hint, fillColor: C.paper, counterText: ''),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Huỷ')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: Text(ok)),
      ],
    ),
  );
}

Widget _page(BuildContext context, {required String title, required List<Widget> children, Widget? bottom}) => Scaffold(
  appBar: AppBar(title: Text(title)),
  body: Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom), children: children),
    ),
  ),
  bottomNavigationBar: bottom == null
      ? null
      : SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 600), child: SizedBox(width: double.infinity, height: 54, child: bottom)),
          ),
        ),
);

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: SizedBox(width: double.infinity, child: child)),
    ),
  );
}

/// Dòng mã bốn số để người dùng so hai màn hình.
class _Code extends StatelessWidget {
  const _Code(this.code);
  final String code;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(code, semanticsLabel: 'Mã ${code.split('').join(' ')}', style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w700, letterSpacing: 8)),
  );
}

/// Bước 1 khi gửi: chọn truyện và đoạn chương.
class SendScreen extends StatefulWidget {
  const SendScreen({super.key, this.bookId, this.hosts});

  /// Truyện được chọn sẵn.
  final int? bookId;
  final Future<List<String>> Function()? hosts;
  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  List<Book>? _books;
  final _picks = <int, (int from, int to)>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = [for (final b in await AppScope.of(context).db.books()) if (b.total > 0) b];
    if (!mounted) return;
    setState(() {
      // Truyện bấm từ trang của nó lên đầu để thấy ngay.
      _books = [for (final b in all) if (b.id == widget.bookId) b, for (final b in all) if (b.id != widget.bookId) b];
      if (_books!.firstOrNull case final b? when b.id == widget.bookId) _picks[b.id] = (0, b.total - 1);
    });
  }

  Future<void> _range(Book b) async {
    final chapters = await AppScope.of(context).db.chapters(b.id);
    if (!mounted || chapters.isEmpty) return;
    final r = await showModalBottomSheet<(int, int)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RangeSheet(book: b, chapters: chapters, start: _picks[b.id] ?? (0, chapters.length - 1)),
    );
    if (r != null && mounted) setState(() => _picks[b.id] = r);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final books = _books;
    if (books == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final chosen = [for (final b in books) if (_picks[b.id] case (final from, final to)) SharePick(b.id, s.title(b), from, to)];
    final count = chosen.fold(0, (n, p) => n + p.count);
    return _page(
      context,
      title: 'Gửi truyện',
      bottom: FilledButton(
        onPressed: chosen.isEmpty ? null : () => push<void>(context, SendToScreen(picks: chosen, hosts: widget.hosts)),
        child: Text(chosen.isEmpty ? 'Chọn truyện để gửi' : 'Tìm máy nhận · ${chosen.length} truyện, $count chương'),
      ),
      children: [
        if (books.isEmpty) const EmptyState(title: 'Chưa có truyện để gửi', body: 'Tải hoặc nhập truyện vào thư viện trước.'),
        for (final b in books) _row(b, s),
      ],
    );
  }

  Widget _row(Book b, Services s) {
    final r = _picks[b.id];
    final whole = r == null || r.$1 == 0 && r.$2 == b.total - 1;
    return _Card(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            value: r != null,
            controlAffinity: ListTileControlAffinity.trailing,
            contentPadding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
            secondary: SizedBox(width: 40, height: 56, child: BookCover(b, title: '', radius: 9, showTitle: false)),
            title: Text(s.title(b), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(b.complete ? '${b.total} chương' : '${b.total} chương, đã tải ${b.downloaded}'),
            onChanged: (v) => setState(() => v! ? _picks[b.id] = (0, b.total - 1) : _picks.remove(b.id)),
          ),
          if (r != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(70, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(child: Text(whole ? 'Gửi cả truyện' : 'Gửi chương ${r.$1 + 1} tới ${r.$2 + 1}', style: const TextStyle(fontSize: 14))),
                  TextButton.icon(onPressed: () => _range(b), icon: const Icon(Icons.content_cut_rounded, size: 18), label: const Text('Tách đoạn')),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Chọn đoạn chương cần tách ra gửi.
class _RangeSheet extends StatefulWidget {
  const _RangeSheet({required this.book, required this.chapters, required this.start});
  final Book book;
  final List<ChapterRow> chapters;
  final (int, int) start;
  @override
  State<_RangeSheet> createState() => _RangeSheetState();
}

class _RangeSheetState extends State<_RangeSheet> {
  late int _from = widget.start.$1.clamp(0, _last), _to = widget.start.$2.clamp(_from, _last);
  late final _a = TextEditingController(text: '${_from + 1}'), _b = TextEditingController(text: '${_to + 1}');
  int get _last => widget.chapters.length - 1;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  bool get _valid {
    final a = int.tryParse(_a.text), b = int.tryParse(_b.text);
    return a != null && b != null && a >= 1 && a <= b && b <= _last + 1;
  }

  void _typed() => setState(() {
    if (!_valid) return;
    _from = int.parse(_a.text) - 1;
    _to = int.parse(_b.text) - 1;
  });

  void _set(int from, int to) => setState(() {
    _from = from;
    _to = to;
    _a.text = '${from + 1}';
    _b.text = '${to + 1}';
  });

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    String name(int i) => s.translate(widget.book, widget.chapters[i].title);
    Widget field(String label, TextEditingController c, int at) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: c,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => _typed(),
            decoration: InputDecoration(labelText: label, fillColor: C.paper),
          ),
          const SizedBox(height: 6),
          Text(name(at), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 13)),
        ],
      ),
    );
    final missing = widget.chapters.sublist(_from, _to + 1).where((c) => !c.hasContent).length;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tách đoạn chương để gửi', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('${s.title(widget.book)} có ${_last + 1} chương. Truyện trên máy này vẫn giữ nguyên.', style: _soft),
            const SizedBox(height: 18),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [field('Từ chương thứ', _a, _from), const SizedBox(width: 12), field('Tới chương thứ', _b, _to)]),
            if (_last > 0)
              RangeSlider(
                values: RangeValues(_from.toDouble(), _to.toDouble()),
                max: _last.toDouble(),
                semanticFormatterCallback: (v) => 'chương ${v.round() + 1}',
                onChanged: (v) => _set(v.start.round(), v.end.round()),
              ),
            if (!_valid)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Nhập số từ 1 tới ${_last + 1}, số đầu không lớn hơn số cuối.', style: const TextStyle(color: Color(0xFFB3261E))))
            else if (missing > 0)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('$missing chương trong đoạn này chưa tải. Máy nhận sẽ thấy tên chương và tự tải từ trang nguồn.', style: _soft)),
            const SizedBox(height: 6),
            Row(
              children: [
                TextButton(onPressed: () => _set(0, _last), child: const Text('Cả truyện')),
                const Spacer(),
                FilledButton(onPressed: _valid ? () => Navigator.pop(context, (_from, _to)) : null, child: Text(_valid ? 'Chọn ${_to - _from + 1} chương' : 'Chọn')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bước 2 khi gửi: chọn máy nhận và theo dõi.
class SendToScreen extends StatefulWidget {
  const SendToScreen({super.key, required this.picks, this.hosts});
  final List<SharePick> picks;
  final Future<List<String>> Function()? hosts;
  @override
  State<SendToScreen> createState() => _SendToScreenState();
}

class _SendToScreenState extends State<SendToScreen> {
  ShareSender? _sender;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sender != null) return;
    _sender = ShareSender(AppScope.of(context).db, name: deviceName(context), hosts: widget.hosts);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sender?.scan().ignore());
  }

  @override
  void dispose() {
    _sender?.dispose();
    super.dispose();
  }

  Future<void> _type() async {
    final v = await _ask(context, title: 'Nhập địa chỉ máy nhận', hint: '192.168.1.20', ok: 'Kết nối', keyboard: TextInputType.url);
    if (v == null || v.trim().isEmpty || !mounted) return;
    final problem = await _sender!.add(v);
    if (problem != null && mounted) showMessage(context, problem);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _sender!,
    builder: (context, _) {
      final s = _sender!;
      final busy = const {SendPhase.asking, SendPhase.sending, SendPhase.saving}.contains(s.phase);
      return PopScope(
        canPop: !busy,
        onPopInvokedWithResult: (did, _) {
          if (!did) showMessage(context, 'Đang gửi. Bấm Dừng gửi trước khi quay lại.');
        },
        child: _page(
          context,
          title: s.phase == SendPhase.idle ? 'Chọn máy nhận' : 'Gửi truyện',
          bottom: switch (s.phase) {
            SendPhase.idle => null,
            SendPhase.done => FilledButton(onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst), child: const Text('Xong')),
            SendPhase.failed => FilledButton(onPressed: s.reset, child: const Text('Chọn lại máy nhận')),
            _ => OutlinedButton(onPressed: s.cancel, child: const Text('Dừng gửi')),
          },
          children: s.phase == SendPhase.idle ? _list(s) : [_status(s)],
        ),
      );
    },
  );

  List<Widget> _list(ShareSender s) => [
    const _Card(child: Text('Trên máy kia: mở HayDocTruyen, vào Thư viện, bấm nút chuyển truyện rồi chọn Nhận truyện. Hai máy phải cùng một mạng Wi-Fi.', style: TextStyle(height: 1.5))),
    for (final p in s.peers)
      _Card(
        padding: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(18, 6, 12, 6),
          leading: const Icon(Icons.devices_rounded, color: C.ink),
          title: Text(p.name, style: _bold),
          subtitle: Text(p.host),
          trailing: const Icon(Icons.chevron_right_rounded, color: C.muted),
          onTap: () => s.send(p, widget.picks),
        ),
      ),
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: C.ink)),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              s.offline
                  ? 'Máy này chưa vào Wi-Fi.'
                  : s.peers.isNotEmpty
                  ? 'Vẫn đang tìm thêm máy…'
                  : s.scanned
                  ? 'Chưa thấy máy nào, vẫn đang tìm. Nếu chờ lâu, hãy nhập địa chỉ hiện trên máy nhận. Một số Wi-Fi công cộng chặn các máy thấy nhau.'
                  : 'Đang tìm máy trong mạng…',
              style: _soft,
            ),
          ),
        ],
      ),
    ),
    if (Platform.isIOS && s.peers.isEmpty && s.scanned)
      const Padding(padding: EdgeInsets.only(bottom: 10), child: Text('Nếu đã từ chối quyền mạng: vào Cài đặt, Quyền riêng tư & Bảo mật, Mạng cục bộ, bật HayDocTruyen.', style: _soft)),
    Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _type, icon: const Icon(Icons.keyboard_rounded), label: const Text('Nhập địa chỉ máy nhận'))),
  ];

  Widget _status(ShareSender s) {
    final to = s.target!.name;
    final n = widget.picks.length;
    final title = widget.picks[min(s.index, n - 1)].title;
    return _Card(
      child: switch (s.phase) {
        SendPhase.asking => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text('Chờ $to đồng ý', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)), _Code(s.code!), const Text('Máy nhận phải hiện đúng mã này. Bấm Nhận trên máy đó để bắt đầu.', style: _soft)],
        ),
        SendPhase.done => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.check_circle_rounded, size: 40, color: Color(0xFF2E7D4F)),
            const SizedBox(height: 12),
            Text('Đã gửi $n truyện sang $to', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(widget.picks.map((p) => p.title).join('\n'), style: _soft),
          ],
        ),
        SendPhase.failed => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Chưa gửi xong', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(s.error ?? '', style: _soft),
            if (s.index > 0 && s.index < n) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${s.index}/$n truyện đã sang tới nơi. Gửi lại cũng không bị trùng.', style: _soft)),
          ],
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(n > 1 ? 'Đang gửi truyện ${s.index + 1}/$n' : 'Đang gửi sang $to', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            LinearProgressIndicator(value: s.phase == SendPhase.saving || s.total == 0 ? null : s.sent / s.total, minHeight: 8, borderRadius: BorderRadius.circular(8)),
            const SizedBox(height: 8),
            Text(s.phase == SendPhase.saving ? 'Máy nhận đang lưu…' : '${s.sent}/${s.total} chương', style: _soft),
            const SizedBox(height: 8),
            const Text('Giữ cả hai máy sáng màn hình và mở app.', style: _soft),
          ],
        ),
      },
    );
  }
}

/// Màn chờ nhận. Máy khác chỉ thấy và gửi được trong lúc màn này mở.
class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key, this.port = Share.port});
  final int port;
  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  ShareReceiver? _r;
  late final Services _s = AppScope.of(context);

  /// Truyện đang tải dở phải dừng trong lúc ghép chương, xong thì tải tiếp.
  final _paused = <int>{};
  late final _life = AppLifecycleListener(onResume: () => _r?.refreshAddress().ignore());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_r == null) _open();
  }

  void _open() {
    _life;
    _r = ShareReceiver(
      _s.db,
      name: deviceName(context),
      port: widget.port,
      before: (b) async {
        final id = await _s.db.findShared(b);
        if (id != null && await _s.novels.settle(id)) _paused.add(id);
      },
      onSaved: (r) {
        _s.content.forget(r.bookId);
        _s.touch();
        if (_paused.remove(r.bookId)) _s.novels.download(r.bookId).ignore();
      },
    )..start().ignore();
  }

  @override
  void dispose() {
    _life.dispose();
    _r?.dispose();
    for (final id in _paused) {
      _s.novels.download(id).ignore();
    }
    super.dispose();
  }

  Future<void> _rename() async {
    final v = await _ask(context, title: 'Tên máy này', hint: 'Ví dụ: iPad của tôi', text: _s.settings.deviceName);
    if (v == null || v.trim().isEmpty || !mounted) return;
    _s.settings.setDeviceName(v);
    setState(() => _r?.name = _s.settings.deviceName);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _r!,
    builder: (context, _) {
      final r = _r!;
      final busy = r.phase == ReceivePhase.receiving;
      return PopScope(
        canPop: !busy,
        onPopInvokedWithResult: (did, _) async {
          if (did) return;
          final nav = Navigator.of(context);
          final yes = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Dừng nhận truyện?'),
              content: const Text('Truyện đang nhận dở sẽ bị bỏ. Các truyện đã nhận xong vẫn còn.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Dừng nhận')),
                FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nhận tiếp')),
              ],
            ),
          );
          if (yes == true && mounted) nav.pop();
        },
        child: _page(
          context,
          title: 'Nhận truyện',
          bottom: switch (r.phase) {
            ReceivePhase.asking => Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: () => r.answer(false), child: const Text('Từ chối'))),
                const SizedBox(width: 12),
                Expanded(child: FilledButton(onPressed: () => r.answer(true), child: const Text('Nhận'))),
              ],
            ),
            ReceivePhase.done => Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: r.again, child: const Text('Nhận thêm'))),
                const SizedBox(width: 12),
                Expanded(child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Xong'))),
              ],
            ),
            _ => null,
          },
          children: [_Card(child: _body(r))],
        ),
      );
    },
  );

  Widget _body(ShareReceiver r) {
    const big = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);
    final o = r.offer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: switch (r.phase) {
        ReceivePhase.starting => [Text(r.error ?? 'Đang chuẩn bị…', style: _soft)],
        ReceivePhase.waiting => [
          const Text('Đang chờ máy gửi', style: big),
          const SizedBox(height: 6),
          const Text('Trên máy kia: mở truyện hoặc Thư viện, chọn Gửi truyện, rồi chọn tên máy này. Hai máy phải cùng một mạng Wi-Fi.', style: _soft),
          const SizedBox(height: 18),
          const LinearProgressIndicator(minHeight: 4),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [const Text('Tên máy này', style: _soft), Text(_s.settings.deviceName, style: _bold.copyWith(fontSize: 17))],
                ),
              ),
              TextButton(onPressed: _rename, child: const Text('Đổi tên')),
            ],
          ),
          const SizedBox(height: 10),
          const Text('Địa chỉ', style: _soft),
          if (r.addresses.isEmpty) const Text('Máy này chưa vào Wi-Fi.', style: _bold) else SelectableText(r.addresses.join('\n'), style: _bold.copyWith(fontSize: 17)),
          const SizedBox(height: 14),
          const Text('Giữ màn hình này mở. Đóng lại thì không máy nào gửi sang được nữa.', style: _soft),
          if (Platform.isWindows) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Nếu Windows hỏi về tường lửa, chọn cho phép trên mạng riêng (Private).', style: _soft)),
        ],
        ReceivePhase.asking => [
          Text('${o!.from} muốn gửi ${o.books.length} truyện', style: big),
          _Code(o.code),
          const Text('Chỉ bấm Nhận nếu máy gửi hiện đúng mã này.', style: _soft),
          const SizedBox(height: 14),
          for (final b in o.books.take(20)) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('${b.title} · ${b.chapters} chương', style: const TextStyle(fontWeight: FontWeight.w600))),
          if (o.books.length > 20) Text('và ${o.books.length - 20} truyện khác', style: _soft),
        ],
        ReceivePhase.receiving => [
          Text('Đang nhận truyện ${min(r.saved.length + 1, o!.books.length)}/${o.books.length}', style: big),
          const SizedBox(height: 6),
          Text(o.books[min(r.saved.length, o.books.length - 1)].title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          LinearProgressIndicator(minHeight: 8, borderRadius: BorderRadius.circular(8)),
          const SizedBox(height: 8),
          Text(r.saving ? 'Đang lưu vào thư viện…' : 'Đã nhận ${(r.bytes / 1048576).toStringAsFixed(1).replaceAll('.', ',')} MB', style: _soft),
          const SizedBox(height: 8),
          const Text('Giữ cả hai máy sáng màn hình và mở app.', style: _soft),
        ],
        ReceivePhase.done => [
          Text(r.error == null ? 'Đã nhận ${r.saved.length} truyện' : 'Chưa nhận hết', style: big),
          if (r.error != null) ...[const SizedBox(height: 6), Text(r.error!, style: const TextStyle(color: Color(0xFFB3261E), height: 1.45))],
          const SizedBox(height: 12),
          for (final (:title, :result) in r.saved)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w600)), Text(_said(result), style: _soft)]),
            ),
        ],
      },
    );
  }

  static String _said(SharedResult r) => r.isNew
      ? 'Thêm mới, ${r.added} chương'
      : r.added + r.filled == 0
      ? 'Trong máy đã có đủ các chương này'
      : ['Ghép vào truyện đang có', if (r.added > 0) 'thêm ${r.added} chương', if (r.filled > 0) 'điền nội dung ${r.filled} chương'].join(', ');
}
