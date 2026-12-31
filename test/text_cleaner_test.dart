import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/services/extractor.dart';
import 'package:truyen_reader/services/text_cleaner.dart';

void main() {
  const a = 'Hắn chậm rãi đẩy cửa bước vào, trong phòng tối om không một bóng người.';
  const b = 'Lục Thanh ngẩng đầu nhìn trời: “Mưa rồi, chúng ta mau về thôi!”';

  final junk = {
    'jwplayer nhiều dòng': '''var playerInstance = jwplayer("player-ads");
playerInstance.setup({
file: "https://cdn.ads.com/v/abc.mp4",
image: "https://cdn.ads.com/v/abc.jpg",
autostart: true,
advertising: {
client: "vast",
tag: "https://ads.com/vast.xml"
}
});
playerInstance.on('ready', function() {
playerInstance.play();
});''',
    'một dòng': "(function(d,s,id){var js,fjs=d.getElementsByTagName(s)[0];if(d.getElementById(id))return;js=d.createElement(s);js.src='//a.com/x.js';fjs.parentNode.insertBefore(js,fjs);}(document,'script','ads'));",
    'adsense': '(adsbygoogle = window.adsbygoogle || []).push({});',
    'đuôi document.write': "');\n});",
    'arrow và promise': "const v = document.querySelector('video');\nv.play().then(() => { v.muted = false; }).catch((e) => { console.log(e); });",
    'if else': "if (window.innerWidth < 768) {\nloadAds('mobile');\n} else {\nloadAds('pc');\n}",
    'css': '.video-ads { position: fixed; bottom: 0; z-index: 999 }\n#preroll .close {\ndisplay: none;\n}\n@media (max-width: 600px) {\n.vjs-tech { width: 100% }\n}',
    'thẻ hiện thành chữ': '<video autoplay muted playsinline><source src="https://a.com/x.mp4" type="video/mp4"></video>\n<script>var x = 1;\nplayAds(x);\n</script>',
    'shortcode': '[video width="640" height="360" mp4="https://a.com/x.mp4"][/video]',
    'video.js dính liền': 'Video Player is loading.Play VideoPlayMuteCurrent Time 0:00/Duration 0:00Loaded: 0%Stream Type LIVESeek to live, currently behind liveRemaining Time -0:00 1x Playback Rate',
    'nút bấm': 'Play Video\nUnmute\n0:00 / 1:30\nBỏ qua quảng cáo sau 5 giây\nQuảng cáo\nThis is a modal window.',
    'trình duyệt': 'Your browser does not support the video tag.\nTrình duyệt của bạn không hỗ trợ phát video.',
    'cấu hình lẻ và link': '"autoplay": true,\ncontrols: false,\nhttps://cdn.ads.com/hls/master.m3u8?token=abc',
  };
  for (final MapEntry(:key, :value) in junk.entries) {
    test('gỡ sạch, giữ nguyên truyện: $key', () {
      expect(TextCleaner.clean('$a\n$value\n$b'), '$a\n$b');
    });
  }

  test('mã dính giữa đoạn văn', () {
    expect(TextCleaner.clean('$a (adsbygoogle = window.adsbygoogle || []).push({}); $b'), '$a $b');
    expect(TextCleaner.clean("$a jwplayer('x').setup({file:'https://a.com/x.mp4',autostart:true}); $b"), '$a $b');
    expect(TextCleaner.clean('$a<br />$b'), '$a $b');
  });

  test('mã bị cắt dở không nuốt phần truyện phía sau', () {
    expect(TextCleaner.clean('$a\nplayer.setup({\nfile: "x.mp4",\n$b\n$a'), '$a\n$b\n$a');
    expect(TextCleaner.clean('$a\n<script>\nvar a = 1;\n$b\n$a'), '$a\n$b\n$a');
  });

  test('không đụng vào lời văn giống mã', () {
    for (final s in [
      '[Hệ thống: Chúc mừng ký chủ nhận được 100 điểm kinh nghiệm; cấp độ hiện tại = 5]',
      '{Tên: Lục Thanh, Cảnh giới: Luyện Khí tầng chín}',
      'HP: 100',
      'Type: 3',
      '“Play” là gì? Hắn không hiểu.',
      '“Quảng cáo?”',
      'Hắn mở điện thoại xem video quảng cáo mới của công ty, thời lượng 30 giây.',
      'Live stream bắt đầu, màn hình hiện chữ: Play now (nhấn để xem).',
      'Hắn gõ dòng lệnh var x = 5 rồi quay sang nhìn cô gái ngồi bên cạnh.',
      'A... a... aaaaa!',
      '***',
      'Tạm dừng.',
      '- Xem lại',
      '20:15',
      'Lực lượng: 12 (+3); nhanh nhẹn: 9 (+1);',
      '“Cút!” (hết chương)',
      '他说：“走吧。”（未完待续）',
      'I love you, he said. Let me go; let us go, please.',
    ]) {
      expect(TextCleaner.clean('$a\n$s\n$b'), '$a\n$s\n$b');
    }
  });

  test('mã nén rất dài vẫn lọc nhanh', () {
    final code = '(function(){${"var a = b ? c : d; if (a > 1) { e(a, 'x'); } " * 4000}})();';
    final w = Stopwatch()..start();
    expect(TextCleaner.clean('$a\n$code\n${'$b\n' * 2000}$a').split('\n').length, 2002);
    expect(w.elapsedMilliseconds, lessThan(3000));
  });

  test('làm hai lần vẫn như một lần', () {
    final one = TextCleaner.clean([a, ...junk.values, b].join('\n'));
    expect(one, '$a\n$b');
    expect(TextCleaner.clean(one), one);
  });

  test('bóc trang có trình phát video và document.write bị vỡ', () {
    final c = Extractor.chapter('''<h1>Chương 5</h1><div class="chapter-content">
<p>$a</p>
<div class="video-js vjs-default-skin"><video src="x.mp4">Trình duyệt cũ</video><button>Play</button><span>Current Time 0:00</span></div>
<script>document.write('<script src="//ads.com/p.js"></script>');
jwplayer("p").setup({ file: "a.mp4", autostart: true });
</script>
<div id="outstream-player"><div>Đang phát thử nghiệm</div></div>
<p>$b</p>${'<p>$a</p>' * 4}</div>''', 'https://a.com/t/chuong-5/');
    expect(c.text.split('\n'), [a, b, a, a, a, a]);
  });
}
