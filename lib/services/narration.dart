import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../data/db.dart';
import '../models.dart';
import 'content_service.dart';
import 'settings.dart';

abstract class Speaker {
  Future<void> configure(String language, double rate);

  /// Hoàn tất khi đọc xong hoặc bị dừng.
  Future<void> speak(String text);

  /// Báo trước câu kế tiếp để chuẩn bị, tránh khoảng lặng giữa hai câu.
  void prepare(String text) {}

  /// Lặng thêm giữa hai đoạn. Giọng của máy đã tự nghỉ nên không cần.
  Future<void> rest(double seconds) async {}
  Future<void> stop();
}

/// Một giọng tiếng Việt cài sẵn trong hệ điều hành.
class DeviceVoice {
  const DeviceVoice(this.name, this.label, {this.online = false});
  final String name, label;
  final bool online;
}

class DeviceSpeaker extends Speaker {
  final _tts = FlutterTts();
  bool _ready = false;

  /// Tên giọng của hệ điều hành; null là giọng mặc định.
  String? voice;

  /// Các giọng tiếng Việt đã cài, giọng nữ đứng trước nếu máy cho biết.
  Future<List<DeviceVoice>> voices() async {
    try {
      final all = [for (final v in await _tts.getVoices as List) Map<String, dynamic>.from(v as Map)];
      final vi = all.where((v) => '${v['locale']}'.toLowerCase().startsWith('vi') && !'${v['features']}'.contains('notInstalled')).toList();
      int rank(Map<String, dynamic> v) => '${v['gender']}' == 'female' ? 0 : 1;
      vi.sort((a, b) => rank(a) - rank(b));
      var n = 0;
      return [
        for (final v in vi)
          DeviceVoice(
            '${v['name']}',
            defaultTargetPlatform == TargetPlatform.iOS ? '${v['name']}${'${v['gender']}' == 'female' ? ' (nữ)' : ''}' : 'Giọng máy ${++n}',
            online: '${v['network_required']}' == '1' || '${v['network_required']}' == 'true',
          ),
      ];
    } catch (_) {
      return const []; // máy không có bộ đọc nào
    }
  }

  @override
  Future<void> configure(String language, double rate) async {
    if (!_ready) {
      _ready = true;
      await _tts.awaitSpeakCompletion(true);
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await _tts.setSharedInstance(true);
        await _tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, []);
      }
    }
    await _tts.setLanguage(language);
    if (voice != null) await _tts.setVoice({'name': voice!, 'locale': language});
    // Thang tốc độ của flutter_tts: 0.5 là tốc độ thường.
    await _tts.setSpeechRate((rate * 0.5).clamp(0.1, 1.0));
  }

  @override
  Future<void> speak(String text) => _tts.speak(text);
  @override
  Future<void> stop() => _tts.stop();
}

/// Nghe truyện bằng giọng đọc của máy, chạy được khi tắt màn hình.
class Narration extends ChangeNotifier {
  Narration(this.db, this.content, this.settings, this.speaker);
  final LibraryDb db;
  final ContentService content;
  final Settings settings;
  final Speaker speaker;

  Book? book;
  List<ChapterRow> chapters = const [];
  ReadMode mode = ReadMode.original;
  int chapter = 0;
  int line = 0;
  ChapterText? text;
  bool playing = false;
  bool loading = false;
  String? error;
  DateTime? sleepAt;
  bool sleepAtChapterEnd = false;

  int _run = 0; // mỗi lần dừng/chuyển tăng lên, vòng đọc cũ tự thoát
  DateTime? _since;

  bool get active => book != null;

  /// Truyện đang nghe vừa đổi tên hoặc bìa.
  void renew(Book b) {
    if (book?.id != b.id) return;
    book = b;
    notifyListeners();
  }
  bool isReading(int bookId, int chapterIndex) => book?.id == bookId && chapter == chapterIndex;

  static const _charsPerSecond = 14.0;
  Duration _time(Iterable<String> l) => Duration(
    seconds: (l.fold<int>(0, (s, x) => s + x.length) / _charsPerSecond / settings.speechRate).round(),
  );
  Duration get position => _time(text?.lines.take(line) ?? const []);
  Duration get duration => _time(text?.lines ?? const []);

