import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:pillion_core/pillion_core.dart';
import 'package:pillion_server/pillion_server.dart';
import 'package:test/test.dart';

/// Password of everybody in the small shop.
const secret = 'secret1';

const phoneOf = {
  'cust': '9000000001',
  'other': '9000000002',
  'shop1': '9000000003',
  'ride1': '9000000004',
  'ride2': '9000000005',
  'boss': '9000000006',
  'help': '9000000007',
};

/// Hashes that are quick to make, so that the tests are too.
const cheap = Passwords(rounds: 2);

/// A small shop with somebody in each role, and an address for one of the customers.
Books smallShop(DateTime now) {
  final books = Books();
  final db = books.db;
  db.put(
    Col.settings,
    ShopSettings(
      id: 'shop',
      name: 'Test Pharmacy',
      phone: '9000000000',
      addressLine: '1 Main Road',
      at: const GeoPoint(12.97, 77.64),
      deliveryFee: Money.of(30),
      freeDeliveryAbove: Money.of(500),
      riderBase: Money.of(25),
      riderPerKm: Money.of(8),
      updatedAt: now,
    ),
  );
  db.put(Col.categories, const Category(id: 'cat', name: 'Everyday'));
  for (final (id, stock, needsRx) in [('para', 20, false), ('amox', 10, true)]) {
    db.put(
      Col.products,
      Product(
        id: id,
        name: id,
        salt: id,
        maker: 'Test Labs',
        categoryId: 'cat',
        form: DosageForm.tablet,
        pack: 'Strip of 10 tablets',
        mrp: Money.of(50),
        price: Money.of(40),
        needsRx: needsRx,
        batches: [StockBatch(batchNo: 'B1', expiry: DateTime(2027, 6, 30), qty: stock)],
        lowAt: 3,
        createdAt: now,
      ),
    );
  }
  const roles = {
    'cust': Role.customer,
    'other': Role.customer,
    'shop1': Role.shopkeeper,
    'ride1': Role.rider,
    'ride2': Role.rider,
    'boss': Role.admin,
    'help': Role.support,
  };
  roles.forEach((id, role) {
    db.put(
      Col.users,
      AppUser(
        id: id,
        role: role,
        name: 'Person $id',
        phone: phoneOf[id]!,
        email: '$id@example.com',
        rider: role == Role.rider
            ? const RiderInfo(vehicle: VehicleType.scooter, online: true)
            : null,
        createdAt: now,
      ),
    );
    books.vault[id] = cheap.hash(secret);
  });
  db.put(
    Col.addresses,
    const Address(
      id: 'home',
      userId: 'cust',
      label: 'Home',
      recipient: 'Cust',
      phone: '9000000001',
      line1: '12 Lake View',
      line2: 'Indiranagar',
      city: 'Bengaluru',
      pincode: '560038',
      at: GeoPoint(12.98, 77.645),
      isDefault: true,
    ),
  );
  return books;
}

/// A server on this machine only, with its own folder and a clock that the test sets.
final class TestServer {
  TestServer._(this.folder, this.beat, this.longestJournal, {this.webOrigin, this.isBehindProxy});

  /// Starts one that is stopped and deleted at the end of the test.
  static Future<TestServer> start({
    Duration beat = const Duration(seconds: 20),
    int longestJournal = 16 << 20,
    String? webOrigin,
    bool isBehindProxy = false,
  }) async {
    final folder = Directory.systemTemp.createTempSync('pillion_test_');
    final it = TestServer._(
      folder,
      beat,
      longestJournal,
      webOrigin: webOrigin,
      isBehindProxy: isBehindProxy,
    );
    await it.open();
    addTearDown(() async {
      if (it._isOpen) await it.server.stop();
      it._client.close(force: true);
      folder.deleteSync(recursive: true);
    });
    return it;
  }

  final Directory folder;
  final Duration beat;
  final int longestJournal;
  final String? webOrigin;
  final bool? isBehindProxy;

  /// Monday, 15 June 2026, 11 in the morning.
  DateTime time = DateTime(2026, 6, 15, 11);

  /// What the server told whoever runs it.
  final said = <String>[];

  late PillionServer server;
  bool _isOpen = false;
  final _client = HttpClient();

  Future<void> open() async {
    server = await PillionServer.start(
      Config(
        data: folder.path,
        host: '127.0.0.1',
        port: 0,
        webOrigin: webOrigin,
        isBehindProxy: isBehindProxy ?? false,
      ),
      say: said.add,
      now: () => time,
      hasher: Hasher(strong: cheap),
      firstBooks: smallShop(time),
      beat: beat,
      longestJournal: longestJournal,
    );
    _isOpen = true;
  }

  Future<void> close() {
    _isOpen = false;
    return server.stop();
  }

  Future<void> restart() async {
    await close();
    await open();
  }

  void pass(Duration time) => this.time = this.time.add(time);

  Future<Answer> send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
  }) async {
    final request = await _client.open(method, '127.0.0.1', server.port, path);
    headers.forEach(request.headers.set);
    final bytes = body == null || body is List<int>
        ? body as List<int>?
        : utf8.encode(body is String ? body : jsonEncode(body));
    if (bytes != null) {
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close();
    final got = await response.fold(<int>[], (all, some) => all..addAll(some));
    return Answer(response.statusCode, response.headers, got);
  }

  Future<Answer> signInAs(String login, {String password = secret, String from = ''}) => send(
    'POST',
    '/v1/signin',
    body: {'login': login, 'password': password},
    headers: {if (from.isNotEmpty) 'x-forwarded-for': from},
  );

  /// Signs [who], one of the people in the small shop, in on a new phone.
  Future<Phone> phone(String who, {String password = secret}) async {
    final answer = await signInAs(phoneOf[who]!, password: password);
    expect(answer.status, 200, reason: '${answer.json}');
    return Phone(this, answer.json.str('token'));
  }

  Future<WebSocket> socket() => WebSocket.connect('ws://127.0.0.1:${server.port}/v1/live');
}

