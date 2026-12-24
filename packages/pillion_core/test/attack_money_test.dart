import 'dart:convert';
import 'dart:math';

import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Ways to get money, points or medicines out of the shop that have to stay closed, and orders
/// that would wait for ever because two things happened at the wrong moment.
void main() {
  late World w;
  setUp(() => w = World());

  /// A customer who signs up themselves, with somewhere to deliver to.
  Future<AppUser> join(String phone, {String code = ''}) async {
    final user = w.engine.signUp(
      SignUp(name: 'Vikram Shah', phone: phone, password: 'mango tree', referralCode: code),
    );
    final home = w.db.get(Col.addresses, 'home').copyWith(id: '', userId: user.id);
    await w.as(user.id).saveAddress(home);
    return user;
  }

  String homeOf(String userId) => w.db.all(Col.addresses).firstWhere((a) => a.userId == userId).id;

  /// Delivers one strip to [userId].
  Future<Order> strip(String userId, {String? coupon}) => w.orderAt(
    OrderStatus.delivered,
    of: w.draft({'para': 1}, address: homeOf(userId), coupon: coupon),
    by: userId,
  );

  Future<void> refundAll(Order o) => w.as('help').refundOrder(o.id, o.bill.total, 'Broken');

  group('medicine on its last day', () {
    /// An express order for packs that are good until tonight.
    Future<Order> lastDay(OrderStatus status) {
      w.addProduct('syrup', price: 90, mrp: 99, stock: 5, expiry: w.time);
      return w.orderAt(status, of: w.draft({'syrup': 1}));
    }

    test('is not packed the next morning, when its order waited', () async {
      final o = await lastDay(OrderStatus.placed);
      w.time = w.time.add(const Duration(days: 1));
      await expectLater(w.advance(o.id, OrderStatus.packed), throwsA(isA<AppFault>()));
      expect(w.order(o.id).status, isNot(OrderStatus.packed));
    });

    test('does not leave the shop when it was packed the day before', () async {
      final o = await lastDay(OrderStatus.packed);
      w.time = w.time.add(const Duration(days: 1));
      await expectLater(w.advance(o.id, OrderStatus.pickedUp), throwsA(isA<AppFault>()));
      expect(w.order(o.id).status, OrderStatus.packed);
    });

    test('is not sold for a delivery after midnight', () async {
      w
        ..setShop((s) => s.copyWith(opensAt: 0, closesAt: 1440))
        ..time = DateTime(2026, 6, 15, 23, 55)
        ..addProduct('syrup', price: 90, mrp: 99, stock: 5, expiry: w.time);
      await w.refuses('out-of-stock', () => w.as('cust').placeOrder(w.draft({'syrup': 1})));
    });
  });

  // Nobody checks that a number is real, so moving away from one takes a second.
  final ways = <String, Future<void> Function(String userId)>{
    'left': (id) => w.as(id).deleteAccount('mango tree'),
    'moved to another number': (id) =>
        w.as(id).updateProfile(phone: '98460000${10 + w.db.all(Col.users).length}'),
  };
  for (final MapEntry(key: how, value: free) in ways.entries) {
    group('signing up again with the number of a customer who $how', () {
      test('does not bring the invite rewards again', () async {
        final asha = await join('9845000001');
        for (var i = 0; i < 3; i++) {
          final friend = await join('9845000002', code: asha.referralCode);
          await strip(friend.id);
          await free(friend.id);
        }
        expect(w.wallet(asha.id), w.db.shop.referralReward);
      });

      test('does not make the next order a first order', () async {
        w.addCoupon('HELLO', CouponKind.flat, value: 3000, firstOrderOnly: true);
        final first = await join('9845000002');
        await strip(first.id, coupon: 'HELLO');
        await free(first.id);
        final again = await join('9845000002');
        await w.refuses('coupon', () => strip(again.id, coupon: 'HELLO'));
      });
    });
  }

  test('invite rewards go back with the order that earned them', () async {
    w.db.put(Col.users, w.user('cust').copyWith(referredBy: () => 'other'));
    final o = await w.orderAt(OrderStatus.delivered);
    await refundAll(o);
    expect(w.wallet('cust') + w.wallet('other'), o.bill.total, reason: 'Nothing was bought');
  });

  group('after a refund in full nothing was bought, so', () {
    late Order first;
    setUp(() async {
      w.setShop((s) => s.copyWith(pointsPer100: 5));
      first = await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 10}));
      expect(w.points('cust'), 20);
    });

    test('points earned on it cannot be saved in an open order', () async {
      final second = await w.as('cust').placeOrder(w.draft({'para': 5}, points: 20));
      await refundAll(first);
      await w.as('cust').cancelOrder(second.id, 'Changed my mind');
      expect(w.points('cust'), 0);
    });

    test('points earned on it cannot be saved in another refunded order', () async {
      final second = await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 5}, points: 20));
      await refundAll(first);
      await refundAll(second);
      expect(w.points('cust'), 0);
    });
  });

  test('an order that points paid for can be refunded', () async {
    w
      ..addProduct('syrup', price: 400, mrp: 400, stock: 5)
      ..setShop((s) => s.copyWith(freeDeliveryAbove: Money.of(300)))
      ..give('cust', LedgerKind.points, 80);
    final o = await w.as('cust').placeOrder(w.draft({'syrup': 1, 'para': 2}, points: 80));
    await w.as('shop1').dropLine(o.id, 'syrup');
    await w.advance(o.id, OrderStatus.delivered);
    final left = w.order(o.id).bill;
    expect((left.subtotal, left.pointsUsed, left.total), (Money.of(80), 80, Money.zero));
    await w.as('help').refundOrder(o.id, Money.zero, 'Broken');
    expect(w.points('cust'), 80);
  });

  group('a coupon', () {
    Coupon rain() => Coupon(
      id: '',
      code: 'RAIN',
      title: 'Rain',
      kind: CouponKind.flat,
      value: 1000,
      startsAt: w.time,
      endsAt: DateTime(2026, 9),
    );
    Future<Coupon> save(Coupon c) async {
      await w.as('boss').saveCoupon(c);
      return w.db.all(Col.coupons).single;
    }

    final order = {'para': 1};

    test('that was used stays used when its first day moves', () async {
      final c = await save(rain());
      await w.as('cust').placeOrder(w.draft(order, coupon: 'RAIN'));
      w.time = w.time.add(const Duration(days: 1));
      // Refusing the move would do as well.
      await save(c.copyWith(startsAt: w.time)).onError<AppFault>((_, _) => c);
      await w.refuses('coupon', () => w.as('cust').placeOrder(w.draft(order, coupon: 'RAIN')));
    });

    test('does not count an order made with an earlier one of the same name', () async {
      final old = await save(rain());
      final o = await w.as('cust').placeOrder(w.draft(order, coupon: 'RAIN'));
      await w.as('boss').deleteCoupon(old.id);
      w.time = w.time.add(const Duration(minutes: 5));
      final next = await save(rain());
      final friend = await join('9845000002');
      await w.as(friend.id).placeOrder(w.draft(order, coupon: 'RAIN', address: homeOf(friend.id)));
      await w.as('cust').cancelOrder(o.id, 'Changed my mind');
      expect(w.db.get(Col.coupons, next.id).used, 1);
    });
  });

  test('one customer cannot take the whole shelf with orders nobody paid for', () async {
    w.addProduct('syrup', price: 90, mrp: 99, stock: 500);
    AppFault? refused;
    while (refused == null && w.product('syrup').stockOn(w.time) > 0) {
      try {
        await w.as('cust').placeOrder(w.draft({'syrup': 10}));
      } on AppFault catch (fault) {
        refused = fault;
      }
    }
    expect(refused?.code, 'too-many', reason: 'They hold every strip in the shop');
  });

  test('a prescription cannot be turned down while its medicines are on the road', () async {
    final rx = await w.prescription();
    final o = await w.orderAt(OrderStatus.pickedUp, of: w.draft({'amox': 1}, rx: rx));
    final shop = w.as('shop1');
    Future<void> reject() => shop.reviewPrescription(rx, approve: false, note: 'Forged');
    await w.refuses('in-use', reject);
    await w.advance(o.id, OrderStatus.arrived);
    await w.refuses('in-use', reject);
    await shop.failDelivery(o.id, 'The prescription is not real');
    await reject();
    expect(w.db.get(Col.prescriptions, rx).status, RxStatus.rejected);
  });

  group('blocking a customer does not strand their order that is', () {
    for (final status in OrderStatus.values.where((s) => s.isOpen)) {
      test(status.name, () async {
        final o = await w.orderAt(status);
        await w.as('boss').setUserStatus('cust', UserStatus.blocked);
        final now = w.order(o.id);
        if (!now.status.isOpen) return;
        final phone = Db()..apply(w.engine.snapshot((id: 'cust', role: Role.customer)));
        final code = phone.find(Col.orders, o.id)?.deliveryCode;
        expect(code, now.deliveryCode, reason: 'The rider will ask for it at the door');
      });
    }
  });

  group('the shop hears about an order that is stuck', () {
    for (final (words, status) in [
      ('because nobody packs it', OrderStatus.accepted),
      ('because its rider never comes for it', OrderStatus.packed),
      ('at the door', OrderStatus.arrived),
    ]) {
      test(words, () async {
        final o = await w.orderAt(status);
        final before = w.notices('shop1').length;
        for (var i = 0; i < 6 * 60; i++) {
          w.time = w.time.add(const Duration(minutes: 1));
          w.engine.tick();
        }
        final heard = [for (final n in w.notices('shop1').skip(before)) n.title];
        expect(heard, contains(contains(o.number)), reason: 'Six hours went by');
      });
    }
  });

  test('a rider cannot take a job again and again to ring everybody', () async {
    final o = await w.orderAt(OrderStatus.packed, rider: null);
    final ride1 = w.as('ride1');
    await ride1.takeJob(o.id);
    await ride1.passJob(o.id);
    final seen = Db()..apply(w.engine.snapshot((id: 'ride1', role: Role.rider)));
    expect(seen.find(Col.orders, o.id), isNull, reason: 'It is not on offer to them any more');
    await w.refuses('gone', () => ride1.takeJob(o.id));
  });

  test('a sale over the counter takes its units off the shelf, also at midnight', () async {
    w.addProduct('syrup', price: 90, mrp: 99, stock: 5, expiry: w.time);
    for (var passes = 1; passes < 10; passes++) {
      var asked = 0;
      final midnight = DateTime(2026, 6, 16);
      final engine = Engine(
        db: Db.fromJson(asJson(jsonDecode(jsonEncode(w.db.toJson())))),
        clock: () => ++asked > passes ? midnight : midnight.subtract(const Duration(seconds: 1)),
      );
      final sale = Order.fromJson(
        asJson(
          engine.run('shop1', 'counterSale', {
            'items': [const CartItem(productId: 'syrup', qty: 2).toJson()],
            'method': 'cash',
          }),
        ),
      );
      final taken = sale.lines.single.batches.fold(0, (t, b) => t + b.qty);
      expect(taken, 2, reason: 'Midnight came after $passes looks at the clock');
    }
  });

  test('everybody has exactly what the orders say, while everything around them changes', () async {
    var rewards = 0, delivered = 0;
    for (var story = 1; story <= _stories; story++) {
      final world = World(testMoney: true);
      final crowd = Crowd(world, 7000 + story);
      final books = _Books(crowd);
      for (var i = 0; i < 2500; i++) {
        await (crowd.chance(7) ? _upheaval(crowd) : crowd.step());
        books.check('step $i of story $story');
      }
      rewards += books.rewards;
      delivered += crowd.done['deliver'] ?? 0;
    }
    // The stories only prove something when enough happened in them.
    expect(delivered, greaterThan(25 * _stories));
    expect(rewards, greaterThan(5 * _stories));
  }, timeout: const Timeout(Duration(minutes: 3)));
}