  Future<void> start(Book b, List<ChapterRow> c, int index, ReadMode m, {int line = 0}) async {
    await _halt();
    book = b;
    chapters = c;
    mode = m;
    chapter = index;
    this.line = line;
    text = null;
    await play();
  }

  Future<void> play() async {
    if (book == null || playing) return;
    playing = true;
    error = null;
    final run = ++_run;
    _since = DateTime.now();
    notifyListeners();
    try {
      while (run == _run) {
        if (text == null) {
          loading = true;
          notifyListeners();
          final t = await content.load(book!, chapters[chapter], mode);
          if (run != _run) return;
          text = t;
          loading = false;
          if (line >= t.lines.length) line = 0;
          await db.saveProgress(book!.id, chapter, 0);
        }
        final t = text!;
        await speaker.configure(t.speech, settings.speechRate);
        var now = line < t.lines.length ? sentences(t.lines[line]) : const <String>[];
        if (line == 0 && run == _run) {
          if (now.isNotEmpty) speaker.prepare(now.first);
          await speaker.speak(t.title);
          if (run == _run) await speaker.rest(.6);
        }
        while (run == _run && line < t.lines.length) {
          notifyListeners();
          final after = line + 1 < t.lines.length ? sentences(t.lines[line + 1]) : const <String>[];
          for (var i = 0; i < now.length; i++) {
            if (run != _run) return;
            final next = i + 1 < now.length ? now[i + 1] : after.firstOrNull;
            final done = speaker.speak(now[i]);
            if (next != null) speaker.prepare(next);
            await done;
          }
          now = after;
          if (run != _run) return;
          await speaker.rest(.25);
          if (run != _run) return;
          line++;
          if (sleepAt != null && DateTime.now().isAfter(sleepAt!)) return await pause();
        }
        if (run != _run) return;
        await db.logReading(chapters: 1);
        if (sleepAtChapterEnd || chapter + 1 >= chapters.length) {
          line = 0;
          return await pause();
        }
        chapter++;
        line = 0;
        text = null;
      }
    } catch (e) {
      if (run != _run) return;
      error = '$e';
      await pause();
    }
  }

  /// Chia đoạn dài thành câu ngắn để dừng nhanh và không vượt giới hạn của máy đọc.
  static List<String> sentences(String s) {
    final out = <String>[];
    var b = '';
    for (final m in RegExp(r'[^.!?…。！？]+[.!?…。！？”"’»]*\s*').allMatches(s)) {
      if (b.isNotEmpty && b.length + m[0]!.length > 280) {
        out.add(b.trim());
        b = '';
      }
      b += m[0]!;
      while (b.length > 1500) {
        out.add(b.substring(0, 1500));
        b = b.substring(1500);
      }
    }
    if (b.trim().isNotEmpty) out.add(b.trim());
    return out.where((x) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(x)).toList();
  }

  Future<void> _halt() async {
    _run++;
    final from = _since;
    _since = null;
    playing = false;
    loading = false;
    if (from != null) {
      final s = DateTime.now().difference(from).inSeconds;
      if (s > 0) await db.logReading(seconds: s);
    }
    await speaker.stop();
  }

  Future<void> pause() async {
    await _halt();
    if (sleepAt != null && DateTime.now().isAfter(sleepAt!)) sleepAt = null;
    sleepAtChapterEnd = false;
    notifyListeners();
  }

  Future<void> toggle() => playing ? pause() : play();

  Future<void> stop() async {
    await _halt();
    book = null;
    text = null;
    error = null;
    sleepAt = null;
    notifyListeners();
  }

  Future<void> _jump(VoidCallback change) async {
    final was = playing;
    await _halt();
    change();
    notifyListeners();
    if (was) await play();
  }

  Future<void> goChapter(int i) async {
    if (i < 0 || i >= chapters.length) return;
    await _jump(() {
      chapter = i;
      line = 0;
      text = null;
    });
    if (text == null && !playing) await play();
  }

