import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:shelf/shelf.dart';

import 'calls.dart';
import 'limits.dart';
import 'pace.dart';
import 'photos.dart';
import 'sessions.dart';
import 'shop.dart';

/// The version of what PROTOCOL.md describes. It goes up when an older app could no longer cope.
const protocolVersion = 1;

/// The HTTP side of the server, as described in PROTOCOL.md. Live connections are not here.
final class Api {
  Api(
    this._shop,
    this._calls,
    this._photos,
    this._limits, {
    required this.addressOf,
    required this.webOrigin,
    required this._warn,
  });

  final Shop _shop;
  final Calls _calls;
  final Photos _photos;
  final Limits _limits;
  final void Function(String) _warn;

  /// Whom to count a request under.
  final String Function(Request) addressOf;

  /// The one website whose pages may call this server, such as `https://shop.example.com`.
  final String? webOrigin;

  /// Longest request in bytes, for signing in and up and for calls.
  static const _shortBody = 8 << 10;
  static const _longBody = 256 << 10;

  /// Answers [request]. Whatever goes wrong becomes an answer with a status and a code, so this
  /// never throws.
  Future<Response> handle(Request request) async {
    Response response;
    try {
      response = await _route(request);
    } on SlowDown catch (e) {
      response = _refusal(429, 'slow-down', e.message, {'retry-after': '${e.seconds}'});
    } on AppFault catch (e) {
      response = _refusal(_statusOf(e.code), e.code, e.message);
    } on FormatException catch (e) {
      response = _refusal(400, 'bad-input', e.message);
    } on HttpException {
      // The phone hung up half-way, so nobody is going to read this.
      response = _refusal(400, 'bad-input', 'The request did not arrive completely.');
    } catch (error, stack) {
      // Only the kind of error, since its message may quote what somebody wrote.
      _warn('A request failed with ${error.runtimeType}.\n$stack');
      response = _refusal(500, 'server', 'Something went wrong on the server. Please try again.');
    }
    await _finishReading(request);
    return response.change(headers: {..._safety, ..._corsFor(request)});
  }

  Future<Response> _route(Request request) => switch ((request.method, request.url.pathSegments)) {
    ('OPTIONS', _) => _preflight(request),
    ('GET', ['v1', 'hello']) => _hello(),
    ('POST', ['v1', 'signin']) => _signIn(request),
    ('POST', ['v1', 'signup']) => _signUp(request),
    ('POST', ['v1', 'signout']) => _signOut(request),
    ('POST', ['v1', 'call', final method]) => _call(request, method),
    ('POST', ['v1', 'photos']) => _addPhoto(request),
    ('GET', ['v1', 'photos', final id]) => _photo(request, id),
    ('GET', ['v1', 'live']) => throw const AppFault('bad-input', 'Use a WebSocket for this.'),
    _ => throw const AppFault('unknown', 'There is nothing here.'),
  };

  // ── What can be asked for ─────────────────────────────────────────────────

  Future<Response> _hello() async {
    final shop = _shop.db.shop;
    return _json({
      // By this the app recognises a server that it can talk to.
      'app': 'medicine-app',
      'protocol': protocolVersion,
      'name': shop.name,
      'open': shop.openOn(_shop.now()),
      if (shop.privacyUrl.isNotEmpty) 'privacy': shop.privacyUrl,
    });
  }

  Future<Response> _signIn(Request request) async {
    final form = await _read(request, _shortBody);
    final login = form.str('login');
    final password = form.str('password');
    final address = addressOf(request);
    // However it is written, it is the same account.
    final account = loginKey(login);

    _limits.addresses.start(address);
    try {
      _limits.accounts.start(account);
    } on SlowDown {
      _limits.addresses.takeBack(address);
      rethrow;
    }
    try {
      final session = await _calls.signIn(login, password);
      _limits.accounts.clear(account);
      _limits.addresses.takeBack(address);
      return _json(session.toJson());
    } on Object catch (error) {
      // Only a wrong password counts. When something else went wrong, such as too many others who
      // sign in at this moment, nobody has learned anything about it.
      if (error is! AppFault || error.code != 'bad-login') {
        _limits.accounts.takeBack(account);
        _limits.addresses.takeBack(address);
      }
      rethrow;
    }
  }

  Future<Response> _signUp(Request request) async {
    final form = await _read(request, _shortBody);
    _limits.signUps.take(addressOf(request));
    return _json((await _calls.signUp(SignUp.fromJson(form))).toJson());
  }

  Future<Response> _signOut(Request request) async {
    final me = _me(request);
    await _shop.change(() => _shop.sessions.end(me));
    return _json({});
  }

  Future<Response> _call(Request request, String method) async {
    final me = _me(request);
    (method == 'moveRider' ? _limits.moves : _limits.calls).take(me.id);
    final args = await _read(request, _longBody);
    final key = request.headers['idempotency-key'];
    final (:result, :seq) = await _calls.run(me, method, args, key: key);
    return result is List<Object?>
        ? Response.ok(_written(result, seq), headers: _isJson)
        : _json({'result': result, 'seq': seq});
  }

  Future<Response> _addPhoto(Request request) async {
    final me = _unblocked(request);
    _limits.uploads.take(me.userId);
    final picture = _body(
      request,
      Photos.largest,
      'That photo is too big. Please choose one under 6 MB.',
    );
    return _json({'id': await _photos.add(me, picture)});
  }

