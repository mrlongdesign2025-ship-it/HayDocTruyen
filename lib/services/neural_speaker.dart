import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

import 'narration.dart';
import 'settings.dart';
import 'voices.dart';

/// Phát một tệp âm thanh; hoàn tất khi phát hết hoặc bị dừng.
abstract class AudioOut {
  Future<void> play(String path);
  Future<void> stop();
}

class DeviceAudioOut implements AudioOut {
  final _p = AudioPlayer(handleInterruptions: false);
  @override
  Future<void> play(String path) async {
    await _p.pause();
    await _p.setFilePath(path);
    await _p.play();
  }

  @override
  Future<void> stop() => _p.stop();
}

typedef _Job = ({String dir, VoicePack pack, int sid, double speed, String text, String out, SendPort reply});

/// Đọc bằng giọng đã tải, tạo âm thanh ngay trên máy trong một isolate riêng.
class NeuralSpeaker extends Speaker {
  NeuralSpeaker(this.store, this.out, this.tmp);
  final VoiceStore store;
  final AudioOut out;
  final String tmp;

  FemaleVoice voice = FemaleVoice.vais;
  double _rate = 1;
  Future<SendPort>? _worker;
  int _run = 0, _n = 0;
  final _ready = <String, Future<String>>{};

  @override
  Future<void> configure(String language, double rate) async => _rate = rate;

  String _key(String t) => '${voice.name}|$_rate|$t';

  Future<SendPort> _start() async {
    final r = ReceivePort();
    await Isolate.spawn(_loop, r.sendPort);
    return await r.first as SendPort;
  }

  Future<String> _make(String text) => _ready[_key(text)] ??= () async {
    final w = await (_worker ??= _start());
    final d = Directory(tmp);
    if (!d.existsSync()) d.createSync(recursive: true);
    final r = ReceivePort();
    final path = p.join(tmp, 'doc_${_n++}.wav');
    final _Job job = (dir: store.dir(voice.pack), pack: voice.pack, sid: voice.sid, speed: _rate * voice.pack.pace, text: readable(text), out: path, reply: r.sendPort);
    w.send(job);
    final e = await r.first;
    if (e != null) throw Exception(e);
    return path;
  }()..ignore();

  void _drop(String key) {
    _ready.remove(key)?.then((f) {
      final x = File(f);
      if (x.existsSync()) x.deleteSync();
    }).ignore();
  }

  @override
  void prepare(String text) {
    final first = pieces(text).firstOrNull;
    if (first != null) _make(first);
  }

  @override
  Future<void> speak(String text) async {
    final run = ++_run;
    final parts = pieces(text);
    for (var i = 0; i < parts.length; i++) {
      final now = _make(parts[i]);
      if (i + 1 < parts.length) _make(parts[i + 1]);
      final key = _key(parts[i]);
      final String path;
      try {
        path = await now;
      } catch (_) {
        _ready.remove(key);
        if (run != _run) return;
        rethrow;
      }
      if (run != _run) return; // đã bấm dừng: giữ lại để lúc nghe tiếp phát được ngay
      await out.play(path);
      if (run != _run) return;
      _drop(key);
    }
    // Tua nhiều lần thì phần chuẩn bị sẵn bị thừa ra.
    while (_ready.length > 6) {
      _drop(_ready.keys.first);
    }
  }

  @override
  Future<void> stop() async {
    _run++;
    await out.stop();
  }

  /// Cắt câu dài thành cụm ngắn để tiếng ra nhanh, chỉ cắt sau dấu câu.
  static List<String> pieces(String s) {
    final o = <String>[];
    var b = '';
    for (final m in RegExp(r'[^,;:.!?…]+[,;:.!?…”"’»]*\s*|[,;:.!?…”"’»]+\s*').allMatches(s)) {
      if (b.length + m[0]!.length > 110 && b.trim().length > 25) {
        o.add(b.trim());
        b = '';
      }
      b += m[0]!;
    }
    if (b.trim().isNotEmpty) o.add(b.trim());
    return o.where((x) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(x)).toList();
  }

  static const _d = ['không', 'một', 'hai', 'ba', 'bốn', 'năm', 'sáu', 'bảy', 'tám', 'chín'];

  /// Số đọc thành chữ, vì mô hình chỉ biết âm tiết.
  static String number(int n) {
    if (n >= 1000000000) return '${number(n ~/ 1000000000)} tỷ${_rest(n % 1000000000, 1000000000)}';
    if (n >= 1000000) return '${number(n ~/ 1000000)} triệu${_rest(n % 1000000, 1000000)}';
    if (n >= 1000) return '${number(n ~/ 1000)} nghìn${_rest(n % 1000, 1000)}';
    if (n >= 100) return '${_d[n ~/ 100]} trăm${_rest(n % 100, 100)}';
    if (n < 10) return _d[n];
    final c = n ~/ 10, u = n % 10;
    final tens = c == 1 ? 'mười' : '${_d[c]} mươi';
    return switch (u) { 0 => tens, 1 when c > 1 => '$tens mốt', 5 => '$tens lăm', _ => '$tens ${_d[u]}' };
  }