const _stories = int.fromEnvironment('stories', defaultValue: 20);

/// What the crowd never does itself: clocks that jump, coupons that change while people use
/// them, other fees, pay and rewards, friends who bring friends, packs for a day or two.
Future<void> _upheaval(Crowd crowd) async {
  final w = crowd.world, boss = w.as('boss');
  int any(List<int> from) => crowd.pick(from);
  try {
    switch (crowd.random.nextInt(5)) {
      case 0:
        w.time = w.time.add(Duration(minutes: any([-60, 59, 1440, 3 * 1440, 31 * 1440])));
      case 1:
        await boss.saveSettings(
          w.db.shop.copyWith(
            deliveryFee: Money(any([0, 3000, 3333])),
            freeDeliveryAbove: Money(any([0, 20000, 50000])),
            riderBase: Money(any([0, 2500])),
            riderPerKm: Money(any([0, 777, 800])),
            pointValue: Money(any([0, 50, 100, 333])),
            referralReward: Money(any([0, 5000, 7500])),
            opensAt: any([0, 480]),
            closesAt: any([1320, 1440]),
          ),
        );
      case 2:
        final c = crowd.pick(w.db.all(Col.coupons));
        final again = crowd.chance(30);
        if (again) await boss.deleteCoupon(c.id);
        await boss.saveCoupon(
          c.copyWith(
            id: again ? '' : c.id,
            kind: crowd.pick(CouponKind.values),
            value: any([1, 33, 100]),
            perUser: any([0, 1, 2]),
            startsAt: w.time.subtract(Duration(days: any([0, 1, 10]))),
            endsAt: w.time.add(Duration(days: any([1, 5, 40]))),
          ),
        );
      case 3:
        final known = w.db.all(Col.users).where((u) => u.referralCode.isNotEmpty);
        final friend = w.engine.signUp(
          SignUp(
            name: 'Meera Rao',
            phone: '97${10000000 + crowd.random.nextInt(89999999)}',
            password: 'secret1x',
            referralCode: known.lastOrNull?.referralCode ?? '',
          ),
        );
        final home = w.db.all(Col.addresses).first;
        await w.as(friend.id).saveAddress(home.copyWith(id: '', userId: friend.id));
      case 4:
        final p = crowd.pick(w.db.all(Col.products));
        final day = w.time.add(Duration(days: any([0, 1, 2])));
        final qty = any([1, 5, 30]);
        final no = 'S${any([1, 2, 3, 4])}';
        await w.as('shop1').addStock(p.id, StockBatch(batchNo: no, expiry: day, qty: qty));
        crowd.shelf.update(p.id, (n) => n + qty, ifAbsent: () => qty);
    }
  } on AppFault {
    // Refused, as it should be.
  }
}

