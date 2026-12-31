import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/services/extractor.dart';
import 'package:truyen_reader/services/genres.dart';

void main() {
  List<String> tags(String html) => Genres.tidy(Extractor.novel('<html><body><h1>Kiếm Lai</h1>$html</body></html>', 'https://a.vn/truyen/kiem-lai/').genres);

  test('gộp nhãn viết khác nhau về một tên', () {
    expect(Genres.tidy(['玄幻小说', 'Huyền Ảo', 'huyen huyen']), ['Huyền huyễn']);
    expect(Genres.tidy(['Tiên Hiệp', '仙俠', '修真']), ['Tiên hiệp']);
    expect(Genres.tidy(['都市', '重生', '系統']), ['Đô thị', 'Trọng sinh', 'Hệ thống']);
    expect(Genres.tidy(['完结', 'Full', 'Hoàn thành', '连载中', '']), isEmpty);
    expect(Genres.tidy(['Nhãn lạ', 'nhãn  lạ']), ['Nhãn lạ']);
    expect(Genres.tidy(['赘婿'], translate: (_) => 'ở rể'), ['Ở rể']);
  });

  test('mọi tên trong bảng nhận ra chính nó, không tên nào trùng cách viết', () {
    for (final g in Genres.names) {
      expect(Genres.tidy([g]), [g]);
    }
  });

  test('bóc thể loại trên nhiều kiểu trang', () {
    expect(tags('<meta property="og:novel:category" content="玄幻小说">'), ['Huyền huyễn']);
    expect(tags('<div class="info"><h3>Thể loại:</h3><a href="/the-loai/tien-hiep/">Tiên Hiệp</a>, <a href="/the-loai/kiem-hiep/">Kiếm Hiệp</a></div>'), ['Tiên hiệp', 'Kiếm hiệp']);
    expect(tags('<ul><li><b>Tác giả:</b> A</li><li><b>Thể loại:</b> <a href="/x/1">Trọng Sinh</a> <a href="/x/2">Đô Thị</a></li></ul>'), ['Trọng sinh', 'Đô thị']);
    expect(tags('<p>Thể loại: Tiên hiệp, Dị giới, Hài hước</p>'), ['Tiên hiệp', 'Kỳ huyễn', 'Hài hước']);
    expect(tags('<div id="info"><p>类别：都市言情 作者：某某</p></div>'), ['Đô thị']);
    expect(tags('<table><tr><td>分类：</td><td>科幻</td></tr></table>'), ['Khoa huyễn']);
    expect(tags('<div class="con_top"><a href="/">首页</a> &gt; <a href="/xuanhuan/">玄幻</a> &gt; 剑来</div>'), ['Huyền huyễn']);
    expect(tags('<script type="application/ld+json">{"@type":"Book","genre":["Ngôn tình","Cổ đại"]}</script>'), ['Ngôn tình', 'Cổ đại']);
  });

  test('menu thể loại của cả trang không phải thể loại của truyện', () {
    final menu = [for (final g in Genres.names.take(20)) '<li><a href="/the-loai/$g">$g</a></li>'].join();
    expect(tags('<nav><ul>$menu</ul></nav><p>Nội dung giới thiệu.</p>'), isEmpty);
    expect(tags('<div class="dropdown-menu"><a href="/the-loai/1">Tiên hiệp</a><a href="/the-loai/2">Đô thị</a></div>'), isEmpty);
    expect(tags('<div class="tags">${[for (final g in Genres.names.take(20)) '<a href="/tag/$g">$g</a>'].join()}</div>'), isEmpty);
  });
}
