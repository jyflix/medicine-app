import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

/// A small shop with one person in each role, on a clock the test controls.
final class World {
  World({DateTime? at, bool testMoney = false}) : time = at ?? DateTime(2026, 6, 15, 11) {
    engine = Engine(
      db: db,
      clock: () => time,
      random: Random(7),
      passwords: const Passwords(rounds: 1),
      testMoney: testMoney,
    );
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
        referralReward: Money.of(50),
        updatedAt: time,
      ),
    );
    db.put(Col.categories, const Category(id: 'cat', name: 'Everyday'));
    addProduct('para', price: 40, mrp: 50, stock: 20);
    addProduct('amox', price: 120, mrp: 150, stock: 10, needsRx: true);
    addUser('cust', Role.customer, '9000000001');
    addUser('other', Role.customer, '9000000002');
    addUser('shop1', Role.shopkeeper, '9000000003');
    addUser('ride1', Role.rider, '9000000004');
    addUser('ride2', Role.rider, '9000000005');
    addUser('boss', Role.admin, '9000000006');
    addUser('help', Role.support, '9000000007');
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
  }

  DateTime time;
  final Db db = Db();
  late final Engine engine;

  void addProduct(
    String id, {
    required num price,
    required num mrp,
    required int stock,
    bool needsRx = false,
    Schedule? schedule,
    bool cold = false,
    DateTime? expiry,
  }) => db.put(
    Col.products,
    Product(
      id: id,
      name: id,
      salt: id,
      maker: 'Test Labs',
      categoryId: 'cat',
      form: DosageForm.tablet,
      pack: 'Strip of 10 tablets',
      mrp: Money.of(mrp),
      price: Money.of(price),
      needsRx: needsRx,
      schedule: schedule,
      cold: cold,
      batches: [StockBatch(batchNo: 'B1', expiry: expiry ?? DateTime(2027, 6, 30), qty: stock)],
      lowAt: 3,
      createdAt: time,
    ),
  );

  void addUser(String id, Role role, String phone, {UserStatus status = UserStatus.active}) {
    db.put(
      Col.users,
      AppUser(
        id: id,
        role: role,
        name: 'Person $id',
        phone: phone,
        status: status,
        rider: role == Role.rider
            ? const RiderInfo(vehicle: VehicleType.scooter, online: true)
            : null,
        confirmedAt: role == Role.customer ? time : null,
        createdAt: time,
      ),
    );
    engine.vault[id] = const Passwords(rounds: 1).hash('secret1');
  }

  /// Typed access as one user, the way a signed-in device has it.
  Rpc as(String userId) => _As(this, userId);

  DeliverySlot get express =>
      DeliverySlot(kind: SlotKind.express, start: time, end: time.add(const Duration(minutes: 40)));

  OrderDraft draft(
    Map<String, int> items, {
    PayMethod pay = PayMethod.cash,
    String? coupon,
    int points = 0,
    bool useWallet = false,
    Money tip = Money.zero,
    String? rx,
    DeliverySlot? slot,
    Money? expected,
    Money? payWith,
    String address = 'home',
  }) => OrderDraft(
    items: [for (final e in items.entries) CartItem(productId: e.key, qty: e.value)],
    addressId: address,
    slot: slot ?? express,
    payMethod: pay,
    couponCode: coupon,
    points: points,
    useWallet: useWallet,
    tip: tip,
    prescriptionId: rx,
    expectedTotal: expected,
    payWith: payWith,
  );

  Order order(String id) => db.get(Col.orders, id);
  Product product(String id) => db.get(Col.products, id);
  AppUser user(String id) => db.get(Col.users, id);
  Money wallet(String id) => Money(balanceOf(db, id, LedgerKind.wallet));
  int points(String id) => balanceOf(db, id, LedgerKind.points);
}

final class _As implements Rpc {
  _As(this.world, this.userId);
  final World world;
  final String userId;

  @override
  Future<Object?> call(String method, [Json args = const {}]) async =>
      world.engine.run(userId, method, args);
}

/// What the parts of [b] come to.
Money partsOf(Bill b) =>
    b.subtotal -
    b.couponOff -
    b.pointsOff +
    b.deliveryFee +
    b.expressFee +
    b.handlingFee +
    b.tip +
    b.roundOff;

/// Shortcuts for tests about orders.
extension OrderSteps on World {
  /// All data, counters and passwords as text. The same text means nothing changed at all.
  String get everything => jsonEncode([db.toJson(), engine.vault]);

  /// Makes [call], which must be refused with [code], and checks that it left no trace: the
  /// data is the same to the last byte and no device was told anything.
  Future<AppFault> refuses(String code, Future<Object?> Function() call) async {
    final before = everything;
    var news = 0;
    final listening = engine.changes.listen((_) => news++);
    try {
      await call();
    } on AppFault catch (fault) {
      expect(fault.code, code, reason: fault.message);
      expect(everything, before, reason: 'A refused request must change nothing');
      expect(news, 0, reason: 'A refused request must not be announced');
      expect(fault.message, matches(RegExp(r'^[^—]+[.?!]$')), reason: 'Not a full sentence');
      return fault;
    } finally {
      unawaited(listening.cancel());
    }
    fail('Expected a refusal with "$code"');
  }