final class Answer {
  const Answer(this.status, this.headers, this.bytes);

  final int status;
  final HttpHeaders headers;
  final List<int> bytes;

  Json get json => asJson(jsonDecode(utf8.decode(bytes)));

  /// Such as `409 out-of-stock`, or `200`.
  String get outcome => status == 200 ? '200' : '$status ${json['code']}';
}

/// One device that somebody is signed in on.
final class Phone implements Rpc {
  Phone(this.server, this.token);

  final TestServer server;
  final String token;

  Map<String, String> get _headers => {'authorization': 'Bearer $token'};

  Future<Answer> send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
  }) => server.send(method, path, body: body, headers: {..._headers, ...headers});

  Future<Answer> tryCall(String method, [Json args = const {}, String? key]) =>
      send('POST', '/v1/call/$method', body: args, headers: {'idempotency-key': ?key});

  /// Seq of the latest call that worked.
  int seq = 0;

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    final answer = await tryCall(method, args);
    if (answer.status != 200) {
      throw AppFault(answer.json.str('code'), answer.json.str('message'));
    }
    seq = answer.json.integer('seq');
    return answer.json['result'];
  }

  Future<Order> order({int packs = 1, String? key}) async {
    final answer = await tryCall('placeOrder', orderFor({'para': packs}).toJson(), key);
    if (answer.status != 200) throw AppFault(answer.json.str('code'), answer.json.str('message'));
    seq = answer.json.integer('seq');
    return Order.fromJson(asJson(answer.json['result']));
  }

  OrderDraft orderFor(Map<String, int> packs) => OrderDraft(
    items: [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value)],
    addressId: 'home',
    slot: DeliverySlot(
      kind: SlotKind.express,
      start: server.time,
      end: server.time.add(const Duration(minutes: 40)),
    ),
    payMethod: PayMethod.cash,
  );

  Future<LivePhone> live() async => LivePhone(await server.socket())..show(token);
}

/// The live connection of a phone, with the copy of the shop that it keeps.
final class LivePhone {
  LivePhone(this.socket) {
    socket.listen((message) {
      final frame = asJson(jsonDecode(message as String));
      frames.add(frame);
      seq = frame.integer('seq');
      if (frame['delta'] case final delta?) db.apply(Delta.fromJson(asJson(delta)));
      for (final (from, reached) in _waiting) {
        if (seq >= from && !reached.isCompleted) reached.complete();
      }
    }, onDone: () => _closed.complete(socket.closeCode ?? 0));
  }

  final WebSocket socket;
  final db = Db();
  final frames = <Json>[];
  int seq = -1;

  final _waiting = <(int, Completer<void>)>[];
  final _closed = Completer<int>();

  void show(String token) => socket.add(jsonEncode({'token': token}));

  /// Waits until this phone knows about the change [seq], as the app does after a call.
  Future<void> reach(int seq) async {
    if (this.seq >= seq) return;
    final reached = Completer<void>();
    _waiting.add((seq, reached));
    await reached.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => fail('Only reached ${this.seq} instead of $seq.'),
    );
  }

  /// The code that the server hangs up with.
  Future<int> get closed => _closed.future.timeout(const Duration(seconds: 5));
}

/// The smallest pictures that pass for one of each kind.
final jpeg = [0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(20, 7)];
final png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List.filled(20, 7)];
final webp = [...ascii.encode('RIFF'), 1, 2, 3, 4, ...ascii.encode('WEBPVP8 '), 7];

/// A connection that does not play by the rules, which a real [WebSocket] does not allow.
final class RudePhone {
  RudePhone._(this._socket) {
    _reading = _socket.listen(
      (bytes) => received += bytes.length,
      onError: (_) {},
      onDone: _gone.complete,
      cancelOnError: true,
    );
  }

  static Future<RudePhone> connect(TestServer server) async {
    final it = RudePhone._(await Socket.connect('127.0.0.1', server.server.port));
    it._socket.write(
      'GET /v1/live HTTP/1.1\r\nHost: x\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n'
      'Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: ${base64Encode(List.filled(16, 1))}\r\n\r\n',
    );
    while (it.received == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return it;
  }

  final Socket _socket;
  late final StreamSubscription<List<int>> _reading;
  final _gone = Completer<void>();

  /// In bytes.
  int received = 0;

  /// Completes when the server hangs up.
  Future<void> get gone => _gone.future.timeout(const Duration(seconds: 5));
  bool get isGone => _gone.isCompleted;

  void stopReading() => _reading.pause();
  void readOn() => _reading.resume();

  static const text = 1, ping = 9;

  void send(int kind, List<int> bytes, {bool isLast = true}) => _socket.add([
    kind | (isLast ? 0x80 : 0),
    // A mask of zeros changes nothing, and the length has to fit into a single byte.
    0x80 | bytes.length, 0, 0, 0, 0,
    ...bytes,
  ]);

  void show(String token) => send(text, utf8.encode(jsonEncode({'token': token})));

  void leave() => _socket.destroy();
}
