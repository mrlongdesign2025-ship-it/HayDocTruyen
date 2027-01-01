import 'dart:convert';

class ChapterRef {
  final String title;
  final String url;

  /// Chỉ thấy trong khối "chương mới nhất", chưa rõ vị trí trong mục lục.
  final bool side;
  const ChapterRef(this.title, this.url, {this.side = false});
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

  /// Vị trí của trang đang đọc giữa [morePages].
  final int tocIndex;

  /// Tên chương mới nhất mà trang tự ghi.
  final String? latest;

  /// Số chương đọc được trong toàn bộ mục lục, trước khi người dùng chọn khoảng.
  final int listed;

  /// Trang mục lục đầy đủ, khi trang này chỉ liệt kê vài chương.
  final String? fullToc;

  /// Tải tới chương cuối cùng của truyện, kể cả chương trang chưa liệt kê.
  final bool untilEnd;

  const NovelInfo({
    required this.title,
    required this.sourceUrl,
    this.author = '',
    this.description = '',
    this.coverUrl,
    this.genres = const [],
    this.chapters = const [],
    this.morePages = const [],
    this.tocIndex = 0,
    this.latest,
    this.listed = 0,
    this.fullToc,
    this.untilEnd = true,
  });

  NovelInfo copyWith({String? title, List<ChapterRef>? chapters, bool? untilEnd, int? listed, String? latest}) => NovelInfo(
    listed: listed ?? this.listed,
    title: title ?? this.title,
    sourceUrl: sourceUrl,
    author: author,
    description: description,
    coverUrl: coverUrl,
    genres: genres,
    chapters: chapters ?? this.chapters,
    untilEnd: untilEnd ?? this.untilEnd,
    latest: latest ?? this.latest,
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

  /// Tên người dùng tự đặt.
  final String? ownTitle;

  /// Bìa do người dùng chọn.
  final bool ownCover;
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

  /// Lấy tiếp tới chương mới nhất, thay vì dừng ở khoảng chương đã chọn.
  final bool untilEnd;

  /// Đang tải dở; mở lại app thì tự tải tiếp.
  final bool downloading;
  final String? selector;

  /// 'zh' nếu là truyện tiếng Trung.
  final String lang;
  final ReadMode mode;

  /// Lần kiểm tra gần nhất: số chương trang nguồn liệt kê và tên chương mới nhất ở đó.
  final int listed;
  final String? latest;
  final DateTime? checkedAt;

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
    this.ownTitle,
    this.ownCover = false,
    this.genres = const [],
    this.saved = false,
    this.untilEnd = true,
    this.downloading = false,
    this.selector,
    this.lang = 'vi',
    this.mode = ReadMode.original,
    this.listed = 0,
    this.latest,
    this.checkedAt,
  });

  bool get isChinese => lang == 'zh';
  bool get started => lastChapter > 0 || lastOffset > 0;
  double get progress => total == 0 ? 0 : (started ? lastChapter + 1 : 0) / total;

  bool get complete => downloaded >= total;

  /// Bản chỉ để xem trước khi bỏ bìa.
  Book withoutCover() => Book(id: id, title: title, author: author, description: description, coverPath: null, sourceUrl: sourceUrl, lastChapter: lastChapter, lastOffset: lastOffset, total: total, downloaded: downloaded);

  factory Book.fromRow(Map<String, Object?> r) => Book(
    id: r['id'] as int,
    title: r['title'] as String,
    ownTitle: r['own_title'] as String?,
    ownCover: r['own_cover'] == 1,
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
    untilEnd: r['until_end'] == 1,
    downloading: r['job'] == 1,
    selector: r['selector'] as String?,
    lang: r['lang'] as String,
    mode: ReadMode.values.asNameMap()[r['mode']] ?? ReadMode.original,
    listed: r['listed'] as int,
    latest: r['latest'] as String?,
    checkedAt: r['checked_at'] == 0 ? null : DateTime.fromMillisecondsSinceEpoch(r['checked_at'] as int),
  );
}

class ChapterRow {
  final int id;
  final int idx;
  final String title;
  final String? url;
  final bool hasContent;

  /// Địa chỉ chương kế ghi trong trang nguồn, biết được khi đã tải.
  final String? nextUrl;
  const ChapterRow(this.id, this.idx, this.title, this.url, this.hasContent, [this.nextUrl]);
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

/// Một chương trong gói gửi sang máy khác. [length]: số chữ, null nếu máy gửi chưa tải chương.
class SharedRef {
  final String title;
  final String? url;
  final int? length;
  const SharedRef(this.title, this.url, this.length);
}

/// Nội dung của chương thứ [index] trong gói.
class SharedText {
  final int index;
  final String text;
  final String? nextUrl, viTitle, viText;
  const SharedText(this.index, this.text, {this.nextUrl, this.viTitle, this.viText});

