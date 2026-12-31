import 'package:flutter/widgets.dart';

import 'data/db.dart';
import 'services/content_service.dart';
import 'services/genres.dart';
import 'services/narration.dart';
import 'services/novel_service.dart';
import 'services/page_fetcher.dart';
import 'services/phrase_store.dart';
import 'services/settings.dart';
import 'services/voices.dart';
import 'translate/quick_translator.dart';
import 'models.dart';

/// Các dịch vụ dùng chung cho mọi màn hình.
class Services {
  Services({
    required this.db,
    required this.fetcher,
    required this.settings,
    required Speaker speaker,
    required this.voices,
    this.phrases,
    this.deviceVoices = _none,
    ContentService Function(NovelService)? content,
  }) : novels = NovelService(db, fetcher) {
    this.content = content?.call(novels) ?? ContentService(db, novels, settings);
    narration = Narration(db, this.content, settings, speaker);
  }

  final LibraryDb db;
  final PageFetcher fetcher;
  final Settings settings;
  final NovelService novels;
  final VoiceStore voices;

  /// Kho cụm từ lớn cho Dịch nhanh.
  final PhraseStore? phrases;

  /// Giọng tiếng Việt cài sẵn trên máy.
  final Future<List<DeviceVoice>> Function() deviceVoices;
  static Future<List<DeviceVoice>> _none() async => const [];
  late final ContentService content;
  late final Narration narration;

  /// Tăng khi tủ truyện hoặc nhật ký đọc thay đổi ngoài [novels].
  final changed = ValueNotifier(0);
  void touch() => changed.value++;

  /// Có sau khi từ điển nạp xong; trước đó giao diện hiện chữ gốc.
  QuickTranslator? quick;
  Future<void> warmUp() async {
    final q = quick = await content.quick();
    touch();
    await phrases?.attach(q);
  }

  final _titles = <String, String>{};

  /// Tên truyện và tác giả tiếng Trung hiện bằng âm Hán Việt, như cách gọi quen thuộc.
  String hanViet(Book b, String s) {
    final q = quick;
    if (q == null || !b.isChinese || b.mode == ReadMode.original || !s.runes.any(QuickTranslator.isHan)) return s;
    return _titles[s] ??= q.hanViet(s);
  }

  String title(Book b) => b.ownTitle ?? hanViet(b, b.title);

  /// Thể loại đã gộp về tên chung; rỗng nếu trang nguồn không ghi.
  List<String> genres(Book b) => Genres.tidy(b.genres, translate: (g) => translate(b, g));

  /// Tên chương, mô tả, thể loại: dịch nghĩa.
  String translate(Book b, String s, [Map<String, String> names = const {}]) {
    final q = quick;
    if (q == null || !b.isChinese || b.mode == ReadMode.original) return s;
    return q.translate(s, names: names);
  }
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});
  final Services services;

  static Services of(BuildContext c) => c.getInheritedWidgetOfExactType<AppScope>()!.services;

  @override
  bool updateShouldNotify(AppScope old) => false;
}
