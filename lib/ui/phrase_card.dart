import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../services/phrase_store.dart';
import 'theme.dart';

/// Thẻ quản lý kho cụm từ VietPhrase của Dịch nhanh.
class PhraseCard extends StatelessWidget {
  const PhraseCard(this.store, {super.key});
  final PhraseStore store;

  static String _count(int n) => '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => '.');

  Future<void> _run(BuildContext context, Future<bool> Function() job) async {
    final s = AppScope.of(context), m = ScaffoldMessenger.of(context);
    if (!await job()) return;
    s.touch();
    m.showSnackBar(SnackBar(content: Text('Đã nạp ${_count(store.count)} cụm từ. Mở lại chương để xem bản dịch mới.')));
  }

  Future<void> _pick(BuildContext context) async {
    final f = await FilePicker.pickFiles();
    final b = await f.firstOrNull?.readAsBytes();
    if (b == null || !context.mounted) return;
    await _run(context, () => store.import(b));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final at = store.progress, err = store.error;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Từ điển VietPhrase', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  store.ready ? 'Đang dùng ${_count(store.count)} cụm từ cho Dịch nhanh.' : 'Thêm hàng trăm nghìn cụm từ và tên riêng để Dịch nhanh sát nghĩa hơn. Tải một lần, dùng không cần mạng.',
                  style: const TextStyle(color: C.muted, height: 1.4),
                ),
                if (at != null) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: at > 0 && at < 1 ? at : null, color: C.yellow, backgroundColor: C.paper, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                  const SizedBox(height: 6),
                  Text(at < 1 ? 'Đang tải ${(at * 100).round()}%' : 'Đang nạp từ điển, chờ chút…'),
                ],
                if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err, style: const TextStyle(color: Color(0xFFB3261E)))),
                if (at == null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!store.ready)
                        FilledButton(
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                          onPressed: () => _run(context, store.download),
                          child: const Text('Tải từ điển'),
                        ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), foregroundColor: C.ink),
                        onPressed: () => _pick(context),
                        child: const Text('Nhập từ tệp'),
                      ),
                      if (store.own)
                        TextButton(
                          style: TextButton.styleFrom(minimumSize: const Size(0, 44), foregroundColor: C.ink),
                          onPressed: () async {
                            final s = AppScope.of(context);
                            await store.remove();
                            s.touch();
                          },
                          child: const Text('Bỏ từ điển này'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