  /// Uploads a prescription for [by] and has the pharmacist look at it, who finds [of] there.
  Future<String> prescription({
    String by = 'cust',
    bool? approve = true,
    String of = 'amox',
  }) async {
    final rx = await as(by).addPrescription(patientName: 'Asha', photos: ['photo-1']);
    if (approve != null) {
      final found = {of: true};
      await as('shop1').reviewPrescription(rx.id, approve: approve, note: 'Checked', found: found);
    }
    return rx.id;
  }

  /// Places an order for two strips of para, or [of], and takes it as far as [status].
  /// [rider] takes the job as soon as it is offered; null leaves it on offer.
  Future<Order> orderAt(
    OrderStatus status, {
    OrderDraft? of,
    String by = 'cust',
    String? rider = 'ride1',
  }) async {
    final placed = await as(by).placeOrder(of ?? draft({'para': 2}));
    await advance(placed.id, status, rider: rider);
    return order(placed.id);
  }

  /// Takes an order from wherever it is to [status], each step by whoever would do it.
  Future<void> advance(String id, OrderStatus status, {String? rider = 'ride1'}) async {
    final shop = as('shop1');
    while (order(id).status != status) {
      final o = order(id);
      switch (o.status) {
        case OrderStatus.placed:
          if (rxNeed(o) == RxNeed.check) {
            await shop.reviewPrescription(o.prescriptionId!, approve: true);
          }
          await shop.acceptOrder(id);
          if (rider != null) await as(rider).takeJob(id);
        case OrderStatus.accepted when status == OrderStatus.cancelled:
          await shop.cancelOrder(id, 'We ran out');
        case OrderStatus.accepted:
          for (final line in o.lines) {
            await shop.setLinePacked(id, line.productId, true);
          }
          await shop.packOrder(id);
        case OrderStatus.packed:
          await as(o.rider!.id).pickUp(id, o.pickupCode!);
        case OrderStatus.pickedUp:
          await as(o.rider!.id).arrive(id);
        case OrderStatus.arrived when status == OrderStatus.returned:
          await as(o.rider!.id).failDelivery(id, 'Nobody was home');
        case OrderStatus.arrived:
          await as(o.rider!.id).deliver(id, o.deliveryCode!);
        case OrderStatus.delivered || OrderStatus.cancelled || OrderStatus.returned:
          throw StateError('${o.status} can never become $status');
      }
    }
  }

  /// Every movement of one of a user's balances, oldest first.
  List<LedgerEntry> entries(String userId, LedgerKind kind) => [
    for (final e in db.all(Col.ledger))
      if (e.userId == userId && e.kind == kind) e,
  ];

  /// What a user was told, oldest first.
  List<Notice> notices(String userId) => [
    for (final n in db.all(Col.notices))
      if (n.userId == userId) n,
  ];

  Prescription rx(String id) => db.get(Col.prescriptions, id);

  /// What has to happen with the prescription of [o].
  RxNeed rxNeed(Order o) =>
      rxNeedOf(o, db.find(Col.prescriptions, o.prescriptionId), (id) => db.find(Col.products, id));

  /// Gives points or wallet money without going through a command.
  void give(String userId, LedgerKind kind, int amount) => db.put(
    Col.ledger,
    LedgerEntry(
      id: 'gift-$userId-${kind.name}-${db.all(Col.ledger).length}',
      userId: userId,
      kind: kind,
      amount: amount,
      title: 'Gift',
      at: time,
    ),
  );

  void addCoupon(
    String code,
    CouponKind kind, {
    int value = 0,
    Money? maxOff,
    Money minOrder = Money.zero,
    int perUser = 1,
    bool firstOrderOnly = false,
    bool active = true,
    DateTime? startsAt,
    DateTime? endsAt,
  }) => db.put(
    Col.coupons,
    Coupon(
      id: 'coupon-$code',
      code: code,
      title: code,
      kind: kind,
      value: value,
      maxOff: maxOff,
      minOrder: minOrder,
      perUser: perUser,
      firstOrderOnly: firstOrderOnly,
      active: active,
      startsAt: startsAt ?? time.subtract(const Duration(days: 1)),
      endsAt: endsAt ?? time.add(const Duration(days: 30)),
    ),
  );

  Coupon coupon(String code) => db.get(Col.coupons, 'coupon-$code');

  /// Changes the shop's settings directly.
  void setShop(ShopSettings Function(ShopSettings shop) change) =>
      db.put(Col.settings, change(db.shop));
}

/// Many people using the shop at once: mostly doing the sensible next thing, and now and
/// then the wrong thing at the wrong moment. The same seed always tells the same story.
final class Crowd {
  Crowd(this.world, int seed) : random = Random(seed) {
    world
      ..addUser('cust3', Role.customer, '9000000011')
      ..addUser('ride3', Role.rider, '9000000012')
      ..addUser('shop2', Role.shopkeeper, '9000000013', status: UserStatus.pending)
      ..addProduct('soap', price: 60, mrp: 70, stock: 40)
      ..addProduct('syrup', price: 310.5, mrp: 350, stock: 30)
      ..addProduct('old', price: 90, mrp: 99, stock: 12, expiry: world.time)
      ..addProduct('cefi', price: 95, mrp: 105, stock: 30, schedule: Schedule.h1)
      ..addCoupon('P20', CouponKind.percent, value: 20, maxOff: Money.of(150), perUser: 0)
      ..addCoupon('F50', CouponKind.flat, value: 5000, minOrder: Money.of(100), perUser: 2)
      ..addCoupon('SHIP', CouponKind.freeDelivery, perUser: 0)
      ..addCoupon('HELLO', CouponKind.flat, value: 3000, firstOrderOnly: true);
    for (final id in ['other', 'cust3']) {
      final home = world.db.get(Col.addresses, 'home');
      world.db.put(Col.addresses, home.copyWith(id: 'home-$id', userId: id, recipient: id));
    }
    _everything = [
      for (var i = 0; i < 40; i++) _moveAnOrder,
      for (var i = 0; i < 3; i++) ...[_shop, _order, _talk],
      for (var i = 0; i < 2; i++) ...[_recall, _unpack, _supply],
      ..._customer,
      ..._staff,
      ..._rider,
      ..._office,
    ];
  }

