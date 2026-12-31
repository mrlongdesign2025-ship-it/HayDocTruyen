import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/services/file_import.dart';

Uint8List zip(Map<String, String> files) {
  final a = Archive();
  files.forEach((k, v) => a.addFile(ArchiveFile.bytes(k, utf8.encode(v))));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  test('TXT có mục lục đầu file', () {
    final r = FileImport.parseSync(
      'Truyện A.txt',
      b(
        'Lời tựa\nChương 1: Một\nChương 2: Hai\n\nChương 1: Một\nNội dung 1\nChương 2: Hai\nNội dung 2',
      ),
    );
    expect(r.title, 'Truyện A');
    expect(r.chapters.map((c) => c.title), [
      'Mở đầu',
      'Chương 1: Một',
      'Chương 2: Hai',
    ]);
    expect(r.chapters.last.text, 'Nội dung 2');
  });

  test('TXT không có chương, UTF-16', () {
    final s = 'Đoạn văn dài. ' * 200;
    final units = [0xfeff, ...('$s\n' * 20).codeUnits];
    final d = ByteData(units.length * 2);
    for (var i = 0; i < units.length; i++) {
      d.setUint16(i * 2, units[i], Endian.little);
    }
    final r = FileImport.parseSync('x.txt', d.buffer.asUint8List());
    expect(r.chapters.length, greaterThan(2));
    expect(r.chapters.first.text, startsWith('Đoạn văn dài.'));
  });

  const container =
      '<container><rootfiles><rootfile full-path="OPS/c.opf"/></rootfiles></container>';
  final epub = {
    'META-INF/container.xml': container,
    'OPS/c.opf':
        '''<package xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata>
      <dc:title>Sách Hay</dc:title><dc:creator>Tác Giả</dc:creator><meta name="cover" content="img"/></metadata>
      <manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
      <item id="a" href="t/ch%201.xhtml"/><item id="c" href="t/2.xhtml"/><item id="img" href="b.jpg"/></manifest>
      <spine><itemref idref="a"/><itemref idref="c"/></spine></package>''',
    'OPS/toc.ncx':
        '<ncx><navMap><navPoint><navLabel><text>Chương 1</text></navLabel><content src="t/ch%201.xhtml"/></navPoint></navMap></ncx>',
    'OPS/t/ch 1.xhtml':
        '<html><body><h1>Chương 1</h1><p>Xin&nbsp;chào</p></body></html>',
    'OPS/t/2.xhtml':
        '<html><body><h2>Chương 2</h2><p>Tạm biệt</p></body></html>',
    'OPS/b.jpg': 'JPG',
  };

  test('EPUB', () {
    final r = FileImport.parseSync('f.epub', zip(epub));
    expect([r.title, r.author], ['Sách Hay', 'Tác Giả']);
    expect(r.chapters.map((c) => '${c.title}|${c.text}'), [
      'Chương 1|Xin chào',
      'Chương 2|Tạm biệt',
    ]);
    expect(utf8.decode(r.cover!), 'JPG');
  });

  test('ZIP nhiều file TXT theo thứ tự số', () {
    final r = FileImport.parseSync(
      'z.zip',
      zip({'10.txt': 'mười', '2.txt': 'hai'}),
    );
    expect(r.chapters.map((c) => c.text), ['hai', 'mười']);
  });

  test('từ chối DRM, PDF, file rỗng, zip lạ, nhị phân', () {
    for (final f in [
      zip({...epub, 'META-INF/rights.xml': '<r/>'}),
      b('%PDF-1.7 abc'),
      Uint8List(0),
      zip({'a.exe': 'x'}),
      Uint8List.fromList(List.filled(100, 0)),
    ]) {
      expect(
        () => FileImport.parseSync('f', f),
        throwsA(isA<ImportException>()),
      );
    }
  });
}
