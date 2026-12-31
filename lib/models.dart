class ChapterRef {
  final String title;
  final String url;
  const ChapterRef(this.title, this.url);
}

/// Kết quả bóc tách trang giới thiệu (mục lục) của một truyện.
class NovelInfo {
  final String title;
  final String author;
  final String description;
  final String? coverUrl;
  final String sourceUrl;
  final List<String> genres;
  final List<ChapterRef> chapters;

  /// Các trang mục lục còn lại (nếu mục lục bị chia trang).
  final List<String> morePages;

  const NovelInfo({
    required this.title,
    required this.sourceUrl,
    this.author = '',
    this.description = '',
    this.coverUrl,
    this.genres = const [],
    this.chapters = const [],
    this.morePages = const [],
  });

  NovelInfo copyWith({String? title, List<ChapterRef>? chapters}) => NovelInfo(
    title: title ?? this.title,
    sourceUrl: sourceUrl,
    author: author,
    description: description,
    coverUrl: coverUrl,
    genres: genres,
    chapters: chapters ?? this.chapters,
  );
}

/// Kết quả bóc tách nội dung một chương.
class ChapterContent {
  final String title;
  final String text; // các đoạn văn cách nhau bằng '\n'
  final String? nextUrl;

  /// Trang kế của cùng chương này, khi trang nguồn cắt chương thành nhiều trang.
  final String? nextPart;
  final bool looksLocked;
  const ChapterContent({
    required this.title,
    required this.text,
    this.nextUrl,
    this.nextPart,
    this.looksLocked = false,
  });
  bool get isUsable => !looksLocked && text.length >= 40;
}

/// Cách hiển thị truyện tiếng Trung.
enum ReadMode {
  original('Bản gốc'),
  quick('Dịch nhanh'),
  ai('Dịch AI');

  const ReadMode(this.label);
  final String label;
}

class Book {
  final int id;
  final String title;
  final String author;
  final String description;
  final String? coverPath;
  final String? sourceUrl;
  final int lastChapter;
  final double lastOffset;
  final int total;
  final int downloaded;
  final List<String> genres;
  final bool saved;

  /// 'zh' nếu là truyện tiếng Trung.
  final String lang;
  final ReadMode mode;

  const Book({
    required this.id,
    required this.title,
    required this.author,
    required this.description,
    required this.coverPath,
    required this.sourceUrl,
    required this.lastChapter,
    required this.lastOffset,
    required this.total,
    required this.downloaded,
    this.genres = const [],
    this.saved = false,
    this.lang = 'vi',
    this.mode = ReadMode.original,
  });

  bool get isChinese => lang == 'zh';
  bool get started => lastChapter > 0 || lastOffset > 0;
  double get progress => total == 0 ? 0 : (started ? lastChapter + 1 : 0) / total;

  bool get complete => downloaded >= total;

  factory Book.fromRow(Map<String, Object?> r) => Book(
    id: r['id'] as int,
    title: r['title'] as String,
    author: r['author'] as String,
    description: r['description'] as String,
    coverPath: r['cover_path'] as String?,
    sourceUrl: r['source_url'] as String?,
    lastChapter: r['last_chapter'] as int,
    lastOffset: (r['last_offset'] as num).toDouble(),
    total: (r['total'] as int?) ?? 0,
    downloaded: (r['downloaded'] as int?) ?? 0,
    genres: (r['genres'] as String).split('|').where((g) => g.isNotEmpty).toList(),
    saved: r['saved'] == 1,
    lang: r['lang'] as String,
    mode: ReadMode.values.asNameMap()[r['mode']] ?? ReadMode.original,
  );
}

class ChapterRow {
  final int id;
  final int idx;
  final String title;
  final String? url;
  final bool hasContent;
  const ChapterRow(this.id, this.idx, this.title, this.url, this.hasContent);
}

/// Chương đọc từ file (EPUB/TXT/HTML), đã có sẵn nội dung.
class ParsedChapter {
  final String title;
  final String text;
  const ParsedChapter(this.title, this.text);
}

class ParsedBook {
  final String title;
  final String author;
  final String description;
  final List<int>? cover;
  final List<String> genres;
  final List<ParsedChapter> chapters;
  const ParsedBook({
    required this.title,
    required this.chapters,
    this.author = '',
    this.description = '',
    this.cover,
    this.genres = const [],
  });
}

class DayLog {
  final DateTime day;
  final int seconds;
  final int chapters;
  const DayLog(this.day, this.seconds, this.chapters);
}