  Future<Response> _photo(Request request, String id) async {
    final me = _unblocked(request);
    _limits.views.take(me.id);
    final photo = _photos.open(_shop.userOf(me), id);
    // The same answer whether it does not exist or is not for them.
    if (photo == null) throw const AppFault.notFound('That photo is not available.');
    return Response.ok(
      photo.file.openRead(),
      headers: {
        'content-type': photo.type,
        'content-length': '${await photo.file.length()}',
        // A photo never changes, so a phone needs to fetch it only once.
        'cache-control': 'private, max-age=31536000, immutable',
      },
    );
  }

  SignedIn _me(Request request) {
    final [scheme, token] = switch (request.headers['authorization']?.split(' ')) {
      [final scheme, final token] => [scheme, token],
      _ => ['', ''],
    };
    final session = scheme.toLowerCase() == 'bearer' ? _shop.sessions.find(token) : null;
    return session ?? (throw const AppFault.signedOut());
  }

  /// Like [_me], but only for people who are not blocked. For calls the engine sees to that.
  SignedIn _unblocked(Request request) {
    final me = _me(request);
    if (_shop.userOf(me).status == UserStatus.blocked) {
      throw const AppFault.blocked();
    }
    return me;
  }

  // ── Reading ───────────────────────────────────────────────────────────────

  /// The body of [request] as JSON. It can have [most] bytes, and an empty one counts as `{}`.
  Future<Json> _read(Request request, int most) async {
    final bytes = BytesBuilder(copy: false);
    await _body(request, most, 'That is too much at once.').forEach(bytes.add);
    if (bytes.isEmpty) return {};
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(bytes.takeBytes()));
    } on FormatException {
      throw const AppFault('bad-input', 'The request is not valid JSON.');
    }
    return asJson(data, 'request');
  }

  /// The body of [request], refused with [tooLong] when it has more than [most] bytes.
  Stream<List<int>> _body(Request request, int most, String tooLong) async* {
    var size = 0;
    await for (final some in request.read()) {
      size += some.length;
      if (size <= most) yield some;
      if (size > most * 4) break;
    }
    if (size > most) throw AppFault('too-large', tooLong);
  }

  /// Reads what is left of a request that was refused early. If the server hung up with some
  /// of it unread, the phone could lose the answer and report a broken connection instead.
  Future<void> _finishReading(Request request) async {
    try {
      await _body(request, 1 << 20, '').drain<void>().timeout(const Duration(seconds: 5));
    } on Object {
      // Most often because it was all read before. If it is too long, the phone is on its own.
    }
  }

  // ── Answering ─────────────────────────────────────────────────────────────

  static const _isJson = {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': 'no-store',
  };

  /// From this many bytes on it is worth it to pack an answer.
  static const _long = 4 << 10;

  static Response _json(Json body, [int status = 200]) {
    final bytes = utf8.encode(jsonEncode(body));
    return Response(
      status,
      // Without a length it is packed on the way for phones that can unpack it.
      body: bytes.length < _long ? bytes : Stream.value(bytes),
      headers: _isJson,
    );
  }

  /// The answer to a call that found [result], which can take megabytes. So it is written while
  /// it is being sent, bit by bit.
  static Stream<List<int>> _written(List<Object?> result, int seq) async* {
    final pace = Pace();
    final text = StringBuffer('{"seq":$seq,"result":[');
    for (final (i, one) in result.indexed) {
      if (i > 0) text.write(',');
      text.write(jsonEncode(one));
      if (text.length < _long * 8) continue;
      yield utf8.encode('$text');
      text.clear();
      if (pace.isBreakDue) await pace.rest();
    }
    text.write(']}');
    yield utf8.encode('$text');
  }

  static Response _refusal(
    int status,
    String code,
    String message, [
    Map<String, String> headers = const {},
  ]) => _json({'code': code, 'message': message}, status).change(headers: headers);

  static int _statusOf(String code) => switch (code) {
    'bad-input' => 400,
    'signed-out' => 401,
    'denied' || 'blocked' || 'pending' => 403,
    'not-found' || 'unknown' => 404,
    'too-large' => 413,
    'no-room' => 507,
    _ => 409,
  };

  /// Nothing here is a page, so a browser should neither guess, show nor link to anything.
  static const _safety = {
    'x-content-type-options': 'nosniff',
    'x-frame-options': 'DENY',
    'content-security-policy': "default-src 'none'; frame-ancestors 'none'",
    'referrer-policy': 'no-referrer',
  };

  Map<String, String> _corsFor(Request request) => {
    if (webOrigin != null) 'vary': 'origin',
    if (_isFromWebsite(request)) ...{
      'access-control-allow-origin': webOrigin!,
      'access-control-expose-headers': 'retry-after',
    },
  };

  /// What a browser asks before it lets a page call another server.
  Future<Response> _preflight(Request request) async => Response(
    204,
    headers: {
      if (_isFromWebsite(request)) ...{
        'access-control-allow-methods': 'GET, POST',
        'access-control-allow-headers': 'authorization, content-type, idempotency-key',
        'access-control-max-age': '86400',
      },
    },
  );

  bool _isFromWebsite(Request request) =>
      webOrigin != null && request.headers['origin'] == webOrigin;
}
