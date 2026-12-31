// Gộp các tệp "chữ Hán=nghĩa" thành assets/dict/cumtu.hdtp.gz (không đưa vào git).
// flutter test --no-pub tool/build_phrases.dart --dart-define=VP=cumtu.txt --dart-define=TEN=ten.txt
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:truyen_reader/translate/phrase_book.dart';
import 'package:truyen_reader/translate/quick_translator.dart';

void main() => test('dựng kho cụm từ', () {
  final q = QuickTranslator.fromGzip(File('assets/dict/zhvi.tsv.gz').readAsBytesSync());
  final b = PhraseBook.build(
    phrases: File(const String.fromEnvironment('VP')).readAsStringSync(),
    names: File(const String.fromEnvironment('TEN')).readAsStringSync(),
    simplify: q.simplify,
  );
  q.book = PhraseBook(b);
  File('assets/dict/cumtu.hdtp.gz').writeAsBytesSync(GZipCodec(level: 9).encode(b));
  // ignore: avoid_print
  print('${q.book!.length} cụm từ; ${q.translate('半个时辰后，费渡来到了山洞深处。')}');
});
