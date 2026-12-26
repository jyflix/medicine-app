// The server has to be compiled first, which takes a while on a busy machine.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'fake_server.dart';
import 'support.dart';

/// The server as it runs at a shop, and the app of everybody who has to do with an order, each on
/// a phone of their own. After every step a phone must have what a new one would get, and nothing
/// that is not for the person who holds it.
void main() {
  late _Program program;
  late _Pharmacy at;
  setUpAll(() async => program = await _Program.start());
  tearDownAll(() => program.stop());
  setUp(() async => at = await _Pharmacy.open(program));

  test('a number that the shop confirms, and that changes later', () async {
    List<bool> isConfirmed() => [
      for (final who in ['shop1', 'mate', 'boss', 'other'])
        at.phones[who]!.app.db.get(Col.users, 'other').isConfirmed,
    ];
    expect(isConfirmed(), everyElement(isFalse));
    await at.shop.confirmNumber('other', _Pharmacy._numbers['other']!);
    await at.check('it is confirmed');
    expect(isConfirmed(), everyElement(isTrue));
    await at.phones['other']!.app.updateProfile(phone: '9000000022');
    await at.check('it is another one');
    expect(isConfirmed(), everyElement(isFalse));
  });

  test('an order by phone, and the change that goes into the wallet', () async {
    final home = (await at.shop.addressesOf('cust')).single;
    final order = await at.shop.phoneOrder(
      items: const [
        CartItem(productId: 'para', qty: 2),
        CartItem(productId: 'amox', qty: 1),
      ],
      payMethod: PayMethod.cash,
      payWith: Money.of(500),
      slot: at.express,
      customerId: 'cust',
      addressId: home.id,
      rxChecked: true,
      patientName: 'Leela',
      doctorName: 'Dr. Rao',
      note: 'Ring twice',
    );
    await at.check('the shop took it down');
    final code = order.deliveryCode!;
    expect(at.seenBy('cust', order).deliveryCode, code);
    expect(at.seenBy('mate', order).deliveryCode, code);
    expect(at.seenBy('mate', order).payWith, Money.of(500));

    await at.pack(order);
    await at.check('it is packed');
    await at.toTheDoor(order);
    await at.check('the rider is at the door');
    expect(at.seenBy('ride1', order).customerNote, 'Ring twice');
    await at.rider.deliver(order.id, code, paidBy: PayMethod.cash, given: Money.of(500));
    await at.check('it is delivered');

    final due = order.bill.payable;
    expect(at.balance('cust', LedgerKind.wallet), Money.of(500) - due);
    expect(at.balance('ride1', LedgerKind.cash), Money.of(500));
    expect(at.seenBy('cust', order).status, OrderStatus.delivered);
  });

  test('an order by phone for somebody without the app', () async {
    final order = await at.shop.phoneOrder(
      items: const [CartItem(productId: 'para', qty: 1)],
      payMethod: PayMethod.cash,
      slot: at.express,
      address: const Address(
        id: '',
        userId: '',
        label: '',
        recipient: 'Meenakshi',
        phone: '5550123456',
        line1: '4 Temple Road',
        city: 'Bengaluru',
        pincode: '560038',
        at: GeoPoint(12.975, 77.642),
      ),
      packed: true,
    );
    await at.check('it is on its way');
    expect(at.phones['cust']!.app.db.find(Col.orders, order.id), isNull);
    await at.toTheDoor(order);
    final code = order.deliveryCode!, due = order.bill.payable;
    await expectLater(
      at.rider.deliver(order.id, code, paidBy: PayMethod.cash, given: due + Money.of(10)),
      throwsFault('no-wallet'),
    );
    await at.check('she has no wallet');
    await at.rider.deliver(order.id, code, paidBy: PayMethod.cash, given: due);
    await at.check('she paid the exact sum');
    expect(at.balance('ride1', LedgerKind.cash), due);
  });

  test('another one instead of what is missing: yes, no, and no answer', () async {
    Future<Order> ask() async {
      final order = await at.order({'para': 1, at.balm: 1});
      await at.shop.acceptOrder(order.id);
      await at.shop.offerInstead(order.id, at.balm, at.cream, 1);
      await at.check('the shop asks');
      expect(at.seenBy('cust', order).offer?.insteadId, at.cream);
      return order;
    }

    Set<String> isIn(Order order) => {for (final l in at.seenBy('cust', order).lines) l.productId};

    final first = await ask();
    await at.customer.answerOffer(first.id, yes: true);
    await at.check('yes');
    expect(isIn(first), {'para', at.cream});

    final second = await ask();
    await at.customer.answerOffer(second.id, yes: false);
    await at.check('no');
    expect(isIn(second), {'para'});

    final third = await ask();
    await at.pass(const Duration(minutes: 11));
    await at.check('nobody answered');
    expect(isIn(third), {'para'});
    await expectLater(at.customer.answerOffer(third.id, yes: true), throwsFault('wrong-step'));

    // The answer and the end of the wait at the same moment, on two phones of one person.
    final fourth = await ask();
    final tablet = await at.anotherPhoneOf('cust');
    final outcomes = await _together([
      () => at.customer.answerOffer(fourth.id, yes: true),
      () => tablet.app.answerOffer(fourth.id, yes: false),
    ]);
    expect(outcomes, unorderedEquals(['done', 'wrong-step']));
    await at.check('both answers came at once');
    await at.shop.setLinePacked(fourth.id, 'para', true);
  });

  test('a bag that comes back, and two people who unpack it', () async {
    final before = at.stock('para');
    final order = await at.order({'para': 3});
    await at.pack(order);
    await at.toTheDoor(order);
    await at.rider.failDelivery(order.id, 'Nobody is at home');
    await at.check('nobody was at home');
    expect(at.seenBy('shop1', order).comingBack, isTrue);
    expect(at.stock('para'), before - 3);

    final outcomes = await _together([
      () => at.shop.bagIsBack(order.id),
      () => at.mate.bagIsBack(order.id),
    ]);
    expect(outcomes, unorderedEquals(['done', 'wrong-step']));
    await at.check('the bag is unpacked');
    expect(at.stock('para'), before);
  });

  test('settling up twice, while answers get lost', () async {
    final line = await at.badLineFor('shop1');
    final order = await at.order({'para': 2});
    await at.pack(order);
    await at.toTheDoor(order);
    await at.rider.deliver(order.id, at.seenBy('cust', order).deliveryCode!);
    await at.check('the rider has the money');
    final cash = at.balance('ride1', LedgerKind.cash),
        pay = at.balance('ride1', LedgerKind.earning);
    expect(cash, order.bill.payable);
    expect(pay.isPositive, isTrue);

    Future<void> settle(RemoteBackend app) => app.settleRider('ride1', cash: cash, pay: pay);
    int settlements() =>
        at.boss.db.all(Col.audit).where((a) => a.action == 'Settled up with a rider').length;

    // The app asks again by itself, and gives up when that gets lost too.
    line.losesReplies = 2;
    await expectLater(settle(at.shop), throwsFault('offline'));
    await at.check('no answer came');
    expect(settlements(), 1);
    // The same thing again is still the same thing.
    await settle(at.shop);
    await at.check('the shopkeeper tapped again');
    expect(settlements(), 1);
    await expectLater(settle(at.mate), throwsFault('changed'));
    await expectLater(settle(at.shop), throwsFault('changed'));
    await at.check('nobody pays twice');
    expect(at.balance('ride1', LedgerKind.cash), Money.zero);
    expect(at.balance('ride1', LedgerKind.earning), Money.zero);
  });

  test('a recall, with packs in a bag, with a customer, and by mistake', () async {
    await at.shop.addStock('para', StockBatch(batchNo: 'OLD', expiry: DateTime(2026, 12), qty: 6));
    final [handed, closed, open] = [
      for (var i = 0; i < 3; i++) await at.order({'para': 2}),
    ];
    expect(at.seenBy('shop1', handed).lines.single.batches.single.batchNo, 'OLD');
    await at.pack(handed);
    await at.toTheDoor(handed);
    await at.rider.deliver(handed.id, at.seenBy('cust', handed).deliveryCode!);
    await at.pack(closed);
    await at.shop.acceptOrder(open.id);
    await at.shop.setLinePacked(open.id, 'para', true);
    await at.check('three orders with the batch');

    await at.boss.recallBatch('para', 'OLD', 'The maker found a wrong label.');
    await at.check('it is recalled');
    List<String> news() => [
      for (final n in at.customer.db.all(Col.notices))
        if (n.title.contains('batch OLD')) n.title,
    ];
    expect(news(), ['Stop taking para from batch OLD']);
    await expectLater(at.shop.packOrder(open.id), throwsFault('recalled'));

    final swaps = await _together([
      () => at.shop.swapBatch(open.id, 'para'),
      () => at.mate.swapBatch(open.id, 'para'),
    ]);
    expect(swaps, contains('done'));
    await at.shop.swapBatch(closed.id, 'para');
    await at.check('other packs are in the bags');
    for (final order in [open, closed]) {
      final batches = at.seenBy('shop1', order).lines.single.batches;
      expect(batches.map((b) => b.batchNo), isNot(contains('OLD')));
      expect(batches.fold(0, (n, b) => n + b.qty), 2);
    }

    final buyer = (await at.mate.whoGotBatch('para', 'OLD')).single;
    expect((buyer.orderId, buyer.qty, buyer.told), (handed.id, 2, Told.sent));
    await at.mate.setTold('para', 'OLD', handed.id, true);
    await at.check('the customer was called');
    expect((await at.shop.whoGotBatch('para', 'OLD')).single.told, Told.yes);

    await at.boss.undoRecall('para', 'OLD');
    await at.check('it was the wrong batch');
    expect(news(), ['para from batch OLD is not recalled']);
  });

  test('a refund to the wallet, asked for by two people at once', () async {
    final order = await at.order({'para': 2});
    await at.pack(order);
    await at.toTheDoor(order);
    await at.rider.deliver(order.id, at.seenBy('cust', order).deliveryCode!);
    final all = order.bill.payable;
    Future<void> giveBack(RemoteBackend app) =>
        app.refundOrder(order.id, all, 'It was damaged.', how: RefundWay.wallet);
    final outcomes = await _together([() => giveBack(at.boss), () => giveBack(at.support)]);
    expect(outcomes.where((o) => o == 'done'), hasLength(1), reason: '$outcomes');
    await at.check('the money is back');
    expect(at.balance('cust', LedgerKind.wallet), all);
    expect(at.seenBy('cust', order).refunds.single.byName, isEmpty);
  });

  test('a box that two people put on the shelves', () async {
    final box = await at.shop.savePurchase({'para': 10, at.balm: 5}, supplier: 'City Wholesale');
    await at.check('it is ordered');
    final before = at.stock('para');
    Future<void> unpack(RemoteBackend app) => app.receiveStock([
      ('para', StockBatch(batchNo: 'N1', expiry: DateTime(2028), qty: 9, cost: Money.of(21))),
      (at.balm, StockBatch(batchNo: 'N2', expiry: DateTime(2028), qty: 5, cost: Money.of(33))),
    ], purchaseId: box.id);
    final line = await at.badLineFor('mate');
    line.losesReplies = 1;
    final outcomes = await _together([() => unpack(at.shop), () => unpack(at.mate)]);
    expect(outcomes, unorderedEquals(['done', 'wrong-step']));
    await at.check('it is on the shelves');
    expect(at.stock('para'), before + 9);
    final kept = at.mate.db.get(Col.purchases, box.id);
    expect(kept.missing.map((l) => (l.productId, l.qty - l.came)), [('para', 1)]);
  });

  test('the drawer, counted twice', () async {
    Future<Order> sell(int packs) => at.shop.counterSale(
      items: [CartItem(productId: 'para', qty: packs)],
      method: PayMethod.cash,
    );
    DayClose due(RemoteBackend app) => drawerSince(
      app.db.all(Col.dayCloses),
      shop: app.db.shop,
      orders: app.db.all(Col.orders),
      ledger: app.db.all(Col.ledger),
      now: at.now,
    );
    final sale = await sell(2);
    await at.check('something was sold');
    final expected = due(at.mate).expected;
    expect(expected, sale.bill.payable);
    // The mate counts while the shopkeeper sells something else.
    await sell(1);
    await expectLater(
      at.mate.closeDay(counted: expected, expected: expected),
      throwsFault('changed'),
    );
    await at.check('it has to be counted again');
    final now = due(at.shop).expected;
    final outcomes = await _together([
      () => at.shop.closeDay(counted: now, expected: now),
      () => at.mate.closeDay(counted: now - Money.of(10), expected: now, note: 'Bus fare'),
    ]);
    expect(outcomes, ['done', 'done']);
    await at.check('two people counted it');
    // One count for each day: whoever counts last has it right.
    expect(at.boss.db.all(Col.dayCloses), hasLength(1));
  });

  test('a day off', () async {
    final today = dayOf(at.now), tomorrow = DateTime(today.year, today.month, today.day + 1);
    DeliverySlot tomorrowAt(int hour) => DeliverySlot(
      kind: SlotKind.scheduled,
      start: DateTime(tomorrow.year, tomorrow.month, tomorrow.day, hour),
      end: DateTime(tomorrow.year, tomorrow.month, tomorrow.day, hour + 2),
    );
    final slots = slotsFrom(at.customer.db.shop, at.now);
    expect(slots.where((s) => dayOf(s.start) == tomorrow), isNotEmpty);
    await at.boss.saveSettings(at.boss.db.shop.copyWith(closedDates: [tomorrow]));
    await at.check('tomorrow is a holiday');
    expect(
      slotsFrom(at.customer.db.shop, at.now).where((s) => dayOf(s.start) == tomorrow),
      isEmpty,
    );
    await expectLater(at.order({'para': 1}, slot: tomorrowAt(12)), throwsFault('slot-gone'));
    await at.boss.saveSettings(at.boss.db.shop.copyWith(closedDates: [today]));
    await at.check('it is closed from now on');
    await expectLater(at.order({'para': 1}), throwsFault('closed'));
    // Somebody is there all the same.
    await at.shop.setShopOpen(true);
    await at.check('it opens for one day');
    await at.order({'para': 1});
    await at.check('and sells something');
  });

  test('a shop and its phones go on from what the first version left', () async {
    final left = File('server/test/first_version.json.gz').readAsBytesSync();
    final had = asJson(asJson(jsonDecode(utf8.decode(gzip.decode(left))))['phones']);
    at = await _Pharmacy.ofTheFirstVersion(program);
    final line = await FakeNetwork.toPort(at._port);
    addTearDown(line.close);
    line.isDown = true;
    for (final MapEntry(key: who, value: phone) in had.entries) {
      final token = asJson(phone).str('token'), opening = asJson(asJson(phone)['opening']);
      final app = at.phones[who] = Phone(line.address, clock: () => at.now);
      app.secrets.all['server-session'] = jsonEncode({
        'server': '${line.address}',
        'userId': who,
        'role': _roles[who]!.name,
        'token': token,
      });
      final about = {
        'server': '${line.address}',
        'userId': who,
        'run': opening['run'],
        'seq': opening['seq'],
        'loadedAt': at.now.millisecondsSinceEpoch,
        'messages': 1,
      };
      app.copy = '${jsonEncode(about)}\n${jsonEncode(opening)}';
      await app.start();
      // Before it has heard from the server, all that it had is there.
      expect(app.app.session.value?.userId, who);
      final rows = asJson(asJson(opening['delta'])['puts']);
      for (final col in Col.values) {
        final saved = rows[col.name] as List<Object?>? ?? const [];
        expect(app.app.db.all<Entity>(col), hasLength(saved.length), reason: '$who, ${col.name}');
      }
    }
    line.isDown = false;
    await Future.wait([for (final phone in at.phones.values) phone.online()]);
    await at.check('the new version knows everybody');
    final open = at.customer.db.all(Col.orders).firstWhere((o) => o.status == OrderStatus.placed);
    await at.pack(open);
    await at.toTheDoor(open);
    await at.rider.deliver(open.id, at.seenBy('cust', open).deliveryCode!, given: Money.of(100));
    await at.check('and the work goes on');
  });

  test('everything is still there when the server was closed and opened again', () async {
    final order = await at.order({'para': 1, at.balm: 1});
    await at.shop.acceptOrder(order.id);
    await at.shop.offerInstead(order.id, at.balm, at.cream, 1);
    await at.shop.savePurchase({at.balm: 5});
    await at.mate.closeDay(counted: Money.of(100), opening: Money.of(100));
    await at.boss.recallBatch('para', 'B1', 'Wrong label');
    await at.restart();
    await at.check('the server is back');
    await at.customer.answerOffer(order.id, yes: true);
    await at.check('and life goes on');
  });
}

