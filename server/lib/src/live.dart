import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pillion_core/pillion_core.dart';

import 'sessions.dart';
import 'shop.dart';

/// Why the server hangs up, for the phone to act on.
abstract final class LiveClose {
  /// The server is stopping.
  static const goingAway = 1001;

  /// The phone sent something else than its token, or has too many connections.
  static const policy = 1008;

  /// The token is not valid, or the session has ended.
  static const signedOut = 4401;
  static const blocked = 4403;

  /// No token came in time.
  static const noToken = 4408;

  /// The server made a mistake.
  static const failed = 1011;
}

/// Tells the phones that are connected about every change they may see.
final class Live {
  Live(this._shop, {this.beat = const Duration(seconds: 20), this.mostWaiting = 1 << 20}) {
    _shop.onNews = _spread;
  }

  /// How often each phone is asked whether it is still there.
  final Duration beat;

  /// How many characters may wait for a slow phone before it has to start again.
  final int mostWaiting;

  static const _tokenWithin = Duration(seconds: 5);
  static const _perPerson = 10;

  final Shop _shop;

  /// The one that has been connected for the longest time comes first.
  final _phones = <_Phone>{};

  /// The sessions that are connected right now.
  Set<String> get sessions => {for (final p in _phones) ?p.session?.id};

  /// Takes over [request], which asks for a WebSocket.
  Future<void> accept(HttpRequest request) async {
    final upgrade = _Upgrade(request);
    final WebSocket socket;
    try {
      socket = await WebSocketTransformer.upgrade(
        upgrade,
        // Less memory for each phone, at the price of a few more bytes on the way.
        compression: const CompressionOptions(serverNoContextTakeover: true),
        maxPayloadLength: _Line.mostPerBeat,
      );
    } on Exception {
      return; // Either it was answered already, or the phone is gone.
    }
    late final _Phone phone;
    var isKnown = false;
    final deadline = Timer(_tokenWithin, () => phone.close(LiveClose.noToken));
    phone = _Phone(
      socket,
      upgrade.response.line,
      beat: beat,
      mostWaiting: mostWaiting,
      onMessage: (message) {
        deadline.cancel();
        // After the token there is nothing for a phone to say here.
        isKnown ? phone.close(LiveClose.policy) : _welcome(phone, message);
        isKnown = true;
      },
      onLeave: () {
        deadline.cancel();
        _phones.remove(phone);
      },
    );
    _phones.add(phone);
  }

  void _welcome(_Phone phone, Object? message) {
    final session = _sessionFor(message);
    session == null ? phone.close(LiveClose.signedOut) : _sendEverything(phone, session);
  }

  SignedIn? _sessionFor(Object? message) {
    try {
      final token = message is String ? asJson(jsonDecode(message)).str('token') : '';
      return _shop.sessions.find(token);
    } on FormatException {
      return null;
    }
  }

  /// When the last phone in line has been sent everything.
  Future<void> _lastInLine = Future.value();

  /// Sends [phone] all that its owner may see, and from then on every change.
  ///
  /// For staff that can be years of orders. So phones wait in line for this, and nobody else
  /// has to wait for them.
  void _sendEverything(_Phone phone, SignedIn session) {
    _lastInLine = _lastInLine
        .then((_) async {
          if (!_phones.contains(phone)) return;
          if (!_shop.sessions.has(session)) return phone.close(_reasonFor(session));
          phone.session = session;
          final mine = _phones.where((p) => p.session?.userId == session.userId);
          if (mine.length > _perPerson) unawaited(mine.first.close(LiveClose.policy));

          final saved = _shop.settled;
          final everything = _everythingFor(_shop.userOf(session));
          // Changes that are made from here on are told after this.
          phone.tell(saved.then((_) => everything));
          await everything;
        })
        .catchError((Object error, StackTrace stack) {
          phone.close(LiveClose.failed);
          Zone.current.handleUncaughtError(error, stack);
        });
  }