/// A second set of books: what everybody must have, worked out from what happened to the
/// orders and never from the ledger.
final class _Books {
  _Books(this.crowd) {
    for (final p in _db.all(Col.products)) {
      _opening[p.id] = _shelf(p);
    }
    crowd.world.engine.changes.listen(_news.add);
  }

  final Crowd crowd;
  Db get _db => crowd.world.db;

  /// How many friends brought somebody a reward.
  int rewards = 0;

  final _news = <Touched>[];
  final _opening = <String, int>{};
  final _orders = <String, Order>{};
  final _balances = <(String, LedgerKind), int>{};

  /// Points that came with each order, and who got a reward for it.
  final _earned = <String, int>{}, _thanked = <String, List<String>>{};

  /// Customers who had a delivery.
  final _served = <String>{};

  /// Balances that may be lower than written here. After a refund in full the shop may take back
  /// an invite reward, and points that were already spent as soon as they are there again.
  final _less = <(String, LedgerKind)>{};

  String _when = '';

  static int _shelf(Product p) => p.batches.fold(0, (t, b) => t + b.qty);

  void _same(Object? got, Object? want, String what) {
    if (got != want) fail('$what: got $got, must be $want, $_when');
  }

  void _add(String who, LedgerKind kind, int amount) =>
      _balances.update((who, kind), (n) => n + amount, ifAbsent: () => amount);

