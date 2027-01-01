import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../models.dart';

/// Gửi truyện giữa hai máy cùng mạng Wi-Fi.
///
/// Máy nhận mở một máy chủ HTTP nhỏ trong lúc màn "Nhận truyện" đang hiện. Máy gửi dò các
/// địa chỉ trong mạng để tìm, xin phép, rồi đẩy từng truyện sang. Không qua máy chủ nào ngoài
/// mạng. Dò từng địa chỉ thay vì phát quảng bá vì iPad đòi giấy phép riêng của Apple cho việc đó.
abstract final class Share {
  static const port = 45871;

  /// Trang web mở trong trình duyệt không gửi được tiêu đề này sang máy khác nếu chưa được phép.
  static const header = 'x-haydoctruyen', token = 'x-hdt-token';

  static const _maxLine = 32 << 20, _maxBook = 2 << 30;

  /// Chỉ gửi trong mạng nhà: dữ liệu không mã hoá nên không cho đi ra internet.
  static bool isLocal(String host) {
    final a = InternetAddress.tryParse(host);
    if (a == null || a.type != InternetAddressType.IPv4) return false;
    final [x, y, _, _] = a.rawAddress;
    return x == 10 || x == 127 || x == 192 && y == 168 || x == 172 && y >= 16 && y < 32 || x == 169 && y == 254 || x == 100 && y >= 64 && y < 128;
  }

  /// Mạng di động và VPN: máy khác trong nhà không ở đó.
  static final _notWifi = RegExp(r'^(?:rmnet|ccmni|pdp_ip|v4-|clat|tun|utun|ipsec|ppp|dummy|lo)', caseSensitive: false);

  /// Địa chỉ của máy này trong mạng nhà.
  static Future<List<String>> addresses() async {
    try {
      return [
        for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
          if (!_notWifi.hasMatch(i.name))
            for (final a in i.addresses)
              if (!a.isLoopback && isLocal(a.address)) a.address,
      ];
    } on SocketException {
      return const [];
    }
  }

  static HttpClient client() => HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(milliseconds: 900);

  /// Gói truyện thành từng dòng JSON rồi nén: dòng đầu là thông tin, mỗi chương một dòng.
  static Stream<List<int>> pack(SharedBook b, Stream<SharedText> texts, {void Function(int sent)? onText}) {
    Stream<List<int>> lines() async* {
      yield utf8.encode('${jsonEncode(b)}\n');
      var n = 0;
      await for (final t in texts) {
        yield utf8.encode('${jsonEncode(t)}\n');
        n++;
        onText?.call(n);
      }
      yield utf8.encode('{"end":$n}\n');
    }

    return lines().transform(gzip.encoder);
  }

  static Stream<String> _lines(Stream<List<int>> bytes) async* {
    final line = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in bytes) {
      if ((total += chunk.length) > _maxBook) throw const FormatException('gói quá lớn');
      var from = 0;
      for (var at = chunk.indexOf(10); at >= 0; at = chunk.indexOf(10, from)) {
        line.add(chunk.sublist(from, at));
        yield utf8.decode(line.takeBytes());
        from = at + 1;
      }
      line.add(chunk.sublist(from));
      if (line.length > _maxLine) throw const FormatException('chương quá dài');
    }
    if (line.isNotEmpty) throw const FormatException('gói bị cắt ngang');
  }

  /// Đọc gói đã lưu ra tệp rồi ghi vào tủ truyện.
  static Future<SharedResult> unpack(LibraryDb db, File f, {Future<void> Function(SharedBook b)? before}) async {
    final lines = StreamIterator(_lines(f.openRead().transform(gzip.decoder)));
    try {
      if (!await lines.moveNext()) throw const FormatException('gói trống');
      final head = jsonDecode(lines.current);
      if (head is Map && head['v'] is int && (head['v'] as int) > SharedBook.version) throw const ShareException('Máy gửi dùng bản app mới hơn. Hãy cập nhật app trên máy nhận.');
      final b = SharedBook.fromJson(head);
      await before?.call(b);
      Stream<SharedText> texts() async* {
        var n = 0;
        while (await lines.moveNext()) {
          final j = jsonDecode(lines.current);
          if (j is Map) {
            if (j['end'] != n) break;
            return;
          }
          n++;
          yield SharedText.fromJson(j);
        }
        throw const FormatException('gói thiếu phần cuối');
      }

      return await db.importShared(b, texts());
    } finally {
      await lines.cancel();
    }
  }
}

