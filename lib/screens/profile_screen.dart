import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../services/settings.dart';
import '../services/stats.dart';
import '../translate/claude_translator.dart';
import '../ui/phrase_card.dart';
import '../ui/theme.dart';
import '../ui/voice_sheet.dart';
import '../ui/widgets.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.stats, required this.bookCount});
  final ReadingStats stats;
  final int bookCount;

  Future<void> _key(BuildContext context, Settings st) async {
    final ctl = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Khoá API Claude'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tạo khoá trong tài khoản Claude Console của bạn rồi dán vào đây. Khoá được mã hoá và chỉ nằm trên máy này. Chi phí dịch tính vào tài khoản đó.', style: TextStyle(height: 1.5)),
            const SizedBox(height: 14),
            TextField(controller: ctl, autocorrect: false, enableSuggestions: false, obscureText: true, decoration: const InputDecoration(hintText: 'sk-ant-…', fillColor: C.paper)),
            TextButton(
              onPressed: () => launchUrl(Uri.parse('https://platform.claude.com/settings/keys'), mode: LaunchMode.externalApplication),
              child: const Text('Mở trang tạo khoá'),
            ),
          ],
        ),
        actions: [
          if (st.hasAi) TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('Xoá khoá')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Lưu khoá')),
        ],
      ),
    );
    if (v == null || (v.isEmpty && !st.hasAi)) return;
    await st.setApiKey(v);
    if (context.mounted) showMessage(context, v.isEmpty ? 'Đã xoá khoá API.' : 'Đã lưu khoá. Chọn Dịch AI trong màn đọc để dùng.');
  }

  Widget _card(List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = s.settings;
    const days = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
    const bold = TextStyle(fontWeight: FontWeight.w600);
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 16, bottom: 150),
            children: [
              const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Text('Cá nhân', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700))),
              const SizedBox(height: 16),
              _card([
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(stats.streak == 0 ? 'Đọc hôm nay để bắt đầu chuỗi ngày' : 'Chuỗi ${stats.streak} ngày đọc', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text('$bookCount truyện trong thư viện', style: const TextStyle(color: C.muted)),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          for (final (i, d) in days.indexed)
                            Expanded(
                              child: Semantics(
                                label: '$d: ${stats.week[i] ? 'đã đọc' : 'chưa đọc'}',
                                excludeSemantics: true,
                                child: Column(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: stats.week[i] ? C.yellow : C.paper,
                                        border: i == stats.todayIndex ? Border.all(color: C.ink, width: 2) : null,
                                      ),
                                      child: stats.week[i] ? const Icon(Icons.check_rounded, size: 20) : null,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(d, style: const TextStyle(fontSize: 12)),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ]),
              const SectionTitle('Dịch truyện Trung'),
              if (AppScope.of(context).phrases case final d?) ...[PhraseCard(d), const SizedBox(height: 12)],
              _card([
                ListTile(
                  title: const Text('Khoá API cho Dịch AI', style: bold),
                  subtitle: Text(st.hasAi ? 'Đã lưu trên máy' : 'Chưa có. Dịch nhanh vẫn dùng được miễn phí'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _key(context, st),
                ),
                const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 2), child: Text('Chất lượng Dịch AI', style: bold)),
                RadioGroup<AiModel>(
                  groupValue: st.aiModel,
                  onChanged: (v) => st.update(() => st.aiModel = v!),
                  child: Column(
                    children: [
                      for (final m in AiModel.values)
                        RadioListTile<AiModel>(
                          value: m,
                          activeColor: C.ink,
                          title: Text(m.label),
                          subtitle: Text('Ước tính ${m.perChapter < .01 ? '0,4' : (m.perChapter * 100).round()} xu Mỹ mỗi chương 3.000 chữ'),
                        ),
                    ],
                  ),
                ),
                SwitchListTile(
                  value: st.autoTranslateWeb,
                  activeTrackColor: C.yellow,
                  activeThumbColor: C.ink,
                  title: const Text('Tự dịch trang web tiếng Trung', style: bold),
                  subtitle: const Text('Dùng Dịch nhanh khi mở trang trong trình duyệt của app'),
                  onChanged: (v) => st.update(() => st.autoTranslateWeb = v),
                ),
              ]),
              const SectionTitle('Mục tiêu và giọng đọc'),
              _card([
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Mục tiêu mỗi ngày: ${st.goalMinutes} phút', style: bold),
                      Slider(value: st.goalMinutes.toDouble(), min: 5, max: 120, divisions: 23, label: '${st.goalMinutes} phút', onChanged: (v) => st.update(() => st.goalMinutes = v.round())),
                      Text('Tốc độ đọc: ${st.speechRate.toStringAsFixed(2).replaceAll('.', ',')}x', style: bold),
                      Slider(value: st.speechRate, min: .5, max: 2, divisions: 6, onChanged: (v) => st.update(() => st.speechRate = v)),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              _card([
                ListTile(
                  leading: const Icon(Icons.record_voice_over_rounded, color: C.ink),
                  title: const Text('Giọng đọc', style: bold),
                  subtitle: const Text('Tải giọng nữ miễn phí, nghe không cần mạng'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showVoices(context),
                ),
              ]),
              const SectionTitle('Ứng dụng'),
              _card([
                const ListTile(title: Text('Không quảng cáo, không theo dõi', style: bold), subtitle: Text('Truyện, tiến độ và cài đặt chỉ nằm trên máy này')),
                ListTile(
                  title: const Text('Giấy phép và nguồn dữ liệu', style: bold),
                  subtitle: const Text('Từ điển CVDICT, phông chữ, thư viện mã nguồn mở'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showLicensePage(context: context, applicationName: 'HayDocTruyen', applicationVersion: '2.1.0', applicationIcon: Padding(padding: const EdgeInsets.all(12), child: Image.asset('assets/logo.png', width: 72))),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
