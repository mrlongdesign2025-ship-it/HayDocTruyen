import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

import 'narration.dart';
import 'prosody.dart';
import 'settings.dart';
import 'voices.dart';

/// Phát một tệp âm thanh; hoàn tất khi phát hết hoặc bị dừng.
abstract class AudioOut {
  Future<void> play(String path, double speed);
  Future<void> stop();
}

class DeviceAudioOut implements AudioOut {
  final _p = AudioPlayer(handleInterruptions: false);
  @override
  Future<void> play(String path, double speed) async {
    await _p.pause();
    await _p.setFilePath(path);
    if (_p.speed != speed) await _p.setSpeed(speed);
    await _p.play();
  }

  @override
  Future<void> stop() => _p.stop();
}

typedef _Job = ({String dir, VoicePack pack, int sid, double speed, String text, double pause, double gain, Float32List? breath, String out, SendPort reply});

/// Đọc bằng giọng đã tải, tạo âm thanh ngay trên máy trong một isolate riêng.
class NeuralSpeaker extends Speaker {
  NeuralSpeaker(this.store, this.out, this.tmp, {this.asset});
  final VoiceStore store;
  final AudioOut out;
  final String tmp;

  /// Đọc một tệp trong assets, để lấy tiếng thở của người đọc.
  final Future<ByteData> Function(String path)? asset;
  bool feeling = true;
  final _breaths = <FemaleVoice, Future<Float32List?>>{};

  FemaleVoice voice = FemaleVoice.vais;
  double _rate = 1;
  Future<SendPort>? _worker;
  int _run = 0, _n = 0;
  final _ready = <(FemaleVoice, Phrase), Future<String>>{};

  @override
  Future<void> configure(String language, double rate) async => _rate = rate;

  (FemaleVoice, Phrase) _key(Phrase p) => (voice, p);
  List<Phrase> _phrases(String t) => Prosody.phrases(t, feeling: feeling);

  /// Tệp WAV 16 bit một kênh, phần đầu dài 44 byte.
  Future<Float32List?> _breath(FemaleVoice v) => _breaths[v] ??= () async {
    if (v.breath == null || asset == null) return null;
    final d = await asset!('assets/voice/${v.breath}.wav');
    return Float32List.fromList([for (var i = 44; i + 1 < d.lengthInBytes; i += 2) d.getInt16(i, Endian.little) / 32768]);
  }();

  Future<SendPort> _start() async {
    final r = ReceivePort();
    await Isolate.spawn(_loop, r.sendPort);
    return await r.first as SendPort;
  }

  Future<String> _make(Phrase x) => _ready[_key(x)] ??= () async {
    final voice = this.voice;
    final w = await (_worker ??= _start());
    final d = Directory(tmp);
    if (!d.existsSync()) d.createSync(recursive: true);
    final r = ReceivePort();
    final path = p.join(tmp, 'doc_${_n++}.wav');
    final _Job job = (dir: store.dir(voice.pack), pack: voice.pack, sid: voice.sid, speed: voice.pack.pace * x.speed, text: readable(x.text), pause: x.pause, gain: x.gain, breath: x.breath ? await _breath(voice) : null, out: path, reply: r.sendPort);
    w.send(job);
    final e = await r.first;
    if (e != null) throw Exception(e);
    return path;
  }()..ignore();

  void _drop((FemaleVoice, Phrase) key) {
    _ready.remove(key)?.then((f) {
      final x = File(f);
      if (x.existsSync()) x.deleteSync();
    }).ignore();
  }

  @override
  void prepare(String text) {
    final first = _phrases(text).firstOrNull;
    if (first != null) _make(first);
  }

  @override
  Future<void> speak(String text) async {
    final run = ++_run;
    final parts = _phrases(text);
    for (var i = 0; i < parts.length; i++) {
      final now = _make(parts[i]);
      for (final x in parts.skip(i + 1).take(2)) {
        _make(x);
      }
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
      // Tạo tiếng ở nhịp đọc rõ nhất rồi mới chỉnh nhanh chậm lúc phát:
      // ép mô hình đọc chậm làm nó nuốt chữ.
      await out.play(path, _rate);
      if (run != _run) return;
      _drop(key);
    }
    // Tua nhiều lần thì phần chuẩn bị sẵn bị thừa ra.
    while (_ready.length > 8) {
      _drop(_ready.keys.first);
    }
  }

  @override
  Future<void> rest(double seconds) => Future<void>.delayed(Duration(milliseconds: (seconds * 1000 / _rate).round()));

  @override
  Future<void> stop() async {
    _run++;
    await out.stop();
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
      .replaceAll(RegExp(r'(…|\.\.+)\s*$'), '.')
      .replaceAll(RegExp(r'…|\.\.+'), ', ')
      .replaceAllMapped(RegExp(r'(?<!\p{L})\p{Lu}{2,}(?!\p{L})', unicode: true), (m) => m[0]!.toLowerCase())
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static void _loop(SendPort hello) {
    final r = ReceivePort();
    hello.send(r.sendPort);
    so.OfflineTts? tts;
    VoicePack? loaded;
    var steps = 8, load = 0.0;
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
          steps = j.pack == VoicePack.korva ? 8 : 5;
          load = 0;
        }
        final w = Stopwatch()..start();
        final a = tts!.generateWithConfig(
          text: j.text,
          config: so.OfflineTtsGenerationConfig(sid: j.sid, speed: j.speed, numSteps: steps, extra: const {'lang': 'vi'}),
        );
        if (a.samples.isEmpty) throw Exception('không tạo được âm thanh');
        // Máy yếu không kịp tạo tiếng thì bớt bước để khỏi đứt quãng.
        final now = w.elapsedMilliseconds / 1000 / (a.samples.length / a.sampleRate);
        load = load == 0 ? now : load * .7 + now * .3;
        if (load > .85 && steps > 6) {
          steps--;
          load = 0;
        }
        final s = Prosody.polish(a.samples, a.sampleRate, pause: j.pause, gain: j.gain, breath: j.breath);
        if (!so.writeWave(filename: j.out, samples: s, sampleRate: a.sampleRate)) throw Exception('không ghi được âm thanh');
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
      VoicePack.supertonic || VoicePack.korva => so.OfflineTtsModelConfig(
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
      neural
        ..voice = f
        ..feeling = settings.feeling;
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
  Future<void> rest(double seconds) => _now.rest(seconds);

  @override
  Future<void> stop() async {
    await neural.stop();
    await device.stop();
  }
}