class ShareException implements Exception {
  final String message;
  const ShareException(this.message);
  @override
  String toString() => message;
}

/// Lời xin gửi đang chờ máy nhận trả lời.
class ShareOffer {
  const ShareOffer({required this.id, required this.from, required this.code, required this.books});
  final String id, from;

  /// Bốn số hiện trên cả hai máy để biết đúng là máy của mình.
  final String code;
  final List<({String title, int chapters})> books;

  Map<String, Object?> toJson() => {
    'id': id,
    'from': from,
    'code': code,
    'books': [for (final b in books) [b.title, b.chapters]],
  };

  factory ShareOffer.fromJson(Object? j) {
    if (j case {'id': final String id, 'from': final String from, 'code': final String code, 'books': final List<Object?> books} when books.isNotEmpty && books.length <= 500 && RegExp(r'^\d{4}$').hasMatch(code)) {
      String cut(String s) => s.length > 120 ? '${s.substring(0, 120)}…' : s;
      return ShareOffer(
        id: id,
        from: cut(from),
        code: code,
        books: [
          for (final b in books)
            switch (b) {
              [final String t, final int n] => (title: cut(t), chapters: n),
              _ => throw const FormatException('lời mời sai định dạng'),
            },
        ],
      );
    }
    throw const FormatException('lời mời sai định dạng');
  }
}

enum ReceivePhase { starting, waiting, asking, receiving, done }

/// Phía nhận: chạy khi màn "Nhận truyện" đang mở.
class ShareReceiver extends ChangeNotifier {
  ShareReceiver(this.db, {required this.name, this.before, this.onSaved, this.port = Share.port, this.patience = const Duration(seconds: 60)});
  final LibraryDb db;
  String name;

  /// Gọi trước và sau khi ghi một truyện vào tủ.
  final Future<void> Function(SharedBook b)? before;
  final void Function(SharedResult r)? onSaved;
  final int port;

  /// Máy gửi im lặng quá lâu thì coi như đã mất kết nối.
  final Duration patience;

  ReceivePhase phase = ReceivePhase.starting;
  ShareOffer? offer;

  /// Địa chỉ để nhập tay trên máy gửi khi không tự tìm thấy.
  List<String> addresses = const [];
  final saved = <({String title, SharedResult result})>[];
  int bytes = 0;
  bool saving = false;
  String? error;

  HttpServer? _server;
  Completer<bool>? _answer;
  String? _token, _peer;
  Timer? _quiet;
  bool _closed = false;
  int get boundPort => _server?.port ?? port;