  final World world;
  final Random random;

  /// Whose reminders were started last from a prescription, and which.
  (String?, List<String>) _begun = (null, const []);

  /// How often each command went through.
  final Map<String, int> done = {};

  /// Units that came to or left the shelf other than by an order, and units that were
  /// taken off orders because they were missing or thrown away when they came back.
  final Map<String, int> shelf = {}, missing = {};

  /// What customers gave at the door on top of what they owed, by order.
  final Map<String, Money> change = {};

  int _codes = 1;
  late final List<Future<void> Function()> _everything;
  late final _staff = _staffActions(), _customer = _customerActions();
  late final _rider = _riderActions(), _office = _officeActions();

  Db get _db => world.db;
  bool chance(int percent) => random.nextInt(100) < percent;
  T pick<T>(Iterable<T> from) {
    // Copied first, because a test with chance in it gives another answer each time.
    final all = [...from];
    return all[random.nextInt(all.length)];
  }

  T? pickOrNull<T>(Iterable<T> from) {
    final all = [...from];
    return all.isEmpty ? null : pick(all);
  }

  /// Somebody rings, with an account or without, and the shop writes it down.
  Future<void> _call() async {
    final home = pickOrNull(_db.all(Col.addresses)), isKnown = home != null && chance(50);
    final slots = slotsFrom(_db.shop, world.time);
    await _counter.phoneOrder(
      items: [
        for (var n = 1 + random.nextInt(2); n > 0; n--)
          CartItem(productId: pick(_db.all(Col.products)).id, qty: 1 + random.nextInt(4)),
      ],
      payMethod: pick(PayMethod.values),
      slot: chance(30) ? pick(slots) : world.express,
      customerId: isKnown ? home.userId : '',
      addressId: isKnown && chance(80) ? home.id : '',
      address: _newDoor(),
      rxChecked: chance(80),
      doctorName: 'Dr. Mehta',
      packed: chance(50),
    );
  }

  Address _newDoor() => Address(
    id: '',
    userId: '',
    label: 'Home',
    recipient: 'Asha',
    phone: '9000000099',
    line1: '${random.nextInt(99)} New Road',
    line2: 'Indiranagar',
    city: 'Bengaluru',
    pincode: '560038',
    at: GeoPoint(12.95 + random.nextDouble() / 20, 77.62 + random.nextDouble() / 20),
    isDefault: chance(30),
  );

  Rpc _as(String id) => _Tallied(world.as(id), done);
  Rpc _any(Role role) => _as(
    pickOrNull(_db.all(Col.users).where((u) => u.role == role && (u.isActive || chance(5))))?.id ??
        'nobody',
  );
  Rpc get _counter => _any(chance(80) ? Role.shopkeeper : Role.admin);

  /// One person does one thing, a moment later. Being refused is part of life.
  Future<void> step() async {
    world.time = world.time.add(Duration(seconds: random.nextInt(150)));
    if (world.time.hour >= 22 && chance(20)) {
      final t = world.time;
      world.time = DateTime(t.year, t.month, t.day + 1, 8, random.nextInt(60));
    }
    try {
      await pick(_everything)();
    } on AppFault {
      // Refused, as it should be.
    }
  }

  Order? _someOrder([bool Function(Order o)? test]) =>
      pickOrNull(_db.all(Col.orders).where(test ?? (_) => true));

