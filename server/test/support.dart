import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/pharmacy_server.dart';
import 'package:pharmacy_server/src/journal.dart';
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

/// What the first version of the server left on the disk after a morning with a bit of everything,
/// as `files` by name, and what each of the `phones` had then: its token, and all that it was sent.
/// Shops like that exist, so every later version has to go on from there.
Json get firstVersion => asJson(
  jsonDecode(utf8.decode(gzip.decode(File('test/first_version.json.gz').readAsBytesSync()))),
);

/// When that was.
final firstVersionLeft = DateTime(2026, 6, 15, 11, 10);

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
        confirmedAt: id == 'cust' ? now : null,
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

/// A server that listens on this machine, however it was started.
abstract base class AnyServer {
  AnyServer() {
    addTearDown(() => _client.close(force: true));
  }

  int get port;

  /// What the server takes for the time.
  DateTime get time;

  final _client = HttpClient();

  Future<Answer> send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
  }) async {
    final request = await _client.open(method, '127.0.0.1', port, path);
    headers.forEach(request.headers.set);
    final bytes = body == null || body is List<int>
        ? body as List<int>?
        : utf8.encode(body is String ? body : jsonEncode(body));
    if (bytes != null) {
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close();
    final got = await response.fold(BytesBuilder(), (all, some) => all..add(some));
    return Answer(response.statusCode, response.headers, got.takeBytes());
  }

  Future<Answer> signInAs(String login, {String password = secret, String from = ''}) => send(
    'POST',
    '/v1/signin',
    body: {'login': login, 'password': password},
    headers: {if (from.isNotEmpty) 'x-forwarded-for': from},
  );

  /// Signs somebody in on a new phone.
  Future<Phone> signIn(String login, String password) async {
    final answer = await signInAs(login, password: password);
    expect(answer.status, 200, reason: '${answer.json}');
    return Phone(this, Session.fromJson(answer.json));
  }

  Future<WebSocket> socket() => WebSocket.connect('ws://127.0.0.1:$port/v1/live');
}

/// A server with its own folder, the small shop, and a clock that the test sets.
final class TestServer extends AnyServer {
  TestServer._(
    this.folder, {
    required this.fill,
    required this.beat,
    required this.patience,
    required this.longestJournal,
    required this.webOrigin,
    required this.isBehindProxy,
    required this.hasher,
  });

  /// Starts one that is stopped and deleted at the end of the test. Its shop is the small one,
  /// with whatever [fill] adds, or the one whose [files] are in its folder already.
  static Future<TestServer> start({
    void Function(Books)? fill,
    Map<String, String> files = const {},
    Duration beat = const Duration(seconds: 20),
    Duration patience = const Duration(minutes: 2),
    int longestJournal = 16 << 20,
    String? webOrigin,
    bool isBehindProxy = false,
    Hasher? hasher,
  }) async {
    final folder = Directory.systemTemp.createTempSync('pharmacy_test_');
    files.forEach((name, text) => File('${folder.path}/$name').writeAsStringSync(text));
    final it = TestServer._(
      folder,
      fill: fill,
      beat: beat,
      patience: patience,
      longestJournal: longestJournal,
      webOrigin: webOrigin,
      isBehindProxy: isBehindProxy,
      hasher: hasher,
    );
    await it.open();
    addTearDown(() async {
      if (it._isOpen) await it.server.stop();
      folder.deleteSync(recursive: true);
    });
    return it;
  }

  final Directory folder;
  final void Function(Books)? fill;
  final Duration beat;
  final Duration patience;
  final int longestJournal;
  final String? webOrigin;
  final bool isBehindProxy;

  /// Checks the passwords. Null for one that is quick.
  final Hasher? hasher;

  /// Monday, 15 June 2026, 11 in the morning.
  @override
  DateTime time = DateTime(2026, 6, 15, 11);

  @override
  int get port => server.port;

  /// How many bytes are left on the disk, or null when nobody knows.
  int? room;

  /// What the server told whoever runs it.
  final said = <String>[];

  late PharmacyServer server;
  bool _isOpen = false;

