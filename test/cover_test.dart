import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/services/extractor.dart';
import 'package:truyen_reader/services/novel_service.dart';

void main() {
  String? cover(String html) => Extractor.novel('<h1>Kiếm Lai</h1>$html', 'https://a.vn/truyen/kiem-lai/').coverUrl;

  test('tìm ảnh bìa trên nhiều kiểu trang', () {
    expect(cover('<meta property="og:image" content="/bia/1.jpg">'), 'https://a.vn/bia/1.jpg');
    expect(cover('<div id="fmimg"><img src="//img.a.vn/2.jpg"></div>'), 'https://img.a.vn/2.jpg');
    expect(cover('<div class="book-img"><img src="/loading.gif" data-src="/bia/3.webp"></div>'), 'https://a.vn/bia/3.webp');
    expect(cover('<p><img alt="Bìa Kiếm Lai" src="4.png"></p>'), 'https://a.vn/truyen/kiem-lai/4.png');
  });

  test('ảnh logo không phải bìa', () {
    expect(cover('<meta property="og:image" content="/logo.png"><div class="cover"><img src="/bia/5.jpg"></div>'), 'https://a.vn/bia/5.jpg');
    expect(cover('<img src="/logo.png" alt="Trang truyện">'), null);
  });

  test('chỉ lưu dữ liệu là ảnh', () {
    expect(NovelService.isImage([0xFF, 0xD8, 0xFF, ...List.filled(100, 1)]), true);
    expect(NovelService.isImage([...'RIFF0000WEBP'.codeUnits, ...List.filled(100, 1)]), true);
    expect(NovelService.isImage('<!DOCTYPE html><html><body>403 Forbidden</body></html>'.codeUnits), false);
  });
}