  /// Why [session] is over.
  int _reasonFor(SignedIn session) =>
      _shop.db.find(Col.users, session.userId)?.status == UserStatus.blocked
      ? LiveClose.blocked
      : LiveClose.signedOut;

  /// The first message for [who]: a delta that starts from nothing, in JSON.
  Future<String> _everythingFor(AppUser who) async {
    final text = StringBuffer('{"seq":${_shop.seq},"delta":{"reset":true,"puts":{');
    // Rows are replaced and never changed, so these stay as they are now, however long it takes.
    final tables = [for (final col in Col.values) (col, _shop.db.all<Entity>(col).toList())];
    final busy = Stopwatch()..start();
    var before = '';
    for (final (col, rows) in tables) {
      final views = <String>[];
      for (final row in rows) {
        if (seenBy(who, col, row) case final view?) views.add(jsonEncode(view));
        if (busy.elapsedMilliseconds < 10) continue;
        await Future<void>.delayed(Duration.zero);
        busy.reset();
      }
      if (views.isEmpty) continue;
      text
        ..write('$before"${col.name}":[')
        ..writeAll(views, ',')
        ..write(']');
      before = ',';
    }
    text.write('},"removes":{}}}');
    return text.toString();
  }

  /// Works out right away what each phone will be told, and tells them once it is saved.
  void _spread(News news) {
    final frames = <String, String?>{};
    for (final phone in _phones.toList()) {
      final session = phone.session;
      if (session == null) continue;
      if (news.ended.contains(session.id)) {
        // Nothing that happens from now on is for them.
        _phones.remove(phone);
        final reason = _reasonFor(session);
        news.saved.then((_) => phone.close(reason)).ignore();
        continue;
      }
      final who = _shop.userOf(session);
      if (frames.putIfAbsent(who.id, () => _frameFor(who, news)) case final frame?) {
        phone.tell(news.saved.then((_) => frame));
      }
      // Someone who was just approved may see much that was there all along.
      final before = news.touches.where((t) => t.id == who.id).map((t) => t.was);
      if (before.any((was) => was is AppUser && was.isActive != who.isActive)) {
        _sendEverything(phone, session);
      }
    }
  }

  /// What [news] means for [who]. Null when it is nothing.
  static String? _frameFor(AppUser who, News news) {
    final puts = <Col<Entity>, List<Json>>{};
    final removes = <Col<Entity>, List<String>>{};
    for (final (:col, :id, :was, :now) in news.touches) {
      if ((now == null ? null : seenBy(who, col, now)) case final seen?) {
        (puts[col] ??= []).add(seen.toJson());
      } else if (was != null && seenBy(who, col, was) != null) {
        (removes[col] ??= []).add(id);
      }
    }
    final delta = Delta(puts: puts, removes: removes);
    if (delta.isEmpty && news.by?.userId != who.id) return null;
    return jsonEncode({'seq': news.seq, if (!delta.isEmpty) 'delta': delta.toJson()});
  }

  /// Says goodbye to everyone.
  Future<void> stop() =>
      Future.wait([for (final phone in _phones.toList()) phone.close(LiveClose.goingAway)]);
}

/// One phone's live connection.
final class _Phone {
  _Phone(
    this._socket,
    this._line, {
    required Duration beat,
    required this.mostWaiting,
    required void Function(Object? message) onMessage,
    required this.onLeave,
  }) {
    _sending = _socket.addStream(
      _frames.stream.map((frame) {
        _waiting -= frame.length;
        return frame;
      }),
    );
    _socket.listen(
      onMessage,
      onDone: () {
        _leave();
        _left.complete();
      },
    );
    _heart = Timer.periodic(beat, (_) => _checkHeart(beat));
    _socket.pingInterval = beat * 0.75;
  }

  final WebSocket _socket;
  final _Line _line;
  final int mostWaiting;

  /// Called once, when there is no point in telling this phone anything any more.
  final void Function() onLeave;

