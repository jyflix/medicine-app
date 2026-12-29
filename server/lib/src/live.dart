import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pharmacy_core/pharmacy_core.dart';

import 'api.dart' show protocolVersion;
import 'pace.dart';
import 'recent.dart';
import 'sessions.dart';
import 'shop.dart';

/// Why the server hangs up, for the phone to act on.
abstract final class LiveClose {
  /// The server is stopping.
  static const goingAway = 1001;

  /// The phone sent more than its token, or its owner has too many connections.
  static const policy = 1008;

  /// The token is not valid, or the session has ended.
  static const signedOut = 4401;

  /// No token came in time.
  static const noToken = 4408;

  /// The server made a mistake.
  static const failed = 1011;
}

/// Tells the phones that are connected about every change they may see.
final class Live {
  Live(this._shop, {this.beat = const Duration(seconds: 20), this.mostWaiting = 1 << 20})
    : _recent = Recent(_shop.seq) {
    _shop.onNews = _spread;
  }

  /// How often each phone is asked whether it is still there.
  final Duration beat;

  /// How many characters may wait for a slow phone before it is cut off.
  final int mostWaiting;

  static const _tokenWithin = Duration(seconds: 5);
  static const _perPerson = 10;
  static final _random = Random.secure();

  final Shop _shop;
  final Recent _recent;

  /// Made up anew each time the server starts. After a restart or a restored backup the same
  /// numbers may stand for other changes, so a phone has to show that its copy is of this run.
  final _run = base64UrlEncode([for (var i = 0; i < 15; i++) _random.nextInt(256)]);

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

  /// Reads the first message of a phone: its token, and which change it heard of last if it was
  /// connected before.
  void _welcome(_Phone phone, Object? message) {
    final SignedIn? session;
    final int? known;
    try {
      final hello = asJson(message is String ? jsonDecode(message) : null);
      session = _shop.sessions.find(hello.str('token'));
      known = switch (hello) {
        {'run': final run, 'seq': final int seq} when run == _run => seq,
        _ => null,
      };
    } on FormatException {
      return unawaited(phone.close(LiveClose.signedOut));
    }
    session == null
        ? phone.close(LiveClose.signedOut)
        : _bringUpToDate(phone, session, run: _run, known: known);
  }

  /// When the last phone in line has been brought up to date.
  Future<void> _lastInLine = Future.value();

  /// Sends [phone] what changed after the change [known], or else everything that its owner may
  /// see. From then on it is told every change.
  ///
  /// For staff that can be a lot. So phones wait in line for this, and everybody else is served in
  /// between.
  void _bringUpToDate(_Phone phone, SignedIn session, {String? run, int? known}) {
    // Until its turn it is told nothing. If it were cut off after hearing of a later change, it
    // would ask for what came after that, and never get what it is waiting for here.
    phone.session = null;
    _lastInLine = _lastInLine
        .then((_) async {
          if (!_phones.contains(phone)) return;
          if (!_shop.sessions.has(session)) return phone.close(LiveClose.signedOut);
          phone.session = session;
          final mine = _phones.where((p) => p.session?.userId == session.userId);
          if (mine.length > _perPerson) unawaited(mine.first.close(LiveClose.policy));

          final saved = _shop.settled;
          final who = _shop.userOf(session);
          final missed = known == null ? null : _missedBy(who, known);
          final letter = _Letter(_shop.seq, run: run, isReset: missed == null);
          final written = missed == null
              ? _writeEverything(letter, who)
              : _writeMissed(letter, who, missed);
          // Changes that are made from here on are told after this.
          phone.tell(Future.wait([saved, written]).then((_) => letter.text));
          await written;
        })
        .catchError((Object error, StackTrace stack) {
          phone.close(LiveClose.failed);
          Zone.current.handleUncaughtError(error, stack);
        });
  }

  /// Writes everything that [who] may see, as `snapshotFor` in the core picks it.
  Future<void> _writeEverything(_Letter letter, AppUser who) async {
    final pace = Pace();
    final threads = _shop.db.all(Col.threads);
    final first = FirstLoad(who.role, _shop.engine.phonesFrom, threads: threads);
    // Rows are replaced and never changed, so these stay as they are now, however long it takes.
    final tables = [for (final col in Col.values) (col, _shop.db.all<Entity>(col).toList())];
    for (final (col, rows) in tables) {
      for (final row in rows) {
        final view = seenBy(who, col, row);
        if (view != null && first.takes(view)) letter.put(col, view.toJson());
        if (pace.isBreakDue) await pace.rest();
      }
      if (col == Col.ledger) {
        for (final entry in first.carriedForward) {
          letter.put(col, entry.toJson());
        }
      }
    }
  }

  /// The records that changed after the change [known], which is the last one that a phone of
  /// [who] heard of. Null when that phone has to start from nothing.
  List<Place>? _missedBy(AppUser who, int known) {
    final missed = known > _shop.seq ? null : _recent.after(known);
    if (missed == null) return null;
    // After that much, sending everything is no more work.
    final all = Col.values.fold(0, (sum, col) => sum + _shop.db.all<Entity>(col).length);
    if (missed.length > all) return null;
    if (missed.any((place) => _isInSum(who, _rowAt(place)))) return null;

    // The core knows when somebody sees all there is with other eyes than before, and then
    // answers with everything. Asking is quick when there is nobody but them in the shop.
    final alone = Db()..put(Col.users, who);
    final touched = {for (final (col, _) in missed) col: <String>{}};
    if (missed.contains((Col.users, who.id))) touched[Col.users]!.add(who.id);
    return deltaFor((id: who.id, role: who.role), alone, touched).reset ? null : missed;
  }

