import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Một tệp cần tải của bộ giọng; mã băm để chắc chắn tải đúng và đủ.
class VoiceFile {
  const VoiceFile(this.name, this.size, this.sha256, [this.from = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models']);
  final String name, sha256, from;
  final int size;
  Uri get url => Uri.parse('$from/$name');
}

const _korva = 'https://raw.githubusercontent.com/mrlongdesign2025-ship-it/HayDocTruyen/63c17825d7d6c6712ae9affdab6f675c2cf3e952';

/// Bộ giọng nữ phát hành công khai, tải một lần rồi đọc không cần mạng.
enum VoicePack {
  korva(
    'Giọng Hà Nội',
    'Hai giọng nữ miền Bắc, trẻ và rõ chữ, biết ngắt nghỉ lấy hơi.',
    'KorvaTTS, Apache 2.0',
    1.25,
    [
      VoiceFile('duration_predictor.int8.onnx', 2632164, '0029af700af3baf018d494145de84fda42e2850358916c4f8d7d793e0f0ba19e', _korva),
      VoiceFile('text_encoder.int8.onnx', 15655979, '810f74f7d747ec00a671ddab3a05df8d4623c27814a2d6b3a56059dbfd21753f', _korva),
      VoiceFile('vector_estimator.int8.onnx', 65914298, '7c65afa7953fe1568fac48f4ce53445962ed6f1821fa385688062b47aa772336', _korva),
      VoiceFile('vocoder.int8.onnx', 25821681, '5552f0ac409ccd5927b86fda5dc1915f71f1f6f9aa9e069b5df1dcfc8cdc3939', _korva),
      VoiceFile('tts.json', 8493, 'd9b6bd2844a45ecccfd521b2defeaf74d45ea23e8cc099b980c1e0198c7f2365', _korva),
      VoiceFile('unicode_indexer.bin', 262144, '8402ca48e5189a8950138580b0fff64db6f072f24ac07cd54ba8b2fbb9883b30', _korva),
      VoiceFile('voice.bin', 103472, 'fea8ffed16748bac00624b534eb3f45692bec2960936bbc55f2a4b1288a11c44', _korva),
    ],
  ),
  supertonic(
    'Supertonic 3 (bộ cũ)',
    'Năm giọng của bản trước. Có thể xoá sau khi đã tải Giọng Hà Nội.',
    'Supertone, OpenRAIL-M',
    1.35,
    [VoiceFile('sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2', 128774318, '82fa96f91c4ef8abaae3a14a3f4153facf88bed821d1f7331cec2700f432c427')],
  ),
  vais(
    'Giọng Việt VAIS',
    'Một giọng nữ. Nhẹ hơn nhưng có tiếng đọc chưa rõ, dành cho máy đời cũ.',
    'VAIS-1000, CC BY 4.0',
    .8,
    [
      VoiceFile('vits-piper-vi_VN-vais1000-medium-int8.tar.bz2', 21574925, '60e8b82a27cfb9bfa527f5789f0879d02ec73a7397659973b937c823c326d5dd'),
      VoiceFile('lexicon-vi.txt', 403469, 'c9ba2697952d3bc68d3edb4faa83e6ba93d1d7ec799ee18db1c7b89d4163cddb'),
    ],
  );

  const VoicePack(this.label, this.note, this.license, this.pace, this.files);
  final String label, note, license;

  /// Hệ số để mọi giọng ở tốc độ 1x đọc nhanh như nhau.
  final double pace;
  final List<VoiceFile> files;
  int get size => files.fold(0, (s, f) => s + f.size);
}

/// Các giọng nữ trong từng bộ. [sid] là số thứ tự người đọc trong mô hình.
enum FemaleVoice {
  khanhVy('Khánh Vy', VoicePack.korva, 0, note: 'Trẻ, trong và nhẹ nhàng', breath: 'khanh_vy'),
  phuongLinh('Phương Linh', VoicePack.korva, 1, note: 'Ấm, rõ chữ', breath: 'phuong_linh'),
  vais('Nữ VAIS', VoicePack.vais, 0),
  f1('Nữ F1', VoicePack.supertonic, 0),
  f2('Nữ F2', VoicePack.supertonic, 1),
  f3('Nữ F3', VoicePack.supertonic, 2),
  f4('Nữ F4', VoicePack.supertonic, 3),
  f5('Nữ F5', VoicePack.supertonic, 4);

  const FemaleVoice(this.label, this.pack, this.sid, {this.note, this.breath});
  final String label;
  final String? note;

  /// Tiếng lấy hơi thật của người đọc, trong assets/voice.
  final String? breath;
  final VoicePack pack;
  final int sid;
}

/// Tải, cài và xoá các bộ giọng.
class VoiceStore extends ChangeNotifier {
  VoiceStore(this.root, {http.Client? client}) : _client = client ?? http.Client();
  final String root;
  final http.Client _client;

  final _progress = <VoicePack, double>{};
  final _errors = <VoicePack, String>{};
  final _cancelled = <VoicePack>{};

  String dir(VoicePack v) => p.join(root, v.name);
  bool installed(VoicePack v) => File(p.join(dir(v), 'ok')).existsSync();

  /// Các bộ nên đưa ra cho người dùng; bộ cũ chỉ hiện khi còn trên máy.
  Iterable<VoicePack> get offered => VoicePack.values.where((v) => v != VoicePack.supertonic || installed(v) || _progress.containsKey(v));
  bool get any => VoicePack.values.any(installed);

  /// null: không tải; từ 0 tới 1: đang tải; 1: đang giải nén.
  double? progress(VoicePack v) => _progress[v];
  String? error(VoicePack v) => _errors[v];

  Future<bool> install(VoicePack v) async {
    if (_progress.containsKey(v)) return false;
    _errors.remove(v);
    _cancelled.remove(v);
    _progress[v] = 0;
    notifyListeners();
    final part = '${dir(v)}.tai';
    try {
      await Directory(part).create(recursive: true);
      var before = 0;
      for (final f in v.files) {
        await _download(v, f, File(p.join(part, f.name)), before);
        before += f.size;
      }
      _progress[v] = 1;
      notifyListeners();
      final files = [for (final f in v.files) (p.join(part, f.name), f.sha256)];
      final to = dir(v);
      await Isolate.run(() => unpack(files, to));
      await Directory(part).delete(recursive: true);
      return true;
    } on _Cancelled {
      return false; // phần đã tải được giữ lại để lần sau tải tiếp
    } on FormatException catch (e) {
      await Directory(part).delete(recursive: true);
      _errors[v] = e.message;
      return false;
    } on FileSystemException {
      _errors[v] = 'Không ghi được vào máy. Kiểm tra dung lượng trống rồi thử lại.';
      return false;
    } catch (_) {
      _errors[v] = 'Mất kết nối khi tải. Bấm Tải về để tải tiếp.';
      return false;
    } finally {
      _progress.remove(v);
      notifyListeners();
    }
  }

  void cancel(VoicePack v) => _cancelled.add(v);

  Future<void> remove(VoicePack v) async {
    final d = Directory(dir(v));
    if (d.existsSync()) await d.delete(recursive: true);
    notifyListeners();
  }

  Future<void> _download(VoicePack v, VoiceFile f, File to, int before) async {
    var have = to.existsSync() ? to.lengthSync() : 0;
    if (have == f.size) return;
    if (have > f.size) have = 0;
    final q = http.Request('GET', f.url);
    if (have > 0) q.headers['Range'] = 'bytes=$have-';
    final r = await _client.send(q).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200 && r.statusCode != 206) throw http.ClientException('HTTP ${r.statusCode}');
    if (r.statusCode == 200) have = 0;
    final out = to.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    var shown = 0.0;
    try {
      await for (final chunk in r.stream.timeout(const Duration(seconds: 40))) {
        if (_cancelled.contains(v)) throw _Cancelled();
        out.add(chunk);
        have += chunk.length;
        final now = ((before + have) / v.size).clamp(0.0, .99);
        if (now - shown > .005) {
          _progress[v] = shown = now;
          notifyListeners();
          await out.flush();
        }
      }
    } finally {
      await out.close();
    }
    if (have != f.size) throw http.ClientException('Tải thiếu');
  }

  /// Kiểm tra mã băm rồi giải nén vào [to]. Chạy trong isolate riêng.
  static Future<void> unpack(List<(String, String)> files, String to) async {
    final tmp = Directory('$to.moi');
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    tmp.createSync(recursive: true);
    for (final (path, hash) in files) {
      final sum = await sha256.bind(File(path).openRead()).first;
      if ('$sum' != hash) throw const FormatException('Tệp giọng tải về bị hỏng. Hãy tải lại.');
    }
    for (final (path, _) in files) {
      if (!path.endsWith('.tar.bz2')) {
        File(path).copySync(p.join(tmp.path, p.basename(path)));
        continue;
      }
      final tar = '$path.tar';
      final i = InputFileStream(path), o = OutputFileStream(tar);
      BZip2Decoder().decodeStream(i, o);
      await i.close();
      await o.close();
      final t = InputFileStream(tar);
      for (final f in TarDecoder().decodeStream(t).files) {
        // Chỉ lấy tệp của mô hình, bỏ dữ liệu phát âm của các ngôn ngữ khác.
        if (!f.isFile || f.name.contains('espeak-ng-data')) continue;
        final w = OutputFileStream(p.join(tmp.path, p.basename(f.name)));
        f.writeContent(w);
        await w.close();
      }
      await t.close();
      File(tar).deleteSync();
    }
    File(p.join(tmp.path, 'ok')).writeAsStringSync('1');
    final d = Directory(to);
    if (d.existsSync()) d.deleteSync(recursive: true);
    tmp.renameSync(to);
  }
}

class _Cancelled implements Exception {}
