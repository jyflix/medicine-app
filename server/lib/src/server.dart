import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'api.dart';
import 'books.dart';
import 'calls.dart';
import 'config.dart';
import 'disk.dart';
import 'first_books.dart';
import 'journal.dart';
import 'limits.dart';
import 'live.dart';
import 'passwords.dart';
import 'photos.dart';
import 'shop.dart';

/// The server of one pharmacy.
final class PharmacyServer {
  PharmacyServer._(
    this._config,
    this._http,
    this._shop,
    this._say, {
    required Hasher hasher,
    required Duration beat,
    required this._patience,
    required int? Function(Directory) room,
  }) : _limits = Limits(_shop.now),
       _live = Live(_shop, beat: beat),
       _photos = Photos(_folderOf(_config), _shop, warn: _say, room: room) {
    _api = Api(
      _shop,
      Calls(_shop, _photos, hasher, _limits, shared: {if (_config.isDemo) ...demoIds.values}),
      _photos,
      _limits,
      addressOf: (request) => _addressOf(
        request.context['shelf.io.connection_info'] as HttpConnectionInfo?,
        request.headers['x-forwarded-for'],
      ),
      webOrigin: _config.webOrigin,
      warn: _say,
    );
  }

  /// Opens the shop in the folder of [config], or a new one if there is none, and starts to
  /// answer. Tests replace the rest.
  static Future<PharmacyServer> start(
    Config config, {
    void Function(String) say = print,
    DateTime Function() now = DateTime.now,
    Hasher? hasher,
    Books? firstBooks,
    Duration beat = const Duration(seconds: 20),
    Duration patience = const Duration(minutes: 2),
    int longestJournal = 16 << 20,
    int? Function(Directory) room = roomIn,
  }) async {
    final hashing = hasher ?? Hasher();
    final folder = _folderOf(config);
    // Before touching any data, because this is what goes wrong most often.
    final http = await HttpServer.bind(config.host, config.port);
    final journal = Journal(folder, warn: say, longest: longestJournal);
    try {
      final saved = await journal.open(Books.read);
      if (saved == null && Directory('${folder.path}/photos').existsSync()) {
        throw StartProblem.damaged('${folder.path} has photos, but the shop itself is missing.');
      }
      final books = saved != null
          ? Books.of(saved.tables)
          : firstBooks ??
                (config.isDemo
                    ? await demoShop(config, now(), hashing)
                    : await newShop(config, now(), hashing, say));
      final shop = Shop(
        books,
        journal,
        now: now,
        warn: say,
        seq: saved?.seq ?? 0,
        planner: config.isDemo ? demoPlanner : null,
      );
      await shop.start();
      return PharmacyServer._(
        config,
        http,
        shop,
        say,
        hasher: hashing,
        beat: beat,
        patience: patience,
        room: room,
      ).._open();
    } catch (_) {
      await http.close(force: true);
      await journal.close();
      rethrow;
    }
  }

  static Directory _folderOf(Config config) =>
      Directory(config.isDemo ? '${config.data}/demo' : config.data);

  final Config _config;
  final HttpServer _http;
  final Shop _shop;
  final Limits _limits;
  final Live _live;
  final Photos _photos;
  final void Function(String) _say;

  /// How long a request and its answer may take. Without an end to it, a few hundred callers
  /// who send or read one byte at a time would use up all connections.
  final Duration _patience;
  late final Api _api;
  late final List<Timer> _clocks;

  /// Requests that are being answered.
  final _running = <Future<void>>{};

  /// The port it listens on, also when [Config.port] left the choice to the system.
  int get port => _http.port;

  /// Completes with the reason when the server cannot go on, because the disk does not take
  /// any more changes.
  Future<Object> get broken => _shop.broken;

  void _open() {
    _http.autoCompress = true;
    // Nobody needs to know what this runs on.
    _http.serverHeader = null;
    _http.defaultResponseHeaders.clear();
    _http.listen(
      _serve,
      onError: (Object error) => _say('A connection could not be accepted: $error'),
    );
    _clocks = [
      Timer.periodic(const Duration(minutes: 1), (_) => remind()),
      Timer.periodic(const Duration(hours: 1), (_) => keepHouse()),
    ];
    remind();
    keepHouse();
  }

  void _serve(HttpRequest request) {
    void report(Object error, StackTrace stack) =>
        _say('A connection failed with ${error.runtimeType}.\n$stack');
    late final Future<void> running;
    running = _answer(request).catchError(report).whenComplete(() => _running.remove(running));
    _running.add(running);
  }

  Future<void> _answer(HttpRequest request) async {
    request.response.deadline = _patience;
    try {
      request.requestedUri
        ..pathSegments
        ..queryParametersAll;
    } on FormatException {
      // Shelf would fill the log with these, and robots send many.
      return _refuse(request, 404, 'unknown', 'There is nothing here.');
    }
    if (request.uri.path != '/v1/live' || !WebSocketTransformer.isUpgradeRequest(request)) {
      return shelf_io.handleRequest(request, _api.handle, poweredByHeader: null);
    }
    final forwarded = request.headers['x-forwarded-for']?.join(',');
    try {
      _limits.connects.take(_addressOf(request.connectionInfo, forwarded));
    } on SlowDown catch (e) {
      request.response.headers.set(HttpHeaders.retryAfterHeader, e.seconds);
      return _refuse(request, 429, 'slow-down', e.message);
    }
    return _live.accept(request);
  }

  static Future<void> _refuse(HttpRequest request, int status, String code, String message) {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'code': code, 'message': message}));
    return request.response.close();
  }

  /// Whom to count a request under.
  ///
  /// A proxy adds the address that called it at the end of the list. Whatever comes before
  /// that was sent by the caller, who could make up a new one for each request.
  String _addressOf(HttpConnectionInfo? connection, String? forwarded) {
    final told = _config.isBehindProxy ? forwarded?.split(',').last.trim() : null;
    final address = InternetAddress.tryParse(told ?? '') ?? connection?.remoteAddress;
    return address == null ? '' : networkOf(address);
  }

  /// Tells people what is due: a refill, or an order that nobody is looking after. Phones in
  /// another time zone have to know what the clock says here.
  Future<void> remind() => _unasked(
    () => _shop.change(
      () => _shop.engine
        ..noteClock()
        ..tick(),
    ),
  );

  /// Forgets what is over: old sessions, and photos that nothing uses.
  Future<void> keepHouse() => _unasked(() async {
    // Whoever is connected uses their session, also when they never tap anything.
    _live.sessions.forEach(_shop.sessions.seen);
    await _shop.change(_shop.sessions.endExpired);
    _limits.tidy();
    await _photos.tidy();
  });

  /// Runs [work] that no phone asked for, so nobody else would hear if it failed.
  Future<void> _unasked(Future<void> Function() work) async {
    try {
      await work();
    } catch (error, stack) {
      _say('Something that is done by the clock failed with ${error.runtimeType}.\n$stack');
    }
  }

  /// Finishes what is being answered, says goodbye to everyone, and closes the shop.
  Future<void> stop() async {
    for (final clock in _clocks) {
      clock.cancel();
    }
    await _http.close();
    await Future.wait(_running).timeout(const Duration(seconds: 10), onTimeout: () => []);
    await _live.stop();
    await _shop.close();
    await _http.close(force: true);
  }
}
