import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../services/narration.dart';
import '../services/voices.dart';
import 'theme.dart';

Future<void> showVoices(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => const VoiceSheet(),
);

/// Tải giọng nữ và chọn giọng đọc.
class VoiceSheet extends StatefulWidget {
  const VoiceSheet({super.key});
  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> {
  Future<List<DeviceVoice>>? _device;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _device ??= AppScope.of(context).deviceVoices();
  }

  static String _mb(int b) => '${(b / 1e6).round()} MB';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const bold = TextStyle(fontWeight: FontWeight.w600);
    return ListenableBuilder(
      listenable: Listenable.merge([s.voices, s.settings]),
      builder: (context, _) {
        final now = s.settings.voice;
        Widget voice(String id, String label, [String? sub]) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          selected: id == now,
          selectedColor: C.ink,
          leading: Icon(id == now ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: C.ink),
          title: Text(label, style: bold),
          subtitle: sub == null ? null : Text(sub),
          onTap: () => s.narration.setVoice(id),
        );
        Widget pack(VoicePack v) {
          final at = s.voices.progress(v), ok = s.voices.installed(v), err = s.voices.error(v);
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            decoration: BoxDecoration(color: C.paper, borderRadius: BorderRadius.circular(22)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(v.label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
                    if (ok)
                      IconButton(
                        tooltip: 'Xoá ${v.label}',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          final using = FemaleVoice.values.asNameMap()[now]?.pack == v;
                          if (using) await s.narration.setVoice('', sample: false);
                          await s.voices.remove(v);
                        },
                      )
                    else if (at == null)
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                        onPressed: () async {
                          // Cài xong thì dùng luôn giọng đầu tiên của bộ.
                          if (await s.voices.install(v)) await s.narration.setVoice(FemaleVoice.values.firstWhere((f) => f.pack == v).name);
                        },
                        child: Text('Tải ${_mb(v.size)}'),
                      )
                    else if (at < 1)
                      TextButton(onPressed: () => s.voices.cancel(v), child: const Text('Dừng')),
                  ],
                ),
                Text(v.note, style: const TextStyle(color: C.muted, height: 1.4)),
                Text('Nguồn: ${v.license}', style: const TextStyle(color: C.muted, fontSize: 13)),
                if (at != null) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: at < 1 ? at : null, color: C.yellow, backgroundColor: Colors.white, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                  const SizedBox(height: 6),
                  Text(at < 1 ? 'Đang tải ${(at * 100).round()}%' : 'Đang cài giọng, chờ chút…'),
                ],
                if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err, style: const TextStyle(color: Color(0xFFB3261E)))),
                if (ok)
                  for (final f in FemaleVoice.values)
                    if (f.pack == v) voice(f.name, f.label, f.note),
              ],
            ),
          );
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              children: [
                const Text('Giọng đọc', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                const Text('Tải một lần, sau đó nghe không cần mạng. Bấm vào giọng để nghe thử.', style: TextStyle(color: C.muted, height: 1.4)),
                const SizedBox(height: 14),
                for (final v in s.voices.offered) pack(v),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: const Text('Đọc truyền cảm', style: bold),
                  subtitle: const Text('Lấy hơi ở câu dài, lên xuống giọng theo lời thoại'),
                  value: s.settings.feeling,
                  onChanged: (v) => s.narration.setFeeling(v),
                ),
                const SizedBox(height: 6),
                const Text('Giọng có sẵn trên máy', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                voice('', 'Mặc định của máy'),
                FutureBuilder(
                  future: _device,
                  builder: (_, r) => Column(children: [for (final d in r.data ?? const <DeviceVoice>[]) voice(d.name, d.label, d.online ? 'Cần mạng' : null)]),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