  Future<void> start() async {
    // Vừa đóng rồi mở lại màn này thì cổng cũ có thể chưa kịp nhả: thử lại trước khi đổi cổng,
    // vì máy gửi chỉ tự tìm thấy ở cổng mặc định.
    for (var n = 0; _server == null; n++) {
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, port == 0 ? 0 : port + max(0, n - 3));
      } on SocketException {
        if (n < 3) await Future<void>.delayed(const Duration(milliseconds: 250));
        if (port != 0 && n < 6 && !_closed) continue;
        error = 'Không mở được cổng nhận truyện. Hãy đóng app rồi mở lại.';
        _tell();
        return;
      }
    }
    if (_closed) {
      await _server!.close(force: true); // màn hình đã đóng trong lúc mở cổng
      return;
    }
    _server!.listen((r) => _serve(r).ignore());
    phase = ReceivePhase.waiting;
    await refreshAddress();
  }

  Future<void> refreshAddress() async {
    final extra = boundPort == Share.port ? '' : ':$boundPort';
    addresses = [for (final a in await Share.addresses()) '$a$extra'];
    _tell();
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _quiet?.cancel();
    if (_answer?.isCompleted == false) _answer!.complete(false);
    _server?.close(force: true).ignore();
    super.dispose();
  }

  /// Người dùng trả lời lời xin gửi.
  void answer(bool yes) {
    if (_answer?.isCompleted == false) _answer!.complete(yes);
  }

  /// Xong một lượt, chờ máy khác gửi tiếp.
  void again() {
    saved.clear();
    error = null;
    offer = null;
    phase = ReceivePhase.waiting;
    _tell();
  }

  Future<void> _serve(HttpRequest r) async {
    final from = r.connectionInfo?.remoteAddress.address;
    Future<void> reply(int status, Map<String, Object?> body) async {
      r.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await r.response.close();
    }

    try {
      if (r.headers.value(Share.header) == null) return await reply(403, const {});
      switch ((r.method, r.uri.path)) {
        case ('GET', '/hdt'):
          return await reply(200, {'app': 'haydoctruyen', 'v': SharedBook.version, 'name': name});
        case ('POST', '/hdt/offer'):
          return await _ask(r, from, reply);
        case ('POST', '/hdt/cancel'):
          if (_answer?.isCompleted == false && from == _peer) _answer!.complete(false);
          if (_token != null && r.headers.value(Share.token) == _token) _end('Máy gửi đã dừng.');
          return await reply(200, const {});
        case ('POST', '/hdt/book' || '/hdt/done') when _token == null || from != _peer || r.headers.value(Share.token) != _token:
          return await reply(403, const {'error': 'Lượt gửi này đã kết thúc.'});
        case ('POST', '/hdt/book'):
          return await _take(r, reply);
        case ('POST', '/hdt/done'):
          _end(null);
          return await reply(200, const {});
        default:
          return await reply(404, const {});
      }
    } catch (e) {
      debugPrint('Nhận truyện: $e');
      try {
        await reply(400, const {'error': 'Máy nhận không đọc được yêu cầu.'});
      } catch (_) {
        // Máy gửi đã ngắt.
      }
    }
  }

  Future<void> _ask(HttpRequest r, String? from, Future<void> Function(int, Map<String, Object?>) reply) async {
    final raw = BytesBuilder(copy: false);
    await for (final c in r) {
      raw.add(c);
      if (raw.length > 1 << 20) throw const FormatException('lời mời quá dài');
    }
    final o = ShareOffer.fromJson(jsonDecode(utf8.decode(raw.takeBytes())));
    if (phase != ReceivePhase.waiting && phase != ReceivePhase.done) return reply(409, const {'error': 'Máy nhận đang bận với một lượt gửi khác.'});
    final answer = _answer = Completer<bool>();
    _peer = from;
    offer = o;
    saved.clear();
    error = null;
    phase = ReceivePhase.asking;
    _tell();
    final yes = await answer.future.timeout(const Duration(minutes: 2), onTimeout: () => false);
    if (!yes) {
      offer = null;
      phase = ReceivePhase.waiting;
      _tell();
      return reply(200, const {'ok': false});
    }
    final rnd = Random.secure();
    _token = [for (var i = 0; i < 24; i++) rnd.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    phase = ReceivePhase.receiving;
    bytes = 0;
    _alive();
    _tell();
    await reply(200, {'ok': true, 'token': _token});
  }

  void _alive() {
    _quiet?.cancel();
    if (_closed) return;
    _quiet = Timer(patience, () => _end('Mất kết nối với máy gửi.'));
  }

  void _end(String? problem) {
    _quiet?.cancel();
    if (_token == null) return;
    _token = null;
    error = problem;
    phase = ReceivePhase.done;
    _tell();
  }

  Future<void> _take(HttpRequest r, Future<void> Function(int, Map<String, Object?>) reply) async {
    final token = _token;
    final dir = await Directory.systemTemp.createTemp('hdt-nhan');
    try {
      final f = File('${dir.path}/goi.gz');
      final out = f.openWrite();
      try {
        var shown = 0;
        await out.addStream(r.map((c) {
          if (_token != token || _closed) throw const ShareException('Lượt gửi này đã kết thúc.');
          bytes += c.length;
          _alive();
          if (bytes - shown > 200000) {
            shown = bytes;
            _tell();
          }
          return c;
        }));
      } finally {
        await out.close();
      }
      _quiet?.cancel(); // ghi truyện dài có thể lâu, máy gửi vẫn đang chờ
      saving = true;
      _tell();
      final title = offer!.books[min(saved.length, offer!.books.length - 1)].title;
      final result = await Share.unpack(db, f, before: before);
      saved.add((title: title, result: result));
      onSaved?.call(result);
      await reply(200, {'ok': true});
    } catch (e) {
      debugPrint('Nhận truyện: $e');
      final why = switch (e) {
        ShareException() => e.message,
        FileSystemException() => 'Máy nhận không ghi được, có thể đã hết chỗ trống.',
        HttpException() || SocketException() => 'Mất kết nối với máy gửi.',
        _ => 'Truyện nhận về bị thiếu hoặc hỏng nên chưa được lưu. Hãy gửi lại.',
      };
      _end(why);
      await reply(400, {'error': why});
    } finally {
      saving = false;
      if (_token != null) _alive();
      _tell();
      await dir.delete(recursive: true);
    }
  }
}