  /// The next thing that would normally happen to one of the open orders.
  Future<void> _moveAnOrder() async {
    final o = _someOrder((o) => o.status.isOpen);
    if (o == null) return _order();
    final rider = _as(o.rider?.id ?? 'nobody');
    // Somebody nearly always sees to recalled packs before anything else.
    if (o.lines.where((l) => l.hasRecalled).firstOrNull case final line? when chance(90)) {
      if (o.status.index > OrderStatus.packed.index) {
        // Now and then the customer has the bag already.
        return chance(20)
            ? _counter.deliver(o.id, '', paidBy: pick([PayMethod.cash, PayMethod.upi]))
            : _giveUp(o, rider);
      }
      return chance(20)
          ? _drop(o)
          : chance(50)
          ? _restock(line.productId)
          : _counter.swapBatch(o.id, line.productId);
    }
    // And to what turned out to be for the shop only.
    final own = o.status.index < OrderStatus.packed.index ? counterOnlyIn(o, world.product) : null;
    if (own != null && chance(90)) {
      if (o.lines.length > 1) return _dropThis(o, own);
      return _counter.cancelOrder(o.id, 'Only in the shop');
    }
    switch (o.status) {
      case OrderStatus.placed:
        final need = world.rxNeed(o);
        await (need == RxNeed.check && chance(95)
            ? _review(o)
            : o.prescriptionId != null && chance(need == RxNeed.another ? 80 : 15)
            ? _swap(o)
            : chance(90)
            ? _counter.acceptOrder(o.id)
            : _drop(o));
      case OrderStatus.accepted when o.allPacked:
        await _counter.packOrder(o.id);
      case OrderStatus.accepted when o.offer != null && chance(70):
        await _losing([
          (o, o.lineOf(o.offer!.productId)!),
        ], () => _as(o.customer.id).answerOffer(o.id, yes: chance(60)));
      case OrderStatus.accepted when chance(12):
        await _drop(o);
      case OrderStatus.accepted when chance(15):
        final others = _db.all(Col.products).where((p) => !p.needsRx || chance(10));
        final line = chance(10) ? pick(o.lines) : pickOrNull(o.lines.where((l) => !l.needsRx));
        final qty = 1 + random.nextInt(4);
        await _counter.offerInstead(o.id, line?.productId ?? '', pick(others).id, qty);
      case OrderStatus.accepted:
        final line = pick(o.lines.where((l) => !l.packed));
        await _counter.setLinePacked(o.id, line.productId, true);
      case OrderStatus.packed when chance(6):
        await _counter.reopenBag(o.id);
      case OrderStatus.packed when o.rider == null:
        await (chance(80)
            ? _any(Role.rider).takeJob(o.id)
            : _counter.assignRider(o.id, pick(['ride1', 'ride2', 'ride3'])));
      case OrderStatus.packed when o.riderHereAt == null && chance(40):
        await rider.atCounter();
      case OrderStatus.packed:
        await rider.pickUp(o.id, chance(90) ? o.pickupCode! : '0000');
      case OrderStatus.pickedUp:
        await (chance(8) ? _giveUp(o, rider) : rider.arrive(o.id));
      case OrderStatus.arrived when chance(8):
        await _giveUp(o, rider);
      case OrderStatus.arrived:
        final how = pick([null, PayMethod.cash, PayMethod.upi]);
        final given = chance(30) ? o.payWith ?? Money.of(pick([100, 500, 2000])) : null;
        await rider.deliver(o.id, chance(90) ? o.deliveryCode! : '0000', paidBy: how, given: given);
        if (given != null) change[o.id] = given - o.bill.payable;
      case OrderStatus.delivered || OrderStatus.cancelled || OrderStatus.returned:
        break;
    }
  }

  /// A pharmacist looks for what is on the order, and finds most of it.
  Future<void> _review(Order o) => _any(Role.shopkeeper).reviewPrescription(
    o.prescriptionId!,
    approve: chance(85),
    note: 'Seen',
    doctorName: 'Dr. Mehta',
    doctorAddress: chance(80) ? '4 Lake Road' : null,
    onceOnly: chance(20) ? chance(80) : null,
    found: chance(40) ? null : {for (final id in o.onRx.keys) id: chance(85)},
    directions: {
      for (final id in o.onRx.keys)
        if (chance(50))
          id: Directions(
            morning: pick(doseAmounts),
            night: pick(doseAmounts),
            days: chance(40) ? 1 + random.nextInt(10) : null,
          ),
    },
  );

  /// The customer sends a better photo, and next time puts one they sent on the order.
  Future<void> _swap(Order o) async {
    final me = _as(chance(95) ? o.customer.id : 'other');
    final sent = _db
        .all(Col.prescriptions)
        .where((p) => p.userId == o.customer.id ? p.id != o.prescriptionId : chance(5));
    final next = pickOrNull(sent);
    await (next == null || chance(20)
        ? me.addPrescription(patientName: 'Asha', photos: ['photo-2'])
        : me.swapPrescription(o.id, next.id));
  }

  Future<void> _giveUp(Order o, Rpc rider) =>
      (chance(70) ? rider : _counter).failDelivery(o.id, 'Nobody was home');

  /// Somebody unpacks a bag that came back and throws away what should not be sold again.
  Future<void> _unpack() async {
    final o = _someOrder((o) => o.comingBack || chance(2));
    if (o == null) return;
    final waste = [
      for (final l in o.lines)
        if (chance(15)) l,
    ];
    await _counter.bagIsBack(o.id, waste: [for (final l in waste) l.productId]);
    for (final l in waste) {
      missing.update(l.productId, (n) => n + l.qty, ifAbsent: () => l.qty);
    }
  }

  Future<void> _drop(Order o) => _dropThis(o, pick(o.lines));

  Future<void> _dropThis(Order o, OrderLine line) =>
      _losing([(o, line)], () => _counter.dropLine(o.id, line.productId));

  /// Runs [act] and writes down which packs of [lines] left their order with it. Those that must
  /// not go out are put back on the shelf, and all others were never there.
  Future<void> _losing(Iterable<(Order, OrderLine)> lines, Future<void> Function() act) async {
    final before = {for (final (_, l) in lines) l.productId: _onShelf(l.productId)};
    await act();
    before.forEach((id, n) {
      final off = lines.where(
        (x) => x.$2.productId == id && world.order(x.$1.id).lineOf(id) == null,
      );
      final gone = off.fold(0, (t, x) => t + x.$2.qty) - (_onShelf(id) - n);
      missing.update(id, (n) => n + gone, ifAbsent: () => gone);
    });
  }

