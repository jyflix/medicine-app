import 'dart:convert';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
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
    /// An express order for packs that are good until tonight, with [more] in the bag.
    Future<Order> lastDay(OrderStatus status, {Map<String, int> more = const {}}) {
      w.addProduct('syrup', price: 90, mrp: 99, stock: 5, expiry: w.time);
      return w.orderAt(status, of: w.draft({'syrup': 1, ...more}));
    }

    test('is not packed the next morning, when its order waited', () async {
      final shop = w.as('shop1');
      final alone = await lastDay(OrderStatus.accepted);
      final o = await lastDay(OrderStatus.accepted, more: {'para': 1});
      for (final (id, item) in [(alone.id, 'syrup'), (o.id, 'syrup'), (o.id, 'para')]) {
        await shop.setLinePacked(id, item, true);
      }
      w.time = w.time.add(const Duration(days: 1));
      final last = await w.refuses('expired', () => shop.packOrder(alone.id));
      expect(
        last.message,
        'syrup will be out of date when ${alone.number} arrives. '
        'Swap it for another batch, or cancel the order.',
      );
      final fault = await w.refuses('expired', () => shop.packOrder(o.id));
      expect(fault.message, endsWith('Swap it for another batch, or take it off the order.'));
      await shop.dropLine(o.id, 'syrup');
      await shop.packOrder(o.id);
    });

    test('is swapped for packs that last, or stays in the shop', () async {
      final shop = w.as('shop1');
      final o = await lastDay(OrderStatus.accepted);
      final shelf = w.product('syrup').batches.single.qty;
      await shop.setLinePacked(o.id, 'syrup', true);
      w.time = w.time.add(const Duration(days: 1));
      await w.refuses('out-of-stock', () => shop.swapBatch(o.id, 'syrup'));
      await shop.addStock('syrup', StockBatch(batchNo: 'B2', expiry: DateTime(2027), qty: 3));
      await shop.swapBatch(o.id, 'syrup');
      expect(w.order(o.id).lines.single.batches.single.batchNo, 'B2');
      expect(
        {for (final b in w.product('syrup').batches) b.batchNo: b.qty},
        {'B1': shelf + 1, 'B2': 2},
      );
      await shop.setLinePacked(o.id, 'syrup', true);
      await shop.packOrder(o.id);
    });

    test('does not leave the shop when it was packed the day before', () async {
      final o = await lastDay(OrderStatus.packed, more: {'para': 1});
      w.time = w.time.add(const Duration(days: 1));
      Future<void> collect() => w.as('ride1').pickUp(o.id, o.pickupCode!);
      final fault = await w.refuses('expired', collect);
      expect(fault.message, endsWith('Leave it here and ask the shop to look at it.'));
      await w.as('shop1').dropLine(o.id, 'syrup');
      await collect();
      expect(w.order(o.id).lines.single.productId, 'para');
    });

    test('is not packed tonight for a door it reaches tomorrow', () async {
      w.setShop((s) => s.copyWith(opensAt: 0, closesAt: 1440));
      final o = await lastDay(OrderStatus.accepted);
      await w.as('shop1').setLinePacked(o.id, 'syrup', true);
      w.time = DateTime(2026, 6, 15, 23, 58);
      await w.refuses('expired', () => w.as('shop1').packOrder(o.id));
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
        w.as(id).updateProfile(phone: '55501 990${10 + w.db.all(Col.users).length}'),
  };
  for (final MapEntry(key: how, value: free) in ways.entries) {
    group('signing up again with the number of a customer who $how', () {
      test('does not bring the invite rewards again', () async {
        final asha = await join('55501 00001');
        for (var i = 0; i < 3; i++) {
          final friend = await join('55501 00002', code: asha.referralCode);
          final news = [for (final n in w.notices(friend.id)) n.title];
          expect(news, [if (i > 0) 'No reward for your invite code']);
          await strip(friend.id);
          await free(friend.id);
        }
        expect(w.wallet(asha.id), w.db.shop.referralReward);
      });

      test('does not make the next order a first order', () async {
        w.addCoupon('HELLO', CouponKind.flat, value: 3000, firstOrderOnly: true);
        final first = await join('55501 00002');
        await strip(first.id, coupon: 'HELLO');
        await free(first.id);
        final again = await join('+91 55501-00002');
        final fault = await w.refuses('coupon', () => strip(again.id, coupon: 'HELLO'));
        // Their phone still shows the code as good, so this is all they have to go by.
        expect(
          fault.message,
          allOf(startsWith('HELLO is for first'), contains('Remove the coupon')),
        );
        await strip(again.id);
      });
    });
  }

  test('an order that is on its way counts as the first of the number it came from', () async {
    w.addCoupon('HELLO', CouponKind.flat, value: 3000, firstOrderOnly: true);
    Future<Order> first(String id) =>
        w.as(id).placeOrder(w.draft({'para': 1}, address: homeOf(id), coupon: 'HELLO'));
    final me = await join('55501 00002');
    await first(me.id);
    await w.as(me.id).updateProfile(phone: '55501 00003');
    final again = await join('55501 00002');
    await w.refuses('coupon', () => first(again.id));
  });

  test('a number that somebody gave up without an order is new to the shop', () async {
    final asha = await join('55501 00001');
    final me = await join('55501 00002');
    final o = await w.as(me.id).placeOrder(w.draft({'para': 1}, address: homeOf(me.id)));
    await w.as(me.id).cancelOrder(o.id, 'Changed my mind');
    await w.as(me.id).deleteAccount('mango tree');
    final next = await join('55501 00002', code: asha.referralCode);
    expect(next.referredBy, asha.id);
  });

  test('what is kept of a number does not tell whose it is, and outlasts a restart', () async {
    final me = await join('55501 23456');
    await strip(me.id);
    await w.as(me.id).deleteAccount('mango tree');
    final books = jsonEncode(w.db.toJson());
    expect(books, isNot(contains('23456')));
    final again = Engine(db: Db.fromJson(asJson(jsonDecode(books))), clock: () => w.time);
    final asha = again.signUp(
      const SignUp(name: 'Asha Rao', phone: '55501 00001', password: 'mango tree'),
    );
    final next = again.signUp(
      SignUp(
        name: 'Vikram Shah',
        phone: '55501 23456',
        password: 'mango tree',
        referralCode: asha.referralCode,
      ),
    );
    expect(next.referredBy, isNull);
  });

  test('a refund does not take back the invite rewards, as it is the shop that gives it', () async {
    w.db.put(Col.users, w.user('cust').copyWith(referredBy: () => 'other'));
    final o = await w.orderAt(OrderStatus.delivered);
    await refundAll(o);
    final reward = w.db.shop.referralReward;
    expect(w.wallet('cust'), o.bill.total + reward);
    expect(w.wallet('other'), reward, reason: 'Whoever invited them did nothing wrong');
  });

  group('after a refund in full nothing was bought, so', () {
    late Order first;
    setUp(() async {
      w
        ..setShop((s) => s.copyWith(pointsPer100: 5))
        ..addProduct('soap', price: 10, mrp: 10, stock: 5);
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

    test('points earned on it cannot be saved in an item that is missing', () async {
      final second = await w.as('cust').placeOrder(w.draft({'para': 3, 'soap': 1}, points: 20));
      await refundAll(first);
      await w.as('shop1').dropLine(second.id, 'para');
      expect(w.order(second.id).bill.pointsUsed, 10, reason: 'All that one soap costs');
      expect(w.points('cust'), 0);
      await w.as('cust').cancelOrder(second.id, 'Changed my mind');
      expect(w.points('cust'), 0);
      w.give('cust', LedgerKind.points, 5);
      final third = await w.as('cust').placeOrder(w.draft({'para': 1}, points: 5));
      await w.as('cust').cancelOrder(third.id, 'Changed my mind');
      expect(w.points('cust'), 5, reason: 'Nothing is taken twice');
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
    Future<void> refund(num rupees) => w.as('help').refundOrder(o.id, Money.of(rupees), 'Broken');
    await w.refuses('bad-input', () => refund(1));
    await refund(0);
    expect(w.points('cust'), 80);
    expect(w.notices('cust').last.title, '80 points refunded for ${o.number}');
    expect(w.db.all(Col.audit).last.details, '80 points on ${o.number}. Broken');
    final fault = await w.refuses('bad-input', () => refund(0));
    expect(fault.message, contains('already refunded in full'));
  });

  test('there is nothing to refund on an order that cost nothing', () async {
    w
      ..addCoupon('GIFT', CouponKind.flat, value: 100000)
      ..setShop((s) => s.copyWith(deliveryFee: Money.zero));
    final o = await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 1}, coupon: 'GIFT'));
    expect(o.bill.total, Money.zero);
    await w.refuses('bad-input', () => w.as('help').refundOrder(o.id, Money.zero, 'Broken'));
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
      final friend = await join('55501 00002');
      await w.as(friend.id).placeOrder(w.draft(order, coupon: 'RAIN', address: homeOf(friend.id)));
      await w.as('cust').cancelOrder(o.id, 'Changed my mind');
      expect(w.db.get(Col.coupons, next.id).used, 1);
    });
  });

  test('nobody learns from an order how much is on the shelf', () async {
    w.addProduct('syrup', price: 90, mrp: 99, stock: 437);
    Future<AppFault> ask(String code, int qty) =>
        w.refuses(code, () => w.as('cust').placeOrder(w.draft({'syrup': qty})));
    expect((await ask('too-many', 500)).message, 'You can order up to 10 of syrup.');
    // What one order could still take is worth knowing.
    w.addProduct('syrup', price: 90, mrp: 99, stock: 4);
    expect((await ask('out-of-stock', 500)).message, 'Only 4 of syrup left.');
  });

  group('one customer', () {
    late List<Order> orders;
    Future<Order> order() => w.as('cust').placeOrder(w.draft({'syrup': 10}));
    setUp(() async {
      w.addProduct('syrup', price: 90, mrp: 99, stock: 500);
      orders = [for (var i = 0; i < 10; i++) await order()];
    });

    test('cannot take the whole shelf with orders nobody paid for', () async {
      final fault = await w.refuses('too-many', order);
      expect(fault.message, contains('Wait until one arrives, or call us'));
      await w.advance(orders.first.id, OrderStatus.delivered);
      await order();
    });

    test('cannot order and cancel for ever', () async {
      Future<void> cancel(Order o) => w.as('cust').cancelOrder(o.id, 'Changed my mind');
      for (final o in orders.take(9)) {
        await cancel(o);
      }
      // What the shop calls off is not held against them.
      await w.as('shop1').cancelOrder(orders.last.id, 'We ran out');
      await cancel(await order());
      final fault = await w.refuses('too-many', order);
      expect(fault.message, contains('Call us'));
      w.time = w.time.add(const Duration(days: 1));
      await order();
    });
  });

  test('a prescription cannot be turned down while its medicines are on the road', () async {
    final rx = await w.prescription();
    final o = await w.orderAt(OrderStatus.pickedUp, of: w.draft({'amox': 1}, rx: rx));
    final shop = w.as('shop1');
    Future<void> reject() => shop.reviewPrescription(rx, approve: false, note: 'Forged');
    final fault = await w.refuses('in-use', reject);
    expect(fault.message, startsWith('Close the delivery of ${o.number} first.'));
    await w.advance(o.id, OrderStatus.arrived);
    await w.refuses('in-use', reject);
    await shop.failDelivery(o.id, 'The prescription is not real');
    await reject();
    expect(w.db.get(Col.prescriptions, rx).status, RxStatus.rejected);
  });

  test('blocking a customer gives back what their open orders took, and tells everybody', () async {
    w
      ..addProduct('soap', price: 510, mrp: 510, stock: 5)
      ..addCoupon('ONCE', CouponKind.flat, value: 1000, perUser: 0)
      ..give('cust', LedgerKind.wallet, 5000)
      ..give('cust', LedgerKind.points, 30);
    final shelf = {for (final p in w.db.all(Col.products)) p.id: p.stockOn(w.time)};
    final draft = w.draft({'soap': 1}, coupon: 'ONCE', points: 10, useWallet: true);
    final inShop = await w.orderAt(OrderStatus.accepted, of: draft);
    final onRoad = await w.orderAt(OrderStatus.pickedUp, of: draft, rider: 'ride2');
    final paid = await w.orderAt(OrderStatus.arrived);
    await w.as('shop1').markPaid(paid.id, PayMethod.upi);

    await w.as('boss').setUserStatus('cust', UserStatus.blocked);
    expect(w.order(inShop.id).status, OrderStatus.cancelled);
    expect(w.order(onRoad.id).status, OrderStatus.returned);
    expect(w.order(paid.id).status, OrderStatus.returned);
    expect(w.coupon('ONCE').used, 0);
    expect(w.points('cust'), 30);
    expect(w.wallet('cust'), Money.of(50) + paid.bill.total);
    expect(w.entries('ride2', LedgerKind.earning).single.amount, onRoad.riderPay.minor);
    String told(String id) => [for (final n in w.notices(id)) n.title].join(', ');
    for (final o in [inShop, onRoad]) {
      expect(told('cust'), contains(o.number));
      expect(told('shop1'), contains('${o.number} ${o == inShop ? 'was cancelled' : 'is coming'}'));
    }
    expect(told('ride1'), contains('${inShop.number} was cancelled'));
    expect(told('ride2'), contains('The shop closed ${onRoad.number}'));
    for (final o in [onRoad, paid]) {
      await w.as('shop1').bagIsBack(o.id);
    }
    expect({for (final p in w.db.all(Col.products)) p.id: p.stockOn(w.time)}, shelf);
  });

  test('the shop hears of an order that an admin called off', () async {
    final o = await w.orderAt(OrderStatus.placed);
    await w.as('boss').cancelOrder(o.id, 'We are closed today');
    final Notice(:title, :body) = w.notices('shop1').last;
    expect((title, body), ('${o.number} was cancelled', 'We are closed today'));
    final next = await w.orderAt(OrderStatus.placed), before = w.notices('shop1').length;
    await w.as('shop1').cancelOrder(next.id, 'We ran out');
    expect(w.notices('shop1').length, before, reason: 'They did it themselves');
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
        expect(heard.single, contains(o.number), reason: 'Six hours went by');
      });
    }

    test('because the next rider does not come either', () async {
      final o = await w.orderAt(OrderStatus.packed);
      List<String> heard() => [
        for (final n in w.notices('shop1'))
          if (n.title == 'Nobody has collected ${o.number} yet') n.body,
      ];
      w
        ..time = w.time.add(const Duration(minutes: 74))
        ..engine.tick();
      expect(heard(), isEmpty);
      await w.as('shop1').assignRider(o.id, 'ride2');
      w
        ..time = w.time.add(const Duration(minutes: 74))
        ..engine.tick();
      expect(heard(), isEmpty, reason: 'It is not long that they have it');
      for (final id in ['ride2', 'ride1']) {
        if (id == 'ride1') await w.as('shop1').assignRider(o.id, id);
        w
          ..time = w.time.add(const Duration(minutes: 75))
          ..engine.tick()
          ..engine.tick();
        expect(heard(), ['Call Person $id, or give it to another rider.']);
      }
    });

    test('but not about one that is packed for tomorrow', () async {
      final slot = slotsFrom(w.db.shop, w.time).last;
      await w.orderAt(OrderStatus.packed, of: w.draft({'para': 1}, slot: slot), rider: null);
      await w.as('shop1').assignRider(w.db.all(Col.orders).single.id, 'ride1');
      final before = w.notices('shop1').length;
      w
        ..time = w.time.add(const Duration(hours: 5))
        ..engine.tick();
      expect(w.notices('shop1').length, before);
    });
  });

  test('a rider cannot take a job again and again to ring everybody', () async {
    final o = await w.orderAt(OrderStatus.packed, rider: null);
    final ride1 = w.as('ride1');
    await ride1.takeJob(o.id);
    await ride1.passJob(o.id);
    final seen = Db()..apply(w.engine.snapshot((id: 'ride1', role: Role.rider)));
    expect(seen.find(Col.orders, o.id), isNull, reason: 'It is not on offer to them any more');
    await w.refuses('gone', () => ride1.takeJob(o.id));
    await w.as('shop1').assignRider(o.id, 'ride1');
    expect(w.order(o.id).rider?.id, 'ride1', reason: 'The shop asked them');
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
            wholeBills: crowd.chance(60),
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
            phone: '55501${10000 + crowd.random.nextInt(89999)}',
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

  /// Points that came with each order, and points of refunded orders that were spent by then.
  final _earned = <String, int>{}, _owed = <String, int>{};

  /// Customers who had a delivery.
  final _served = <String>{};

  String _when = '';

  static int _shelf(Product p) => p.batches.fold(0, (t, b) => t + b.qty);

  void _same(Object? got, Object? want, String what) {
    if (got != want) fail('$what: got $got, must be $want, $_when');
  }

  void _add(String who, LedgerKind kind, int amount) =>
      _balances.update((who, kind), (n) => n + amount, ifAbsent: () => amount);

  /// Points that were used come back, and what is owed goes with them.
  void _pointsBack(String who, int points, {int owed = 0}) {
    if (who.isEmpty) return;
    _add(who, LedgerKind.points, points);
    final due = owed + (_owed[who] ?? 0);
    final gone = min(due, _balances[(who, LedgerKind.points)]!);
    _add(who, LedgerKind.points, -gone);
    _owed[who] = due - gone;
  }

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
      // Without an order, money moves for one person at a time: a credit, a payout, cash that was
      // handed over, or the last two in one step.
      final entries = [...?touched[Col.ledger]].map((id) => _db.get(Col.ledger, id)).toList();
      if ({for (final e in entries) e.userId}.length > 1 ||
          {for (final e in entries) e.kind}.length < entries.length) {
        fail('Money moved twice, $when');
      }
      for (final e in entries) {
        _same(e.amount.isNegative, e.kind != LedgerKind.wallet, e.title);
        _same(e.kind == LedgerKind.points, false, e.title);
        _add(e.userId, e.kind, e.amount);
      }
    }
    _news.clear();
    _wholeShop();
  }

  static int _hundreds(Bill b) => (b.subtotal - b.couponOff - b.pointsOff).minor ~/ 10000;

  /// Writes down what it must have cost or brought everybody that [from] became [to].
  void _moved(Order? from, Order to) {
    final b = to.bill, who = to.customer.id;
    _same(b.subtotal, Money.sum(to.lines.map((l) => l.price * l.qty)), '${to.number} goods');
    _same(b.total, partsOf(b), '${to.number} total');
    for (final part in [b.couponOff, b.pointsOff, b.total, b.walletUsed, b.payable]) {
      _same(part.isNegative, false, '${to.number} below zero');
    }
    if (_db.shop.wholeBills && b.total != from?.bill.total) {
      _same(b.payable, b.payable.round(), '${to.number} in coins');
    }
    // Whoever has no account gets what is theirs over the counter.
    void book(LedgerKind kind, int n) => who.isEmpty ? null : _add(who, kind, n);
    void wallet(Money amount) => book(LedgerKind.wallet, amount.minor);
    void points(int n) => book(LedgerKind.points, n);
    if (to.isCounter) {
      // Points, and what an admin puts in the wallet, are all that reaches an account.
      if (who.isEmpty) return;
      if (from == null) return points(_earned[to.id] = _hundreds(b) * _db.shop.pointsPer100);
      if (to.refunds.length > from.refunds.length && to.refunds.last.how == RefundWay.wallet) {
        wallet(to.refunds.last.amount);
      }
      if (from.payStatus != to.payStatus) _pointsBack(who, 0, owed: _earned[to.id] ?? 0);
      return;
    }
    if (from == null) {
      wallet(-b.walletUsed);
      points(-b.pointsUsed);
      return;
    }
    // What the customer has given so far: the whole bill, or only what the wallet paid.
    final paid = from.payStatus != PayStatus.due;
    Money given(Bill bill) => paid ? bill.total : bill.walletUsed;
    final kept = {for (final l in to.lines) l.productId};
    if (!kept.containsAll(from.lines.map((l) => l.productId))) {
      if (paid) _same(b.total <= from.bill.total, true, '${to.number} costs more after they paid');
      wallet(given(from.bill) - given(b));
      _pointsBack(who, from.bill.pointsUsed - b.pointsUsed);
    } else {
      _same(b.total, from.bill.total, '${to.number} changed its price');
    }
    if (from.status == to.status) {
      final byHand = to.refunds.isNotEmpty && to.refunds.last.how != RefundWay.wallet;
      if (!byHand) wallet(to.refunded - from.refunded);
      if (from.payStatus != to.payStatus && to.payStatus == PayStatus.refunded) {
        _pointsBack(who, b.pointsUsed, owed: _earned[to.id] ?? 0);
      }
      return;
    }
    switch (to.status) {
      case OrderStatus.cancelled || OrderStatus.returned:
        wallet(given(b));
        _pointsBack(who, b.pointsUsed);
        if (to.status == OrderStatus.cancelled) return;
        _add(to.rider!.id, LedgerKind.earning, to.riderPay.minor);
      case OrderStatus.delivered:
        _add(to.rider!.id, LedgerKind.earning, (to.riderPay + b.tip).minor);
        if (!paid && to.payMethod == PayMethod.cash) {
          final over = crowd.change[to.id] ?? Money.zero;
          _add(to.rider!.id, LedgerKind.cash, (b.payable + over).minor);
          wallet(over);
        }
        points(_earned[to.id] = _hundreds(b) * _db.shop.pointsPer100);
        if (who.isEmpty) return;
        final inviter = _db.get(Col.users, who).referredBy;
        final reward = _db.shop.referralReward;
        if (!_served.add(who) || inviter == null || reward.isZero) return;
        rewards++;
        for (final id in [who, if (_db.find(Col.users, inviter) != null) inviter]) {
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
      final got = sums[of] ?? 0;
      if (got < 0) fail('$of is below zero, $_when');
      _same(got, _balances[of] ?? 0, '$of');
    }

    final orders = _db.all(Col.orders).toList();
    for (final p in _db.all(Col.products)) {
      int units(bool Function(Order o) which) => orders
          .where(which)
          .expand((o) => o.lines.where((l) => l.productId == p.id))
          .expand((l) => l.batches)
          .fold(0, (t, b) => t + b.qty - b.back);
      final received = _opening[p.id]! + (crowd.shelf[p.id] ?? 0) - (crowd.missing[p.id] ?? 0);
      final out = units((o) => o.isCounter || !o.status.isFailed || o.comingBack);
      _same(_shelf(p) + out, received, '${p.id} on the shelf');
      _same(p.sold, units((o) => o.isCounter || o.status == OrderStatus.delivered), '${p.id} sold');
    }
    for (final c in _db.all(Col.coupons)) {
      final uses = orders.where((o) => !o.status.isFailed && o.bill.couponId == c.id).length;
      _same(c.used, uses, 'uses of ${c.code}');
    }
    for (final o in orders.where((o) => o.status.isOpen && o.rider != null)) {
      final rider = _db.find(Col.users, o.rider!.id);
      if (rider == null || !rider.isActive) fail('${o.number} waits for nobody, $_when');
    }
  }
}