const _roles = {
  'cust': Role.customer,
  'shop1': Role.shopkeeper,
  'ride1': Role.rider,
  'ride2': Role.rider,
  'boss': Role.admin,
  'help': Role.support,
};

/// What came of each of [jobs] when they all start at once: `done`, or the code of the refusal.
Future<List<String>> _together(List<Future<void> Function()> jobs) => Future.wait([
  for (final job in jobs) job().then((_) => 'done', onError: (Object e) => (e as AppFault).code),
]);

/// `server/test/shops.dart`, which opens real shops on this machine.
final class _Program {
  _Program._(this._process) {
    _process.stderr.transform(utf8.decoder).listen((text) => _trouble += text);
  }

  static Future<_Program> start() async {
    // The server has packages of its own, which nobody may have fetched yet.
    if (!File('server/.dart_tool/package_config.json').existsSync()) {
      final got = await Process.run('dart', ['pub', 'get'], workingDirectory: 'server');
      if (got.exitCode != 0) fail('${got.stderr}');
    }
    return _Program._(await Process.start('dart', ['test/shops.dart'], workingDirectory: 'server'));
  }

  final Process _process;
  String _trouble = '';
  late final _answers = StreamIterator(
    _process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );

  Future<String> tell(String order) async {
    _process.stdin.writeln(order);
    if (!await _answers.moveNext()) fail('The server has gone: $_trouble');
    return _answers.current;
  }