  Future<void> _order() async {
    final home = pickOrNull(_db.all(Col.addresses));
    if (home == null) return _moveIn();
    // Almost always from their own door.
    final me = chance(97) ? home.userId : pick(_db.all(Col.users)).id;
    final rx = _db.all(Col.prescriptions).where((p) => p.userId == me || chance(5));
    final slots = slotsFrom(_db.shop, world.time);
    await _as(me).placeOrder(
      world.draft(
        {
          for (var n = 1 + random.nextInt(3); n > 0; n--)
            pick(_db.all(Col.products)).id: 1 + random.nextInt(chance(10) ? 14 : 5),
        },
        pay: pick(PayMethod.values),
        coupon: chance(45) ? pick(_db.all(Col.coupons)).code : null,
        points: chance(40) ? random.nextInt(60) : 0,
        useWallet: chance(40),
        tip: chance(30) ? Money.of(pick([10, 20, 35.5])) : Money.zero,
        rx: pickOrNull(rx)?.id,
        slot: chance(35) ? pick(slots) : null,
        payWith: chance(20) ? Money.of(pick([100, 500, 2000])) : null,
        address: home.id,
      ),
    );
  }

  /// Somebody new writes down where they live.
  Future<void> _moveIn() => _any(Role.customer).saveAddress(_newDoor());

  Future<void> _shop() async {
    final p = pick(_db.all(Col.products));
    switch (random.nextInt(5)) {
      case 0 when p.batches.isNotEmpty:
        final b = pick(p.batches), left = max(0, b.qty - random.nextInt(4));
        await _counter.adjustStock(p.id, b.batchNo, left, 'Counted');
        shelf.update(p.id, (n) => n + left - b.qty, ifAbsent: () => left - b.qty);
      case 1 when p.batches.isNotEmpty && chance(50):
        final cost = chance(80) ? Money(1000 + random.nextInt(9000)) : null;
        await _counter.setCost(p.id, pick(p.batches).batchNo, cost);
      case 1:
        await _counter.setProductActive(p.id, chance(85));
      case 2:
        await _counter.saveProduct(
          p.copyWith(price: Money.min(p.price + Money.of(random.nextInt(7) - 3), p.mrp)),
        );
      case 3 when chance(20):
        // The pharmacist finds out that it is on another list, or that it was not after all.
        final list = pick(const [Schedule.h, Schedule.h, Schedule.h1, Schedule.x]);
        await _counter.saveProduct(world.product('cefi').copyWith(schedule: list));
      default:
        await _restock(p.id);
    }
  }

  Future<void> _restock(String id) async {
    final batch = _batch(1 + random.nextInt(20));
    await _counter.addStock(id, batch);
    shelf.update(id, (n) => n + batch.qty, ifAbsent: () => batch.qty);
  }

  /// Somebody orders from a wholesaler, or unpacks what came, which is not always what was ordered.
  Future<void> _supply() async {
    final awaited = _db.all(Col.purchases).where((p) => !p.hasArrived || chance(3));
    final order = pickOrNull(awaited);
    Iterable<Product> some() => [
      for (var n = 1 + random.nextInt(3); n > 0; n--) pick(_db.all(Col.products)),
    ];
    if (order == null || awaited.length < 3 && chance(50)) {
      final packs = {for (final p in some()) p.id: 1 + random.nextInt(9)};
      final id = chance(20) ? order?.id : null;
      await _counter.savePurchase(packs, supplier: pick(['', 'Peepul Tree']), id: id);
      return;
    }
    if (chance(10)) return _counter.deletePurchase(order.id);
    final items = [
      for (final l in order.lines)
        if (chance(85)) (l.productId, _batch(chance(80) ? l.qty : random.nextInt(9))),
      if (chance(20)) (pick(_db.all(Col.products)).id, _batch(2)),
    ];
    await _counter.receiveStock(items, purchaseId: chance(90) ? order.id : null);
    for (final (id, batch) in items) {
      shelf.update(id, (n) => n + batch.qty, ifAbsent: () => batch.qty);
    }
  }

  StockBatch _batch(int qty) => StockBatch(
    batchNo: 'N${random.nextInt(6)}',
    expiry: DateTime(2027, 1 + random.nextInt(12)),
    qty: qty,
    // Not everybody writes it down.
    cost: chance(60) ? Money(1000 + random.nextInt(9000)) : null,
  );

  int _onShelf(String id) => world.product(id).batches.fold(0, (t, b) => t + b.qty);

  /// A batch is called back, somebody rings the people who got it, or it was the wrong one.
  Future<void> _recall() async {
    final recalled = [
      for (final p in _db.all(Col.products))
        for (final b in p.batches)
          if (b.recalled != null) (p.id, b.batchNo),
    ];
    if (recalled.isEmpty || chance(30)) {
      // Mostly one that waits in a bag, because that is when it matters.
      final line = _someOrder((o) => o.status.isOpen || chance(5))?.lines.first;
      final no = line?.batches.first.batchNo ?? 'B1';
      return _counter.recallBatch(line?.productId ?? 'para', no, 'Wrong label');
    }
    final (id, no) = pick(recalled);
    final got = await _counter.whoGotBatch(id, no);
    if (chance(40)) return _counter.undoRecall(id, no);
    await _counter.setTold(id, no, pickOrNull(got)?.orderId ?? '', chance(80));
  }

