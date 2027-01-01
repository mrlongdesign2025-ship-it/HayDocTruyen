import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:truyen_reader/data/db.dart';
import 'package:truyen_reader/services/extractor.dart';
import 'package:truyen_reader/services/novel_service.dart';
import 'package:truyen_reader/services/page_fetcher.dart';

const _zh = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
String zh(int n) {
  if (n < 10) return _zh[n];
  if (n < 20) return '十${n == 10 ? '' : _zh[n - 10]}';
  if (n < 100) return '${_zh[n ~/ 10]}十${n % 10 == 0 ? '' : _zh[n % 10]}';
  final r = n % 100;
  return '${_zh[n ~/ 100]}百${r == 0 ? '' : (r < 10 ? '零${_zh[r]}' : (r < 20 ? '一${zh(r)}' : zh(r)))}';
}

/// Mỗi trang giả lập là một bản đồ đường dẫn → HTML.
void main() {
  sqfliteFfiInit();
  final body = '他缓缓睁开了眼睛，体内的灵气顿时涌动起来。' * 6;
  late HttpServer server;
  late Directory dir;
  late LibraryDb db;
  late NovelService svc;
  late String root;
  var site = <String, String>{};
  final hits = <String, int>{};

  setUp(() async {
    HttpOverrides.global = null;
    site = {};
    hits.clear();
    server = await HttpServer.bind('127.0.0.1', 0);
    root = 'http://127.0.0.1:${server.port}';
    server.listen((r) async {
      final p = '${r.uri}';
      hits[p] = (hits[p] ?? 0) + 1;
      final h = site[p];
      r.response.statusCode = h == null ? 404 : 200;
      r.response.headers.contentType = ContentType.html;
      r.response.add(utf8.encode(h ?? ''));
      await r.response.close();
    });
    dir = await Directory.systemTemp.createTemp('toc');
    db = await LibraryDb.open(dir.path, factory: databaseFactoryFfi);
    svc = NovelService(
      db,
      PageFetcher(cookies: (_) async => '', rendered: (_) async => throw const FetchException('x'), retryDelay: Duration.zero),
      backoff: Duration.zero,
    );
  });
  tearDown(() async {
    await db.close();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  String a(String href, String text) => '<dd><a href="$href">$text</a></dd>';
  String chapter(String title, {String? next, String toc = './', String extra = ''}) =>
      '<h1>$title</h1><div id="content">$body</div><a href="$toc">返回目录</a>${next == null ? '' : '<a href="$next">下一章</a>'}$extra';

  /// Bộ truyện /book/12/{100+i}.html có sẵn nút chương sau.
  List<(String, String)> story(int n, {String Function(int i)? name, String dir = '/book/12/', String ext = '.html'}) {
    final all = [for (var i = 1; i <= n; i++) ('$dir${100 + i}$ext', name?.call(i) ?? '第${zh(i)}章 风起')];
    for (final (i, c) in all.indexed) {
      site[c.$1] = chapter(c.$2, next: i + 1 < n ? all[i + 1].$1 : dir, toc: dir);
    }
    return all;
  }

  Future<List<String>> titles(int id) async => [for (final c in await db.chapters(id)) c.title];
  Future<int> add([String path = '/book/12/']) async {
    final id = await svc.addNovel(await svc.analyze('$root$path'));
    await svc.download(id);
    return id;
  }

  Future<void> full(int id, List<(String, String)> want) async {
    expect(await titles(id), [for (final c in want) c.$2]);
    final b = (await db.book(id))!;
    expect(b.downloaded, b.total);
  }

  String top(List<(String, String)> s, [int n = 9]) => '<dt>《青云剑》最新章节</dt>${s.reversed.take(n).map((c) => a(c.$1, c.$2)).join()}';

  test('khối chương mới nhất ở đầu, có chương không ghi "第…章"', () async {
    final s = story(40, name: (i) => switch (i) { 1 => '楔子', 20 => '番外 旧梦', 33 => '请假条', 40 => '大结局', _ => '第${zh(i - 1)}章 风起' });
    site['/book/12/'] = '<h1>青云剑</h1><dl>${top(s)}<dt>《青云剑》正文</dt>${s.map((c) => a(c.$1, c.$2)).join()}</dl>';
    final id = await add();
    await full(id, s);
  });

  test('số chương viết kiểu "12、…", "12 …", chữ số rộng, 第…话, 第一卷 第三章', () async {
    for (final name in <String Function(int)>[(i) => '$i、风起', (i) => '$i 风起', (i) => '第${String.fromCharCodes('$i'.codeUnits.map((c) => c + 0xFEE0))}章 风起', (i) => '第$i话 风起', (i) => '第1卷 青山 第$i章 风起', (i) => '風起$i', (i) => '第${zh(i)}節 風起']) {
      final s = story(25, name: name);
      site['/book/12/'] = '<h1>青云剑</h1><a href="/book/12/101.html">开始阅读</a><dl>${top(s)}<dt>正文</dt>${s.map((c) => a(c.$1, c.$2)).join()}</dl><div><a href="/book/13/">别的书</a></div>';
      expect((await svc.analyze('$root/book/12/')).chapters.map((c) => c.title), [for (final c in s) c.$2], reason: name(3));
    }
  });

  test('chương mới chỉ có tên, không số: cập nhật vẫn thấy', () async {
    var s = story(30, name: (i) => i > 27 ? '番外之$i' : '第$i章');
    String toc(List<(String, String)> s) => '<h1>青云剑</h1><dl>${top(s)}<dt>正文</dt>${s.map((c) => a(c.$1, c.$2)).join()}</dl>';
    site['/book/12/'] = toc(s);
    final id = await add();
    s = story(34, name: (i) => i > 27 ? '番外之$i' : '第$i章');
    site['/book/12/'] = toc(s);
    final r = await svc.refresh((await db.book(id))!);
    expect(r.added, 4);
    await full(id, s);
    final again = await svc.refresh((await db.book(id))!);
    expect([again.added, again.filled, again.listed, again.latest], [0, 0, 34, '番外之34']);
  });

  test('mục lục chia trang: 下一页 kiểu /12_2/, nút 尾页, số trang 1 2 3', () async {
    final s = story(50);
    String page(int p, String nav) => '<h1>青云剑</h1><ul>${top(s, 5)}</ul><h2>章节目录</h2><ul>${s.skip((p - 1) * 10).take(10).map((c) => a(c.$1, c.$2)).join()}</ul>$nav';
    String u(int p) => p == 1 ? '/wap/12/' : '/wap/12_$p/';
    for (final nav in <String Function(int)>[
      (p) => p < 5 ? '<a href="${u(p + 1)}">下一页</a>' : '',
      (p) => '${p < 5 ? '<a href="${u(p + 1)}">下一页</a>' : ''}<a href="${u(5)}">尾页</a>',
      (p) => '<div class="pagination">${[for (var i = 1; i <= 5; i++) '<a href="${u(i)}">$i</a>'].join()}</div>',
      (p) => '<select onchange="go(this)">${[for (var i = 1; i <= 5; i++) '<option value="${u(i)}">${i * 10 - 9} - ${i * 10}</option>'].join()}</select>',
    ]) {
      for (var p = 1; p <= 5; p++) {
        site[u(p)] = page(p, nav(p));
      }
      expect((await svc.analyze('$root/wap/12/')).chapters.map((c) => c.title), [for (final c in s) c.$2], reason: nav(1));
    }
    // Mở từ giữa mục lục vẫn ra đúng thứ tự.
    site[u(3)] = page(3, '<select>${[for (var i = 1; i <= 5; i++) '<option value="${u(i)}">第$i页</option>'].join()}</select>');
    expect((await svc.analyze('$root/wap/12_3/')).chapters.map((c) => c.title), [for (final c in s) c.$2]);
  });

  test('trang giới thiệu chỉ có vài chương, mục lục ở trang khác', () async {
    final s = story(40);
    for (final t in ['查看全部章节', '点击查看完整目录', '章节目录', '查看更多章节>>', '全部章节目录', '目录列表', '查看所有章节(40)']) {
      site['/info/12.html'] = '<h1>青云剑</h1><ul>${top(s, 6)}</ul><a href="/list/12.html">$t</a>';
      site['/list/12.html'] = '<h1>青云剑</h1><ul>${s.map((c) => a(c.$1, c.$2)).join()}</ul>';
      expect((await svc.analyze('$root/info/12.html')).chapters.length, 40, reason: t);
    }
  });

  test('mục lục chỉ hiện đầu và cuối, tên chương không số: lấp đủ ở giữa', () async {
    final s = story(60, name: (i) => '风起云涌之${zh(i)}');
    site['/book/12/'] = '<h1>青云剑</h1><ul>${[...s.take(10), ...s.skip(55)].map((c) => a(c.$1, c.$2)).join()}</ul>';
    await full(await add(), s);
  });

  test('địa chỉ chương kết thúc bằng /, hoặc dạng ?cid=, hoặc nút sau nằm trong JavaScript', () async {
    var s = story(15, ext: '/');
    site['/book/12/'] = '<h1>青云剑</h1><ul>${s.take(10).map((c) => a(c.$1, c.$2)).join()}</ul>';
    await full(await add(), s);

    s = [for (var i = 1; i <= 15; i++) ('/read.php?bid=7&cid=${900 + i * 3}', '第$i章 风')];
    for (final (i, c) in s.indexed) {
      site[c.$1] = chapter(c.$2, next: i < 14 ? s[i + 1].$1.replaceAll('&', '&amp;') : '/b7/', toc: '/b7/');
    }
    site['/b7/'] = '<h1>青云剑</h1><ul>${s.take(10).map((c) => a(c.$1.replaceAll('&', '&amp;'), c.$2)).join()}</ul>';
    await full(await add('/b7/'), s);

    s = [for (var i = 1; i <= 15; i++) ('/js/5/${700 + i * 7}.html', '第$i章 风')];
    for (final (i, c) in s.indexed) {
      site[c.$1] = '${chapter(c.$2, toc: '/js/5/')}<a href="javascript:next()">下一章</a><script>var prevpage="/js/5/";var nextpage="${i < 14 ? s[i + 1].$1 : '/js/5/'}";</script>';
    }
    site['/js/5/'] = '<h1>青云剑</h1><ul>${s.take(10).map((c) => a(c.$1, c.$2)).join()}</ul>';
    await full(await add('/js/5/'), s);
  });

  test('địa chỉ /12_57.html là chương 57, không phải trang 57 của một chương', () async {
    final s = [for (var i = 1; i <= 20; i++) ('/t/12_$i.html', '第$i章 风')];
    for (final (i, c) in s.indexed) {
      site[c.$1] = chapter(c.$2, next: i < 19 ? s[i + 1].$1 : '/t/12/', toc: '/t/12/');
    }
    site['/t/12/'] = '<h1>青云剑</h1><ul>${s.map((c) => a(c.$1, c.$2)).join()}</ul>';
    final id = await add('/t/12/');
    await full(id, s);
    expect((await db.content((await db.chapters(id))[4].id))!.length, lessThan(body.length + 20));
  });

  test('/chapter/12/101.html: số trong địa chỉ là mã truyện, không phải số chương', () async {
    final s = story(30, dir: '/chapter/12/', name: (i) => i % 7 == 0 ? '番外$i' : '第$i章 风');
    site['/book/12.html'] = '<h1>青云剑</h1><ul>${s.map((c) => a(c.$1, c.$2)).join()}</ul>';
    await full(await add('/book/12.html'), s);
  });

  test('tủ truyện cũ thiếu chương ở giữa và lộn thứ tự: cập nhật là sửa xong, giữ chỗ đang đọc', () async {
    final s = story(30, name: (i) => i % 10 == 0 ? '番外$i' : '第$i章 风');
    site['/book/12/'] = '<h1>青云剑</h1><ul>${s.map((c) => a(c.$1, c.$2)).join()}</ul>';
    final id = await add();
    final raw = await databaseFactoryFfi.openDatabase('${dir.path}/library.db', options: OpenDatabaseOptions(singleInstance: false));
    await raw.delete('chapters', where: "title LIKE '番外%'");
    // Ba chương mới nhất nằm ở đầu như bản cũ từng lưu.
    await raw.rawUpdate('UPDATE chapters SET idx=idx+1000');
    for (final (i, n) in [29, 28, 27].indexed) {
      await raw.rawUpdate("UPDATE chapters SET idx=? WHERE title='第$n章 风'", [i]);
    }
    await raw.rawUpdate('UPDATE chapters SET next_url=NULL');
    final rows = await raw.query('chapters', orderBy: 'idx');
    for (final (i, r) in rows.indexed) {
      await raw.rawUpdate('UPDATE chapters SET idx=? WHERE id=?', [i, r['id']]);
    }
    await raw.update('books', {'last_chapter': rows.indexWhere((r) => r['title'] == '第15章 风')});
    await raw.close();
    final r = await svc.refresh((await db.book(id))!);
    expect(r.added, 3);
    await full(id, s);
    final b = (await db.book(id))!;
    expect((await db.chapters(id))[b.lastChapter].title, '第15章 风');
  });

  test('tải nốt chương đang thiếu thì báo đúng là tải nốt', () async {
    final s = story(12);
    site['/book/12/'] = '<h1>青云剑</h1><ul>${s.map((c) => a(c.$1, c.$2)).join()}</ul>';
    final id = await svc.addNovel(await svc.analyze('$root/book/12/'));
    final r = await svc.refresh((await db.book(id))!);
    expect([r.added, r.filled], [0, 12]);
  });

  test('truyện thêm từ một chương: cập nhật tự tìm mục lục qua nút 返回目录', () async {
    final s = story(20);
    site['/book/12/'] = '<h1>青云剑</h1><ul>${s.map((c) => a(c.$1, c.$2)).join()}</ul>';
    // Chương 15 mất nút chương sau nên lần theo nút là kẹt ở đây.
    site[s[14].$1] = chapter(s[14].$2, toc: '/book/12/');
    final u = '$root${s[9].$1}';
    final id = await svc.addFromChapter(u, await svc.readChapter(u), 'x');
    await svc.download(id);
    expect((await db.book(id))!.total, 6);
    expect((await svc.refresh((await db.book(id))!)).added, 5);
    await full(id, s.sublist(9));
  });

  test('nút sau dùng địa chỉ kiểu khác với mục lục: không tải trùng', () async {
    final s = story(15);
    for (final (i, c) in s.indexed) {
      site['/read/12/${100 + i + 1}.html'] = site[c.$1] = chapter(c.$2, next: i < 14 ? '/read/12/${102 + i}.html' : '/book/12/');
    }
    site['/book/12/'] = '<h1>青云剑</h1><ul>${s.map((c) => a(c.$1, c.$2)).join()}</ul>';
    await full(await add(), s);
  });

  test('trang ghi chương mới nhất trong thẻ meta mà mục lục thiếu', () async {
    final s = story(30);
    site['/book/12/'] = '<meta property="og:novel:lastest_chapter_name" content="${s.last.$2}"><meta property="og:novel:lastest_chapter_url" content="${s.last.$1}"><h1>青云剑</h1><ul>${s.take(12).map((c) => a(c.$1, c.$2)).join()}</ul>';
    final n = await svc.analyze('$root/book/12/');
    expect(n.latest, s.last.$2);
    expect(n.chapters.last.title, s.last.$2);
    await full(await add(), s);
  });

  // Theo cấu trúc thật của uukanshu.cc: một trang liệt kê hết, xen lẫn thông báo và tên gõ sai.
  test('kiểu uukanshu: tên gõ sai, thông báo, lời kết đều được nhận và cập nhật', () async {
    const odd = {3: '的3章 龍女附體', 7: '第7 惡人族', 9: '8章 雙重對決', 12: '第三個狂戰神', 15: '午夜，寫在夜深人靜時！', 18: '返回地球', 21: '第二行零一章 自創', 30: '完本感言'};
    final s = story(30, name: (i) => odd[i] ?? '第$i章 地獄靈芝');
    String toc(int n) =>
        '<meta property="og:novel:latest_chapter_name" content="${s[n - 1].$2}"><meta property="og:novel:latest_chapter_url" content="$root${s[n - 1].$1}">'
        '<ol class="breadcrumb"><li><a href="/">首頁</a></li></ol><div class="bookinfo"><h1>傲世丹神</h1><p>最新章節：<a class="bookchapter" href="${s[n - 1].$1}">${s[n - 1].$2}</a></p>'
        '<a href="#tuijian">直達底部</a></div><dl class="chapterlist"><h2>《傲世丹神》全部章節目錄</h2><div>${s.take(n).map((c) => a(c.$1, c.$2)).join()}</div></dl>';
    site['/book/12/'] = toc(20);
    site[s[19].$1] = chapter(s[19].$2, toc: '/book/12/');
    final id = await add();
    await full(id, s.take(20).toList());
    site['/book/12/'] = toc(30);
    final r = await svc.refresh((await db.book(id))!);
    expect([r.added, r.filled, r.listed], [10, 0, 30]);
    expect(r.message(), 'Đã thêm 10 chương mới.');
    await full(id, s);
    expect((await svc.refresh((await db.book(id))!)).message(), 'Đã đủ: trang nguồn có 30 chương, trong máy có 30. Mới nhất: 完本感言.');
  });

  test('bỏ câu quảng cáo chèn cuối đoạn, giữ câu truyện', () {
    final c = Extractor.chapter('<h1>第1章 風起</h1><div id="content">$body大雨即將來臨。本書最新免費章節請訪問。<br>$body</div>', 'https://a.cn/book/12/1.html');
    expect(c.text, contains('大雨即將來臨。'));
    expect(c.text, isNot(contains('訪問')));
  });

  test('không nhặt link lạ: truyện khác, xếp hạng, tải xuống', () {
    final n = Extractor.novel(
      '<h1>青云剑</h1><a href="/book/12/txt.html">TXT下载</a><a href="/book/12/">青云剑</a><ul>${[for (var i = 1; i <= 8; i++) a('/book/12/$i.html', '第$i章 风')].join()}</ul>'
      '<h3>热门推荐</h3><ul>${[for (var i = 20; i < 60; i++) a('/book/$i/', '好书$i')].join()}${[for (var i = 20; i < 60; i++) a('/book/$i/9.html', '第九章 雨')].join()}</ul>'
      '<a href="/book/12/9.html">加入书签</a>',
      'https://a.cn/book/12/',
    );
    expect(n.chapters.map((c) => c.title), [for (var i = 1; i <= 8; i++) '第$i章 风']);
  });
}
