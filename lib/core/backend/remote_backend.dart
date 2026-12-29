import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Link;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../brand.dart';
import 'backend.dart';
import 'files.dart';
import 'secrets.dart';

/// How long server mode waits for things. Tests pass shorter times.
final class RemoteTiming {
  const RemoteTiming({
    this.reply = const Duration(seconds: 15),
    this.long = const Duration(seconds: 60),
    this.farewell = const Duration(seconds: 4),
    this.breather = const Duration(milliseconds: 500),
    this.politeWait = const Duration(seconds: 5),
    this.dial = const Duration(seconds: 10),
    this.entry = const Duration(seconds: 60),
    this.start = const Duration(seconds: 5),
    this.quiet = const Duration(seconds: 45),
    this.steady = const Duration(seconds: 10),
    this.catchUp = const Duration(seconds: 2),
    this.silence = const Duration(seconds: 8),
    this.firstRetry = const Duration(seconds: 1),
    this.lastRetry = const Duration(seconds: 30),
    this.sleepAfter = const Duration(seconds: 30),
    this.saveAfter = const Duration(minutes: 5),
  });

  /// For an answer, with the second try included.
  final Duration reply;

  /// For sending or fetching something long: a photo, or a month of old orders.
  final Duration long;

  /// For telling the server that someone signed out.
  final Duration farewell;

  /// Between a connection that broke and the second try.
  final Duration breather;

  /// The longest the app waits by itself when the server asks it to slow down.
  final Duration politeWait;

  /// For a connection to come about.
  final Duration dial;

  /// For everything a person may see to arrive when they sign in.
  final Duration entry;

  /// For the same at start-up, when no saved copy can stand in for it.
  final Duration start;

  /// The server pings every 20 seconds. After this long without a sound the live link is dead.
  final Duration quiet;

  /// A live link that lasted this long was a good one.
  final Duration steady;

  /// For the live link to show what a command changed.
  final Duration catchUp;

  /// How much longer a live link may leave that out before it counts as dead.
  final Duration silence;

  /// The shortest and longest pause between tries to connect.
  final Duration firstRetry;
  final Duration lastRetry;

  /// Time in the background, without a command, before the live link is closed. It stays for
  /// whoever [awaitsNews].
  final Duration sleepAfter;

  /// Between a change and writing it to the phone, while the app is in use. A save that comes
  /// too late loses nothing: the server tells again what the copy does not have.
  final Duration saveAfter;
}

/// A live link that is open or opening. `drop` ends it at once, without waiting for the
/// other side to agree.
typedef LiveLink = ({WebSocketChannel channel, void Function() drop});

/// Opens the live link, and calls [onSound] whenever anything at all comes in. Tests pass
/// their own.
typedef LiveConnector = LiveLink Function(Uri address, void Function() onSound);

/// Server mode: the pharmacy's own server holds the data and many phones share it.
///
/// A command goes out as one request. Whatever changes, for this person or anyone else,
/// comes back on one live link, and a command only returns once its own change is in [db].
/// The last copy stays on the phone, so the app opens at once and can be read offline, and a
/// phone that was away only fetches what changed in the meantime.
final class RemoteBackend implements Backend {
  RemoteBackend(
    Uri address,
    this._files,
    this._secrets, {
    http.Client? client,
    LiveConnector? connect,
    DateTime Function()? clock,
    Random? random,
    RemoteTiming timing = const RemoteTiming(),
  }) : _base = address.replace(path: address.path.replaceFirst(RegExp(r'/+$'), '')),
       _timing = timing,
       _client = client ?? IOClient(HttpClient()..connectionTimeout = timing.dial),
       _dial = connect ?? _openLive,
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  /// The version of the language between app and server that this app speaks. A server that speaks
  /// a later one is too new for it.
  static const _protocol = 1;
  static const _outdated = AppFault(
    'newer-server',
    'This shop uses a newer version of $appName. Update the app and try again.',
  );

  /// Where the keychain has the session, together with the address of the server it is for.
  static const _secret = 'server-session';
  static const _copyFile = 'server/copy.json';
  static const _largestPhoto = 6 << 20;

  /// The server remembers a command for ten minutes. A little less is on the safe side.
  static const _keyLife = Duration(minutes: 9);

  final Uri _base;
  final Files _files;
  final Secrets _secrets;
  final RemoteTiming _timing;
  final http.Client _client;
  final LiveConnector _dial;
  final DateTime Function() _clock;
  final Random _random;

  final _changes = StreamController<Set<Col<Entity>>>.broadcast(sync: true);
  final _session = ValueNotifier<Session?>(null);
  final _link = ValueNotifier(Link.online);
  late final _photos = _PhotoShelf(_files);

  _Stay? _stay;
  _Line? _line;
  Timer? _retry;

  /// When the live link was lost, or first tried. Null again once a new one proves steady.
  DateTime? _downSince;

  bool _active = true;
  bool _asleep = false;

  /// When something last needed the live link while the app was out of sight.
  late DateTime _awakeAt;
  Timer? _sleep;

  Timer? _saveSoon;
  Future<void> _disk = Future.value();

  final _lanes = List.filled(4, Future<void>.value());
  int _nextLane = 0;

  /// Everything that is waiting, so that closing can end it all.
  final _waits = <Completer<void>, Timer>{};

  /// Commands that are done but whose change has not come in yet.
  final _behind = <Completer<void>, int>{};
  bool _closed = false;

  @override
  final Db db = Db();
  @override
  bool get isDemo => false;
  @override
  Stream<Set<Col<Entity>>> get changes => _changes.stream;
  @override
  ValueListenable<Session?> get session => _session;
  @override
  ValueListenable<Link> get link => _link;

  // ── Coming and going ──────────────────────────────────────────────────────

  @override
  Future<void> open() async {
    final session = await _savedSession();
    Uint8List? bytes;
    try {
      if (session != null) bytes = await _files.readBytes(_copyFile);
    } on Object {
      bytes = Uint8List(0); // Unreadable is not the same as never written.
    }
    if (_closed) return;
    if (session == null || bytes == null) {
      // A keychain can outlive the app. A token with no data beside it comes from an earlier
      // installation, and whoever installed the app this time may be someone else.
      unawaited(wipe());
      return;
    }
    ({Db rows, _Copy copy})? saved;
    try {
      final file = (bytes: bytes, server: '$_base', userId: session.userId);
      saved = bytes.length < _large ? _readCopy(file) : await compute(_readCopy, file);
    } on Object catch (e) {
      // The server sends everything again. Until then there is nothing to show.
      debugPrint('The saved copy could not be used: ${_gist(e)}');
    }
    if (_closed) return;
    final stay = _stay = _Stay(session, saved?.copy ?? _Copy());
    if (saved != null) {
      db.takeIn(saved.rows);
      _letIn(stay);
    }
    _link.value = Link.connecting;
    _connect();
    if (_session.value == null) await _wait(_timing.start, stay.settled);
  }

