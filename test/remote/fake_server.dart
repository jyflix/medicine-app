import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pharmacy_core/pharmacy_core.dart';

/// Everyone in the test shop, with the phone number they sign in with.
const people = {
  'cust': '5550000001',
  'other': '5550000002',
  'shop1': '5550000003',
  'ride1': '5550000004',
  'boss': '5550000006',
};
const password = 'secret1';

/// A pharmacy's server as the protocol describes it: the real rules engine behind real sockets,
/// on this machine only, with a switch for everything that can go wrong on the way.
final class FakeServer {
  /// Starts with a small shop, or with [world] and the people in it.
  FakeServer({int products = 2, DemoWorld? world})
    : db = world?.db ?? Db(),
      _vault = world?.vault ?? {} {
    if (world == null) _stock(products);
    engine.changes.listen(_onTouched);
  }

  static final monday = DateTime(2026, 6, 15, 11);

  /// The shop's clock stands still on a Monday morning, until a test moves it on.
  DateTime now = monday;

  final Db db;
  final Map<String, String> _vault;
  late final engine = Engine(
    db: db,
    vault: _vault,
    clock: () => now,
    // Not the number the demo world is made with, or old ids would be given out again.
    random: Random(11),
    passwords: const Passwords(rounds: 1),
  );

  /// What reached the server, such as `POST /v1/signin`, which commands really ran, and which
  /// of them came without a key.
  final List<String> requests = [];
  final List<String> ran = [];
  final List<String> keyless = [];

  /// How each live link began: what the phone said, and what it was told.
  final List<({Json hello, Json opening})> links = [];
  final Map<String, ({Uint8List bytes, String type, String owner})> photos = {};

  /// How long the server thinks, how long a reply is on its way, and how long a live message is.
  Duration work = Duration.zero;
  Duration replyDelay = Duration.zero;
  Duration frameDelay = Duration.zero;

  /// How often it asks each phone whether it is still there.
  Duration beat = const Duration(seconds: 20);

  /// Live messages wait here while this is set.
  Completer<void>? frameGate;

  /// This many requests are still dealt with and then lose their reply.
  int losesReplies = 0;

  /// Whether live links are let in, and whether what is sent on them is packed.
  bool isLive = true;
  bool isPacked = true;

  /// Sent instead of the next answers, first one first.
  final List<({int status, String body, Map<String, String> headers})> instead = [];

  /// Sent instead of what the next live links should begin with.
  final List<Json> openings = [];

  /// How many answers were sent zipped.
  int zipped = 0;

  int _port = 0;
  int _seq = 0;
  int _given = 0;

  /// Above 1 it is too new for this app.
  int protocol = 1;

  /// Commands that it has never heard of, because it is from before them.
  final Set<String> unheard = {};

  /// Made up anew at every start. The same numbers may stand for other changes then.
  String run = '';
  int _starts = 0;

  /// What each of the latest changes touched, for phones that come back.
  final _recent = <Touched>[];
  HttpServer? _http;
  final _tokens = <String, String>{};
  final _phones = <_Phone>{};
  final _answers = <String, Future<({int status, Json body})>>{};

  Uri get address => Uri.parse('http://127.0.0.1:$_port');
  int get port => _port;
  int get liveCount => _phones.where((p) => p.userId != null).length;
  int get sessionCount => _tokens.length;

  /// Every open connection, live or not.
  int get connections => (_http?.connectionsInfo().total ?? 0) + _phones.length;

  /// The number of the last change.
  int get seq => _seq;

  /// Listens on the same port as before, if there was one.
  Future<void> start() async {
    run = 'run-${++_starts}';
    forgetChanges();
    final server = _http = await HttpServer.bind(InternetAddress.loopbackIPv4, _port);
    server.autoCompress = true;
    _port = server.port;
    server.listen((r) => unawaited(_serve(r).catchError((Object _) {})));
  }

