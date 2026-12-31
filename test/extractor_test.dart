import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/services/extractor.dart';

final para =
    'Trời vừa sáng, hắn đã bước ra khỏi cửa và nhìn về phía ngọn núi xa. ' * 3;

void main() {
  group('mục lục', () {
    test('chia trang, có khối chương mới và truyện khác ở cột bên', () {
      final html =
          '''<html><head><meta property="og:image" content="/bia.jpg"></head><body>
        <h1>Kiếm Lai</h1><a itemprop="author" href="/tac-gia/x/">Phong Hoả</a>
        <div class="desc-text">$para</div>
        <ul class="new"><li><a href="/kiem-lai/chuong-120/">Chương 120</a></li></ul>
        <ul class="list">${[for (var i = 1; i <= 50; i++) '<li><a href="/kiem-lai/chuong-$i/" title="Kiếm Lai - Chương $i">Chương $i: Tên $i</a></li>'].join()}</ul>
        <div class="side">${[for (var i = 1; i <= 90; i++) '<a href="/truyen-khac-$i/chuong-$i/">Chương $i</a>'].join()}</div>
        <ul class="pagination"><li><a href="/kiem-lai/trang-2/#list-chapter">2</a></li>
        <li><a href="/kiem-lai/trang-3/#list-chapter">Cuối</a></li></ul></body></html>''';
      final n = Extractor.novel(html, 'https://www.site.vn/kiem-lai/');
      expect(n.title, 'Kiếm Lai');
      expect(n.author, 'Phong Hoả');
      expect(n.coverUrl, 'https://www.site.vn/bia.jpg');
      expect(n.chapters.length, 51);
      expect(n.chapters.first.title, 'Chương 1: Tên 1');
      expect(n.chapters.last.url, endsWith('chuong-120/'));
      expect(n.morePages, [
        'https://www.site.vn/kiem-lai/trang-2/',
        'https://www.site.vn/kiem-lai/trang-3/',
      ]);
    });

    test('danh sách giảm dần được sắp lại, .html', () {
      final html =
          '<h1>ABC</h1>${[for (var i = 30; i > 0; i--) '<a href="abc/chapter-$i.html">Chapter $i</a>'].join()}';
      final n = Extractor.novel(html, 'https://a.com/abc.html');
      expect(n.chapters.first.title, 'Chapter 1');
      expect(n.chapters.last.title, 'Chapter 30');
    });

    test('đánh số lại theo quyển thì giữ thứ tự trang', () {
      final html =
          '<h1>ABC</h1>${[for (var q = 1; q < 3; q++)
            for (var i = 1; i < 11; i++) '<a href="/abc/quyen-$q-chuong-$i">Quyển $q - Chương $i</a>'].join()}';
      final n = Extractor.novel(html, 'https://a.com/abc');
      expect(n.chapters.length, 20);
      expect(n.chapters[10].title, 'Quyển 2 - Chương 1');
    });
  });

  group('chương', () {
    test('khối quen thuộc, bỏ quảng cáo và lấy link chương sau', () {
      final html =
          '''<h1>Kiếm Lai</h1><h2><a class="chapter-title">Chương 5: Gió</a></h2>
        <a href="/kiem-lai/chuong-6/" id="next_chap">Chương tiếp</a>
        <div id="chapter-c">$para<br><br><div class="ads-responsive">MUA NGAY</div>
        <script>var x=1</script><p>Đoạn hai.</p><p style="display: none">ẩn</p></div>''';
      final c = Extractor.chapter(html, 'https://a.com/kiem-lai/chuong-5/');
      expect(c.title, 'Chương 5: Gió');
      expect(c.text.split('\n').length, 2);
      expect(c.text, isNot(contains('MUA')));
      expect(c.text, isNot(contains('ẩn')));
      expect(c.nextUrl, 'https://a.com/kiem-lai/chuong-6/');
      expect(c.isUsable, true);
    });

    test('bố cục lạ: chọn khối nhiều chữ nhất', () {
      final html =
          '<div class="menu">${'<a href="/x">Thể loại dài dài</a>' * 80}</div>'
          '<div class="xyz9"><p>$para</p><p>$para</p></div>';
      final c = Extractor.chapter(html, 'https://a.com/t/chuong-1');
      expect(c.text.split('\n').length, 2);
      expect(c.text, isNot(contains('Thể loại')));
    });

    test('chương khoá không được coi là nội dung', () {
      final html =
          '<div id="chapter-content"><p>Bạn cần đăng nhập để đọc chương VIP này.</p></div>';
      final c = Extractor.chapter(html, 'https://a.com/t/chuong-9');
      expect(c.isUsable, false);
      expect(c.looksLocked, true);
    });

    test('chương cuối không có link sau', () {
      final c = Extractor.chapter(
        '<div id="chapter-c">$para</div><a href="/t/">Chương sau</a><a href="javascript:void(0)">Tiếp</a>',
        'https://a.com/t/chuong-9/',
      );
      expect(c.nextUrl, null);
    });
  });
}