  /// It tidies up and ends when nobody can tell it anything any more.
  Future<void> stop() async {
    await _process.stdin.close();
    await _process.exitCode;
    expect(_trouble, isEmpty);
  }
}

final class _Pharmacy {
  _Pharmacy._(this._program, this._port);

  static Future<_Pharmacy> ofTheFirstVersion(_Program program) async =>
      _Pharmacy._(program, int.parse(await program.tell('first')))
        ..now = DateTime(2026, 6, 15, 11, 10);

  /// A shop in which everything has been set up from phones, as at a real one.
  static Future<_Pharmacy> open(_Program program) async {
    final at = _Pharmacy._(program, int.parse(await program.tell('open')));
    await at._signIn('boss');
    await at.boss.createStaff(
      name: 'Person mate',
      phone: _numbers['mate']!,
      role: Role.shopkeeper,
      password: password,
    );
    await Future.wait([
      for (final who in _numbers.keys)
        if (who != 'boss') at._signIn(who),
    ]);
    Future<String> stock(String name, {required int price, required int cost}) async {
      final made = await at.boss.saveProduct(
        Product(
          id: '',
          name: name,
          salt: name,
          maker: 'Test Labs',
          categoryId: 'cat',
          form: DosageForm.cream,
          pack: 'Tube of 30 g',
          mrp: Money.of(100),
          price: Money.of(price),
          batches: const [],
          createdAt: at.now,
        ),
      );
      final batch = StockBatch(
        batchNo: 'C1',
        expiry: DateTime(2028),
        qty: 20,
        cost: Money.of(cost),
      );
      await at.shop.receiveStock([(made.id, batch)]);
      return made.id;
    }

    at.balm = await stock('Balm', price: 90, cost: 61);
    at.cream = await stock('Cream', price: 80, cost: 47);
    await at.check('the shop is ready');
    return at;
  }