  /// Goes down. Sessions and data are still there after [start].
  Future<void> stop() async {
    for (final phone in _phones.toList()) {
      unawaited(phone.socket.close(1001));
    }
    _phones.clear();
    _answers.clear();
    await _http?.close(force: true);
    _http = null;
  }

  /// From here on it cannot tell any more what changed until now.
  void forgetChanges() => _recent.clear();

  ({Json rows, int seq}) get backup => (rows: db.toJson(), seq: _seq);

  /// Goes back to [backup]. What happened since is lost, and the numbers are used again.
  void putBack(({Json rows, int seq}) backup) {
    db.apply(Delta.fromJson({'reset': true, 'puts': backup.rows}));
    _seq = backup.seq;
  }

  int ranTimes(String method) => ran.where((m) => m == method).length;
  int asked(String request) => requests.where((r) => r == request).length;

  /// Runs a command as someone whose phone is not part of the test.
  Rpc as(String userId) => _Inside(this, userId);

  /// Ends every session of one person, as a password reset does.
  void expire(String userId) {
    forget(userId);
    hangUp(userId, 4401);
  }

  /// The same, without a word to their phones.
  void forget(String userId) => _tokens.removeWhere((_, id) => id == userId);

  Future<void> block(String userId) => as('boss').setUserStatus(userId, UserStatus.blocked);
  Future<void> unblock(String userId) => as('boss').setUserStatus(userId, UserStatus.active);

  /// Closes the live links of one person, for the reason that [code] stands for.
  void hangUp(String userId, int code) {
    for (final phone in _phones.where((p) => p.userId == userId)) {
      phone.userId = null; // Nothing that happens from now on is for them.
      unawaited(phone.outbox.then((_) => phone.socket.close(code)));
    }
  }

  /// Sends [text] down every live link, whatever it is.
  void say(String text) {
    for (final phone in _phones) {
      phone.socket.add(text);
    }
  }

  // ── Requests ──────────────────────────────────────────────────────────────

  Future<void> _serve(HttpRequest r) async {
    final path = r.uri.path;
    requests.add('${r.method} $path');
    if (path == '/v1/live') return isLive ? _live(r) : _reply(r, 503, const []);
    final body = BytesBuilder();
    await r.forEach(body.add);
    if (instead.isNotEmpty) {
      final answer = instead.removeAt(0);
      answer.headers.forEach(r.response.headers.set);
      return _reply(r, answer.status, utf8.encode(answer.body));
    }
    ({int status, Json body}) answer;
    try {
      if (path.startsWith('/v1/photos/')) return await _sendPhoto(r, path.split('/').last);
      answer = await _answer(r, path, body.takeBytes());
    } on AppFault catch (e) {
      answer = _refusal(e);
    }
    if (losesReplies > 0) {
      losesReplies--;
      return (await r.response.detachSocket(writeHeaders: false)).destroy();
    }
    r.response.headers.contentType = ContentType.json;
    await _reply(r, answer.status, utf8.encode(jsonEncode(answer.body)));
  }

  Future<void> _reply(HttpRequest r, int status, List<int> bytes) async {
    if (replyDelay > Duration.zero) await Future<void>.delayed(replyDelay);
    r.response
      ..statusCode = status
      ..add(bytes);
    await r.response.close();
    if (r.response.headers.value('content-encoding') == 'gzip') zipped++;
  }