  /// Null when there is none, or when it is for another server, which must never see it.
  Future<Session?> _savedSession() async {
    try {
      final saved = asJson(jsonDecode(await _secrets.read(_secret) ?? '{}'));
      return saved['server'] == '$_base' ? Session.fromJson(saved) : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<Session> signIn(String login, String password) =>
      _enter('/v1/signin', {'login': login, 'password': password});

  // Not sent twice: if only the reply was lost, a second try would find the number taken.
  @override
  Future<Session> signUp(SignUp form) => _enter('/v1/signup', form.toJson(), retry: false);

  @override
  Future<String> privacyUrl() async {
    final answer = await _send('GET', '/v1/hello');
    return answer.json?.str('privacy', or: '') ?? '';
  }

  Future<Session> _enter(String path, Json form, {bool retry = true}) async {
    final answer = await _send(
      'POST',
      path,
      headers: _jsonBody,
      body: utf8.encode(jsonEncode(form)),
      retry: retry,
    );
    final session = answer.read(Session.fromJson);
    await signOut(); // Whoever was here before.
    if (_closed) throw const AppFault.offline();
    final stay = _stay = _Stay(session, _Copy());
    _downSince = null;
    _connect();
    await _wait(_timing.entry, stay.settled);
    if (identical(stay, _stay) && _session.value != null) {
      // The copy goes first: a token without one would not count.
      unawaited(_save());
      final proof = jsonEncode({'server': '$_base', ...session.toJson()});
      unawaited(_onDisk(() => _secrets.write(_secret, proof)));
      return session;
    }
    if (identical(stay, _stay)) await _leave(stay.fault);
    unawaited(_endOnServer(session.token));
    throw stay.fault ??
        const AppFault(
          'offline',
          'The shop answered, but not everything came through. Try again, or try another network.',
        );
  }

  /// The person's data is in place, so the app can show it.
  void _letIn(_Stay stay) {
    _session.value = stay.session;
    _changes.add(Col.values.toSet());
    _finish(stay.settled);
  }

  @override
  Future<void> signOut() async {
    final token = _stay?.session.token;
    if (token == null) return;
    await _leave();
    await _endOnServer(token);
  }

  /// Ends the stay on this phone. Memory goes first, so nothing of theirs is on the screen
  /// while the disk catches up.
  Future<void> _leave([AppFault? why]) {
    final stay = _stay;
    if (stay == null) return _disk;
    _stay = null;
    _hangUp();
    _saveSoon?.cancel();
    _saveSoon = null;
    final wasIn = _session.value != null;
    _session.value = null;
    db.clear();
    _link.value = Link.online;
    if (wasIn) _changes.add(Col.values.toSet());
    _behind.keys.forEach(_finish);
    stay.fault = why;
    _finish(stay.settled);
    return wipe();
  }

  /// If the server cannot be told, the session runs out there by itself.
  Future<void> _endOnServer(String token) async {
    try {
      await _send(
        'POST',
        '/v1/signout',
        headers: _tokenOf(token),
        limit: _timing.farewell,
        retry: false,
      );
    } on AppFault catch (e) {
      debugPrint('Could not sign out on the server: ${e.code}');
    }
  }

  /// The account turns out to be blocked. The person stays, and so does what [seenBy] still shows
  /// them: that it is so, and the medicine reminders, which have to go on ringing. The rest goes.
  ///
  /// The refusal that tells of it may be old news by now. A new live link will say how things
  /// are, so this ends the one there is.
  void _shut(_Stay stay) {
    final me = db.find(Col.users, stay.session.userId);
    if (me == null || me.status == UserStatus.blocked) return;
    _hangUp();
    final blocked = me.copyWith(status: UserStatus.blocked);
    db.put(Col.users, blocked);
    final rest = Delta(
      reset: true,
      puts: {
        for (final col in Col.values)
          col: [for (final row in db.all<Entity>(col)) ?seenBy(blocked, col, row)?.toJson()],
      },
    );
    db.apply(rest);
    stay.copy.keepOnly(rest);
    _clearOut();
    _changes.add(Col.values.toSet());
  }

  /// What a blocked person can no longer see should not stay on the disk either.
  void _clearOut() {
    unawaited(_save());
    _photos.clearNear();
    unawaited(_onDisk(_photos.wipe));
  }

  @override
  void setActive(bool active) {
    if (_closed || active == _active) return;
    _active = active;
    _sleep?.cancel();
    if (!active) {
      unawaited(_save());
      return _stayAwake();
    }
    // Timers can stand still in the background, so the clock has the last word.
    final slept = _asleep || _clock().difference(_awakeAt) >= _timing.sleepAfter;
    _asleep = false;
    _downSince = null;
    if (_stay == null || (_line != null && !slept)) return;
    _hangUp();
    if (_link.value != Link.outdated) _link.value = Link.connecting;
    _connect();
  }

  /// Lets the live link go on for a while in the background. Commands call this too: a rider's
  /// phone sends its position while they follow directions in another app, and they have to
  /// hear about it when the shop closes that delivery.
  void _stayAwake() {
    _asleep = false;
    _awakeAt = _clock();
    _restLater();
  }

  /// Not while somebody waits for news. The phone itself puts the app to sleep soon enough, and
  /// [setActive] cannot tell what became of the link then, so that one always opens a new one.
  void _restLater() {
    _sleep?.cancel();
    _sleep = Timer(_timing.sleepAfter, () {
      if (awaitsNews(db, _session.value, _clock())) return _restLater();
      _asleep = true;
      _hangUp();
      unawaited(_save());
    });
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _hangUp();
    _sleep?.cancel();
    _client.close();
    _waits.forEach((waiting, limit) {
      limit.cancel();
      _finish(waiting);
    });
    final saved = _save();
    _stay = null; // From here on nobody can start anything new.
    await saved;
    await _changes.close();
    _session.dispose();
    _link.dispose();
  }

  // ── The live link ─────────────────────────────────────────────────────────

  Uri _at(String path) => _base.replace(path: '${_base.path}$path');

  /// Opens the live link now, unless there is one already or nobody needs it.
  void _connect() {
    _retry?.cancel();
    final stay = _stay;
    if (stay == null || _line != null || _asleep || _closed) return;
    // The port is spelled out because Dart knows no usual one for wss.
    final scheme = _base.isScheme('https') ? 'wss' : 'ws';
    final address = _at('/v1/live').replace(scheme: scheme, port: _base.port);
    _line = _Line(
      (onSound) => _dial(address, onSound),
      stay.session.token,
      _timing,
      from: stay.copy.placeAt(_clock()),
      onFrame: (line, frame) => _onFrame(stay, line, frame),
      onEnd: (line, code) => _onEnd(stay, line, code),
    );
  }

  void _hangUp() {
    _retry?.cancel();
    _line?.hangUp();
    _line = null;
  }

  void _onFrame(_Stay stay, _Line line, _Frame frame) {
    UserStatus? status() => db.find(Col.users, stay.session.userId)?.status;
    final before = status();
    final moved = frame.applyTo(db);
    stay.copy.note(frame, run: line.run, now: _clock());
    if (moved.isNotEmpty) {
      final after = status();
      if (after == null) {
        unawaited(_leave(const AppFault.signedOut('This account is no longer there.')));
        return;
      }
      _saveSoon ??= Timer(_timing.saveAfter, _save);
      if (after == UserStatus.blocked && before != after) _clearOut();
    }
    _link.value = Link.online;
    if (_session.value == null) {
      _letIn(stay);
    } else if (moved.isNotEmpty) {
      _changes.add(moved);
    }
    _behind.forEach((waiting, seq) {
      if (seq <= frame.seq) _finish(waiting);
    });
  }

  void _onEnd(_Stay stay, _Line line, int? code) {
    _line = null;
    if (!line.madeSense) stay.copy.place = null;
    // What the server says when a token is not valid or its session has ended.
    if (code == 4401) return unawaited(_leave(const AppFault.signedOut()));
    if (line.isOutdated) {
      // The next try would bring the same, so there is none until somebody opens the app again.
      _link.value = Link.outdated;
      stay.fault = _outdated;
      return _finish(stay.settled);
    }
    if (line.upFor >= _timing.steady) _downSince = null;
    _link.value = line.isUp ? Link.connecting : Link.offline;
    _retry = Timer(_nextPause(), _connect);
    // Whoever is signing in should not have to watch this fail for a whole minute.
    if (_clock().difference(_downSince!) >= _timing.reply) _finish(stay.settled);
  }

  /// Up to twice as long as the link has been down, so the pauses grow by themselves. The
  /// random part keeps phones that lost the server together from coming back all at once.
  Duration _nextPause() {
    final now = _clock();
    final down = now.difference(_downSince ??= now) * 2;
    final most = down.inMilliseconds.clamp(
      _timing.firstRetry.inMilliseconds * 2,
      _timing.lastRetry.inMilliseconds,
    );
    return Duration(milliseconds: (most * (0.5 + _random.nextDouble() / 2)).round());
  }

  /// Waits until the live link has brought change number [seq], so that a screen opened right
  /// after a command finds its data. Gives up quietly after a moment.
  Future<void> _catchUp(int seq) async {
    final line = _line;
    if (line == null || line.seq >= seq) return;
    final caughtUp = Completer<void>();
    _behind[caughtUp] = seq;
    await _wait(_timing.catchUp, caughtUp);
    _behind.remove(caughtUp);
    if (line.isUp && line.seq < seq) unawaited(_doubt(line, seq));
  }

  /// The server tells the phone that sent a command about it at once. When nothing comes, the
  /// line is dead, whatever the phone believes.
  Future<void> _doubt(_Line line, int seq) async {
    await _wait(_timing.silence);
    if (line.seq < seq && identical(line, _line)) line.giveUp();
  }

  // ── Commands ──────────────────────────────────────────────────────────────

  _Stay get _here {
    final stay = _stay;
    return stay == null || _session.value == null ? throw const AppFault.signedOut() : stay;
  }

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    final stay = _here;
    final body = jsonEncode(args);
    final path = '/v1/call/$method';
    if (Engine.lookups.contains(method)) {
      // This changes nothing, so it may run twice, and there is no change to wait for.
      final answer = await _ask(
        stay,
        'POST',
        path,
        headers: _jsonBody,
        body: utf8.encode(body),
        limit: _timing.long,
      );
      return answer.read((j) => j['result']);
    }
    // When no answer came, the command may still have run. Someone who tries the same thing
    // again means that one command, so it goes out under the same key and runs only once.
    final held = stay.unclear[method];
    final same = held != null && held.body == body && _clock().isBefore(held.until);
    final key = same ? held.key : _newKey();
    void hold() => stay.unclear[method] = (body: body, key: key, until: _clock().add(_keyLife));

    final _Answer answer;
    try {
      answer = await _ask(
        stay,
        'POST',
        path,
        headers: {..._jsonBody, 'Idempotency-Key': key},
        body: utf8.encode(body),
      );
    } on AppFault {
      hold();
      rethrow;
    }
    answer.isFinal ? stay.unclear.remove(method) : hold();
    final (result, seq) = answer.read((j) => (j['result'], j.integer('seq')));
    if (identical(stay, _stay)) await _catchUp(seq);
    return result;
  }

  String _newKey() =>
      List.generate(4, (_) => _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0')).join();

  static const _jsonBody = {'Content-Type': 'application/json; charset=utf-8'};
  static Map<String, String> _tokenOf(String token) => {'Authorization': 'Bearer $token'};

  /// Sends a request as the person in [stay], and acts on what the answer says about them.
  Future<_Answer> _ask(
    _Stay stay,
    String verb,
    String path, {
    Map<String, String> headers = const {},
    List<int>? body,
    Duration? limit,
  }) async {
    if (!identical(stay, _stay)) throw const AppFault.signedOut();
    // The server might take a command for something else by now, and nobody would see.
    if (_link.value == Link.outdated) throw _outdated;
    if (!_active) _stayAwake();
    _connect(); // Someone wants something, so the next try need not wait its turn.
    final _Answer answer;
    try {
      answer = await _send(
        verb,
        path,
        headers: {..._tokenOf(stay.session.token), ...headers},
        body: body,
        limit: limit,
      );
    } on AppFault catch (e) {
      // What stopped this will have stopped the live link too, only it does not know yet.
      final line = identical(stay, _stay) ? _line : null;
      if (e.code == 'offline' && line != null && line.isUp) line.giveUp();
      rethrow;
    }
    if (!identical(stay, _stay)) return answer;
    if (answer.status == 401 && answer.isClear) {
      unawaited(_leave(answer.fault));
    } else {
      if (answer.status == 403 && answer.fault.code == 'blocked') _shut(stay);
      _connect(); // The server can be reached after all.
    }
    return answer;
  }

  /// Sends a request and waits for the whole answer, all within one [limit].
  ///
  /// A connection that broke gets one more try. That is safe for commands because their key
  /// keeps the server from running them twice.
  Future<_Answer> _send(
    String verb,
    String path, {
    Map<String, String> headers = const {},
    List<int>? body,
    Duration? limit,
    bool retry = true,
  }) async {
    final stop = Completer<void>();
    unawaited(_wait(limit ?? _timing.reply, stop));
    var canRetry = retry, canPause = true;
    try {
      while (true) {
        try {
          final answer = await _request(
            _client,
            verb,
            _at(path),
            stop.future,
            headers: headers,
            body: body,
          );
          final pause = canPause ? answer.askedPause : null;
          if (pause == null || pause > _timing.politeWait) return answer;
          canPause = false;
          await _wait(pause);
        } on Exception catch (e) {
          if (stop.isCompleted) throw _noAnswer;
          if (_isBadCertificate(e)) {
            throw const AppFault(
              'not-secure',
              'The secure connection to the shop could not be checked. Try another network.',
            );
          }
          if (!canRetry) throw const AppFault.offline();
          canRetry = false;
          await _wait(_timing.breather);
        }
      }
    } finally {
      _finish(stop);
    }
  }

  /// One request with its whole answer, but never past [stop]. The client by itself only gives
  /// up on a request once it is connected.
  static Future<_Answer> _request(
    http.Client client,
    String verb,
    Uri address,
    Future<void> stop, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) {
    final request = http.AbortableRequest(verb, address, abortTrigger: stop)
      ..followRedirects = false
      ..headers.addAll(headers);
    if (body != null) request.bodyBytes = body;
    return Future.any([
      client.send(request).then(http.Response.fromStream).then(_Answer.of),
      stop.then((_) => throw _noAnswer),
    ]);
  }

  static const _noAnswer = AppFault(
    'no-answer',
    'The shop is taking too long to answer. Check your connection and try again.',
  );

  static bool _isBadCertificate(Exception e) =>
      e is TlsException && '$e'.contains('CERTIFICATE_VERIFY_FAILED');

  // ── Photos ────────────────────────────────────────────────────────────────

  static final _photoId = RegExp(r'^pic_[A-Za-z0-9_-]+$');

  @override
  Future<String> putPhoto(Uint8List bytes) async {
    final stay = _here;
    final type = _photoType(bytes);
    if (type == null) {
      throw const AppFault('bad-input', 'Choose a photo saved as JPEG, PNG or WebP.');
    }
    if (bytes.length > _largestPhoto) {
      throw const AppFault('too-large', 'That photo is too large. Choose one under 6 MB.');
    }
    final answer = await _ask(
      stay,
      'POST',
      '/v1/photos',
      headers: {'Content-Type': type},
      body: bytes,
      limit: _timing.long,
    );
    final id = answer.read((j) => j.str('id'));
    if (identical(stay, _stay) && _photoId.hasMatch(id)) _keepPhoto(id, bytes);
    return id;
  }

  @override
  Future<Uint8List?> photo(String id) async {
    final stay = _stay;
    if (stay == null || !_photoId.hasMatch(id)) return null;
    return _photos.near(id) ?? await (stay.fetching[id] ??= _fetchPhoto(stay, id));
  }

  Future<Uint8List?> _fetchPhoto(_Stay stay, String id) async {
    try {
      final saved = await _photos.far(id);
      if (!identical(stay, _stay)) return null;
      if (saved != null) {
        _photos.keepNear(id, saved);
        return saved;
      }
      final answer = await _inLane(() => _ask(stay, 'GET', '/v1/photos/$id', limit: _timing.long));
      // Not after they left, or it would still be here for the next person.
      if (!identical(stay, _stay)) return null;
      if (answer.status != 200 || _photoType(answer.body) == null) return null;
      _keepPhoto(id, answer.body);
      return answer.body;
    } on AppFault {
      return null;
    } finally {
      unawaited(stay.fetching.remove(id));
    }
  }

  /// A page full of photos would open as many connections at once, and commands would have to
  /// share the line with all of them. So only a few are on their way at a time.
  Future<T> _inLane<T>(Future<T> Function() work) {
    final lane = _nextLane = (_nextLane + 1) % _lanes.length;
    final done = _lanes[lane].then((_) => work());
    _lanes[lane] = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  void _keepPhoto(String id, Uint8List bytes) {
    _photos.keepNear(id, bytes);
    unawaited(_onDisk(() => _photos.keepFar(id, bytes)));
  }

  // ── Saving ────────────────────────────────────────────────────────────────

  /// Writes the copy now, if there is anything new in it.
  Future<void> _save() {
    _saveSoon?.cancel();
    _saveSoon = null;
    final stay = _stay;
    if (stay == null || !stay.copy.isUnsaved) return _disk;
    stay.copy.isUnsaved = false;
    return _onDisk(() async {
      await stay.copy.shorten();
      await _files.writeBytes(_copyFile, await stay.copy.toFile('$_base', stay.session.userId));
    });
  }

  /// Removes what is kept of the last person: the token, the copy and the photos. The token goes
  /// first, so stopping half-way can never leave anyone signed in. The server hears nothing of
  /// this, only [signOut] tells it.
  Future<void> wipe() {
    _photos.clearNear();
    unawaited(_onDisk(() => _secrets.write(_secret, null)));
    unawaited(_onDisk(() => _files.erase(_copyFile)));
    return _onDisk(_photos.wipe);
  }

  /// One thing at a time and in order, so that clearing up after one person can never hit the
  /// next one. The copy is a convenience: when the phone is full, the app works without it.
  Future<void> _onDisk(Future<void> Function() work) =>
      _disk = _disk.then((_) => work()).catchError((Object e) => debugPrint('Not saved: $e'));

  // ── Waiting ───────────────────────────────────────────────────────────────

  /// Waits for [event], until [limit] has passed or this is closed. Without an [event] it is a
  /// pause.
  Future<void> _wait(Duration limit, [Completer<void>? event]) {
    final done = event ?? Completer<void>();
    if (_closed) _finish(done);
    if (done.isCompleted) return Future.value();
    _waits[done] = Timer(limit, () => _finish(done));
    return done.future.whenComplete(() => _waits.remove(done)?.cancel());
  }

  static void _finish(Completer<void> waiting) {
    if (!waiting.isCompleted) waiting.complete();
  }

  // ── Finding a server ──────────────────────────────────────────────────────

  /// Finds the shop behind an address someone typed, such as `shop.example.com`,
  /// `192.168.1.10:8080` or a full link, and returns the address to use and the shop's name.
  ///
  /// It has to be https, except inside the shop's own network or on this phone. There a
  /// certificate is hard to come by, and what is sent does not cross the internet. With
  /// [onlySecure] it has to be https there too.
  static Future<({Uri address, String name})> checkServer(
    String typed, {
    bool onlySecure = false,
    http.Client? client,
    Duration limit = const Duration(seconds: 6),
  }) async {
    final (:address, :scheme) = _addressIn(typed, onlySecure: onlySecure);
    final isLocal = _isLocal(address.host), mayBePlain = isLocal && !onlySecure;
    final asker = client ?? IOClient(HttpClient()..connectionTimeout = limit);
    Future<({Uri address, String name})> hello(String scheme) => _hello(
      asker,
      address.replace(scheme: scheme),
      limit,
      isLocal: isLocal,
      onlySecure: onlySecure,
    );
    // Both at once saves a wait. Asking for the name gives nothing away, so plain http is tried
    // even where it may not be used, to tell "not secure" from "not there".
    final secure = scheme == 'http' && mayBePlain ? null : hello('https');
    final plain = scheme == 'https' ? null : hello('http');
    plain?.ignore();
    final faults = <AppFault>[];
    try {
      for (final asked in [secure, plain].nonNulls) {
        try {
          final found = await asked;
          if (found.address.isScheme('https') || mayBePlain) return found;
          faults.add(_notSecure(found.address, isLocal: false, onlySecure: onlySecure));
        } on AppFault catch (e) {
          faults.add(e);
        }
      }
    } finally {
      if (client == null) asker.close();
    }
    // Two ways in failed. The one that got further says more about what is wrong.
    const byProgress = [
      'not-found',
      'not-secure',
      'not-ours',
      'bad-certificate',
      'server-down',
      'newer-server',
    ];
    int progress(AppFault fault) => byProgress.indexOf(fault.code);
    throw faults.reduce((a, b) => progress(b) > progress(a) ? b : a);
  }

  /// Reads what was typed. People paste what their browser shows, so the rest is dropped.
  static ({Uri address, String? scheme}) _addressIn(String typed, {required bool onlySecure}) {
    final text = typed.trim();
    if (text.isEmpty) throw const AppFault('bad-input', 'Enter the address of the shop.');
    final link = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    final isUsable =
        link != null &&
        (link.isScheme('https') || link.isScheme('http')) &&
        link.userInfo.isEmpty &&
        link.port > 0 &&
        link.port < 1 << 16 &&
        (RegExp(r'^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$').hasMatch(link.host) ||
            InternetAddress.tryParse(link.host) != null);
    if (!isUsable) {
      throw AppFault(
        'bad-input',
        'That does not look like an address. Try something like shop.example.com'
            '${onlySecure ? '' : ' or 192.168.1.10:8080'}.',
      );
    }
    return (
      address: Uri(
        scheme: 'https',
        host: link.host,
        port: link.hasPort ? link.port : null,
        path: link.path.replaceFirst(RegExp(r'(/v1(/.*)?|/+)$'), ''),
      ),
      scheme: text.contains('://') ? link.scheme : null,
    );
  }

  static Future<({Uri address, String name})> _hello(
    http.Client client,
    Uri address,
    Duration limit, {
    required bool isLocal,
    required bool onlySecure,
  }) async {
    final where = address.authority;
    final stop = Completer<void>();
    final timer = Timer(limit, stop.complete);
    try {
      final hello = address.replace(path: '${address.path}/v1/hello');
      final answer = await _request(client, 'GET', hello, stop.future);
      if (answer.isUnavailable) throw answer.fault;
      switch (answer.status == 200 ? answer.json : null) {
        case {'app': 'medicine-app', 'protocol': final int protocol, 'name': final String name}:
          return protocol <= _protocol ? (address: address, name: name) : throw _outdated;
        default:
          throw AppFault(
            'not-ours',
            '$where answered, but there is no $appName shop there. Check the address with the pharmacy.',
          );
      }
    } on TlsException catch (e) {
      if (!_isBadCertificate(e)) {
        throw _notSecure(address, isLocal: isLocal, onlySecure: onlySecure);
      }
      throw AppFault(
        'bad-certificate',
        'The security certificate of $where is not valid, so the app did not connect. '
            'Ask the pharmacy to check it.',
      );
    } on Exception catch (e) {
      if (e is AppFault && e.code != _noAnswer.code) rethrow;
      throw AppFault('not-found', switch (isLocal) {
        false => 'Nothing answered at $where. Check the address and your internet connection.',
        // iOS asks about the local network at the first try, which fails while it asks.
        true when defaultTargetPlatform == TargetPlatform.iOS =>
          'Nothing answered at $where. Check that this phone is on the same Wi-Fi and may find '
              'devices on it, then try again.',
        true =>
          'Nothing answered at $where. Check the address and that this phone is on the same '
              'Wi-Fi.',
      });
    } finally {
      timer.cancel();
    }
  }

  static AppFault _notSecure(Uri address, {required bool isLocal, required bool onlySecure}) =>
      AppFault(
        'not-secure',
        onlySecure
            ? '${address.authority} does not offer a secure connection, so others could read what '
                  'you send. To keep you safe, the app did not connect. Ask the pharmacy for an '
                  'address that begins with https.'
            : isLocal
            ? '${address.authority} does not offer a secure connection. Try it without https:// in '
                  'front.'
            : '${address.authority} does not offer a secure connection, so others could read what '
                  'you send. That is only allowed inside the shop, on its own Wi-Fi.',
      );

  /// Whether [host] can only be on this phone or in the same building.
  static bool _isLocal(String host) {
    if (RegExp(r'(^|\.)(localhost|local)$').hasMatch(host)) return true;
    final address = InternetAddress.tryParse(host);
    if (address == null) return false;
    if (address.isLoopback || address.isLinkLocal) return true;
    final [a, b, ...] = address.rawAddress;
    if (address.type == InternetAddressType.IPv6) return a & 0xfe == 0xfc;
    return a == 10 || (a == 172 && b & 0xf0 == 16) || (a == 192 && b == 168);
  }
}

/// What came back for a request.
final class _Answer {
  _Answer._(this._response, this.json);

  static Future<_Answer> of(http.Response response) async {
    final body = response.bodyBytes;
    if (_photoType(body) != null) return _Answer._(response, null);
    final json = body.length < _large ? _jsonIn(body) : await compute(_jsonIn, body);
    return _Answer._(response, json);
  }

  static Json? _jsonIn(Uint8List body) {
    try {
      return asJson(jsonDecode(utf8.decode(body)));
    } on FormatException {
      return null;
    }
  }

  final http.Response _response;

  int get status => _response.statusCode;
  Uint8List get body => _response.bodyBytes;

  /// Null for a photo, and when someone other than the shop's server wrote this, such as a
  /// hotel network that wants people to sign in first.
  final Json? json;

  /// Whether the shop's server itself decided this.
  bool get isClear => switch (json) {
    {'code': String _, 'message': String _} => true,
    final j => j != null && status == 200,
  };

  /// Whether it is certain what became of a command. Being told to slow down is not about the
  /// command at all, so an earlier try may still have worked.
  bool get isFinal => isClear && status < 500 && status != 429;

  /// The server is stopped, and whatever stands in front of it says so.
  bool get isUnavailable => !isClear && status >= 502 && status <= 504;

  AppFault get fault => switch (json) {
    // The app can do more than a server from before it, and has to say so in its own words.
    {'code': 'unknown'} => const AppFault(
      'older-server',
      "Sorry, this pharmacy's server is too old for that. Please ask the pharmacy to update it.",
    ),
    {'code': final String code, 'message': final String message} => AppFault(code, message),
    _ when isUnavailable => const AppFault(
      'server-down',
      'The shop cannot be reached right now. Please try again in a few minutes.',
    ),
    _ when status == 413 => const AppFault('too-large', 'That is too large to send.'),
    _ => const AppFault(
      'not-the-shop',
      'Something on this network stands between you and the shop. Try another network.',
    ),
  };

  /// How long the server wants a rest, when it says so.
  Duration? get askedPause {
    final seconds = status == 429 ? int.tryParse(_response.headers['retry-after'] ?? '') : null;
    return seconds == null ? null : Duration(seconds: seconds);
  }

  /// The part [from] looks for, or the fault this carries.
  T read<T>(T Function(Json) from) {
    final j = json;
    if (status != 200 || j == null) throw fault;
    try {
      return from(j);
    } on FormatException {
      throw const AppFault('server', 'Something went wrong on the server. Please try again.');
    }
  }
}

/// One person's stay, from signing in to signing out. Work that ends after they left compares
/// its stay with the current one, so nothing of theirs reaches the next person.
final class _Stay {
  _Stay(this.session, this.copy);

  final Session session;
  final _Copy copy;

  /// Done once their data is in, or once they left without it.
  final settled = Completer<void>();

  /// Why they could not come in, or had to leave.
  AppFault? fault;

  /// By name, the last command that got no clear answer.
  final Map<String, ({String body, String key, DateTime until})> unclear = {};

  /// Photos on their way, so that the same one is never fetched twice at once.
  final Map<String, Future<Uint8List?>> fetching = {};
}

/// How far a phone has followed the server: which run of it, and the number of the last
/// message taken in.
typedef _Place = ({String run, int seq});

/// The copy that is kept on the phone: the last message that had everything, and every change
/// since, word for word. Writing all records out again for each save would hold up the screen.
final class _Copy {
  _Copy() : _frames = [], _loadedAt = DateTime(0);
  _Copy._saved(this._frames, this.place, this._loadedAt);

  final List<String> _frames;

  /// How far these messages go. The server leaves out what came before, so this must never
  /// claim more than is in them. Null when a new link has to start from nothing.
  _Place? place;

  /// When everything last came in, by the clock of this phone.
  DateTime _loadedAt;

  /// Whether there is anything that the file does not have yet.
  bool isUnsaved = false;

  static const _longestLife = Duration(days: 14);

  /// Where a new link may go on from. After two weeks everything has to come again once: a
  /// full load leaves out work that was finished long ago, and nothing else takes that off
  /// the phone.
  _Place? placeAt(DateTime now) {
    final age = now.difference(_loadedAt);
    // Negative when the clock was set back, and then it says nothing.
    return age.isNegative || age > _longestLife ? null : place;
  }

  /// Adds a message from the server's [run]. One without a change still tells how far this goes.
  void note(_Frame frame, {required String? run, required DateTime now}) {
    if (frame.reset) {
      _frames.clear();
      _loadedAt = now;
    }
    if (frame.hasChange) _frames.add(frame.text);
    final reached = run == null ? null : (run: run, seq: frame.seq);
    if (frame.hasChange || reached != place) isUnsaved = true;
    place = reached;
  }

  /// Keeps [rest] and nothing else. It is not from the server, which cannot go on from it.
  void keepOnly(Delta rest) {
    _frames
      ..clear()
      ..add(jsonEncode({'delta': rest.toJson()}));
    place = null;
    isUnsaved = true;
  }

  /// Folds a long tail of changes into one message that has everything.
  Future<void> shorten() async {
    final before = [..._frames];
    final tail = before.skip(1).fold(0, (total, frame) => total + frame.length);
    if (tail < max(_large, before.first.length ~/ 4)) return;
    final whole = await compute(_fold, before);
    // Unless everything came again meanwhile and made all of this old.
    if (identical(_frames.first, before.first)) _frames.replaceRange(0, before.length, [whole]);
  }

  /// What [_readCopy] reads: a line about the copy, and then one for each message.
  Future<Uint8List> toFile(String server, String userId) async {
    final about = {
      'server': server,
      'userId': userId,
      'run': ?place?.run,
      'seq': ?place?.seq,
      'loadedAt': _loadedAt.millisecondsSinceEpoch,
      'messages': _frames.length,
    };
    final lines = [jsonEncode(about), ..._frames];
    final length = lines.fold(0, (total, line) => total + line.length);
    return length < _large ? _inBytes(lines) : await compute(_inBytes, lines);
  }
}

/// One connection of the live link, from dialling to its end. After [hangUp] it stays silent.
final class _Line {
  _Line(
    LiveLink Function(void Function() onSound) dial,
    String token,
    RemoteTiming timing, {
    required this.from,
    required this.onFrame,
    required this.onEnd,
  }) {
    // On a slow connection the first message takes long. As long as parts of it come in, the
    // line is alive, so this goes by any sound and not by whole messages.
    _patience = Timer(timing.dial, giveUp);
    _live = dial(() {
      if (_isOver) return;
      _patience.cancel();
      _patience = Timer(timing.quiet, giveUp);
    });
    _live.channel.ready.then((_) {
      final hello = {'token': token, 'run': ?from?.run, 'seq': ?from?.seq};
      if (!_isOver) _live.channel.sink.add(jsonEncode(hello));
    }, onError: (_) {}); // The stream ends too, and that is where it is dealt with.
    _frames = _live.channel.stream.listen(
      _read,
      onError: (_) {},
      onDone: () => _end(_live.channel.closeCode),
    );
  }

  /// How far the phone is, for the server to go on from. Null asks for everything.
  final _Place? from;
  final void Function(_Line line, _Frame frame) onFrame;
  final void Function(_Line line, int? code) onEnd;

  late final LiveLink _live;
  late final StreamSubscription<Object?> _frames;
  late Timer _patience;
  final _up = Stopwatch();
  bool _isOver = false;

  /// The number of the last change that came in. The first message makes a line count as up.
  int seq = -1;
  bool get isUp => seq >= 0;
  Duration get upFor => _up.elapsed;

  /// Which run of the server this is. Only the first message says so.
  String? run;

  /// False after a message that cannot be right. The phone and the server no longer agree
  /// then, so the next line has to start from nothing.
  bool madeSense = true;

  /// Whether the server is too new for this app.
  bool isOutdated = false;

  void _read(Object? message) {
    if (message is! String) return _reject();
    if (message.length >= _large) {
      // Read away from the UI thread. Those behind it have to wait, so the order holds.
      final read = compute(_Frame.read, message);
      return _frames.pause(read.then(_take, onError: _misread));
    }
    final _Frame frame;
    try {
      frame = _Frame.read(message);
    } on Object catch (e) {
      return _misread(e);
    }
    _take(frame);
  }

  void _misread(Object error) {
    if (_isOver) return;
    isOutdated = error is AppFault;
    if (isOutdated) return giveUp();
    debugPrint('The server sent something unreadable: ${_gist(error)}');
    _reject();
  }

  void _take(_Frame frame) {
    if (_isOver) return;
    if (!isUp) {
      // Changes mean nothing without what they build on. So first comes everything, unless
      // this line asked to go on from what the phone has, and that is what the server does.
      final from = this.from;
      final goesOn = from != null && frame.run == from.run && frame.seq >= from.seq;
      if (!frame.reset && !goesOn) return _reject();
      run = frame.run;
      _up.start();
    }
    seq = frame.seq;
    onFrame(this, frame);
  }

  void _reject() {
    if (_isOver) return;
    madeSense = false;
    giveUp();
  }

  /// Ends a line that is of no use any more, as if it had dropped.
  void giveUp() => _end(null);

  void _end(int? code) {
    if (_isOver) return;
    hangUp();
    onEnd(this, code);
  }

  void hangUp() {
    _isOver = true;
    _patience.cancel();
    unawaited(_frames.cancel());
    _live.drop();
  }
}

/// One message on the live link, with its records already read. That is most of the work, and
/// for a large message it happens away from the UI thread.
final class _Frame {
  _Frame._(this.text, Json j, Delta delta, this._rows, this._touched)
    : seq = j.integer('seq'),
      run = j.strOrNull('run'),
      hasChange = j['delta'] != null,
      reset = delta.reset,
      _removes = delta.removes;

  factory _Frame.read(String text) {
    final j = asJson(jsonDecode(text));
    // Before all else, because a later version may write everything else in another way.
    if (j['protocol'] case final int protocol when protocol > RemoteBackend._protocol) {
      throw RemoteBackend._outdated;
    }
    final delta = j.objOrNull('delta', Delta.fromJson) ?? const Delta();
    final rows = Db();
    final touched = rows.apply(Delta(reset: delta.reset, puts: delta.puts));
    return _Frame._(text, j, delta, rows, touched);
  }

  /// The message as it came in, for the copy on the phone.
  final String text;
  final int seq;
  final String? run;

  /// Whether this says more than how far the server is.
  final bool hasChange;

  /// Whether this is everything, and not only what changed.
  final bool reset;
  final Db _rows;
  final Set<Col<Entity>> _touched;
  final Map<Col<Entity>, List<String>> _removes;

  /// Returns what changed.
  Set<Col<Entity>> applyTo(Db db) {
    if (reset) db.clear();
    db.takeIn(_rows);
    return {..._touched, ...db.apply(Delta(removes: _removes))};
  }
}

/// Photos seen lately: the last few in memory, more of them on disk.
final class _PhotoShelf {
  _PhotoShelf(this._files);

  static const _list = 'server/photos.json';
  static const _mostNear = 16 << 20;
  static const _mostFar = 64 << 20;

  final Files _files;

  /// Oldest first, like the photos on disk with their sizes.
  final Map<String, Uint8List> _near = {};
  Map<String, int>? _far;

  static String _file(String id) => 'server/photos/$id';

  Uint8List? near(String id) {
    final bytes = _near.remove(id);
    return bytes == null ? null : _near[id] = bytes;
  }

  void keepNear(String id, Uint8List bytes) {
    _near
      ..remove(id)
      ..[id] = bytes;
    var total = _near.values.fold(0, (total, b) => total + b.length);
    while (total > _mostNear && _near.length > 1) {
      total -= _near.remove(_near.keys.first)!.length;
    }
  }

  void clearNear() => _near.clear();

  Future<Uint8List?> far(String id) async {
    try {
      final bytes = await _files.readBytes(_file(id));
      return bytes == null || _photoType(bytes) == null ? null : bytes;
    } on Object {
      return null;
    }
  }

  Future<void> keepFar(String id, Uint8List bytes) async {
    final far = await _listed();
    far
      ..remove(id)
      ..[id] = bytes.length;
    var total = far.values.fold(0, (total, size) => total + size);
    while (total > _mostFar && far.length > 1) {
      final oldest = far.keys.first;
      total -= far.remove(oldest)!;
      await _files.erase(_file(oldest));
    }
    // Listed before it is there: a photo that nobody lists could never be found and removed.
    await _files.writeText(_list, jsonEncode(far));
    await _files.writeBytes(_file(id), bytes);
  }

  Future<void> wipe() async {
    for (final id in (await _listed()).keys) {
      await _files.erase(_file(id));
    }
    await _files.erase(_list);
    _far = null;
  }

  Future<Map<String, int>> _listed() async {
    if (_far case final far?) return far;
    try {
      final text = await _files.readText(_list);
      return _far = {...asJson(jsonDecode(text ?? '{}')).cast<String, int>()};
    } on Object {
      return _far = {};
    }
  }
}

/// What went wrong, for the log. The rest of a [FormatException] quotes the data, which may be
/// about someone's health.
String _gist(Object error) => error is FormatException ? error.message : '$error';

/// Text at least this long is read and written away from the UI thread.
const _large = 100000;

/// Reads what was saved last time. Throws when it is damaged or not from this person.
({Db rows, _Copy copy}) _readCopy(({Uint8List bytes, String server, String userId}) file) {
  final [first, ...frames] = utf8.decode(file.bytes).split('\n');
  final about = asJson(jsonDecode(first));
  if (about['server'] != file.server || about['userId'] != file.userId) {
    throw const FormatException('It belongs to someone else.');
  }
  final rows = _rowsOf(frames);
  // A file that was cut off between two messages would claim to go further than it does.
  final isWhole = frames.length == about['messages'];
  if (!isWhole || !rows.hasShop || rows.find(Col.users, file.userId) == null) {
    throw const FormatException('Something is missing.');
  }
  final place = switch (about) {
    {'run': final String run, 'seq': final int seq} => (run: run, seq: seq),
    _ => null,
  };
  return (rows: rows, copy: _Copy._saved(frames, place, about.date('loadedAt')));
}

/// JSON never needs a line break, so each line stays in one piece.
Uint8List _inBytes(List<String> lines) =>
    utf8.encode([for (final line in lines) line.replaceAll('\n', ' ')].join('\n'));

/// Turns everything and the changes after it into one message. It never looks at what is in a
/// record: something that only the next version of the app understands has to be there still
/// when that is installed, because the server will not send it again.
String _fold(List<String> frames) {
  const none = <String, Object?>{};
  final all = <String, Map<Object?, Object?>>{};
  for (final text in frames) {
    final delta = asJson(asJson(jsonDecode(text))['delta']);
    asJson(delta['puts'] ?? none).forEach((col, rows) {
      final known = all[col] ??= {};
      for (final row in rows! as List<Object?>) {
        known[asJson(row)['id']] = row;
      }
    });
    asJson(delta['removes'] ?? none).forEach((col, ids) {
      (ids! as List<Object?>).forEach((all[col] ??= {}).remove);
    });
  }
  return jsonEncode({
    'delta': {
      'reset': true,
      'puts': {
        for (final MapEntry(key: col, value: rows) in all.entries) col: [...rows.values],
      },
    },
  });
}

Db _rowsOf(List<String> frames) {
  final db = Db();
  for (final text in frames) {
    db.apply(asJson(jsonDecode(text)).obj('delta', Delta.fromJson));
  }
  return db;
}

/// What kind of photo this is, going by its first bytes. Null when it is none.
String? _photoType(Uint8List bytes) => switch (bytes) {
  [0xFF, 0xD8, 0xFF, ...] => 'image/jpeg',
  [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...] => 'image/png',
  [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] => 'image/webp',
  _ => null,
};

/// Keeps hold of the socket itself. Closing a WebSocket waits for the other side to agree, and
/// a dead line never answers.
LiveLink _openLive(Uri address, void Function() onSound) {
  ConnectionTask<Socket>? dialled;
  var isDropped = false;
  void destroy() {
    dialled?.cancel();
    dialled?.socket.then((socket) => socket.destroy()).ignore();
  }

  final client = HttpClient()
    ..findProxy = null
    ..connectionFactory = (url, _, _) async {
      final task = dialled = await (url.isScheme('https')
          ? SecureSocket.startConnect(url.host, url.port)
          : Socket.startConnect(url.host, url.port));
      if (isDropped) destroy();
      return ConnectionTask.fromSocket(
        task.socket.then((socket) => _Wire(socket, onSound)),
        task.cancel,
      );
    };
  return (
    channel: IOWebSocketChannel.connect(address, customClient: client),
    drop: () {
      isDropped = true;
      destroy();
    },
  );
}

/// The socket below the live link, which tells when anything comes in. A WebSocket keeps pings
/// and the parts of a message to itself.
final class _Wire extends StreamView<Uint8List> implements Socket {
  _Wire(this._socket, void Function() onSound)
    : super(
        _socket.map((bytes) {
          onSound();
          return bytes;
        }),
      );

  final Socket _socket;

  @override
  InternetAddress get address => _socket.address;
  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
  @override
  int get port => _socket.port;
  @override
  int get remotePort => _socket.remotePort;
  @override
  bool setOption(SocketOption option, bool enabled) => _socket.setOption(option, enabled);
  @override
  void add(List<int> bytes) => _socket.add(bytes);
  @override
  Future<void> addStream(Stream<List<int>> stream) => _socket.addStream(stream);
  @override
  Future<void> flush() => _socket.flush();
  @override
  Future<void> get done => _socket.done;
  @override
  Future<void> close() => _socket.close();
  @override
  void destroy() => _socket.destroy();

  /// Dart's HTTP client uses nothing else of a socket.
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

extension on Db {
  /// Adds every record of [other], and replaces those that are here already.
  void takeIn(Db other) {
    for (final col in Col.values) {
      for (final row in other.all<Entity>(col)) {
        put(col, row);
      }
    }
  }
}

extension on Files {
  /// Deletes a file together with the draft that a crash may have left beside it: a new write
  /// takes the place of that draft. A full phone refuses the write, but the file still goes.
  Future<void> erase(String name) async {
    try {
      await writeText(name, '');
    } on Object catch (e) {
      debugPrint('Not overwritten: $e');
    }
    await delete(name);
  }
}