  void check(String when) {
    _when = when;
    if (_news.isEmpty) return;
    for (final touched in _news) {
      final orders = touched[Col.orders] ?? const <String>{};
      for (final id in orders) {
        final now = _db.get(Col.orders, id);
        _moved(_orders[id], now);
        _orders[id] = now;
      }
      final left = touched[Col.users]?.any((id) => _db.find(Col.users, id) == null) ?? false;
      if (orders.isNotEmpty || left) continue;
      // Without an order, money moves for one person at a time: a credit, a payout or cash
      // that was handed over.
      final entries = [...?touched[Col.ledger]].map((id) => _db.get(Col.ledger, id)).toList();
      if (entries.length > 1) fail('Money moved twice, $when');
      for (final e in entries) {
        _same(e.amount.isNegative, e.kind != LedgerKind.wallet, e.title);
        _same(e.kind == LedgerKind.points, false, e.title);
        _add(e.userId, e.kind, e.amount);
      }
    }
    _news.clear();
    _wholeShop();
  }

  /// Writes down what it must have cost or brought everybody that [from] became [to].
  void _moved(Order? from, Order to) {
    final b = to.bill, who = to.customer.id;
    _same(b.subtotal, Money.sum(to.lines.map((l) => l.price * l.qty)), '${to.number} goods');
    final fees = b.deliveryFee + b.expressFee + b.handlingFee + b.tip;
    _same(b.total, b.subtotal - b.couponOff - b.pointsOff + fees, '${to.number} total');
    for (final part in [b.couponOff, b.pointsOff, fees, b.total, b.walletUsed, b.payable]) {
      _same(part.isNegative, false, '${to.number} below zero');
    }
    if (to.isCounter) return;
    void wallet(Money amount) => _add(who, LedgerKind.wallet, amount.minor);
    void points(int n) => _add(who, LedgerKind.points, n);
    if (from == null) {
      wallet(-b.walletUsed);
      points(-b.pointsUsed);
      return;
    }
    // What the customer has given so far: the whole bill, or only what the wallet paid.
    final paid = from.payStatus != PayStatus.due;
    Money given(Bill bill) => paid ? bill.total : bill.walletUsed;
    if (to.lines.length < from.lines.length) {
      wallet(given(from.bill) - given(b));
      points(from.bill.pointsUsed - b.pointsUsed);
    } else {
      _same(b.total, from.bill.total, '${to.number} changed its price');
    }
    if (from.status == to.status) {
      wallet(to.refunded - from.refunded);
      if (from.payStatus != to.payStatus && to.payStatus == PayStatus.refunded) {
        final has = _balances[(who, LedgerKind.points)] ?? 0;
        final back = b.pointsUsed - (_earned[to.id] ?? 0);
        points(max(back, -has));
        if (has + back < 0) _less.add((who, LedgerKind.points));
        _less.addAll([
          for (final id in _thanked[to.id] ?? const <String>[]) (id, LedgerKind.wallet),
        ]);
      }
      return;
    }
    switch (to.status) {
      case OrderStatus.cancelled || OrderStatus.returned:
        wallet(given(b));
        points(b.pointsUsed);
        if (to.status == OrderStatus.cancelled) return;
        _add(to.rider!.id, LedgerKind.earning, to.riderPay.minor);
      case OrderStatus.delivered:
        _add(to.rider!.id, LedgerKind.earning, (to.riderPay + b.tip).minor);
        if (!paid && to.payMethod == PayMethod.cash) {
          _add(to.rider!.id, LedgerKind.cash, b.payable.minor);
        }
        final hundreds = (b.subtotal - b.couponOff - b.pointsOff).minor ~/ 10000;
        points(_earned[to.id] = hundreds * _db.shop.pointsPer100);
        final inviter = _db.get(Col.users, who).referredBy;
        final reward = _db.shop.referralReward;
        if (!_served.add(who) || inviter == null || reward.isZero) return;
        rewards++;
        _thanked[to.id] = [who, if (_db.find(Col.users, inviter) != null) inviter];
        for (final id in _thanked[to.id]!) {
          _add(id, LedgerKind.wallet, reward.minor);
        }
      default:
    }
  }