  Future<({int status, Json body})> _answer(HttpRequest r, String path, Uint8List body) async {
    ({int status, Json body}) ok(Json body) => (status: 200, body: body);
    Json json() => asJson(jsonDecode(utf8.decode(body)));
    switch (path) {
      case '/v1/hello':
        return ok({
          'app': 'medicine-app',
          'protocol': protocol,
          'name': db.shop.name,
          'open': true,
          if (db.shop.privacyUrl.isNotEmpty) 'privacy': db.shop.privacyUrl,
        });
      case '/v1/signin':
        final j = json();
        return ok(_begin(engine.signIn(j.str('login'), j.str('password'))));
      case '/v1/signup':
        return ok(_begin(engine.signUp(SignUp.fromJson(json()))));
      case '/v1/signout':
        _who(r, evenBlocked: true);
        _tokens.remove(_tokenOf(r));
        return ok({});
      case '/v1/photos':
        final id = 'pic_${photos.length}abc';
        photos[id] = (bytes: body, type: '${r.headers.contentType}', owner: _who(r).id);
        return ok({'id': id});
    }
    if (!path.startsWith('/v1/call/')) throw const AppFault.notFound();
    // The engine knows what somebody who is blocked can still do.
    final me = _who(r, evenBlocked: true).id;
    final method = path.split('/').last;
    final key = r.headers.value('idempotency-key');
    if (key == null) keyless.add(method);
    final job = _jobOf(me, method, json());
    return key == null ? job() : _answers['$me $key'] ??= job();
  }

  Future<({int status, Json body})> Function() _jobOf(String me, String method, Json args) =>
      () async {
        if (work > Duration.zero) await Future<void>.delayed(work);
        try {
          if (unheard.contains(method)) throw const AppFault('unknown', 'Unknown request.');
          ran.add(method);
          final result = engine.run(me, method, args);
          final seq = _seq;
          for (final phone in _phones.where((p) => p.userId == me && p.seq < seq)) {
            _push(phone, seq);
          }
          return (status: 200, body: {'result': jsonDecode(jsonEncode(result)), 'seq': seq});
        } on AppFault catch (e) {
          return _refusal(e);
        }
      };

  static ({int status, Json body}) _refusal(AppFault e) => (
    status: switch (e.code) {
      'signed-out' => 401,
      'denied' || 'blocked' || 'pending' => 403,
      'not-found' || 'unknown' => 404,
      'bad-input' => 400,
      _ => 409,
    },
    body: {'code': e.code, 'message': e.message},
  );

  Json _begin(AppUser user) {
    final token = 'token ${_given++} of ${user.id}'.replaceAll(' ', '-');
    _tokens[token] = user.id;
    return Session(userId: user.id, role: user.role, token: token).toJson();
  }

  static String _tokenOf(HttpRequest r) =>
      (r.headers.value('authorization') ?? '').replaceFirst('Bearer ', '');

  Actor _who(HttpRequest r, {bool evenBlocked = false}) {
    final user = db.find(Col.users, _tokens[_tokenOf(r)]);
    if (user == null) throw const AppFault.signedOut();
    if (user.status == UserStatus.blocked && !evenBlocked) {
      throw const AppFault.blocked();
    }
    return (id: user.id, role: user.role);
  }

  Future<void> _sendPhoto(HttpRequest r, String id) async {
    final me = _who(r);
    final photo = photos[id];
    if (photo == null || !_maySee(me, id, photo.owner)) throw const AppFault.notFound();
    r.response.headers.set('content-type', photo.type);
    await _reply(r, 200, photo.bytes);
  }

  bool _maySee(Actor me, String id, String owner) {
    final users = [
      for (final p in db.all(Col.products))
        if (p.photo == id) (Col.products, p),
      for (final p in db.all(Col.prescriptions))
        if (p.photos.contains(id)) (Col.prescriptions, p),
      for (final t in db.all(Col.threads))
        if (t.messages.any((m) => m.photo == id)) (Col.threads, t),
    ];
    if (users.isEmpty) return owner == me.id;
    return users.any((use) => viewOf(me, use.$1, use.$2) != null);
  }

  // ── The live link ─────────────────────────────────────────────────────────

  Future<void> _live(HttpRequest r) async {
    final packing = isPacked
        ? CompressionOptions.compressionDefault
        : CompressionOptions.compressionOff;
    final phone = _Phone(await WebSocketTransformer.upgrade(r, compression: packing));
    phone.socket.pingInterval = beat;
    _phones.add(phone);
    phone.socket.listen((message) {
      if (phone.userId != null) return;
      final hello = asJson(jsonDecode(message as String));
      final user = db.find(Col.users, _tokens[hello['token']]);
      if (user == null) return unawaited(phone.socket.close(4401));
      phone.userId = user.id;
      final opening = openings.isEmpty ? _openingFor(user, hello) : openings.removeAt(0);
      links.add((hello: hello, opening: opening));
      _push(phone, _seq, opening);
    }, onDone: () => _phones.remove(phone));
  }