  static String _rest(int r, int unit) {
    if (r == 0) return '';
    if (unit == 100) return r < 10 ? ' lẻ ${_d[r]}' : ' ${number(r)}';
    if (unit == 1000 && r < 100) return ' không trăm${_rest(r, 100)}';
    return ' ${number(r)}';
  }

  static String readable(String s) => s
      .replaceAllMapped(RegExp(r'\d{1,3}(?:\.\d{3})+(?!\d)'), (m) => m[0]!.replaceAll('.', ''))
      .replaceAllMapped(RegExp(r'(\d+)(?:,(\d+))?(%?)'), (m) {
        String say(String x) => x.length > 12 || (x.length > 1 && x.startsWith('0')) ? x.split('').map((c) => _d[int.parse(c)]).join(' ') : number(int.parse(x));
        return '${say(m[1]!)}${m[2] == null ? '' : ' phẩy ${say(m[2]!)}'}${m[3]!.isEmpty ? '' : ' phần trăm'}';
      })
      .replaceAll(RegExp(r'[“”"«»‘’()\[\]*_#~]'), ' ')
      .replaceAll('…', ', ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static void _loop(SendPort hello) {
    final r = ReceivePort();
    hello.send(r.sendPort);
    so.OfflineTts? tts;
    VoicePack? loaded;
    r.listen((m) {
      final j = m as _Job;
      try {
        if (loaded != j.pack) {
          tts?.free();
          tts = null;
          loaded = null;
          so.initBindings();
          tts = so.OfflineTts(so.OfflineTtsConfig(model: _model(j.pack, j.dir)));
          loaded = j.pack;
        }
        final a = tts!.generateWithConfig(
          text: j.text,
          config: so.OfflineTtsGenerationConfig(sid: j.sid, speed: j.speed, numSteps: 5, extra: const {'lang': 'vi'}),
        );
        if (a.samples.isEmpty || !so.writeWave(filename: j.out, samples: a.samples, sampleRate: a.sampleRate)) throw Exception('không tạo được âm thanh');
        j.reply.send(null);
      } catch (e) {
        j.reply.send('$e');
      }
    });
  }

  static so.OfflineTtsModelConfig _model(VoicePack v, String dir) {
    String f(String n) => p.join(dir, n);
    return switch (v) {
      VoicePack.vais => so.OfflineTtsModelConfig(
        vits: so.OfflineTtsVitsModelConfig(model: f('vi_VN-vais1000-medium.onnx'), tokens: f('tokens.txt'), lexicon: f('lexicon-vi.txt')),
        numThreads: 2,
        debug: false,
      ),
      VoicePack.supertonic => so.OfflineTtsModelConfig(
        supertonic: so.OfflineTtsSupertonicModelConfig(
          durationPredictor: f('duration_predictor.int8.onnx'),
          textEncoder: f('text_encoder.int8.onnx'),
          vectorEstimator: f('vector_estimator.int8.onnx'),
          vocoder: f('vocoder.int8.onnx'),
          ttsJson: f('tts.json'),
          unicodeIndexer: f('unicode_indexer.bin'),
          voiceStyle: f('voice.bin'),
        ),
        numThreads: 3,
        debug: false,
      ),
    };
  }
}

/// Chọn giọng đã tải hay giọng của máy theo cài đặt và ngôn ngữ của chương.
class VoiceRouter extends Speaker {
  VoiceRouter(this.settings, this.store, this.device, this.neural);
  final Settings settings;
  final VoiceStore store;
  final DeviceSpeaker device;
  final NeuralSpeaker neural;
  late Speaker _now = device;

  @override
  Future<void> configure(String language, double rate) async {
    final f = FemaleVoice.values.asNameMap()[settings.voice];
    if (language.startsWith('vi') && f != null && store.installed(f.pack)) {
      neural.voice = f;
      _now = neural;
    } else {
      device.voice = language.startsWith('vi') && f == null && settings.voice.isNotEmpty ? settings.voice : null;
      _now = device;
    }
    await _now.configure(language, rate);
  }

  @override
  void prepare(String text) => _now.prepare(text);

  @override
  Future<void> speak(String text) async {
    try {
      await _now.speak(text);
    } catch (_) {
      if (_now != neural) rethrow;
      settings.update(() => settings.voice = '');
      throw 'Giọng này không chạy được trên máy. Đã chuyển về giọng của máy, hãy bấm nghe lại.';
    }
  }

  @override
  Future<void> stop() async {
    await neural.stop();
    await device.stop();
  }
}