  void _wholeShop() {
    // Whoever left has nothing any more.
    _balances.removeWhere((of, _) => _db.find(Col.users, of.$1) == null);
    final sums = <(String, LedgerKind), int>{};
    for (final e in _db.all(Col.ledger)) {
      sums.update((e.userId, e.kind), (n) => n + e.amount, ifAbsent: () => e.amount);
    }
    for (final of in {..._balances.keys, ...sums.keys}) {
      final got = sums[of] ?? 0, most = _balances[of] ?? 0;
      if (got < 0) fail('$of is below zero, $_when');
      if (!_less.contains(of) || got > most) _same(got, most, '$of');
    }

    final orders = _db.all(Col.orders).toList();
    for (final p in _db.all(Col.products)) {
      int units(bool Function(Order o) which) => orders
          .where(which)
          .expand((o) => o.lines)
          .fold(0, (t, l) => l.productId == p.id ? t + l.qty : t);
      final received = _opening[p.id]! + (crowd.shelf[p.id] ?? 0) - (crowd.missing[p.id] ?? 0);
      _same(_shelf(p) + units((o) => !o.status.isFailed), received, '${p.id} on the shelf');
      _same(p.sold, units((o) => o.status == OrderStatus.delivered), '${p.id} sold');
    }
    for (final c in _db.all(Col.coupons)) {
      final uses = orders.where((o) => !o.status.isFailed && o.bill.couponCode == c.code).length;
      if (c.used < 0 || c.used > uses) fail('${c.code} used ${c.used} of $uses times, $_when');
    }
    for (final o in orders.where((o) => o.status.isOpen && o.rider != null)) {
      final rider = _db.find(Col.users, o.rider!.id);
      if (rider == null || !rider.isActive) fail('${o.number} waits for nobody, $_when');
    }
  }
}