/// Một máy đang chờ nhận trong mạng.
class SharePeer {
  const SharePeer(this.name, this.host, this.port);
  final String name, host;
  final int port;
  Uri uri(String path) => Uri(scheme: 'http', host: host, port: port, path: path);

  @override
  bool operator ==(Object other) => other is SharePeer && other.host == host && other.port == port && other.name == name;
  @override
  int get hashCode => Object.hash(name, host, port);
}

/// Truyện và đoạn chương người dùng chọn gửi; [from] và [to] tính từ 0, gồm cả hai đầu.
class SharePick {
  const SharePick(this.bookId, this.title, this.from, this.to);
  final int bookId;
  final String title;
  final int from, to;
  int get count => to - from + 1;
}

enum SendPhase { idle, asking, sending, saving, done, failed }

/// Phía gửi: tìm máy và đẩy truyện sang.
class ShareSender extends ChangeNotifier {
  ShareSender(this.db, {required this.name, this.hosts});
  final LibraryDb db;
  final String name;

  /// Các địa chỉ cần dò; mặc định là mọi địa chỉ cùng mạng với máy này.
  final Future<List<String>> Function()? hosts;

  final peers = <SharePeer>[];
  bool scanning = false;

  /// Đã dò hết mạng ít nhất một lượt.
  bool scanned = false;
  bool offline = false;

  SendPhase phase = SendPhase.idle;
  String? error, code;
  SharePeer? target;
  int index = 0, sent = 0, total = 0;