  /// Somebody gets money back, often for some of the packs, which may be good enough to sell.
  Future<void> _refund() async {
    final o = _someOrder((o) => o.status == OrderStatus.delivered || chance(10));
    if (o == null) return;
    final by = pick(const [Role.support, Role.admin, Role.shopkeeper]);
    final how = pick(
      chance(90) && o.refundWays(by).isNotEmpty ? o.refundWays(by) : RefundWay.values,
    );
    final items = [
      if (chance(60))
        for (final i in o.itemsLeft)
          if (chance(60)) i.copyWith(qty: 1 + random.nextInt(i.qty + (chance(5) ? 2 : 0))),
    ];
    final amount = items.isNotEmpty
        ? refundFor(o, items, shop: _db.shop)
        : Money(chance(50) ? o.refundLeft.minor : random.nextInt(9000));
    final restock = items.isNotEmpty && chance(o.isCounter ? 50 : 5);
    await _any(by).refundOrder(o.id, amount, 'Broken', how: how, items: items, restock: restock);
  }

  Future<void> _talk() async {
    if (chance(30)) {
      // Mostly while it matters: a chat has to follow the rider when the job changes hands.
      final o = _someOrder(chance(75) ? (o) => o.status.isOpen : null);
      if (o == null) return;
      final who = pick([o.customer.id, o.rider?.id ?? '', pick(_db.all(Col.users)).id]);
      await _as(who).orderChat(o.id);
      return;
    }
    final t = pickOrNull(_db.all(Col.threads));
    if (t == null || chance(10)) {
      await _any(pick(const [Role.customer, Role.rider, Role.shopkeeper])).openTicket(
        subject: 'A question',
        text: 'Hello',
        topic: chance(40) ? pharmacistTopic : '',
        orderId: chance(40) ? _someOrder()?.id : null,
        productId: chance(20) ? pick(_db.all(Col.products)).id : null,
      );
      return;
    }
    final who = _as(chance(70) ? pick([...t.members, 'help']) : pick(_db.all(Col.users)).id);
    final shown = chance(15) ? pick(_db.all(Col.products)).id : null;
    await (chance(60) ? who.sendMessage(t.id, text: 'Hi', productId: shown) : who.readThread(t.id));
  }

  /// Somebody finds a review or a message out of place, mostly one that they can see.
  Future<void> _report() async {
    final chat = chance(60) ? pickOrNull(_db.all(Col.threads)) : null;
    final id = chat == null ? pickOrNull(_db.all(Col.reviews))?.id : pickOrNull(chat.messages)?.id;
    final near = chat != null && chance(70) ? pick([...chat.members, 'shop1', 'help']) : null;
    await _as(near ?? pick(_db.all(Col.users)).id).report(
      id ?? '',
      threadId: chat?.id,
      reason: pick(ReportReason.values),
      text: chance(60) ? 'Not nice' : '',
    );
  }

  List<Future<void> Function()> _customerActions() {
    Rpc me() => _any(Role.customer);
    // Usually the owner, now and then a stranger.
    Rpc owner(String? id) => id == null || chance(8) ? me() : _as(id);
    Address? address() => pickOrNull(_db.all(Col.addresses));
    Reminder? reminder() => pickOrNull(_db.all(Col.reminders));
    return [
      () async {
        final o = _someOrder((o) => o.status.isOpen);
        await owner(o?.customer.id).cancelOrder(o?.id ?? '', 'Changed my mind');
      },
      () async {
        final o = _someOrder((o) => o.status == OrderStatus.delivered && !o.isCounter);
        await owner(o?.customer.id).rateOrder(
          o?.id ?? '',
          shopStars: 1 + random.nextInt(5),
          riderStars: 1 + random.nextInt(5),
        );
      },
      () async {
        final o = _someOrder((o) => o.status == OrderStatus.delivered && !o.isCounter);
        await owner(o?.customer.id).reviewProduct(
          pickOrNull(o?.lines ?? const <OrderLine>[])?.productId ?? 'para',
          stars: 1 + random.nextInt(5),
          text: 'Fine',
        );
      },
      _report,
      () => me().addTestMoney(Money.of(1 + random.nextInt(900))),
      () => me().addPrescription(patientName: 'Asha', photos: ['photo-1']),
      () async {
        // Mostly one that no order was dispensed on, because only those can go.
        final kept = {
          for (final o in _db.all(Col.orders))
            if (!o.status.isFailed) o.prescriptionId,
        };
        final rx = pickOrNull(
          _db.all(Col.prescriptions).where((r) => chance(10) || !kept.contains(r.id)),
        );
        if (chance(30)) await owner(rx?.userId).deletePrescription(rx?.id ?? '');
      },
      _moveIn,
      () async {
        final a = address();
        if (a == null) return;
        await owner(a.userId).saveAddress(a.copyWith(line1: 'Flat ${random.nextInt(99)}'));
      },
      () async {
        final a = address();
        if (a != null && chance(40)) await owner(a.userId).deleteAddress(a.id);
      },
      () => me().toggleFavourite(pick(_db.all(Col.products)).id),
      () => me().savePatient(Patient(id: '', name: 'P${random.nextInt(9)}', relation: 'Child')),
      () async {
        final u = pick(_db.all(Col.users).where((u) => u.role == Role.customer));
        await _as(u.id).deletePatient(pickOrNull(u.patients)?.id ?? '');
      },
      () => me().changePassword(
        current: pick(['secret1', 'secret1x', 'a few words']),
        next: pick(['secret1x', 'a few words']),
      ),
      () => me().saveReminder(
        Reminder(
          id: '',
          userId: '',
          medicine: 'para',
          productId: 'para',
          times: const [540, 1260],
          startsOn: world.time,
          stockLeft: 20,
          createdAt: world.time,
        ),
      ),
      () async {
        final r = reminder();
        final due = r == null ? <DateTime>[] : r.dosesOn(world.time);
        await owner(r?.userId).logDose(
          r?.id ?? '',
          pickOrNull(due) ?? world.time,
          pick([DoseState.taken, DoseState.skipped, null]),
        );
      },
      () async {
        final r = reminder();
        if (chance(30)) await owner(r?.userId).deleteReminder(r?.id ?? '');
      },
      () async {
        final rx = pickOrNull(_db.all(Col.prescriptions));
        _begun = (rx?.userId, await owner(rx?.userId).startReminders(rx?.id ?? ''));
      },
      () => owner(_begun.$1).removeReminders(_begun.$2),
      () => me().saveRefill(
        RefillPlan(
          id: '',
          userId: '',
          title: 'Monthly',
          items: const [CartItem(productId: 'para', qty: 2)],
          nextOn: world.time.add(const Duration(days: 2)),
          createdAt: world.time,
        ),
      ),
      () async {
        final r = pickOrNull(_db.all(Col.refills));
        if (chance(30)) await owner(r?.userId).deleteRefill(r?.id ?? '');
      },
      () => _as(pick(_db.all(Col.users)).id).readNotices(),
      () => _as(pick(_db.all(Col.users)).id).clearNotices(),
      () => _as(pick(_db.all(Col.users)).id).updateProfile(name: 'New Name${random.nextInt(9)}'),
      () => _losing([
        for (final o in _db.all(Col.orders))
          if (o.offer case final asked?) (o, o.lineOf(asked.productId)!),
      ], () async => world.engine.tick()),
    ];
  }