  static const _numbers = {
    'cust': '9000000001',
    'other': '9000000002',
    'shop1': '9000000003',
    'ride1': '9000000004',
    'ride2': '9000000005',
    'boss': '9000000006',
    'help': '9000000007',
    'mate': '9000000008',
  };

  final _Program _program;
  final int _port;
  final phones = <String, Phone>{};
  late final String balm, cream;
  DateTime now = DateTime(2026, 6, 15, 11);

  RemoteBackend get customer => phones['cust']!.app;
  RemoteBackend get shop => phones['shop1']!.app;
  RemoteBackend get mate => phones['mate']!.app;
  RemoteBackend get rider => phones['ride1']!.app;
  RemoteBackend get boss => phones['boss']!.app;
  RemoteBackend get support => phones['help']!.app;

  Future<Phone> anotherPhoneOf(String who, {int? port}) async {
    final phone = Phone(Uri.parse('http://127.0.0.1:${port ?? _port}'), clock: () => now);
    await phone.start();
    await phone.app.signIn(_numbers[who]!, password);
    return phone;
  }

  Future<void> _signIn(String who, {int? port}) async =>
      phones[who] = await anotherPhoneOf(who, port: port);

  /// Gives somebody a new phone, on a connection that can lose answers.
  Future<FakeNetwork> badLineFor(String who) async {
    final line = await FakeNetwork.toPort(_port);
    addTearDown(line.close);
    await _signIn(who, port: line.address.port);
    return line;
  }