  /// Only what changed since [hello] when that is known, or else everything.
  Json _openingFor(AppUser user, Json hello) {
    final who = (id: user.id, role: user.role);
    final missed = hello['run'] == run ? _since(hello['seq']) : null;
    final delta = missed == null ? engine.snapshot(who) : engine.delta(who, missed);
    return {
      'seq': _seq,
      'run': run,
      'protocol': protocol,
      if (!delta.isEmpty) 'delta': delta.toJson(),
    };
  }

  /// What the changes after number [seq] touched. Null when that is too long ago, or when it
  /// makes no sense.
  Touched? _since(Object? seq) {
    final missed = seq is int ? _seq - seq : -1;
    if (missed < 0 || missed > _recent.length) return null;
    final all = <Col<Entity>, Set<String>>{};
    for (final touched in _recent.skip(_recent.length - missed)) {
      touched.forEach((col, ids) => (all[col] ??= {}).addAll(ids));
    }
    return all;
  }

  void _onTouched(Touched touched) {
    _seq++;
    _recent.add(touched);
    for (final phone in _phones) {
      final userId = phone.userId;
      if (userId == null) continue;
      final user = db.find(Col.users, userId);
      if (user == null) {
        expire(userId);
        continue;
      }
      final delta = engine.delta((id: userId, role: user.role), touched);
      if (!delta.isEmpty) _push(phone, _seq, {'seq': _seq, 'delta': delta.toJson()});
    }
  }

  /// Without a [message] of its own, [phone] is only told how far the server is.
  void _push(_Phone phone, int seq, [Json? message]) {
    phone.seq = seq;
    // Written down now, because the data moves on while the message waits.
    final text = jsonEncode(message ?? {'seq': seq});
    phone.outbox = phone.outbox.then((_) async {
      await frameGate?.future;
      if (frameDelay > Duration.zero) await Future<void>.delayed(frameDelay);
      try {
        phone.socket.add(text);
      } on StateError {
        // The phone hung up in the meantime.
      }
    });
  }

  // ── The shop ──────────────────────────────────────────────────────────────

  void _stock(int products) {
    db
      ..put(
        Col.settings,
        ShopSettings(
          id: 'shop',
          name: 'Test Pharmacy',
          phone: '5550000000',
          addressLine: '1 Main Road',
          at: const GeoPoint(12.97, 77.64),
          opensAt: 0,
          closesAt: 1440,
          deliveryFee: Money.of(30),
          freeDeliveryAbove: Money.of(500),
          riderBase: Money.of(25),
          riderPerKm: Money.of(8),
          updatedAt: now,
        ),
      )
      ..put(Col.categories, const Category(id: 'cat', name: 'Everyday'))
      ..put(
        Col.addresses,
        const Address(
          id: 'home',
          userId: 'cust',
          label: 'Home',
          recipient: 'Cust',
          phone: '5550000001',
          line1: '12 Lake View',
          line2: 'Indiranagar',
          city: 'Bengaluru',
          pincode: '560038',
          at: GeoPoint(12.98, 77.645),
          isDefault: true,
        ),
      );
    for (var i = 0; i < products; i++) {
      db.put(
        Col.products,
        Product(
          id: 'p$i',
          name: 'Medicine $i',
          salt: 'Salt $i',
          maker: 'Test Labs',
          categoryId: 'cat',
          form: DosageForm.tablet,
          pack: 'Strip of 10 tablets',
          mrp: Money.of(50),
          price: Money.of(40),
          batches: [StockBatch(batchNo: 'B$i', expiry: DateTime(2028), qty: 100)],
          createdAt: now,
        ),
      );
    }
    people.forEach((id, phone) {
      db.put(
        Col.users,
        AppUser(
          id: id,
          role: switch (id) {
            'shop1' => Role.shopkeeper,
            'ride1' => Role.rider,
            'boss' => Role.admin,
            _ => Role.customer,
          },
          name: 'Person $id',
          phone: phone,
          rider: id == 'ride1' ? const RiderInfo(vehicle: VehicleType.scooter) : null,
          createdAt: now,
        ),
      );
      engine.vault[id] = const Passwords(rounds: 1).hash(password);
    });
  }

