import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/services/ad_block.dart';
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
  group('chặn quảng cáo', () {
    final ads = AdBlock.fromGzip(File('assets/adblock/rules.json.gz').readAsBytesSync());

    test('máy chủ', () {
      for (final h in ['ad.doubleclick.net', 'mgid.com', 'pagead2.googlesyndication.com', 'cdn.popads.net', 'admicro.vn']) {
        expect(ads.isAdHost(h), true, reason: h);
      }
      for (final h in ['notmgid.com', 'truyenfull.live', 'wikidich.com', 'sangtacviet.com', 'metruyencv.com', 'www.google.com', 'challenges.cloudflare.com', '69shuba.com', 'cdn.jsdelivr.net']) {
        expect(ads.isAdHost(h), false, reason: h);
      }
      expect(ads.core.length, inInclusiveRange(1000, 10000));
      expect(ads.core.every((h) => RegExp(r'^[a-z0-9.-]+$').hasMatch(h)), true);
    });
    test('không tự chặn trang đang đọc, có luật theo đường dẫn', () {
      final own = Uri.parse('https://cdn.popads.net/a.js');
      expect(ads.blocks(own, page: 'popads.net'), false);
      expect(ads.blocks(own, page: 'truyen.vn'), true);
      expect(ads.blocks(Uri.parse('https://khotruyen.ac/banner_image/1.jpg'), page: 'khotruyen.ac'), true);
      expect(ads.blocks(Uri.parse('https://khotruyen.ac/chuong-1'), page: 'khotruyen.ac'), false);
      expect(ads.hidden('truyenfull.live'), contains('#header-ads-full'));
      expect(ads.hidden('a.vn'), isNot(contains('#header-ads-full')));
    });
    test('trang tự nhảy', () {
      NavVerdict go(String to, {String page = 'truyenfull.vision', bool opening = false}) => ads.judge(Uri.parse(to), page: page, opening: opening);
      expect(go('https://truyenfull.vision/chuong-2'), NavVerdict.allow);
      expect(go('https://m.truyenfull.live/chuong-2'), NavVerdict.allow, reason: 'trang đổi đuôi tên miền');
      expect(go('https://s.shopee.vn/abc'), NavVerdict.ask);
      expect(go('https://s.shopee.vn/abc', opening: true), NavVerdict.allow);
      expect(go('https://popads.net/x', opening: true), NavVerdict.drop);
      expect(go('https://truyen.vn/', page: 'www.google.com.vn'), NavVerdict.allow);
      expect(go('about:blank'), NavVerdict.allow);
      expect(sameSite('a.com.vn', 'b.com.vn'), false);
      expect(sameSite('m.abc.com.vn', 'abc.com.vn'), true);
    });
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
