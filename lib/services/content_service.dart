import '../data/db.dart';
import '../models.dart';
import '../translate/claude_translator.dart';
import '../translate/quick_translator.dart';
import 'novel_service.dart';
import 'settings.dart';
import 'text_cleaner.dart';

class ChapterText {
  final String title;
  final List<String> lines;

  /// Mã ngôn ngữ để chọn giọng đọc.
  final String speech;
  const ChapterText(this.title, this.lines, this.speech);
}

/// Lấy nội dung chương theo chế độ đọc: bản gốc, dịch nhanh hoặc dịch AI.
class ContentService {
  ContentService(this.db, this.novels, this.settings, {this.quick = QuickTranslator.load, this.makeAi});
  final LibraryDb db;
  final NovelService novels;
  final Settings settings;
  final Future<QuickTranslator> Function() quick;
  final ClaudeTranslator Function()? makeAi;

  final _names = <int, Map<String, String>>{};
  final _pending = <int, Future<AiResult>>{};

  ClaudeTranslator _ai() =>
      makeAi?.call() ?? ClaudeTranslator(apiKey: settings.apiKey!, model: settings.aiModel);

  Future<Map<String, String>> names(int bookId) async {
    final known = _names[bookId];
    if (known != null) return known;
    var m = await db.names(bookId);
    if (m.isEmpty) {
      // Lần đầu: đoán tên nhân vật từ vài chương đã tải để cả truyện gọi thống nhất.
      final b = StringBuffer();
      for (final c in (await db.chapters(bookId)).where((c) => c.hasContent).take(8)) {
        b.writeln(await db.content(c.id));
      }
      m = (await quick()).guessNames(b.toString(), min: 4);
      for (final e in m.entries) {
        await db.setName(bookId, e.key, e.value);
      }
    }
    return _names[bookId] = m;
  }

  Future<void> setName(int bookId, String zh, String? vi) async {
    await db.setName(bookId, zh, vi);
    _names[bookId] = await db.names(bookId);
  }

  void forget(int bookId) => _names.remove(bookId);

  /// Nội dung gốc; chương chưa tải thì lấy từ trang nguồn rồi lưu lại.
  Future<String> source(ChapterRow ch, [String? selector]) async {
    final saved = await db.content(ch.id);
    // Chương tải bằng bản cũ có thể còn lẫn mã quảng cáo; truyện từ file thì để nguyên.
    if (saved != null) return ch.url == null ? saved : TextCleaner.clean(saved);
    if (ch.url == null) throw const TranslateException('Chương không có nội dung.');
    final r = await novels.readChapter(ch.url!, selector);
    if (!r.isUsable) {
      throw TranslateException(
        r.looksLocked
            ? 'Chương bị khoá hoặc cần đăng nhập trên trang nguồn.'
            : 'Không nhận ra nội dung chương.',
      );
    }
    await db.saveContent(ch.id, r.text, r.nextUrl);
    return r.text;
  }

  Future<ChapterText> load(Book book, ChapterRow ch, ReadMode mode, {void Function(String soFar)? onText}) async {
    if (!book.isChinese) return ChapterText(ch.title, _split(await source(ch, book.selector)), 'vi-VN');
    if (mode == ReadMode.ai) {
      final done = await db.translated(ch.id);
      if (done != null) return ChapterText(done.$1, _split(done.$2), 'vi-VN');
      if (makeAi == null && !settings.hasAi) {
        throw const TranslateException('Chưa có khoá API cho Dịch AI. Thêm khoá trong tab Cá nhân.');
      }
    }
    final text = await source(ch, book.selector);
    switch (mode) {
      case ReadMode.original:
        return ChapterText(ch.title, _split(text), 'zh-CN');
      case ReadMode.quick:
        final q = await quick();
        final nm = {...q.guessNames(text, min: 4), ...await names(book.id)};
        return ChapterText(q.translate(ch.title, names: nm), _split(q.translate(text, names: nm)), 'vi-VN');
      case ReadMode.ai:
        // Màn đọc và phần nghe có thể cùng hỏi một chương: chỉ gọi (và trả tiền) một lần.
        final r = await (_pending[ch.id] ??= () async {
          final r = await _ai().chapter(ch.title, text, names: await names(book.id), onText: onText);
          await db.saveTranslated(ch.id, r.title, r.text);
          for (final e in r.names.entries) {
            await setName(book.id, e.key, e.value);
          }
          return r;
        }().whenComplete(() => _pending.remove(ch.id)));
        return ChapterText(r.title, _split(r.text), 'vi-VN');
    }
  }

  static List<String> _split(String s) => s.split('\n').where((l) => l.trim().isNotEmpty).toList();
}