  /// One strip of the first medicine to `cust`, paid at the door.
  OrderDraft draft({int qty = 1}) => OrderDraft(
    items: [CartItem(productId: 'p0', qty: qty)],
    addressId: 'home',
    slot: DeliverySlot(
      kind: SlotKind.express,
      start: now,
      end: now.add(const Duration(minutes: 40)),
    ),
    payMethod: PayMethod.cash,
  );
}

final class _Phone {
  _Phone(this.socket);

  final WebSocket socket;
  String? userId;
  int seq = -1;
  Future<void> outbox = Future.value();
}

final class _Inside implements Rpc {
  _Inside(this.server, this.userId);

  final FakeServer server;
  final String userId;

  @override
  Future<Object?> call(String method, [Json args = const {}]) async =>
      jsonDecode(jsonEncode(server.engine.run(userId, method, args)));
}

/// The stretch of network between a phone and the server. It can break, it can be slow, and it
/// can go dark, which is worse: nothing arrives any more and nobody is told.
final class FakeNetwork {
  FakeNetwork._(this._entry, this._port) {
    _entry.listen(_join);
  }

  static Future<FakeNetwork> to(FakeServer server) => toPort(server.port);
  static Future<FakeNetwork> toPort(int port) async =>
      FakeNetwork._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), port);

  final ServerSocket _entry;
  final int _port;

  /// Every connection of a phone, and whether it is a live link.
  final _open = <Socket, bool>{};

  /// Everything sent from now on disappears, both ways.
  bool isDark = false;

  /// New connections break at once.
  bool isDown = false;

  /// This many answers get lost on the way, after the server has done what it was asked.
  int losesReplies = 0;

  /// What comes from the server trickles in, 200 bytes every 10 milliseconds.
  bool isSlow = false;

  Uri get address => Uri.parse('http://127.0.0.1:${_entry.port}');
  int get connections => _open.length;

  Future<void> _join(Socket phone) async {
    if (isDown) return phone.destroy();
    _open[phone] = false;
    final Socket server;
    try {
      server = await Socket.connect(InternetAddress.loopbackIPv4, _port);
    } on Exception {
      _open.remove(phone);
      return phone.destroy();
    }
    void end() {
      _open.remove(phone);
      phone.destroy();
      server.destroy();
    }

    // Writing to a side that has just gone is no news either.
    phone.done.ignore();
    server.done.ignore();
    phone.listen(
      (data) {
        if (ascii.decode(data, allowInvalid: true).startsWith('GET /v1/live')) _open[phone] = true;
        if (!isDark) server.add(data);
      },
      onError: (_) {},
      onDone: end,
    );
    late final StreamSubscription<Uint8List> coming;
    Future<void> trickle(Uint8List data) async {
      for (var i = 0; i < data.length; i += 200) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        phone.add(Uint8List.sublistView(data, i, min(i + 200, data.length)));
      }
    }

    coming = server.listen(
      (data) {
        if (isDark) return;
        if (losesReplies > 0 && _open[phone] == false) {
          losesReplies--;
          return end();
        }
        isSlow ? coming.pause(trickle(data)) : phone.add(data);
      },
      onError: (_) {},
      onDone: end,
    );
  }

  /// Breaks the open connections, and leaves live links alone when [live] is false.
  void cut({bool live = true}) {
    for (final MapEntry(key: phone, value: isLive) in _open.entries.toList()) {
      if (live || !isLive) phone.destroy();
    }
  }

  Future<void> close() async {
    cut();
    await _entry.close();
  }
}