  Future<void> pass(Duration time) async {
    now = now.add(time);
    await _program.tell('pass $_port ${time.inSeconds}');
  }

  Future<void> restart() async {
    await _program.tell('restart $_port');
    await Future.wait([for (final phone in phones.values) phone.online()]);
  }

  // ── What people do ────────────────────────────────────────────────────────

  DeliverySlot get express =>
      DeliverySlot(kind: SlotKind.express, start: now, end: now.add(const Duration(minutes: 40)));

  Future<Order> order(Map<String, int> packs, {DeliverySlot? slot}) => customer.placeOrder(
    OrderDraft(
      items: [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value)],
      addressId: 'home',
      slot: slot ?? express,
      payMethod: PayMethod.cash,
    ),
  );

  Future<void> pack(Order order) async {
    await until(() => shop.db.find(Col.orders, order.id) != null);
    if (seenBy('shop1', order).status == OrderStatus.placed) await shop.acceptOrder(order.id);
    for (final line in order.lines) {
      await shop.setLinePacked(order.id, line.productId, true);
    }
    await shop.packOrder(order.id);
  }

  Future<void> toTheDoor(Order order) async {
    await until(() => rider.db.find(Col.orders, order.id) != null);
    await rider.takeJob(order.id);
    await rider.pickUp(order.id, seenBy('shop1', order).pickupCode!);
    await rider.arrive(order.id);
  }

  // ── What is on their phones ───────────────────────────────────────────────

  Order seenBy(String who, Order order) => phones[who]!.app.db.get(Col.orders, order.id);

  int stock(String productId) =>
      shop.db.get(Col.products, productId).batches.fold(0, (n, b) => n + b.qty);

  /// As the person sees it on their own phone.
  Money balance(String who, LedgerKind kind) => Money(
    phones[who]!.app.db
        .all(Col.ledger)
        .where((e) => e.kind == kind)
        .fold(0, (sum, e) => sum + e.amount),
  );

  Future<void> check(String step) async {
    // The server lets nobody connect without end, so time goes on.
    await pass(const Duration(seconds: 30));
    for (final MapEntry(key: who, value: phone) in phones.entries) {
      final fresh = _rows(await _newCopyFor(phone));
      Set<String> differs() {
        final has = _rows(phone.app.db);
        return {
          for (final row in has.difference(fresh)) 'Only on this phone: $row',
          for (final row in fresh.difference(has)) 'Missing: $row',
        };
      }

      final waited = Stopwatch()..start();
      while (differs().isNotEmpty && waited.elapsedMilliseconds < 5000) {
        await pause(5);
      }
      expect(differs(), isEmpty, reason: '$who, when $step');
      expect(_strange(phone), isEmpty, reason: '$who, when $step');
    }
  }

  static Set<String> _rows(Db db) => {
    for (final col in Col.values)
      for (final row in db.all<Entity>(col)) '${col.name} ${jsonEncode(row.toJson())}',
  };

  /// Everything the server has for a phone that starts from nothing.
  Future<Db> _newCopyFor(Phone phone) async {
    final link = await WebSocket.connect('ws://127.0.0.1:$_port/v1/live');
    link.add(jsonEncode({'token': phone.app.session.value!.token}));
    final opening = asJson(jsonDecode(await link.first as String));
    await link.close();
    return Db()..apply(Delta.fromJson(asJson(opening['delta'])));
  }

  /// What is on this phone although it is none of the business of whoever holds it.
  static Iterable<String> _strange(Phone phone) sync* {
    final AppUser(:id, :role) = phone.me;
    final db = phone.app.db;
    final isStaff = role == Role.shopkeeper || role == Role.admin;
    if (!isStaff) {
      if (db.all(Col.purchases).isNotEmpty) yield 'orders to wholesalers';
      if (db.all(Col.dayCloses).isNotEmpty) yield 'the drawer';
      final all = jsonEncode(db.toJson());
      for (final word in ['"cost"', '"lastCost"', '"tillCash"']) {
        if (all.contains(word)) yield word;
      }
      final batches = db.all(Col.products).expand((p) => p.batches);
      if (batches.any((b) => b.recalled != null)) yield 'a recalled batch';
    }
    if (role != Role.admin && db.all(Col.audit).isNotEmpty) yield 'the log';
    for (final o in db.all(Col.orders)) {
      final isTheirs = o.customer.id == id;
      if (role == Role.customer && !isTheirs) yield '${o.number}, which somebody else ordered';
      if (o.deliveryCode != null && !isTheirs && !(isStaff && o.byPhone)) {
        yield 'the door code of ${o.number}';
      }
      if (o.pickupCode != null && !isStaff) yield 'the counter code of ${o.number}';
      if (o.offer != null && role == Role.rider) yield 'the question about ${o.number}';
      final register = '${o.patientName}${o.doctorName}${o.checkedBy}';
      if (register.isNotEmpty && !isStaff && !isTheirs) yield 'the register entry of ${o.number}';
    }
    for (final e in db.all(Col.ledger)) {
      if (e.userId != id && (role == Role.customer || role == Role.rider)) yield 'other money';
    }
    if (db.all(Col.notices).any((n) => n.userId != id)) yield 'news for somebody else';
    if (db.all(Col.addresses).any((a) => a.userId != id)) yield 'a door of somebody else';
  }
}