  /// Who this is, once they have shown their token.
  SignedIn? session;

  /// Hands over a frame at once if the socket is ready for it, and otherwise keeps it.
  final _frames = StreamController<String>(sync: true);
  late final Future<void> _sending;
  int _waiting = 0;

  late final Timer _heart;
  int _silentBeats = 0;
  final _left = Completer<void>();

  /// What this phone was told last.
  Future<void> _last = Future.value();

  bool get isGone => _frames.isClosed;

  /// Sends [frame] when it is ready and everything before it was sent.
  void tell(Future<String> frame) {
    // If this one cannot be saved, nothing after it is sent either.
    frame.ignore();
    _last = _last.then((_) async => _send(await frame))..ignore();
  }

  void _send(String frame) {
    if (isGone) return;
    // It gets everything afresh when it connects again, so there is no point in piling up more.
    if (_waiting > 0 && _waiting + frame.length > mostWaiting) return _hangUp();
    _waiting += frame.length;
    _frames.add(frame);
  }

  /// Hangs up on a phone that was not heard for four beats.
  ///
  /// The socket pings by itself, but would hang up when the answer takes longer than the pause
  /// between two pings. On a slow connection it has to queue behind the first big message, and
  /// that can take longer. Setting the interval anew each time keeps the socket from doing so.
  void _checkHeart(Duration beat) {
    _silentBeats = _line.heard == 0 ? _silentBeats + 1 : 0;
    _line.heard = 0;
    _silentBeats < 4 ? _socket.pingInterval = beat * 0.75 : _hangUp();
  }

  void _hangUp() {
    _leave();
    _line.destroy();
  }

  /// Sends what is still waiting and says goodbye. A phone that does not answer that within two
  /// seconds is cut off.
  Future<void> close(int code) async {
    _leave();
    try {
      await _sending
          .then((_) => _socket.close(code))
          .then((_) => _left.future)
          .timeout(const Duration(seconds: 2));
    } on TimeoutException {
      _line.destroy();
    }
  }

  void _leave() {
    if (isGone) return;
    _heart.cancel();
    _socket.pingInterval = null;
    _frames.close();
    onLeave();
  }
}

/// The plain connection below a WebSocket. Being in between makes it possible to notice how
/// much a phone sends, whatever it is, and to hang up without saying goodbye.
final class _Line extends Stream<Uint8List> implements Socket {
  _Line(this._socket);

  /// In bytes. The token and an answer to each ping are all that a phone has to send.
  static const mostPerBeat = 4096;

  final Socket _socket;

  /// Bytes that came in during this beat.
  int heard = 0;

  Uint8List _count(Uint8List bytes) {
    heard += bytes.length;
    if (heard > mostPerBeat) destroy();
    return bytes;
  }

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _socket
      .map(_count)
      .listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  Future<void> addStream(Stream<List<int>> stream) => _socket.addStream(stream);

  @override
  Future<void> close() => _socket.close();

  @override
  void destroy() => _socket.destroy();

  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;

  @override
  int get remotePort => _socket.remotePort;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A request for a WebSocket that puts a [_Line] below it.
final class _Upgrade implements HttpRequest {
  _Upgrade(this._request) : response = _UpgradeResponse(_request.response);

  final HttpRequest _request;

  @override
  final _UpgradeResponse response;

  @override
  String get method => _request.method;

  @override
  Uri get requestedUri => _request.requestedUri;

  @override
  HttpHeaders get headers => _request.headers;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UpgradeResponse implements HttpResponse {
  _UpgradeResponse(this._response);

  final HttpResponse _response;
  late final _Line line;

  @override
  HttpHeaders get headers => _response.headers;

  @override
  set statusCode(int code) => _response.statusCode = code;

  @override
  Future<Socket> detachSocket({bool writeHeaders = true}) async =>
      line = _Line(await _response.detachSocket(writeHeaders: writeHeaders));

  @override
  Future<void> close() => _response.close();

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