  HttpClient? _client;
  String? _token;
  bool _closed = false, _cancelled = false;

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    cancel();
    _closed = true;
    super.dispose();
  }

  static Future<List<String>> _around() async {
    final mine = await Share.addresses();
    return {
      for (final a in mine)
        for (var i = 1; i < 255; i++) '${a.substring(0, a.lastIndexOf('.'))}.$i',
    }.difference(mine.toSet()).toList();
  }

  /// Dò mạng liên tục cho tới khi bắt đầu gửi hoặc đóng màn hình.
  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    _tell();
    while (!_closed && phase == SendPhase.idle) {
      final all = await (hosts ?? _around)();
      offline = all.isEmpty;
      final found = <SharePeer>{};
      final client = Share.client();
      var next = 0;
      Future<void> worker() async {
        while (next < all.length && !_closed && phase == SendPhase.idle) {
          final p = await _probe(client, all[next++], Share.port);
          if (p == null || !found.add(p) || peers.contains(p)) continue;
          peers.add(p);
          _tell();
        }
      }

      await Future.wait([for (var i = 0; i < 48; i++) worker()]);
      client.close(force: true);
      if (_closed || phase != SendPhase.idle) break;
      peers.removeWhere((p) => !found.contains(p) && !_typed.contains(p));
      scanned = true;
      _tell();
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    scanning = false;
    _tell();
  }

  static Future<SharePeer?> _probe(HttpClient client, String host, int port) async {
    try {
      final q = await client.getUrl(Uri(scheme: 'http', host: host, port: port, path: '/hdt'));
      q.headers.set(Share.header, '1');
      final r = await q.close().timeout(const Duration(seconds: 3));
      final j = jsonDecode(await utf8.decodeStream(r).timeout(const Duration(seconds: 3)));
      return j is Map && j['app'] == 'haydoctruyen' && j['name'] is String ? SharePeer(j['name'] as String, host, port) : null;
    } catch (_) {
      return null; // không có máy ở đó, hoặc không phải app này
    }
  }

  final _typed = <SharePeer>{};

  /// Thêm máy theo địa chỉ người dùng nhập. Trả về lời báo lỗi, hoặc null khi tìm thấy.
  Future<String?> add(String input) async {
    final m = RegExp(r'^(?:http://)?([\d.]+)(?::(\d{1,5}))?/?$').firstMatch(input.trim());
    if (m == null || !Share.isLocal(m[1]!)) return 'Nhập đúng địa chỉ hiện trên máy nhận, ví dụ 192.168.1.20.';
    final client = Share.client()..connectionTimeout = const Duration(seconds: 4);
    final p = await _probe(client, m[1]!, int.tryParse(m[2] ?? '') ?? Share.port);
    client.close(force: true);
    if (p == null) return 'Không kết nối được. Kiểm tra máy kia đang mở màn Nhận truyện và hai máy cùng Wi-Fi.';
    _typed.add(p);
    if (!peers.contains(p)) peers.add(p);
    _tell();
    return null;
  }

  Future<void> send(SharePeer to, List<SharePick> picks) async {
    if (phase != SendPhase.idle && phase != SendPhase.failed) return;
    _cancelled = false;
    _token = null;
    error = null;
    target = to;
    index = sent = total = 0;
    code = '${1000 + Random.secure().nextInt(9000)}';
    phase = SendPhase.asking;
    _tell();
    final client = _client = Share.client()..connectionTimeout = const Duration(seconds: 6);
    try {
      final offer = ShareOffer(id: '${DateTime.now().microsecondsSinceEpoch}', from: name, code: code!, books: [for (final p in picks) (title: p.title, chapters: p.count)]);
      final a = await _post(client, to, '/hdt/offer', (q) => q.add(utf8.encode(jsonEncode(offer)))).timeout(const Duration(seconds: 135));
      if (a['ok'] != true) throw const ShareException('Máy nhận không đồng ý nhận truyện.');
      _token = a['token'] as String;
      for (index = 0; index < picks.length; index++) {
        final p = picks[index];
        final made = await db.shareBook(p.bookId, from: p.from, to: p.to);
        if (made == null || made.$1.toc.isEmpty) throw ShareException('"${p.title}" không có chương nào gửi được.');
        final (b, ids) = made;
        sent = 0;
        total = b.texts;
        phase = SendPhase.sending;
        _tell();
        var shown = DateTime.now();
        await _post(client, to, '/hdt/book', (q) async {
          await q.addStream(Share.pack(b, db.shareTexts(ids), onText: (n) {
            if (_cancelled) throw const ShareException('Đã dừng gửi.');
            sent = n;
            final now = DateTime.now();
            if (now.difference(shown).inMilliseconds < 120) return;
            shown = now;
            _tell();
          }));
          phase = SendPhase.saving;
          _tell();
        });
      }
      await _post(client, to, '/hdt/done', (_) {});
      phase = SendPhase.done;
    } catch (e) {
      debugPrint('Gửi truyện: $e');
      error = _cancelled
          ? 'Đã dừng gửi.'
          : e is ShareException
          ? e.message
          : 'Mất kết nối với ${to.name}. Giữ cả hai máy sáng màn hình, ở cùng Wi-Fi rồi gửi lại.';
      phase = SendPhase.failed;
    } finally {
      client.close(force: true);
      _client = null;
      _tell();
    }
  }

  Future<Map<String, Object?>> _post(HttpClient client, SharePeer to, String path, FutureOr<void> Function(HttpClientRequest q) body) async {
    final q = await client.postUrl(to.uri(path));
    q.headers.set(Share.header, '1');
    if (_token != null) q.headers.set(Share.token, _token!);
    await body(q);
    final r = await q.close();
    final j = jsonDecode(await utf8.decodeStream(r));
    final m = j is Map<String, Object?> ? j : const <String, Object?>{};
    if (r.statusCode != 200) throw ShareException(m['error'] as String? ?? 'Máy nhận báo lỗi ${r.statusCode}.');
    return m;
  }

  /// Dừng lượt gửi đang chạy và báo cho máy nhận.
  void cancel() {
    final c = _client, to = target;
    if (c == null || to == null || _cancelled) return;
    _cancelled = true;
    final token = _token;
    c.close(force: true);
    () async {
      final c = Share.client();
      try {
        final q = await c.postUrl(to.uri('/hdt/cancel'));
        q.headers.set(Share.header, '1');
        if (token != null) q.headers.set(Share.token, token);
        await (await q.close()).drain<void>();
      } finally {
        c.close(force: true);
      }
    }().ignore();
  }

  /// Quay lại danh sách máy để gửi lần nữa.
  void reset() {
    phase = SendPhase.idle;
    error = null;
    target = null;
    _tell();
    scan().ignore();
  }
}