  List<Object?> toJson() => [index, text, nextUrl, viTitle, viText];

  factory SharedText.fromJson(Object? j) => switch (j) {
    [final int i, final String t, final String? n, final String? vt, final String? vx] => SharedText(i, t, nextUrl: SharedBook.link(n), viTitle: vt, viText: vx),
    _ => throw const FormatException('chương sai định dạng'),
  };
}

/// Cả truyện hoặc một đoạn chương, đóng gói để gửi sang máy khác.
class SharedBook {
  static const version = 1;

  /// Nhận ra cùng một truyện ở các lần gửi sau, kể cả truyện nhập từ file.
  final String shareId;
  final String title, author, description, lang;
  final ReadMode mode;
  final String? ownTitle, sourceUrl, selector;
  final List<String> genres;
  final bool ownGenres, ownCover;

  /// Đoạn gửi có chương cuối của truyện, nên máy nhận được tải tiếp các chương sau.
  final bool untilEnd;

  /// Chỗ đang đọc, tính trong đoạn gửi.
  final int lastChapter;
  final double lastOffset;
  final Map<String, String> names;
  final List<int>? cover;
  final List<SharedRef> toc;
  const SharedBook({
    required this.shareId,
    required this.title,
    required this.toc,
    this.author = '',
    this.description = '',
    this.lang = 'vi',
    this.mode = ReadMode.original,
    this.ownTitle,
    this.sourceUrl,
    this.selector,
    this.genres = const [],
    this.ownGenres = false,
    this.ownCover = false,
    this.untilEnd = true,
    this.lastChapter = 0,
    this.lastOffset = 0,
    this.names = const {},
    this.cover,
  });

  /// Số chương có nội dung đi kèm.
  int get texts => toc.where((c) => c.length != null).length;

  /// Chỉ nhận địa chỉ web: máy gửi không được đưa vào kiểu địa chỉ khác.
  static String? link(String? u) => u != null && RegExp(r'^https?://[^/\s]+', caseSensitive: false).hasMatch(u) ? u : null;

  Map<String, Object?> toJson() => {
    'v': version,
    'id': shareId,
    'title': title,
    'ownTitle': ownTitle,
    'author': author,
    'about': description,
    'lang': lang,
    'mode': mode.name,
    'source': sourceUrl,
    'selector': selector,
    'genres': genres,
    'ownGenres': ownGenres,
    'ownCover': ownCover,
    'untilEnd': untilEnd,
    'at': lastChapter,
    'offset': lastOffset,
    'names': names,
    'cover': cover == null ? null : base64Encode(cover!),
    'toc': [for (final c in toc) [c.title, c.url, c.length]],
  };

  factory SharedBook.fromJson(Object? j) {
    if (j is! Map<String, Object?>) throw const FormatException('gói sai định dạng');
    T get<T>(String k) => switch (j[k]) { final T v => v, _ => throw FormatException('thiếu $k') };
    final toc = [
      for (final c in get<List<Object?>>('toc'))
        switch (c) {
          [final String t, final String? u, final int? n] => SharedRef(t, link(u), n),
          _ => throw const FormatException('mục lục sai định dạng'),
        },
    ];
    final cover = get<String?>('cover');
    final at = get<int>('at');
    return SharedBook(
      shareId: get('id'),
      title: get('title'),
      ownTitle: get('ownTitle'),
      author: get('author'),
      description: get('about'),
      lang: get<String>('lang') == 'zh' ? 'zh' : 'vi',
      mode: ReadMode.values.asNameMap()[get<String>('mode')] ?? ReadMode.original,
      sourceUrl: link(get('source')),
      selector: get('selector'),
      genres: get<List<Object?>>('genres').cast<String>().toList(),
      ownGenres: get('ownGenres'),
      ownCover: get('ownCover'),
      untilEnd: get('untilEnd'),
      lastChapter: at >= 0 && at < toc.length ? at : 0,
      lastOffset: at >= 0 && at < toc.length ? get<num>('offset').toDouble() : 0,
      names: get<Map<String, Object?>>('names').cast<String, String>(),
      cover: cover == null ? null : base64Decode(cover),
      toc: toc,
    );
  }
}

/// Kết quả nhận một truyện.
class SharedResult {
  const SharedResult(this.bookId, {required this.isNew, this.added = 0, this.filled = 0});
  final int bookId;
  final bool isNew;

  /// Chương mới thêm; chương đã có tên trong máy mà giờ mới có nội dung.
  final int added, filled;
}

class DayLog {
  final DateTime day;
  final int seconds;
  final int chapters;
  const DayLog(this.day, this.seconds, this.chapters);
}