  Future<void> goLine(int i) => _jump(() => line = i.clamp(0, (text?.lines.length ?? 1) - 1));

  Future<void> seekFraction(double f) {
    final l = text?.lines ?? const <String>[];
    final total = l.fold<int>(0, (s, x) => s + x.length);
    var sum = 0, i = 0;
    while (i < l.length - 1 && sum + l[i].length <= total * f) {
      sum += l[i++].length;
    }
    return goLine(i);
  }

  Future<void> skip(int seconds) {
    final d = duration.inSeconds;
    if (d == 0) return Future.value();
    final target = position.inSeconds + seconds;
    var i = line;
    // Đoạn văn là đơn vị nhỏ nhất: luôn dịch ít nhất một đoạn.
    if (seconds > 0) {
      do {
        i++;
      } while (i < text!.lines.length - 1 && _time(text!.lines.take(i)).inSeconds < target);
    } else {
      do {
        i--;
      } while (i > 0 && _time(text!.lines.take(i)).inSeconds > target);
    }
    return goLine(i);
  }

  Future<void> setRate(double r) => _jump(() => settings.update(() => settings.speechRate = r));

  Future<void> setFeeling(bool v) => _jump(() => settings.update(() => settings.feeling = v));

  /// Đổi giọng: đang nghe thì đọc tiếp bằng giọng mới, không thì đọc thử một câu.
  Future<void> setVoice(String id, {bool sample = true}) async {
    if (playing) return _jump(() => settings.update(() => settings.voice = id));
    await speaker.stop();
    settings.update(() => settings.voice = id);
    if (!sample) return;
    try {
      await speaker.configure('vi-VN', settings.speechRate);
      await speaker.speak('Đêm xuống, gió khẽ lay ngoài hiên. Nàng mỉm cười, nhẹ nhàng nói: “Để ta kể cho ngươi nghe một câu chuyện.”');
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  void setSleep(Duration? d, {bool chapterEnd = false}) {
    sleepAt = d == null ? null : DateTime.now().add(d);
    sleepAtChapterEnd = chapterEnd;
    notifyListeners();
  }
}

/// Nối phần nghe với màn hình khoá, tai nghe và thông báo của hệ điều hành.
class NarrationHandler extends BaseAudioHandler {
  NarrationHandler(this.n) {
    n.addListener(_sync);
  }
  final Narration n;

  static Future<void> attach(Narration n) async {
    await AudioService.init(
      builder: () => NarrationHandler(n),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'io.reader.truyen_reader.audio',
        androidNotificationChannelName: 'Nghe truyện',
        androidNotificationOngoing: true,
        androidNotificationIcon: 'drawable/ic_stat_book',
      ),
    );
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    session.becomingNoisyEventStream.listen((_) => n.pause());
    session.interruptionEventStream.listen((e) {
      if (e.begin && e.type != AudioInterruptionType.duck && n.playing) n.pause();
    });
    n.addListener(() {
      if (n.playing) session.setActive(true);
    });
  }

  void _sync() {
    final b = n.book;
    if (b != null) {
      mediaItem.add(
        MediaItem(
          id: '${b.id}/${n.chapter}',
          title: n.text?.title ?? n.chapters[n.chapter].title,
          album: b.ownTitle ?? b.title,
          artist: b.author,
          duration: n.duration,
          artUri: b.coverPath == null ? null : Uri.file(b.coverPath!),
        ),
      );
    }
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          n.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        processingState: b == null
            ? AudioProcessingState.idle
            : (n.loading ? AudioProcessingState.loading : AudioProcessingState.ready),
        playing: n.playing,
        updatePosition: n.position,
      ),
    );
  }

  @override
  Future<void> play() => n.play();
  @override
  Future<void> pause() => n.pause();
  @override
  Future<void> stop() async {
    await n.stop();
    await super.stop();
  }

  @override
  Future<void> skipToNext() => n.goChapter(n.chapter + 1);
  @override
  Future<void> skipToPrevious() => n.goChapter(n.chapter - 1);
}
