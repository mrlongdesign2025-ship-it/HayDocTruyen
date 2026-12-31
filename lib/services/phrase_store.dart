import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../translate/phrase_book.dart';
import '../translate/quick_translator.dart';

const _source = 'https://raw.githubusercontent.com/duongden/script-vietphrase-translator/aaf3aa6455e9c097c614e50823263aa57596557b';

// Hàm ngoài lớp: việc chạy ở luồng riêng không được kéo theo kết nối mạng của kho.
Future<Uint8List> _unzip(Uint8List z) => Isolate.run(() => Uint8List.fromList(gzip.decode(z)));
Future<Uint8List> _read(String path) => Isolate.run(() => File(path).readAsBytesSync());
Future<Uint8List> _pack(String phrases, String names, Map<String, String> simp) =>
    Isolate.run(() => PhraseBook.build(phrases: phrases, names: names, simplify: (s) => s.split('').map((c) => simp[c] ?? c).join()));

/// Kho cụm từ VietPhrase cho Dịch nhanh: có sẵn trong app, tải về, hoặc nhập từ tệp.
class PhraseStore extends ChangeNotifier {
  PhraseStore(this.path, {http.Client? client, this.bundled, this.files = published}) : _client = client ?? http.Client();

  /// Tệp trên máy giữ kho cụm từ đã dựng.
  final String path;
  final http.Client _client;

  /// Kho đóng kèm app; null nếu bản cài không có.
  final Future<ByteData?> Function()? bundled;

  /// Hai tệp công khai: cụm từ và tên riêng (địa chỉ, dung lượng, sha256).
  final List<(String, int, String)> files;
  static const published = [
    ('$_source/Vietphrase.txt', 24490522, 'ac56abb627c02a389cd09249e2345f2ee583dc3336acf75d7d8e1eeae10e1b39'),
    ('$_source/Names.txt', 5012946, 'f57277b337737f080ea701c2b87c44a9e817c59098fec29cb0911701d8c5f21a'),
  ];

  QuickTranslator? _quick;
  double? progress;
  String? error;

  int get count => _quick?.book?.length ?? 0;
  bool get ready => count > 0;

  /// Tệp người dùng tự tải hoặc nhập được ưu tiên hơn kho đóng kèm.
  bool get own => File(path).existsSync();

  Future<void> attach(QuickTranslator q) async {
    _quick = q;
    if (own) {
      try {
        return _use(await _read(path));
      } catch (e) {
        debugPrint('Từ điển trên máy bị hỏng, bỏ qua: $e');
        await File(path).delete().catchError((_) => File(path));
      }
    }
    await _useBundled();
  }

  Future<void> _useBundled() async {
    final b = await bundled?.call();
    if (b == null) {
      _quick?.book = null;
      return notifyListeners();
    }
    _use(await _unzip(Uint8List.sublistView(b)));
  }

  void _use(Uint8List b) {
    _quick?.book = PhraseBook(b);
    notifyListeners();
  }

  Future<bool> download() => _job(() async {
    final total = files.fold(0, (n, f) => n + f.$2);
    var done = 0;
    final text = <String>[];
    for (final (url, size, sum) in files) {
      final r = await _client.send(http.Request('GET', Uri.parse(url))).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw http.ClientException('HTTP ${r.statusCode}');
      final b = BytesBuilder(copy: false);
      await for (final c in r.stream.timeout(const Duration(seconds: 30))) {
        b.add(c);
        final p = (done + b.length) / total;
        if (p - (progress ?? 0) > .01) {
          progress = p.clamp(0, .99);
          notifyListeners();
        }
      }
      final bytes = b.takeBytes();
      if (sha256.convert(bytes).toString() != sum) throw const FormatException('Tệp tải về không đúng. Thử lại sau.');
      done += size;
      text.add(utf8.decode(bytes));
    }
    await _build(text[0], text[1]);
  });

  /// Nhập từ tệp: "chữ Hán=nghĩa" (VietPhrase.txt) hoặc kho đã dựng (.hdtp, .gz).
  Future<bool> import(Uint8List bytes) => _job(() async {
    var b = bytes;
    if (b.length > 2 && b[0] == 0x1f && b[1] == 0x8b) b = await _unzip(b);
    if (b.length > 12 && ascii.decode(b.sublist(0, 4), allowInvalid: true) == 'HDTP') return _save(b);
    final wide = b.length > 2 && b[0] == 0xff && b[1] == 0xfe;
    final text = wide ? String.fromCharCodes([for (var i = 2; i + 1 < b.length; i += 2) b[i] | b[i + 1] << 8]) : utf8.decode(b, allowMalformed: true);
    await _build(text, '');
  });

  Future<void> remove() async {
    if (own) await File(path).delete();
    await _useBundled();
  }

  Future<void> _build(String phrases, String names) async {
    progress = 1;
    notifyListeners();
    final q = _quick ??= await QuickTranslator.load();
    final b = await _pack(phrases, names, q.simplified);
    if (PhraseBook(b).length < 50) throw const FormatException('Tệp không phải từ điển dạng "chữ Hán=nghĩa".');
    await _save(b);
  }

  Future<void> _save(Uint8List b) async {
    PhraseBook(b);
    await File(path).parent.create(recursive: true);
    final t = File('$path.tam');
    await t.writeAsBytes(b, flush: true);
    await t.rename(path);
    _use(b);
  }

  Future<bool> _job(Future<void> Function() run) async {
    if (progress != null) return false;
    error = null;
    progress = 0;
    notifyListeners();
    try {
      await run();
      return true;
    } on FormatException catch (e) {
      error = e.message;
    } on FileSystemException {
      error = 'Không ghi được vào máy. Kiểm tra dung lượng trống rồi thử lại.';
    } on ArgumentError catch (e) {
      debugPrint('$e');
      error = 'App không nạp được từ điển này.';
    } catch (_) {
      error = 'Mất kết nối khi tải. Bấm Tải để thử lại.';
    } finally {
      progress = null;
      notifyListeners();
    }
    return false;
  }
}
