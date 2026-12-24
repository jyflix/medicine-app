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
    final deadline = Timer(_tokenWithin, () => phone.close(LiveClose.noToken));
    phone = _Phone(
      socket,
      upgrade.response.line,
      beat: beat,
      mostWaiting: mostWaiting,
      onMessage: (message) {
        deadline.cancel();
        // After the token there is nothing for a phone to say here.
        phone.session == null ? _welcome(phone, message) : phone.close(LiveClose.policy);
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
    if (session == null) {
      phone.close(LiveClose.signedOut);
      return;
    }
    final others = _phones.where((p) => p.session?.userId == session.userId).toList();
    if (others.length >= _perPerson) others.first.close(LiveClose.policy);
    phone.session = session;
    // From here on every change is sent as well. This must not be sent before all that is in
    // it has been saved.
    final everything = _everythingFor(session.userId);
    _shop.settled.then((_) => phone.send(everything)).ignore();
  }

  SignedIn? _sessionFor(Object? message) {
    try {
      final token = message is String ? asJson(jsonDecode(message)).str('token') : '';
      return _shop.sessions.find(token);
    } on FormatException {
      return null;
    }
  }

  String _everythingFor(String userId) {
    final who = actorOf(_shop.db.get(Col.users, userId));
    return jsonEncode({'seq': _shop.seq, 'delta': _shop.engine.snapshot(who).toJson()});
  }

  /// Works out right away what each phone will be told, and tells them once it is saved.
  void _spread(News news) {
    final frames = <String, String?>{};
    final told = <(_Phone, String)>[];
    final leaving = <(_Phone, int)>[];
    for (final phone in _phones) {
      final session = phone.session;
      if (session == null) continue;
      if (news.ended.contains(session.id)) {
        final user = _shop.db.find(Col.users, session.userId);
        final isBlocked = user?.status == UserStatus.blocked;
        leaving.add((phone, isBlocked ? LiveClose.blocked : LiveClose.signedOut));
      } else {
        final id = session.userId;
        final frame = frames.putIfAbsent(id, () => _frameFor(id, news));
        if (frame != null) told.add((phone, frame));
      }
    }
    // Nothing that happens from now on is for them.
    for (final (phone, _) in leaving) {
      phone.session = null;
    }
    news.saved.then((_) {
      for (final (phone, frame) in told) {
        phone.send(frame);
      }
      for (final (phone, code) in leaving) {
        phone.close(code);
      }
    }).ignore();
  }

  /// What [news] means for [userId]. Null when it is nothing.
  String? _frameFor(String userId, News news) {
    final who = actorOf(_shop.db.get(Col.users, userId));
    final puts = <Col<Entity>, List<Json>>{};
    final removes = <Col<Entity>, List<String>>{};
    for (final (:col, :id, :was, :now) in news.touches) {
      // Someone who was just approved may see much that was there all along.
      if (id == userId && was is AppUser && actorOf(was) != who) return _everythingFor(userId);
      if ((now == null ? null : viewOf(who, col, now)) case final seen?) {
        (puts[col] ??= []).add(seen.toJson());
      } else if (was != null && viewOf(who, col, was) != null) {
        (removes[col] ??= []).add(id);
      }
    }
    final delta = Delta(puts: puts, removes: removes);
    if (delta.isEmpty && news.by?.userId != userId) return null;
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

  void send(String frame) {
    if (_frames.isClosed) return;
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
    if (_frames.isClosed) return;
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