  Entity? _rowAt(Place place) => _shop.db.find<Entity>(place.$1, place.$2);

  /// Whether [row] is so old that a phone of [who] may only have it as part of what was carried
  /// forward. Sent on its own as well, it would count twice.
  bool _isInSum(AppUser who, Entity? row) =>
      row is LedgerEntry &&
      seenBy(who, Col.ledger, row) != null &&
      !FirstLoad(who.role, _shop.engine.phonesFrom).takes(row);

  /// Writes what became of the records at [places], as far as it concerns [who].
  Future<void> _writeMissed(_Letter letter, AppUser who, List<Place> places) async {
    final pace = Pace();
    final me = (id: who.id, role: who.role);
    // The way they are now, however long it takes.
    final rows = [for (final place in places) _rowAt(place)];
    final db = Db()..put(Col.users, who);
    for (final (i, (col, id)) in places.indexed) {
      if (rows[i] case final row?) db.put(col, row);
      final Delta(:puts, :removes) = deltaFor(me, db, {
        col: {id},
      });
      puts[col]?.forEach((view) => letter.put(col, view));
      removes[col]?.forEach((id) => letter.remove(col, id));
      if (pace.isBreakDue) await pace.rest();
    }
  }

  /// Works out right away what each phone will be told, and tells them once it is saved.
  void _spread(News news) {
    for (final touch in news.touches) {
      _recent.add((touch.col, touch.id), news.seq);
    }
    final frames = <String, String?>{};
    for (final phone in _phones.toList()) {
      final session = phone.session;
      if (session == null) continue;
      if (news.ended.contains(session.id)) {
        // Nothing that happens from now on is for them.
        _phones.remove(phone);
        news.saved.then((_) => phone.close(LiveClose.signedOut)).ignore();
        continue;
      }
      final who = _shop.userOf(session);
      if (news.touches.any((touch) => _needsNewStart(who, touch))) {
        _bringUpToDate(phone, session);
      } else if (frames.putIfAbsent(who.id, () => _frameFor(who, news)) case final frame?) {
        phone.tell(news.saved.then((_) => frame));
      }
    }
  }

  /// Whether what is on the phone of [who] cannot be put right by sending only what changed.
  bool _needsNewStart(AppUser who, Touch touch) => switch (touch.was) {
    // Somebody who was just approved may see much that was there all along, and somebody who
    // was just blocked has to lose it.
    final AppUser was when was.id == who.id => was.isActive != who.isActive,
    _ => _isInSum(who, touch.now),
  };

  /// Whether nothing changed about an order but what is hidden from [who], such as what the shop
  /// paid for the packs. Other records go to so many people that asking takes longer than sending.
  static bool _looksLike(AppUser who, Order was, Entity seen) {
    final before = seenBy(who, Col.orders, was);
    return before != null &&
        !identical(before, was) &&
        jsonEncode(before.toJson()) == jsonEncode(seen.toJson());
  }

  /// What [news] means for [who]. Null when it is nothing.
  static String? _frameFor(AppUser who, News news) {
    final puts = <Col<Entity>, List<Json>>{};
    final removes = <Col<Entity>, List<String>>{};
    for (final (:col, :id, :was, :now) in news.touches) {
      if ((now == null ? null : seenBy(who, col, now)) case final seen?) {
        if (was is Order && _looksLike(who, was, seen)) continue;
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

/// A long message for one phone, which is written bit by bit.
final class _Letter {
  _Letter(this._seq, {required this._run, required this._isReset});

  final int _seq;
  final String? _run;

  /// Whether the phone should forget what it has.
  final bool _isReset;

  /// In JSON.
  final _puts = <Col<Entity>, List<String>>{};
  final _removes = <Col<Entity>, List<String>>{};

  void put(Col<Entity> col, Json view) => (_puts[col] ??= []).add(jsonEncode(view));
  void remove(Col<Entity> col, String id) => (_removes[col] ??= []).add(jsonEncode(id));

  /// The whole message. Everything goes to its place at once, because copies of a long text would
  /// keep everybody else waiting.
  String get text {
    final text = StringBuffer('{"seq":$_seq');
    void write(String name, Map<Col<Entity>, List<String>> lists) {
      text.write('"$name":{');
      for (final (i, MapEntry(key: col, value: items)) in lists.entries.indexed) {
        text
          ..write('${i == 0 ? '' : ','}"${col.name}":[')
          ..writeAll(items, ',')
          ..write(']');
      }
      text.write('}');
    }

    if (_run != null) text.write(',"run":"$_run","protocol":$protocolVersion');
    if (_isReset || _puts.isNotEmpty || _removes.isNotEmpty) {
      text.write(',"delta":{${_isReset ? '"reset":true,' : ''}');
      write('puts', _puts);
      text.write(',');
      write('removes', _removes);
      text.write('}');
    }
    return (text..write('}')).toString();
  }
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
    // When it connects again it gets what it missed, so there is no point in piling up more.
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

/// The answer to an [_Upgrade], which puts the [_Line] in place when the socket is handed over.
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
