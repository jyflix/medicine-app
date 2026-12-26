import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late World w;
  late Rpc cust;
  setUp(() {
    w = World();
    cust = w.as('cust');
  });

  Future<AppFault> refused(String code, OrderDraft draft, {String by = 'cust'}) =>
      w.refuses(code, () => w.as(by).placeOrder(draft));

  void address(String id, {String userId = 'cust', GeoPoint at = const GeoPoint(12.98, 77.645)}) =>
      w.db.put(
        Col.addresses,
        w.db.get(Col.addresses, 'home').copyWith(id: id, userId: userId, at: at),
      );

  group('an order is refused', () {
    test('without an address, or with somebody else’s', () async {
      await refused('no-address', w.draft({'para': 1}, address: ''));
      await refused('no-address', w.draft({'para': 1}, address: 'gone'));
      address('theirs', userId: 'other');
      await refused('no-address', w.draft({'para': 1}, address: 'theirs'));
      await refused('no-address', w.draft({'para': 1}), by: 'other');
    });

    test('outside the delivery area, to the metre', () async {
      // One degree of latitude is 111.195 km.
      address('edge', at: const GeoPoint(12.97 + 7.99 / 111.195, 77.64));
      await cust.placeOrder(w.draft({'para': 1}, address: 'edge'));
      address('far', at: const GeoPoint(12.97 + 8.01 / 111.195, 77.64));
      final fault = await refused('too-far', w.draft({'para': 1}, address: 'far'));
      expect(fault.message, contains('outside our 8 km'));
      w.setShop((s) => s.copyWith(radiusKm: 2.5));
      expect(
        (await refused('too-far', w.draft({'para': 1}, address: 'far'))).message,
        contains('2.5 km'),
      );
    });

    test('while the shop is not on the map, whatever else is wrong with it', () async {
      final at = w.db.shop.at, slot = slotsFrom(w.db.shop, w.time).first;
      w.setShop((s) => s.copyWith(at: const GeoPoint(0, 0), open: false));
      expect(w.db.shop.onTheMap, isFalse);
      final fault = await refused('not-ready', w.draft({'para': 1}, address: ''));
      expect(fault.message, 'We are still setting up. Please order in a few days.');
      await refused('not-ready', w.draft({'para': 1}, slot: slot));
      // Somebody at the counter is served all the same.
      final items = [const CartItem(productId: 'para', qty: 1)];
      await w.as('shop1').counterSale(items: items, method: PayMethod.cash);

      w.setShop((s) => s.copyWith(at: at));
      expect(w.db.shop.onTheMap, isTrue);
      await cust.placeOrder(w.draft({'para': 1}, slot: slot));
    });

    test('for now when the shop is closed, but not for a later slot', () async {
      final slot = slotsFrom(w.db.shop, w.time).first;
      w.setShop((s) => s.copyWith(open: false));
      await refused('closed', w.draft({'para': 1}));
      await cust.placeOrder(w.draft({'para': 1}, slot: slot));
      w
        ..setShop((s) => s.copyWith(open: true))
        ..time = DateTime(2026, 6, 15, 22);
      await refused('closed', w.draft({'para': 1}));
      w.time = DateTime(2026, 6, 15, 21, 59);
      await cust.placeOrder(w.draft({'para': 1}));
    });

    test('for a slot that is gone or was never offered', () async {
      final slot = slotsFrom(w.db.shop, w.time).first;
      await cust.placeOrder(w.draft({'para': 1}, slot: slot));
      w.time = w.time.add(const Duration(minutes: 1));
      await refused('slot-gone', w.draft({'para': 1}, slot: slot));
      final next = slotsFrom(w.db.shop, w.time).first;
      for (final odd in [
        next.copyWith(end: next.end.add(const Duration(hours: 1))),
        next.copyWith(start: next.start.add(const Duration(minutes: 5))),
        next.copyWith(start: DateTime(2036), end: DateTime(2036, 1, 1, 2)),
        next.copyWith(start: next.end, end: next.start),
      ]) {
        await refused('slot-gone', w.draft({'para': 1}, slot: odd));
      }
    });

    test('without a prescription that can be used', () async {
      final fault = await refused('needs-rx', w.draft({'para': 1, 'amox': 1}));
      expect(fault.message, 'amox needs a prescription. Add one to continue.');
      await refused('needs-rx', w.draft({'amox': 1}, rx: 'gone'));
      await refused('needs-rx', w.draft({'amox': 1}, rx: await w.prescription(by: 'other')));
      final no = await w.prescription(approve: false);
      expect(
        (await refused('needs-rx', w.draft({'amox': 1}, rx: no))).message,
        contains('not accepted'),
      );

      final rx = await w.prescription();
      await cust.placeOrder(w.draft({'amox': 1}, rx: rx));
      final last = w.db.get(Col.prescriptions, rx).validUntil!;
      w.time = DateTime(last.year, last.month, last.day, 20);
      await cust.placeOrder(w.draft({'amox': 1}, rx: rx));
      w.time = DateTime(last.year, last.month, last.day + 1, 11);
      expect(
        (await refused('needs-rx', w.draft({'amox': 1}, rx: rx))).message,
        contains('expired'),
      );
    });

    test('with a code that does not work', () async {
      w
        ..addCoupon('BIG', CouponKind.flat, value: 1000, minOrder: Money.of(500))
        ..addCoupon('OFF', CouponKind.flat, value: 1000, active: false)
        ..addCoupon('ONCE', CouponKind.flat, value: 1000)
        ..addCoupon('FREE', CouponKind.freeDelivery, perUser: 0)
        ..addCoupon('OLD', CouponKind.flat, value: 1000, endsAt: w.time);
      Future<String> why(String code, [int qty = 1]) async =>
          (await refused('coupon', w.draft({'para': qty}, coupon: code))).message;
      expect(await why('nope'), 'We could not find the code "NOPE".');
      expect(await why('BIG'), 'Add ₹460 more to use this code.');
      expect(await why('OFF'), contains('not active'));
      expect(await why('OLD'), contains('expired'));
      await cust.placeOrder(w.draft({'para': 1}, coupon: ' once '));
      expect(await why('ONCE'), contains('already used'));
      w.addProduct('syrup', price: 600, mrp: 600, stock: 5);
      final free = w.draft({'syrup': 1}, coupon: 'FREE');
      expect((await refused('coupon', free)).message, contains('already free'));
    });

    test('below the smallest order, counting goods and not fees', () async {
      w.setShop((s) => s.copyWith(minOrder: Money.of(80)));
      final fault = await refused('min-order', w.draft({'para': 1}, tip: Money.of(500)));
      expect(fault.message, 'The smallest order we deliver is ₹80.');
      await cust.placeOrder(w.draft({'para': 2}));
    });

    test('when the price is not what the customer saw', () async {
      final fault = await refused('price-changed', w.draft({'para': 1}, expected: Money.of(69)));
      expect(fault.message, contains('Your new total is ₹70.'));
      final o = await cust.placeOrder(w.draft({'para': 1}, expected: Money.of(70)));
      expect(o.bill.total, Money.of(70));
    });

    test('by wallet when the wallet is short', () async {
      w.give('cust', LedgerKind.wallet, 6999);
      final fault = await refused('wallet-low', w.draft({'para': 1}, pay: PayMethod.wallet));
      expect(fault.message, contains('₹0.01 short'));
      w.give('cust', LedgerKind.wallet, 1);
      final o = await cust.placeOrder(w.draft({'para': 1}, pay: PayMethod.wallet));
      expect(o.payStatus, PayStatus.paid);
      expect(w.wallet('cust'), Money.zero);
    });

    test('for more than there is on the shelf', () async {
      expect(
        (await refused('out-of-stock', w.draft({'amox': 11}))).message,
        'Only 10 of amox left.',
      );
      w.addProduct('none', price: 10, mrp: 10, stock: 0);
      expect(
        (await refused('out-of-stock', w.draft({'none': 1}))).message,
        'none just went out of stock.',
      );
      w.addProduct('old', price: 10, mrp: 10, stock: 9, expiry: DateTime(2026, 6, 14));
      await refused('out-of-stock', w.draft({'old': 1}));
    });

    test('for something that is not sold here', () async {
      await refused('out-of-stock', w.draft({'gone': 1}));
      w.db.put(Col.products, w.product('para').copyWith(active: false));
      final fault = await refused('out-of-stock', w.draft({'para': 1}));
      expect(fault.message, contains('no longer sold'));
    });

    test('for more than one person may buy, even spread over several lines', () async {
      final fault = await refused('too-many', w.draft({'para': 11}));
      expect(fault.message, 'You can order up to 10 of para.');
      const six = CartItem(productId: 'para', qty: 6);
      await refused('too-many', _with(w.draft({}), [six, six]));
      await cust.placeOrder(w.draft({'para': 10}));
    });

    test('counts the limit for the medicine, whoever makes it', () async {
      w.addProduct('para2', price: 35, mrp: 40, stock: 20);
      w.db.put(
        Col.products,
        w.product('para2').copyWith(salt: 'PARA', name: 'Other para', maxPerOrder: 6),
      );
      final fault = await refused('too-many', w.draft({'para': 4, 'para2': 3}));
      expect(
        fault.message,
        'para and Other para are the same medicine. You can order up to 6 of them together.',
      );
      w.db.put(Col.products, w.product('para2').copyWith(name: 'para'));
      expect(
        (await refused('too-many', w.draft({'para': 4, 'para2': 3}))).message,
        'You can order up to 6 of para, whoever makes it.',
      );
      await w.as('cust').placeOrder(w.draft({'para': 4, 'para2': 2}));

      // The pharmacist decides at the counter.
      await w
          .as('shop1')
          .counterSale(
            items: const [
              CartItem(productId: 'para', qty: 5),
              CartItem(productId: 'para2', qty: 5),
            ],
            method: PayMethod.cash,
          );

      // Another strength is another medicine.
      w.db.put(Col.products, w.product('para2').copyWith(strength: '650 mg'));
      await w.as('cust').placeOrder(w.draft({'para': 8, 'para2': 6}));
    });

    test('when it is empty or a quantity makes no sense', () async {
      await refused('empty', w.draft({}));
      for (final qty in [0, -1, -9000000000000000000]) {
        await refused('bad-input', w.draft({'para': qty}));
      }
      await refused('bad-input', w.draft({'para': 2, 'amox': -1}));
      // Counts this large add up to a negative number in 64 bits.
      const huge = CartItem(productId: 'para', qty: 9223372036854775807);
      await refused('out-of-stock', _with(w.draft({}), [huge, huge]));
      await refused(
        'out-of-stock',
        _with(w.draft({}), [huge, huge, const CartItem(productId: 'para', qty: 4)]),
      );
    });

    test('with a tip that makes no sense', () async {
      await refused('bad-input', w.draft({'para': 1}, tip: const Money(-1)));
      final fault = await refused('bad-input', w.draft({'para': 1}, tip: const Money(100001)));
      expect(fault.message, 'Tips can be up to ₹1,000.');
      await refused('bad-input', w.draft({'para': 1}, tip: const Money(9223372036854775807)));
      final o = await cust.placeOrder(w.draft({'para': 1}, tip: Money.of(1000)));
      expect(o.bill.total, Money.of(1070));
    });

    test('with a note as long as a letter', () async {
      OrderDraft note(int length) => OrderDraft.fromJson({
        ...w.draft({'para': 1}).toJson(),
        'note': 'x' * length,
      });
      final fault = await refused('bad-input', note(301));
      expect(fault.message, 'Please keep it to 300 characters or fewer.');
      expect((await cust.placeOrder(note(300))).customerNote, hasLength(300));
    });

    test('from anyone who is not an active customer', () async {
      for (final id in ['shop1', 'ride1', 'boss', 'help']) {
        await refused('denied', w.draft({'para': 1}), by: id);
      }
      w
        ..addUser('new', Role.customer, '9', status: UserStatus.pending)
        ..addUser('bad', Role.customer, '8', status: UserStatus.blocked);
      await refused('pending', w.draft({'para': 1}), by: 'new');
      await refused('blocked', w.draft({'para': 1}), by: 'bad');
      await refused('signed-out', w.draft({'para': 1}), by: 'nobody');
    });
  });

  group('a placed order', () {
    test('has one line for each product, with the units added up', () async {
      final o = await cust.placeOrder(
        _with(w.draft({}), const [
          CartItem(productId: 'para', qty: 2),
          CartItem(productId: 'soap', qty: 1),
          CartItem(productId: 'para', qty: 3),
        ], before: () => w.addProduct('soap', price: 30, mrp: 30, stock: 5)),
      );
      expect([for (final l in o.lines) '${l.qty} ${l.productId}'], ['5 para', '1 soap']);
      expect(o.bill.subtotal, Money.of(230));
      expect(w.product('para').stockOn(w.time), 15);
    });

    test('is charged at the shop’s prices and keeps them', () async {
      final o = await cust.placeOrder(w.draft({'para': 1}));
      w.db.put(Col.products, w.product('para').copyWith(price: Money.of(400), name: 'Dearer'));
      expect(w.order(o.id).lines.single.price, Money.of(40));
      expect(w.order(o.id).lines.single.name, 'para');
    });

    test('takes the wallet and points at once, each with its reason', () async {
      w
        ..give('cust', LedgerKind.wallet, 5000)
        ..give('cust', LedgerKind.points, 100);
      final o = await cust.placeOrder(w.draft({'para': 5}, useWallet: true, points: 100));
      expect(o.bill.subtotal, Money.of(200));
      expect(o.bill.pointsUsed, 40, reason: 'A fifth of the goods at most');
      expect(o.bill.total, Money.of(190));
      expect(o.bill.walletUsed, Money.of(50));
      expect(o.bill.payable, Money.of(140));
      expect(o.payStatus, PayStatus.due);
      expect(o.payMethod, PayMethod.cash);
      expect(w.wallet('cust'), Money.zero);
      expect(w.points('cust'), 60);
      final wallet = w.entries('cust', LedgerKind.wallet).last;
      expect((wallet.amount, wallet.title, wallet.orderId), (-5000, 'Order ${o.number}', o.id));
      final points = w.entries('cust', LedgerKind.points).last;
      expect((points.amount, points.title, points.orderId), (-40, 'Used on ${o.number}', o.id));
    });

    test('cannot use more points than there are', () async {
      w.give('cust', LedgerKind.points, 3);
      final o = await cust.placeOrder(w.draft({'para': 5}, points: 100));
      expect(o.bill.pointsUsed, 3);
      expect(w.points('cust'), 0);
    });

    test('leaves the wallet alone unless asked, and writes no empty entries', () async {
      w.give('cust', LedgerKind.wallet, 5000);
      final o = await cust.placeOrder(w.draft({'para': 1}));
      expect(o.bill.walletUsed, Money.zero);
      expect(w.db.all(Col.ledger), hasLength(1));
    });

    test('that costs nothing at the door is already paid', () async {
      w
        ..addCoupon('GIFT', CouponKind.flat, value: 100000)
        ..setShop((s) => s.copyWith(deliveryFee: Money.zero));
      final o = await cust.placeOrder(w.draft({'para': 1}, coupon: 'GIFT'));
      expect(o.bill.total, Money.zero);
      expect(o.payStatus, PayStatus.paid);
    });

    test('counts its coupon, and a failed order frees the code again', () async {
      w.addCoupon('ONCE', CouponKind.flat, value: 1000);
      final o = await cust.placeOrder(w.draft({'para': 1}, coupon: 'once'));
      expect(o.bill.couponCode, 'ONCE');
      expect(w.coupon('ONCE').used, 1);
      address('theirs', userId: 'other');
      await w.as('other').placeOrder(w.draft({'para': 1}, coupon: 'ONCE', address: 'theirs'));
      expect(w.coupon('ONCE').used, 2);
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.coupon('ONCE').used, 1);
      await cust.placeOrder(w.draft({'para': 1}, coupon: 'ONCE'));
      expect(w.coupon('ONCE').used, 2);
    });

    test('is not held against a new coupon with the code of an old one', () async {
      w.addCoupon('SALE', CouponKind.flat, value: 1000);
      await cust.placeOrder(w.draft({'para': 1}, coupon: 'SALE'));
      await w.refuses('coupon', () => cust.placeOrder(w.draft({'para': 1}, coupon: 'SALE')));

      final spring = w.coupon('SALE');
      await w.as('boss').deleteCoupon(spring.id);
      await w.as('boss').saveCoupon(spring.copyWith(id: '', value: 2000));
      final o = await cust.placeOrder(w.draft({'para': 1}, coupon: 'SALE'));
      expect(o.bill.couponOff, Money.of(20));
      await w.refuses('coupon', () => cust.placeOrder(w.draft({'para': 1}, coupon: 'SALE')));
    });

    test('sent from two phones at once is only good for what there is', () async {
      w
        ..give('cust', LedgerKind.wallet, 7000)
        ..give('cust', LedgerKind.points, 40)
        ..addProduct('last', price: 100, mrp: 100, stock: 1)
        ..addCoupon('ONCE', CouponKind.flat, value: 1000);
      final phone = w.as('cust'), tablet = w.as('cust');

      Future<List<Object>> both(OrderDraft draft) => Future.wait([
        for (final device in [phone, tablet])
          device.placeOrder(draft).then<Object>((o) => o, onError: (Object e) => e),
      ]);
      String second(List<Object> replies) {
        expect(replies.first, isA<Order>());
        return (replies.last as AppFault).code;
      }

      expect(second(await both(w.draft({'para': 1}, pay: PayMethod.wallet))), 'wallet-low');
      expect(w.wallet('cust'), Money.zero);
      expect(second(await both(w.draft({'last': 1}))), 'out-of-stock');
      expect(w.product('last').stockOn(w.time), 0);
      expect(second(await both(w.draft({'para': 1}, coupon: 'ONCE'))), 'coupon');
      expect(w.coupon('ONCE').used, 1);

      // Points only make the order cheaper, so the second one costs more than it said.
      final cheaper = w.draft({'para': 5}, points: 40, expected: Money.of(200 - 40 + 30));
      expect(second(await both(cheaper)), 'price-changed');
      expect(w.points('cust'), 0);
    });

    test('is the first order until one goes through', () async {
      w.addCoupon('HELLO', CouponKind.flat, value: 1000, firstOrderOnly: true, perUser: 0);
      final o = await cust.placeOrder(w.draft({'para': 1}));
      await refused('coupon', w.draft({'para': 1}, coupon: 'HELLO'));
      await cust.cancelOrder(o.id, 'Changed my mind');
      await cust.placeOrder(w.draft({'para': 1}, coupon: 'HELLO'));
    });

    test('keeps the customer’s contact as it is on the address', () async {
      w.db.put(
        Col.addresses,
        w.db.get(Col.addresses, 'home').copyWith(recipient: 'Gran', phone: '9111111111'),
      );
      final o = await cust.placeOrder(w.draft({'para': 1}));
      expect((o.customer.id, o.customer.name, o.customer.phone), ('cust', 'Gran', '9111111111'));
      await cust.saveAddress(w.db.get(Col.addresses, 'home').copyWith(line1: 'New door'));
      expect(
        w.order(o.id).address!.line1,
        '12 Lake View',
        reason: 'The rider goes where it was sent',
      );
    });

    test('tells every shopkeeper and nobody else', () async {
      w
        ..addUser('shop2', Role.shopkeeper, '7')
        ..addUser('shop3', Role.shopkeeper, '6', status: UserStatus.pending);
      final o = await cust.placeOrder(w.draft({'para': 1}));
      final all = w.db.all(Col.notices).toList();
      expect({for (final n in all) n.userId}, {'shop1', 'shop2'});
      expect(all.first.title, 'New order ${o.number}');
      expect(all.first.body, '1 pack for ₹70. para');
      expect(all.first.route, Paths.shopOrder(o.id));
      await cust.placeOrder(w.draft({'para': 2}));
      expect(w.notices('shop1').last.body, startsWith('2 packs for ₹110'));
    });

    test('does not tell the customer the code for the shop', () async {
      final o = await cust.placeOrder(w.draft({'para': 1}));
      expect(o.pickupCode, isNull);
      expect(o.deliveryCode, matches(r'^\d{4}$'));
      expect(w.order(o.id).pickupCode, matches(r'^\d{4}$'));
    });

    test('is numbered in order, and a refused one leaves no gap', () async {
      final a = await cust.placeOrder(w.draft({'para': 1}));
      await refused('too-many', w.draft({'para': 11}));
      final b = await cust.placeOrder(w.draft({'para': 1}));
      expect([a.number, b.number], ['P-1001', 'P-1002']);
    });

    test('says when it will come', () async {
      final now = await cust.placeOrder(
        w.draft(
          {'para': 1},
          // Whatever the phone's own clock thinks, the shop decides.
          slot: DeliverySlot(kind: SlotKind.express, start: DateTime(2001), end: DateTime(2099)),
        ),
      );
      expect(now.slot!.start, w.time);
      expect(now.slot!.end, now.eta);
      expect(now.eta, w.time.add(Duration(minutes: 10 + etaMinutes(now.distanceKm))));
      final slot = slotsFrom(w.db.shop, w.time)[3];
      final later = await cust.placeOrder(w.draft({'para': 1}, slot: slot));
      expect(later.eta, slot.end);
      expect(later.isScheduled, isTrue);
    });

    test('pays the rider for the road, not the straight line', () async {
      final o = await cust.placeOrder(w.draft({'para': 1}));
      expect(o.path.first, w.db.shop.at);
      expect(o.path.last, o.address!.at);
      expect(o.distanceKm, closeTo(pathKm(o.path), 1e-9));
      expect(w.order(o.id).riderPay, (Money.of(25) + Money.of(8) * o.distanceKm).ceil());
      expect(o.riderPay, Money.zero, reason: 'that is between the shop and its riders');
      w.setShop((s) => s.copyWith(wholeBills: false));
      final exact = await cust.placeOrder(w.draft({'para': 1}));
      expect(w.order(exact.id).riderPay, Money.of(25) + Money.of(8) * o.distanceKm);
    });

    test('ignores a prescription that it does not need', () async {
      final rx = await w.prescription();
      final o = await cust.placeOrder(w.draft({'para': 1}, rx: rx));
      expect(o.prescriptionId, isNull);
      final need = await cust.placeOrder(w.draft({'para': 1, 'amox': 1}, rx: rx));
      expect(need.prescriptionId, rx);
    });

    test('may wait for a prescription that is still being checked', () async {
      final rx = await w.prescription(approve: null);
      final o = await cust.placeOrder(w.draft({'amox': 1}, rx: rx));
      await w.refuses('needs-rx', () => w.as('shop1').acceptOrder(o.id));
      await w.as('shop1').reviewPrescription(rx, approve: true);
      await w.as('shop1').acceptOrder(o.id);
    });
  });
}

OrderDraft _with(OrderDraft draft, List<CartItem> items, {void Function()? before}) {
  before?.call();
  return OrderDraft.fromJson({
    ...draft.toJson(),
    'items': [for (final i in items) i.toJson()],
  });
}
