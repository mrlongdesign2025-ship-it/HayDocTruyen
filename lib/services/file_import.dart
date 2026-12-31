import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:charset/charset.dart' show gbk;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../models.dart';
import 'extractor.dart';

class ImportException implements Exception {
  final String message;
  const ImportException(this.message);
  @override
  String toString() => message;
}

/// Đọc file truyện EPUB / TXT / HTML, hoặc ZIP chứa các file đó.
class FileImport {
  static const extensions = ['epub', 'txt', 'html', 'htm', 'zip'];
  static const maxBytes = 200 * 1024 * 1024;

  /// Chạy ở isolate riêng để không đứng giao diện với file lớn.
  static Future<ParsedBook> parse(String name, Uint8List bytes) =>
      Isolate.run(() => parseSync(name, bytes));

  static ParsedBook parseSync(String name, Uint8List bytes) {
    if (bytes.isEmpty) throw const ImportException('File rỗng.');
    if (bytes.length > maxBytes) throw const ImportException('File quá lớn.');
    final base = p.basenameWithoutExtension(name).trim();
    final title = base.isEmpty ? 'Truyện chưa đặt tên' : base;
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
      return _zip(title, bytes);
    }
    if (bytes.length > 4 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == '%PDF') {
      throw const ImportException('Chưa hỗ trợ PDF. Hãy dùng EPUB hoặc TXT.');
    }
    final text = decodeText(bytes);
    final head = text.trimLeft();
    final sniff = head.substring(0, head.length.clamp(0, 300)).toLowerCase();
    if (sniff.startsWith('<!doctype html') || sniff.contains('<html')) {
      return _checked(
        ParsedBook(
          title: title,
          chapters: splitText(Extractor.htmlToText(text)),
        ),
      );
    }
    if (text.substring(0, text.length.clamp(0, 2000)).contains('\u0000')) {
      throw const ImportException('Định dạng file không được hỗ trợ.');
    }
    return _checked(ParsedBook(title: title, chapters: splitText(text)));
  }

  static ParsedBook _checked(ParsedBook b) => b.chapters.isEmpty
      ? throw const ImportException('Không tìm thấy nội dung chữ trong file.')
      : b;

  static String decodeText(Uint8List b) {
    if (b.length >= 2 && b[0] == 0xff && b[1] == 0xfe) {
      return _utf16(b, Endian.little);
    }
    if (b.length >= 2 && b[0] == 0xfe && b[1] == 0xff) {
      return _utf16(b, Endian.big);
    }
    try {
      return utf8.decode(b).replaceFirst('\ufeff', '');
    } on FormatException {
      return decodeLegacy(b);
    }
  }

  /// File không phải UTF-8: thử GBK (truyện Trung Quốc) trước, rồi Latin-1.
  static String decodeLegacy(Uint8List b) {
    final n = b.length > 6000 ? 6000 : b.length;
    try {
      final head = gbk.decode(b.sublist(0, n), allowMalformed: true);
      final han = head.runes.where((c) => c >= 0x4e00 && c <= 0x9fff).length;
      final bad = head.runes.where((c) => c == 0xfffd).length;
      if (han > head.length * 0.3 && bad < head.length * 0.02) {
        return gbk.decode(b, allowMalformed: true);
      }
    } catch (_) {}
    return latin1.decode(b);
  }

  static String _utf16(Uint8List b, Endian e) {
    final d = ByteData.sublistView(b);
    return String.fromCharCodes([
      for (var i = 2; i + 1 < b.length; i += 2) d.getUint16(i, e),
    ]);
  }

  static List<ParsedChapter> splitText(String text) {
    final lines = const LineSplitter()
        .convert(text)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final out = <ParsedChapter>[];
    String? title;
    var buf = <String>[];
    void flush() {
      if (buf.isNotEmpty) {
        out.add(ParsedChapter(title ?? 'Mở đầu', buf.join('\n')));
      }
      buf = [];
    }

    var headings = 0;
    for (final l in lines) {
      if (l.length < 120 && Extractor.isChapterLabel(l)) {
        headings++;
        flush(); // Mục lục đầu file tự bị bỏ vì các dòng đó không có nội dung.
        title = l;
      } else {
        buf.add(l);
      }
    }
    flush();
    if (headings > 0) return out;

    // Không có tiêu đề chương: chia thành phần ~15.000 ký tự.
    final parts = <ParsedChapter>[];
    var size = 0;
    var part = <String>[];
    void cut() {
      if (part.isNotEmpty) {
        parts.add(ParsedChapter('Phần ${parts.length + 1}', part.join('\n')));
      }
      part = [];
      size = 0;
    }

    for (final l in lines) {
      part.add(l);
      size += l.length;
      if (size > 15000) cut();
    }
    cut();
    return parts;
  }

  // ------------------------------------------------------------- ZIP / EPUB

  static ParsedBook _zip(String title, Uint8List bytes) {
    final Archive a;
    try {
      a = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const ImportException('File ZIP/EPUB bị hỏng.');
    }
    if (a.files.fold<int>(0, (s, f) => s + f.size) > 3 * maxBytes) {
      throw const ImportException('File giải nén quá lớn.');
    }
    if (_read(a, 'META-INF/container.xml') != null) {
      try {
        return _epub(title, a);
      } on XmlException {
        throw const ImportException('EPUB không hợp lệ.');
      }
    }
    final inner = a.files.where((f) {
      final e = p.extension(f.name).toLowerCase();
      return f.isFile && const ['.epub', '.txt', '.html', '.htm'].contains(e);
    }).toList()..sort((x, y) => _natural(x.name, y.name));
    if (inner.isEmpty) {
      throw const ImportException('ZIP không chứa file EPUB, TXT hoặc HTML.');
    }
    if (inner.length == 1 ||
        p.extension(inner.first.name).toLowerCase() == '.epub') {
      return parseSync(inner.first.name, inner.first.readBytes()!);
    }
    // Nhiều file chữ: mỗi file là một hoặc nhiều chương.
    final chapters = <ParsedChapter>[];
    for (final f in inner) {
      if (p.extension(f.name).toLowerCase() == '.epub') continue;
      final cs = parseSync(f.name, f.readBytes()!).chapters;
      chapters.addAll(
        cs.length == 1 && !Extractor.isChapterLabel(cs.first.title)
            ? [ParsedChapter(p.basenameWithoutExtension(f.name), cs.first.text)]
            : cs,
      );
    }
    return _checked(ParsedBook(title: title, chapters: chapters));
  }

  static int _natural(String a, String b) {
    String pad(String s) => s.toLowerCase().replaceAllMapped(
      RegExp(r'\d+'),
      (m) => m[0]!.padLeft(8, '0'),
    );
    return pad(a).compareTo(pad(b));
  }

  static Uint8List? _read(Archive a, String path) {
    final want = p.posix.normalize(path).toLowerCase();
    for (final f in a.files) {
      if (f.isFile && p.posix.normalize(f.name).toLowerCase() == want) {
        return f.readBytes();
      }
    }
    return null;
  }

  static Iterable<XmlElement> _all(XmlNode n, String local) =>
      n.descendants.whereType<XmlElement>().where((e) => e.name.local == local);

  static ParsedBook _epub(String fallback, Archive a) {
    if (_read(a, 'META-INF/rights.xml') != null) {
      throw const ImportException(
        'EPUB này có khoá bản quyền (DRM) nên không mở được.',
      );
    }
    XmlDocument xml(Uint8List b) => XmlDocument.parse(decodeText(b));
    final opfPath = _all(
      xml(_read(a, 'META-INF/container.xml')!),
      'rootfile',
    ).firstOrNull?.getAttribute('full-path');
    final opfBytes = opfPath == null ? null : _read(a, opfPath);
    if (opfBytes == null) {
      throw const ImportException('EPUB thiếu file mục lục (OPF).');
    }
    final opf = xml(opfBytes);
    final dir = p.posix.dirname(opfPath!);
    String at(String from, String href) => p.posix.normalize(
      p.posix.join(from, Uri.decodeFull(href.split('#').first)),
    );

    String meta(String n) => _all(opf, n).firstOrNull?.innerText.trim() ?? '';
    final items = {
      for (final e in _all(opf, 'item'))
        if (e.getAttribute('id') != null && e.getAttribute('href') != null)
          e.getAttribute('id')!: e,
    };

    // Tên chương từ mục lục NCX (EPUB 2) hoặc nav (EPUB 3).
    final names = <String, String>{};
    for (final e in items.values) {
      final path = at(dir, e.getAttribute('href')!);
      final from = p.posix.dirname(path);
      if (e.getAttribute('media-type') == 'application/x-dtbncx+xml') {
        final b = _read(a, path);
        if (b == null) continue;
        for (final np in _all(xml(b), 'navPoint')) {
          final src = _all(np, 'content').firstOrNull?.getAttribute('src');
          final label = _all(np, 'text').firstOrNull?.innerText.trim();
          if (src != null && label != null) {
            names.putIfAbsent(at(from, src), () => label);
          }
        }
      } else if ((e.getAttribute('properties') ?? '')
          .split(' ')
          .contains('nav')) {
        final b = _read(a, path);
        if (b == null) continue;
        for (final l in _all(xml(b), 'a')) {
          final src = l.getAttribute('href');
          if (src != null) {
            names.putIfAbsent(at(from, src), () => l.innerText.trim());
          }
        }
      }
    }

    final chapters = <ParsedChapter>[];
    for (final ref in _all(opf, 'itemref')) {
      final it = items[ref.getAttribute('idref')];
      if (it == null || (it.getAttribute('properties') ?? '').contains('nav')) {
        continue;
      }
      final path = at(dir, it.getAttribute('href')!);
      final b = _read(a, path);
      if (b == null) continue;
      final html = decodeText(b);
      var text = Extractor.htmlToText(html);
      final title =
          names[path] ??
          Extractor.firstHeading(html) ??
          'Phần ${chapters.length + 1}';
      if (text.startsWith('$title\n')) text = text.substring(title.length + 1);
      if (text.trim().isEmpty || text == title) continue;
      chapters.add(ParsedChapter(title, text));
    }

    final coverId = _all(opf, 'meta')
        .where((m) => m.getAttribute('name') == 'cover')
        .firstOrNull
        ?.getAttribute('content');
    final cover =
        items.values
            .where(
              (e) =>
                  (e.getAttribute('properties') ?? '').contains('cover-image'),
            )
            .firstOrNull ??
        items[coverId];
    final t = meta('title');
    return _checked(
      ParsedBook(
        title: t.isEmpty ? fallback : t,
        author: meta('creator'),
        genres: _all(opf, 'subject').map((e) => e.innerText.trim()).where((g) => g.length > 1 && g.length < 30).take(5).toList(),
        description: Extractor.htmlToText(meta('description')),
        cover: cover == null
            ? null
            : _read(a, at(dir, cover.getAttribute('href')!)),
        chapters: chapters,
      ),
    );
  }
}