  List<Future<void> Function()> _staffActions() => [
    () => _counter.counterSale(
      items: [CartItem(productId: pick(_db.all(Col.products)).id, qty: 1 + random.nextInt(4))],
      method: pick(PayMethod.values),
      customerId: chance(50) ? pick(_db.all(Col.users)).id : '',
      rxChecked: chance(60),
      customerName: chance(70) ? 'Ravi' : '',
      doctorName: 'Dr. Mehta',
      doctorAddress: chance(70) ? '4 Lake Road' : '',
    ),
    _call,
    () => _counter.addressesOf(pick(_db.all(Col.users)).id),
    () async {
      final who = pick(_db.all(Col.users));
      await _counter.confirmNumber(who.id, chance(80) ? who.phone : '55501 77777');
    },
    () async => _counter.cancelOrder(_someOrder((o) => o.status.isOpen)?.id ?? '', 'We ran out'),
    () async => _counter.cancelOrder(_someOrder((o) => o.isCounter)?.id ?? '', 'Rung up wrongly'),
    () async => _counter.markPaid(
      _someOrder((o) => o.status.isOpen)?.id ?? '',
      pick([PayMethod.cash, PayMethod.upi]),
    ),
    () async => _counter.setShopNote(_someOrder()?.id ?? '', 'Fragile'),
    () => _any(pick(const [Role.shopkeeper, Role.admin, Role.support])).pastOrders(
      from: world.time.subtract(const Duration(days: 7)),
      to: world.time,
      onlyRx: chance(50),
      refunds: chance(50),
    ),
    () async => _counter.assignRider(
      _someOrder((o) => o.status.isOpen)?.id ?? '',
      pick(['ride1', 'ride2', 'ride3']),
    ),
    () => _counter.setShopOpen(chance(90)),
    () {
      final due = drawerSince(
        _db.all(Col.dayCloses),
        shop: _db.shop,
        orders: _db.all(Col.orders),
        ledger: _db.all(Col.ledger),
        now: world.time,
      ).expected;
      return _counter.closeDay(
        counted: Money.max(Money.zero, due + Money.of(pick([0, 0, 5, -20]))),
        expected: chance(90) ? due : null,
        note: chance(20) ? 'Ask ${pick(_db.all(Col.users)).phone}' : '',
      );
    },
    () async {
      final rider = pick(['ride1', 'ride2', 'ride3']);
      final owed = balanceOf(_db, rider, LedgerKind.cash);
      await _counter.settleCash(rider, Money(chance(80) ? owed : owed + 1));
    },
    () async {
      final rider = pick(['ride1', 'ride2', 'ride3']);
      final earned = balanceOf(_db, rider, LedgerKind.earning);
      await _counter.payRider(rider, Money(chance(80) ? earned ~/ 2 : earned + 1));
    },
    () async {
      final rider = pick(['ride1', 'ride2', 'ride3']);
      Money has(LedgerKind kind) => Money(balanceOf(_db, rider, kind) + (chance(10) ? 1 : 0));
      await _counter.settleRider(
        rider,
        cash: has(LedgerKind.cash),
        pay: has(LedgerKind.earning),
        by: pick(const [PayMethod.cash, PayMethod.upi]),
      );
    },
  ];