  Future<void> open() async {
    final books = smallShop(time);
    fill?.call(books);
    server = await PharmacyServer.start(
      Config(
        data: folder.path,
        host: '127.0.0.1',
        port: 0,
        webOrigin: webOrigin,
        isBehindProxy: isBehindProxy,
      ),
      say: said.add,
      now: () => time,
      hasher: hasher ?? Hasher(strong: cheap),
      firstBooks: books,
      beat: beat,
      patience: patience,
      longestJournal: longestJournal,
      room: (_) => room,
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

  /// Staff who sign in now do not get what was finished before this day.
  DateTime get phonesFrom => DateTime(time.year, time.month, time.day - Engine.daysOnPhones);

  /// What is on the disk right now, read the way it would be after a power cut.
  Future<({Books books, int seq})> onDisk() async {
    final copy = Directory.systemTemp.createTempSync('pharmacy_copy_');
    try {
      for (final file in folder.listSync().whereType<File>()) {
        final name = file.uri.pathSegments.last;
        // Those get their real name at any moment.
        if (!name.endsWith('.new')) file.copySync('${copy.path}/$name');
      }
      final journal = Journal(copy, warn: fail);
      final saved = (await journal.open(Books.read))!;
      await journal.close();
      return (books: Books.of(saved.tables), seq: saved.seq);
    } finally {
      copy.deleteSync(recursive: true);
    }
  }

  /// Signs [who], one of the people in the small shop, in on a new phone.
  Future<Phone> phone(String who) => signIn(phoneOf[who]!, secret);

  /// Takes [order], for which [rider] has the job, from the counter to the door.
  Future<void> deliver(Order order, Phone rider) async {
    final Order(:pickupCode, :deliveryCode) = (await onDisk()).books.db.get(Col.orders, order.id);
    await rider.pickUp(order.id, pickupCode!);
    await rider.arrive(order.id);
    await rider.deliver(order.id, deliveryCode!);
  }

  /// The phone of somebody who wants to work in the shop. An admin has to say yes first.
  Future<Phone> applicant([Role role = Role.shopkeeper]) async {
    final form = SignUp(
      name: 'New ${role.label}',
      phone: '9222222222',
      password: 'blue kite',
      role: role,
    );
    final answer = await send('POST', '/v1/signup', body: form.toJson());
    expect(answer.status, 200, reason: '${answer.json}');
    return Phone(this, Session.fromJson(answer.json));
  }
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
  Phone(this.server, this.session);

  final AnyServer server;
  final Session session;

  String get id => session.userId;
  String get token => session.token;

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

  /// Sends a picture and returns its id.
  Future<String> addPhoto([List<int>? picture]) async {
    final answer = await send('POST', '/v1/photos', body: picture ?? jpeg);
    expect(answer.status, 200, reason: '${answer.json}');
    return answer.json.str('id');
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

  /// Accepts and packs [order], so that riders can take it.
  Future<void> prepare(Order order) async {
    await acceptOrder(order.id);
    await setLinePacked(order.id, 'para', true);
    await packOrder(order.id);
  }

  /// Connects, and goes on with what it had [before] if that is given.
  Future<LivePhone> live({LivePhone? before}) async =>
      LivePhone(await server.socket(), before: before)
        ..show(token, run: before?.run, seq: before?.seq);
}

/// The live connection of a phone, with the copy of the shop that it keeps.
final class LivePhone {
  LivePhone(this.socket, {LivePhone? before})
    : db = before?.db ?? Db(),
      run = before?.run,
      seq = before?.seq ?? -1 {
    socket.listen((message) {
      if (_isGone) return;
      final frame = asJson(jsonDecode(message as String));
      frames.add(frame);
      seq = frame.integer('seq');
      if (frame['run'] case final String id) run = id;
      if (frame['delta'] case final delta?) db.apply(Delta.fromJson(asJson(delta)));
      if (!_opening.isCompleted) _opening.complete(frame);
      for (final (from, reached) in _waiting) {
        if (seq >= from && !reached.isCompleted) reached.complete();
      }
    }, onDone: () => _closed.complete(socket.closeCode ?? 0));
  }

  final WebSocket socket;
  final Db db;
  final frames = <Json>[];
  String? run;
  int seq;

  final _waiting = <(int, Completer<void>)>[];
  final _opening = Completer<Json>();
  final _closed = Completer<int>();
  bool _isGone = false;

  void show(String token, {Object? run, Object? seq}) =>
      socket.add(jsonEncode({'token': token, 'run': ?run, 'seq': ?seq}));

  /// The first message of this connection.
  Future<Json> get opening => _opening.future.timeout(const Duration(seconds: 5));

  /// Loses the connection, and with it whatever was on its way.
  void drop() {
    _isGone = true;
    socket.close();
  }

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
  Future<int> get closed => _closed.future.timeout(const Duration(seconds: 8));
}

/// The smallest pictures that pass for one of each kind.
final jpeg = [0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(20, 7)];
final png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List.filled(20, 7)];
final webp = [...ascii.encode('RIFF'), 1, 2, 3, 4, ...ascii.encode('WEBPVP8 '), 7];

/// A connection that does not play by the rules, which Dart's own clients do not allow.
final class RudePhone {
  RudePhone._(this._socket) {
    _reading = _socket.listen(
      (bytes) => received += bytes.length,
      onError: (_) => _gone.complete(),
      onDone: _gone.complete,
      cancelOnError: true,
    );
    // Whoever is cut off in the middle of a sentence hears that twice: here, and above.
    _socket.done.ignore();
  }

  /// Connects and sends [text], such as half a request.
  static Future<RudePhone> say(TestServer server, String text) async =>
      RudePhone._(await Socket.connect('127.0.0.1', server.server.port)).._socket.write(text);

  /// Opens a live connection.
  static Future<RudePhone> connect(TestServer server) async {
    final it = await say(
      server,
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

  void write(String text) => _socket.write(text);

  void leave() => _socket.destroy();
}

/// The records of [db] in an order that does not depend on when each one arrived.
Map<String, Map<String, Json>> sorted(Db db) => {
  for (final col in Col.values)
    col.name: {
      for (final row in [...db.all<Entity>(col)]..sort((a, b) => a.id.compareTo(b.id)))
        row.id: row.toJson(),
    },
};
