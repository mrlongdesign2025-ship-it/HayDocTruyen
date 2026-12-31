import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:truyen_reader/translate/claude_translator.dart';

http.StreamedResponse sse(String text, {String stop = 'end_turn'}) {
  final ev = [
    {'type': 'message_start', 'message': <String, Object>{}},
    {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'thinking', 'thinking': ''}},
    {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'signature_delta', 'signature': 'x'}},
    for (final c in text.split(' ')) {'type': 'content_block_delta', 'index': 1, 'delta': {'type': 'text_delta', 'text': '$c '}},
    {'type': 'message_delta', 'delta': {'stop_reason': stop}, 'usage': {'output_tokens': 5}},
    {'type': 'message_stop'},
  ];
  final bytes = utf8.encode(ev.map((e) => 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n').join());
  // Cắt giữa ký tự nhiều byte để thử bộ giải mã luồng.
  return http.StreamedResponse(
    Stream.fromIterable([for (var i = 0; i < bytes.length; i += 7) bytes.sublist(i, (i + 7).clamp(0, bytes.length))]),
    200,
  );
}

void main() {
  ClaudeTranslator make(http.StreamedResponse Function(Map<String, dynamic> body, http.BaseRequest r) f, {AiModel m = AiModel.opus}) =>
      ClaudeTranslator(
        apiKey: 'k',
        model: m,
        retryDelay: Duration.zero,
        client: MockClient.streaming((r, b) async => f(jsonDecode(await b.bytesToString()) as Map<String, dynamic>, r)),
      );

  const good = '<tieu_de>Chương 1: Gió</tieu_de>\n<ban_dich>\nLâm Động cười.\n\nHắn đi.\n</ban_dich>\n'
      '<ten_rieng>\n林动=Lâm Động\n假名=Bịa Đặt\n</ten_rieng>';

  test('dịch chương, nhận theo luồng, chỉ giữ tên có thật', () async {
    final seen = <String>[];
    late Map<String, dynamic> body;
    final r = await make((b, req) {
      body = b;
      expect(req.headers['x-api-key'], 'k');
      expect(req.headers['anthropic-version'], '2026-10-21');
      expect(req.headers['anthropic-beta'], isNotNull);
      return sse(good);
    }).chapter('第一章 风', '林动笑了。\n他走了。', names: {'青云宗': 'Thanh Vân Tông'}, onText: seen.add);
    expect(r.title, 'Chương 1: Gió');
    expect(r.text, 'Lâm Động cười.\nHắn đi.');
    expect(r.names, {'林动': 'Lâm Động'});
    expect(seen.last, 'Lâm Động cười.\nHắn đi.');
    expect(seen.every((s) => !s.contains('<')), true);
    expect(body['model'], 'claude-opus-5-6');
    expect(body.containsKey('temperature'), false);
    expect('${body['messages']}', isNot(contains('青云宗'))); // không gửi tên không dùng tới
  });

  test('chương dài được chia đoạn, tên chuyển sang đoạn sau', () async {
    var n = 0;
    final long = List.generate(30, (i) => '林动${'走' * 300}').join('\n');
    final r = await make((b, _) {
      n++;
      if (n == 2) expect('${b['messages']}', contains('林动=Lâm Động'));
      return sse(good);
    }).chapter('第一章', long);
    expect(n, 2);
    expect(r.text.split('\n').length, 4);
  });

  test('từ chối, sai khoá, quá tải', () async {
    expect(make((_, _) => sse('', stop: 'refusal')).chapter('a', '他'), throwsA(isA<TranslateException>()));
    await expectLater(
      make((_, _) => http.StreamedResponse(Stream.value(utf8.encode('{}')), 401)).chapter('a', '他'),
      throwsA(predicate((e) => '$e'.contains('Khoá API'))),
    );
    var n = 0;
    final r = await make((_, _) => ++n < 3 ? http.StreamedResponse(const Stream.empty(), 529) : sse(good)).chapter('a', '林动');
    expect([n, r.title], [3, 'Chương 1: Gió']);
  });

  test('mẩu chữ trên web, haiku không gửi fallbacks', () async {
    final r = await make((b, _) {
      expect(b.containsKey('fallbacks'), false);
      return sse('1|Trang chủ\n3|Chương sau\n9|lạc');
    }, m: AiModel.haiku).segments(['首页', '书架', '下一章']);
    expect(r, ['Trang chủ', null, 'Chương sau']);
  });
}