  List<Future<void> Function()> _riderActions() {
    Rpc rider() => _any(Role.rider);
    String job() =>
        _someOrder((o) => o.isOpenJob || (o.rider != null && o.status.isOpen))?.id ?? '';
    return [
      () => rider().takeJob(job()),
      () => rider().takeJob(job()),
      () => rider().passJob(job()),
      () => rider().passJob(job()),
      () => rider().atCounter(),
      () => rider().setOnline(chance(85)),
      () => rider().updateVehicle(pick(VehicleType.values), plate: 'KA0${random.nextInt(9)}'),
      () => rider().moveRider(
        world.db.shop.at.lerp(const GeoPoint(12.98, 77.645), random.nextDouble()),
        heading: random.nextInt(360).toDouble(),
      ),
      () => rider().arrive(job()),
      () => rider().failDelivery(job(), 'Flat tyre'),
      () => rider().deliver(job(), '1234'),
    ];
  }

  List<Future<void> Function()> _officeActions() {
    Rpc boss() => _any(Role.admin);
    Rpc helper() => _any(chance(50) ? Role.support : Role.admin);
    return [
      () => boss().setUserStatus(
        pick(_db.all(Col.users).where((u) => u.role != Role.admin)).id,
        chance(75) ? UserStatus.active : UserStatus.blocked,
      ),
      () => boss().resetPassword(pick(_db.all(Col.users)).id, 'secret1x'),
      () async {
        if (chance(60)) return;
        await boss().createStaff(
          name: 'New Person',
          phone: '98${10000000 + random.nextInt(89999999)}',
          role: pick([Role.shopkeeper, Role.rider, Role.support]),
          password: 'secret1x',
        );
      },
      () async {
        if (chance(60)) return;
        world.engine.signUp(
          SignUp(
            name: 'Fresh Face',
            phone: '97${10000000 + random.nextInt(89999999)}',
            password: 'secret1x',
            role: pick([Role.customer, Role.shopkeeper, Role.rider]),
          ),
        );
        done.update('signUp', (n) => n + 1, ifAbsent: () => 1);
      },
      () async {
        final new_ = _db.all(Col.users).where((u) => u.phone.startsWith('97'));
        if (chance(30)) await _as(pickOrNull(new_)?.id ?? 'nobody').deleteAccount('secret1x');
      },
      () => boss().saveSettings(
        _db.shop.copyWith(
          expressFee: Money.of(random.nextInt(30)),
          handlingFee: Money.of(random.nextInt(8)),
          pointsPer100: random.nextInt(5),
          closedWeekdays: [if (chance(20)) 1 + random.nextInt(7)],
        ),
      ),
      () => boss().saveCoupon(
        Coupon(
          id: '',
          code: 'TMP${_codes++}',
          title: 'For now',
          kind: CouponKind.percent,
          value: 5 + random.nextInt(20),
          perUser: 0,
          active: chance(80),
          startsAt: world.time,
          endsAt: world.time.add(const Duration(days: 2)),
        ),
      ),
      () async {
        final c = pickOrNull(_db.all(Col.coupons).where((c) => c.code.startsWith('TMP')));
        if (chance(40)) await boss().deleteCoupon(c?.id ?? '');
      },
      () => boss().savePromo(Promo(id: '', title: 'Sale', body: 'This week', active: chance(70))),
      // Switching something off has to take it off every phone.
      () async {
        final c = pickOrNull(_db.all(Col.coupons).where((c) => c.code.startsWith('TMP')));
        if (c != null) await boss().saveCoupon(c.copyWith(active: !c.active));
      },
      () async {
        final p = pickOrNull(_db.all(Col.promos));
        if (p != null) await boss().savePromo(p.copyWith(active: !p.active));
      },
      () async => boss().deletePromo(pickOrNull(_db.all(Col.promos))?.id ?? ''),
      () async => boss().setReviewHidden(pickOrNull(_db.all(Col.reviews))?.id ?? '', chance(50)),
      () => boss().broadcast(title: 'Hello', body: 'News', roles: {pick(Role.values)}),
      () => helper().creditWallet(
        pick(_db.all(Col.users).where((u) => u.role == Role.customer)).id,
        Money.of(1 + random.nextInt(60)),
        'Sorry',
      ),
      _refund,
      _refund,
      () async {
        final t = pickOrNull(_db.all(Col.threads).where((t) => t.kind == ThreadKind.support));
        await (chance(70) ? helper() : _counter).updateTicket(
          t?.id ?? '',
          status: chance(70) ? pick(TicketStatus.values) : null,
          topic: chance(30) ? pick([pharmacistTopic, 'Order']) : null,
          assignToMe: chance(50),
          release: chance(20),
        );
      },
      () => _counter.saveCategory(Category(id: '', name: 'Group ${random.nextInt(9)}')),
      () async {
        final c = pickOrNull(_db.all(Col.categories).where((c) => c.id != 'cat'));
        await _counter.deleteCategory(c?.id ?? '');
      },
    ];
  }
}

final class _Tallied implements Rpc {
  _Tallied(this.inner, this.done);
  final Rpc inner;
  final Map<String, int> done;

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    final answer = await inner.call(method, args);
    done.update(method, (n) => n + 1, ifAbsent: () => 1);
    return answer;
  }
}
