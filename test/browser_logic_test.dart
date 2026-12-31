import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/services/browser_logic.dart';

void main() {
  test('thanh địa chỉ', () {
    expect(addressToUrl('  '), null);
    expect(addressToUrl('http://a.vn/x'), 'http://a.vn/x');
    expect(
      addressToUrl('gutenberg.org/ebooks'),
      'https://gutenberg.org/ebooks',
    );
    expect(
      addressToUrl('truyện kiều'),
      startsWith('https://www.google.com/search?q=truy'),
    );
    expect(
      addressToUrl('javascript:alert(1)'),
      startsWith('https://www.google.com/search'),
    );
  });
  test('chặn máy chủ quảng cáo', () {
    expect(isAdHost('ad.doubleclick.net'), true);
    expect(isAdHost('mgid.com'), true);
    expect(isAdHost('notmgid.com'), false);
  });
  test('tên file tải về', () {
    expect(
      downloadName(
        'https://a.vn/d?id=1',
        disposition: 'attachment; filename="Kiều.epub"',
      ),
      'Kiều.epub',
    );
    expect(
      downloadName(
        'https://a.vn/x',
        disposition: "attachment; filename*=UTF-8''Ki%E1%BB%81u.txt",
      ),
      'Kiều.txt',
    );
    expect(
      downloadName('https://a.vn/x', disposition: 'filename="../../etc/a.txt"'),
      'a.txt',
    );
    expect(downloadName('https://a.vn/s%C3%A1ch.epub'), 'sách.epub');
  });
}
