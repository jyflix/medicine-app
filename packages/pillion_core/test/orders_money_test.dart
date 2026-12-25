import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late World w;
  late Rpc cust, shop, ride1;
  setUp(() {
    w = World();
    cust = w.as('cust');
    shop = w.as('shop1');
    ride1 = w.as('ride1');
    w
      ..addProduct('soap', price: 60, mrp: 70, stock: 50)
      ..addProduct('costly', price: 1000, mrp: 1200, stock: 5);
  });

  /// Every bill must add up, whatever happened to it.
  void addsUp(String id) {
    final o = w.order(id);
    final b = o.bill;
    expect(b.subtotal, Money.sum(o.lines.map((l) => l.total)));
    expect(b.mrpTotal, Money.sum(o.lines.map((l) => l.mrpValue)));
    expect(b.total, partsOf(b));
    expect(b.walletUsed <= b.total, isTrue);
    expect(b.payable.isNegative, isFalse);
    expect(b.gstIncluded.isNegative, isFalse);
    expect(b.gstIncluded < b.subtotal, isTrue);
  }

  group('taking off an item that turned out to be missing', () {
    test('lowers what a cash customer pays at the door', () async {
      final o = await cust.placeOrder(w.draft({'para': 2, 'soap': 1}));
      expect(o.bill.total, Money.of(170));
      await shop.dropLine(o.id, 'soap');
      final now = w.order(o.id);
      expect(now.bill.total, Money.of(110));
      expect(now.payStatus, PayStatus.due);
      expect(now.refunded, Money.zero);
      expect(w.wallet('cust'), Money.zero, reason: 'They have not paid anything yet');
      expect(w.notices('cust').last.body, 'We took it off ${o.number}. Your new total is ₹110.');
      addsUp(o.id);
      await w.advance(o.id, OrderStatus.delivered);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 11000);
    });

    test('does not put the missing units back on the shelf', () async {
      final o = await cust.placeOrder(w.draft({'para': 2, 'soap': 3}));
      await shop.dropLine(o.id, 'soap');
      expect(w.product('soap').stockOn(w.time), 47);
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.product('soap').stockOn(w.time), 47);
      expect(w.product('para').stockOn(w.time), 20);
      final log = w.db.all(Col.audit).last;
      expect((log.action, log.details), ('Took an item off an order', '3 × soap, ${o.number}'));
    });

    test('returns the money of someone who paid by wallet', () async {
      w.give('cust', LedgerKind.wallet, 50000);
      final o = await cust.placeOrder(w.draft({'para': 2, 'soap': 1}, pay: PayMethod.wallet));
      expect(w.wallet('cust'), Money.of(330));
      await shop.dropLine(o.id, 'soap');
      expect(w.wallet('cust'), Money.of(390));
      final now = w.order(o.id);
      expect(now.bill.walletUsed, Money.of(110));
      expect(now.payStatus, PayStatus.paid);
      expect(w.entries('cust', LedgerKind.wallet).last.title, 'soap was unavailable');
      expect(w.entries('cust', LedgerKind.wallet).last.orderId, o.id);
      expect(
        w.notices('cust').last.body,
        'We took it off ${o.number} and put ₹60 in your wallet. Your new total is ₹110.',
      );
      addsUp(o.id);
      // Cancelling afterwards returns the rest, not the whole first bill again.
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.wallet('cust'), Money.of(500));
    });

    test('lowers the cash part first when the wallet paid a part', () async {
      w.give('cust', LedgerKind.wallet, 10000);
      final o = await cust.placeOrder(w.draft({'para': 2, 'soap': 1}, useWallet: true));
      expect((o.bill.walletUsed, o.bill.payable), (Money.of(100), Money.of(70)));
      await shop.dropLine(o.id, 'soap');
      var now = w.order(o.id);
      expect((now.bill.walletUsed, now.bill.payable), (Money.of(100), Money.of(10)));
      expect(w.wallet('cust'), Money.zero);
      addsUp(o.id);
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.wallet('cust'), Money.of(100));

      final b = await cust.placeOrder(w.draft({'para': 1, 'soap': 1}, useWallet: true));
      expect(b.bill.payable, Money.of(30));
      await shop.dropLine(b.id, 'soap');
      now = w.order(b.id);
      expect((now.bill.walletUsed, now.bill.payable), (Money.of(70), Money.zero));
      expect(now.payStatus, PayStatus.paid, reason: 'Nothing is left to collect');
      expect(w.wallet('cust'), Money.of(30));
      await w.advance(b.id, OrderStatus.delivered);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 0);
    });

    test('can be worked out first, so that the counter knows what it will do', () async {
      w.give('cust', LedgerKind.wallet, 10000);
      final o = await cust.placeOrder(w.draft({'para': 1, 'soap': 1}, useWallet: true));
      final told = billWithout(o, 'soap', shop: w.db.shop);
      expect((told.bill.total, told.back, told.points), (Money.of(70), Money.of(30), 0));
      await shop.dropLine(o.id, 'soap');
      expect(w.order(o.id).bill.toJson(), told.bill.toJson());
      expect(w.wallet('cust'), told.back);
    });

    test('keeps every amount whole', () async {
      w
        ..addProduct('drops', price: 45.3, mrp: 50, stock: 5)
        ..give('cust', LedgerKind.wallet, 5080);
      final o = await cust.placeOrder(w.draft({'para': 1, 'drops': 2}, useWallet: true));
      expect((o.bill.total, o.bill.roundOff), (Money.of(161), Money.of(0.4)));
      expect((o.bill.walletUsed, o.bill.payable), (Money.of(50), Money.of(111)));
      await shop.dropLine(o.id, 'para');
      final now = w.order(o.id).bill;
      expect((now.total, now.roundOff, now.payable), (Money.of(121), Money.of(0.4), Money.of(71)));
      addsUp(o.id);
    });

    test('never makes a bill dearer that was not whole yet', () async {
      w
        ..setShop((s) => s.copyWith(deliveryFee: Money.of(30.6), wholeBills: false))
        ..addCoupon('F100', CouponKind.flat, value: 10000, perUser: 0);
      final due = await cust.placeOrder(w.draft({'para': 1, 'soap': 1}, coupon: 'F100'));
      final paid = await cust.placeOrder(w.draft({'para': 1, 'soap': 1}, coupon: 'F100'));
      await shop.markPaid(paid.id, PayMethod.upi);
      expect((due.bill.total, due.bill.roundOff), (Money.of(30.6), Money.zero));
      w.setShop((s) => s.copyWith(wholeBills: true));
      for (final o in [due, paid]) {
        await shop.dropLine(o.id, 'soap');
        final now = w.order(o.id).bill;
        expect((now.total, now.roundOff), (Money.of(30), -Money.of(0.6)));
        addsUp(o.id);
      }
      expect(w.wallet('cust'), Money.of(0.6), reason: 'Only the one that was paid');
    });

    test('returns the difference when the shop already took the money', () async {
      final o = await cust.placeOrder(w.draft({'para': 2, 'soap': 1}));
      await shop.markPaid(o.id, PayMethod.upi);
      await shop.dropLine(o.id, 'soap');
      expect(w.wallet('cust'), Money.of(60));
      expect(w.order(o.id).payStatus, PayStatus.paid);
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.wallet('cust'), Money.of(170));
      expect(w.order(o.id).refunded, Money.of(110));
      expect(w.order(o.id).payStatus, PayStatus.refunded);
    });

    test('works out a percentage again, so the rest is not free', () async {
      w
        ..addCoupon('P20', CouponKind.percent, value: 20)
        ..give('cust', LedgerKind.wallet, 200000);
      final o = await cust.placeOrder(
        w.draft({'para': 2, 'costly': 1}, coupon: 'P20', pay: PayMethod.wallet),
      );
      expect(o.bill.couponOff, Money.of(216));
      expect(o.bill.total, Money.of(864));
      await shop.dropLine(o.id, 'costly');
      final now = w.order(o.id).bill;
      expect(now.couponOff, Money.of(16));
      expect(now.total, Money.of(64));
      expect(now.deliveryFee, Money.zero, reason: 'Free delivery was promised');
      expect(w.wallet('cust'), Money.of(2000 - 64));
      addsUp(o.id);
    });

    test('keeps a fixed discount, up to what is left to pay for', () async {
      w.addCoupon('F100', CouponKind.flat, value: 10000, minOrder: Money.of(120), perUser: 0);
      final o = await cust.placeOrder(w.draft({'para': 3, 'soap': 2}, coupon: 'F100'));
      expect(o.bill.couponOff, Money.of(100));
      await shop.dropLine(o.id, 'soap');
      expect(w.order(o.id).bill.couponOff, Money.of(100), reason: 'Below the minimum is our fault');
      expect(w.order(o.id).bill.total, Money.of(50));
      final b = await cust.placeOrder(w.draft({'para': 1, 'soap': 3}, coupon: 'F100'));
      await shop.dropLine(b.id, 'soap');
      expect(w.order(b.id).bill.couponOff, Money.of(40));
      expect(w.order(b.id).bill.total, Money.of(30));
      addsUp(b.id);
    });

    test('does not depend on the coupon still being there', () async {
      w.addCoupon('P20', CouponKind.percent, value: 20);
      final o = await cust.placeOrder(w.draft({'para': 5, 'soap': 5}, coupon: 'P20'));
      expect(o.bill.couponOff, Money.of(100));
      w.db.remove(Col.coupons, 'coupon-P20');
      await shop.dropLine(o.id, 'soap');
      expect(w.order(o.id).bill.couponOff, Money.of(40), reason: '20% of what is left');
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.order(o.id).status, OrderStatus.cancelled);
    });

    test('keeps the percentage that was promised, whatever an admin made of the coupon', () async {
      for (final now in [90, 5]) {
        w.addCoupon('P20', CouponKind.percent, value: 20, perUser: 0);
        final o = await cust.placeOrder(w.draft({'para': 5, 'soap': 5}, coupon: 'P20'));
        w.db.put(Col.coupons, w.coupon('P20').copyWith(value: now));
        await shop.dropLine(o.id, 'soap');
        expect(w.order(o.id).bill.couponOff, Money.of(40), reason: 'now $now%');
      }
    });

    test('keeps to the most a percentage may take off', () async {
      w.addCoupon('P50', CouponKind.percent, value: 50, maxOff: Money.of(60));
      final o = await cust.placeOrder(w.draft({'para': 5, 'soap': 5}, coupon: 'P50'));
      expect(o.bill.couponOff, Money.of(60));
      await shop.dropLine(o.id, 'soap');
      expect(w.order(o.id).bill.couponOff, Money.of(60), reason: 'half of 200 is still more');
    });

    test('hands back points that have nothing left to pay for', () async {
      w
        ..addCoupon('F150', CouponKind.flat, value: 15000)
        ..give('cust', LedgerKind.points, 30);
      final o = await cust.placeOrder(w.draft({'para': 5, 'soap': 1}, coupon: 'F150', points: 30));
      expect((o.bill.couponOff, o.bill.pointsUsed), (Money.of(150), 22));
      expect(w.points('cust'), 8);
      await shop.dropLine(o.id, 'soap');
      expect(w.order(o.id).bill.pointsUsed, 22);
      addsUp(o.id);

      w.addCoupon('F190', CouponKind.flat, value: 19000);
      w.give('cust', LedgerKind.points, 20);
      final b = await cust.placeOrder(w.draft({'para': 5, 'soap': 2}, coupon: 'F190', points: 26));
      expect((b.bill.couponOff, b.bill.pointsUsed), (Money.of(190), 26));
      final had = w.points('cust');
      await shop.dropLine(b.id, 'soap');
      final now = w.order(b.id).bill;
      expect((now.couponOff, now.pointsUsed, now.pointsOff), (Money.of(190), 10, Money.of(10)));
      expect(now.total, Money.zero + now.deliveryFee);
      expect(w.points('cust'), had + 16);
      expect(w.entries('cust', LedgerKind.points).last.title, 'soap was unavailable');
      addsUp(b.id);
      await cust.cancelOrder(b.id, 'Changed my mind');
      expect(w.points('cust'), had + 26, reason: 'Every point is back exactly once');
    });

    test('leaves a refund after delivery limited to the new bill', () async {
      w.give('cust', LedgerKind.wallet, 50000);
      final o = await cust.placeOrder(w.draft({'para': 2, 'soap': 1}, pay: PayMethod.wallet));
      await shop.dropLine(o.id, 'soap');
      await w.advance(o.id, OrderStatus.delivered);
      final boss = w.as('boss');
      await expectLater(
        boss.refundOrder(o.id, Money.of(110.01), 'Broken strip'),
        throwsA(isA<AppFault>().having((f) => f.message, 'message', contains('up to ₹110'))),
      );
      await boss.refundOrder(o.id, Money.of(110), 'Broken strip');
      expect(w.wallet('cust'), Money.of(500));
      await expectLater(boss.refundOrder(o.id, Money.of(1), 'Again'), throwsA(isA<AppFault>()));
    });

    test('works for the last but one item, not the last', () async {
      final o = await cust.placeOrder(w.draft({'para': 1, 'soap': 1}));
      await w.refuses('not-found', () => shop.dropLine(o.id, 'costly'));
      await shop.dropLine(o.id, 'soap');
      final fault = await w.refuses('last-line', () => shop.dropLine(o.id, 'para'));
      expect(fault.message, contains('Cancel the order instead'));
      await w.refuses('last-line', () => shop.dropLine(o.id, 'para'));
    });

    test('works out the tax again', () async {
      w.addProduct('zero', price: 100, mrp: 100, stock: 5);
      for (final (id, percent) in [('para', 12), ('zero', 0)]) {
        w.db.put(Col.products, w.product(id).copyWith(gstPercent: percent));
      }
      final o = await cust.placeOrder(w.draft({'para': 1, 'zero': 1}));
      expect(o.bill.gstIncluded, Money.of(4.29));
      await shop.dropLine(o.id, 'para');
      expect(w.order(o.id).bill.gstIncluded, Money.zero);
    });
  });

  group('cancelling', () {
    test('a cash order costs nobody anything', () async {
      final o = await cust.placeOrder(w.draft({'para': 2}));
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.db.all(Col.ledger), isEmpty);
      final done = w.order(o.id);
      expect((done.refunded, done.payStatus), (Money.zero, PayStatus.due));
      expect(done.cashToCollect, Money.zero);
      expect(w.notices('shop1').last.title, '${o.number} was cancelled');
      expect(w.notices('shop1').last.body, 'Changed my mind');
    });

    test('returns wallet money, points and the tip, once', () async {
      w
        ..give('cust', LedgerKind.wallet, 50000)
        ..give('cust', LedgerKind.points, 100);
      final o = await cust.placeOrder(
        w.draft({'para': 5}, pay: PayMethod.wallet, points: 40, tip: Money.of(20)),
      );
      expect(o.bill.total, Money.of(210));
      await shop.cancelOrder(o.id, 'We ran out.');
      expect(w.wallet('cust'), Money.of(500));
      expect(w.points('cust'), 100);
      final done = w.order(o.id);
      expect((done.refunded, done.payStatus), (Money.of(210), PayStatus.refunded));
      expect(w.notices('cust').last.body, '₹210 is back in your wallet. We ran out.');
      await w.refuses('wrong-step', () => shop.cancelOrder(o.id, 'Again'));
      await w.refuses('wrong-step', () => cust.cancelOrder(o.id, 'Again'));
      expect(w.wallet('cust'), Money.of(500));
    });

    test('returns only the wallet part when the rest was still to pay', () async {
      w.give('cust', LedgerKind.wallet, 5000);
      final o = await cust.placeOrder(w.draft({'para': 2}, useWallet: true));
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.wallet('cust'), Money.of(50));
      expect(w.order(o.id).refunded, Money.of(50));
    });

    test('after the shop took the money returns all of it to the wallet', () async {
      w.give('cust', LedgerKind.wallet, 5000);
      final o = await cust.placeOrder(w.draft({'para': 2}, useWallet: true));
      await shop.markPaid(o.id, PayMethod.cash);
      await shop.cancelOrder(o.id, 'We ran out');
      expect(w.wallet('cust'), Money.of(110));
      expect(w.order(o.id).refunded, Money.of(110));
    });

    test('does not lower the coupon count below zero', () async {
      w.addCoupon('ONCE', CouponKind.flat, value: 1000);
      final o = await cust.placeOrder(w.draft({'para': 2}, coupon: 'ONCE'));
      w.db.put(Col.coupons, w.coupon('ONCE').copyWith(used: 0));
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.coupon('ONCE').used, 0);
    });

    test('tells the rider who was waiting for it', () async {
      final o = await w.orderAt(OrderStatus.packed);
      await shop.cancelOrder(o.id, 'We ran out');
      expect(w.notices('ride1').last.title, '${o.number} was cancelled');
      expect(balanceOf(w.db, 'ride1', LedgerKind.earning), 0);
      await ride1.setOnline(false);
    });
  });

  group('paying early', () {
    test('means there is nothing to collect at the door', () async {
      final o = await w.orderAt(OrderStatus.pickedUp);
      expect(o.cashToCollect, Money.of(110));
      await shop.markPaid(o.id, PayMethod.upi);
      final paid = w.order(o.id);
      expect((paid.payMethod, paid.payStatus), (PayMethod.upi, PayStatus.paid));
      expect(paid.cashToCollect, Money.zero);
      expect(w.notices('cust').last.body, '₹110 by UPI. There is nothing left to pay at the door.');
      expect(w.notices('ride1').last.title, '${o.number} is already paid');
      final log = w.db.all(Col.audit).last;
      expect((log.action, log.details), ('Marked an order as paid', '₹110 by UPI for ${o.number}'));
      await w.advance(o.id, OrderStatus.delivered);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 0);
      expect(w.order(o.id).payMethod, PayMethod.upi);
    });

    test('in cash at the shop is not the rider’s cash', () async {
      final o = await cust.placeOrder(w.draft({'para': 2}));
      await shop.markPaid(o.id, PayMethod.cash);
      expect(w.notices('cust').last.body, startsWith('₹110 in cash.'));
      await w.advance(o.id, OrderStatus.delivered);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 0);
    });

    test('happens once, and never from the wallet', () async {
      final o = await cust.placeOrder(w.draft({'para': 2}));
      await w.refuses('bad-input', () => shop.markPaid(o.id, PayMethod.wallet));
      await shop.markPaid(o.id, PayMethod.card);
      final fault = await w.refuses('wrong-step', () => shop.markPaid(o.id, PayMethod.cash));
      expect(fault.message, '${o.number} is already settled.');
    });
  });

  group('at the door', () {
    test('cash goes on the rider’s account, UPI and cards do not', () async {
      for (final (method, cash) in [
        (PayMethod.cash, 11000),
        (PayMethod.upi, 0),
        (PayMethod.card, 0),
      ]) {
        final before = balanceOf(w.db, 'ride1', LedgerKind.cash);
        final o = await w.orderAt(OrderStatus.arrived);
        await ride1.deliver(o.id, o.deliveryCode!, paidBy: method);
        expect(balanceOf(w.db, 'ride1', LedgerKind.cash) - before, cash, reason: method.name);
        final done = w.order(o.id);
        expect((done.payMethod, done.payStatus), (method, PayStatus.paid));
      }
    });

    test('is what was agreed when the rider says nothing', () async {
      final o = await w.orderAt(
        OrderStatus.delivered,
        of: w.draft({'para': 2}, pay: PayMethod.upi),
      );
      expect(o.payMethod, PayMethod.upi);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 0);
    });

    test('cannot be the wallet, and an order that is paid keeps how it was paid', () async {
      final due = await w.orderAt(OrderStatus.arrived);
      await w.refuses(
        'bad-input',
        () => ride1.deliver(due.id, due.deliveryCode!, paidBy: PayMethod.wallet),
      );
      w.give('cust', LedgerKind.wallet, 11000);
      final paid = await w.orderAt(
        OrderStatus.arrived,
        of: w.draft({'para': 2}, pay: PayMethod.wallet),
      );
      await ride1.deliver(paid.id, paid.deliveryCode!, paidBy: PayMethod.cash);
      expect(w.order(paid.id).payMethod, PayMethod.wallet);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 0);
    });

    test('collects only what the wallet did not cover', () async {
      w.give('cust', LedgerKind.wallet, 4000);
      await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 2}, useWallet: true));
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 7000);
    });

    test('pays the rider for the trip and the whole tip', () async {
      final o = await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 2}, tip: Money.of(20)));
      final pay = w.entries('ride1', LedgerKind.earning).single;
      expect(pay.amount, (o.riderPay + Money.of(20)).minor);
      expect((pay.title, pay.orderId), ('Delivered ${o.number}', o.id));
    });
  });

  group('a delivery that fails', () {
    Future<Order> failed({bool byShop = false}) async {
      w
        ..addCoupon('F10', CouponKind.flat, value: 1000, perUser: 0)
        ..give('cust', LedgerKind.wallet, 50000)
        ..give('cust', LedgerKind.points, 100);
      final o = await w.orderAt(
        OrderStatus.arrived,
        of: w.draft(
          {'para': 5},
          pay: PayMethod.wallet,
          coupon: 'F10',
          points: 100,
          tip: Money.of(20),
        ),
      );
      expect(o.bill.pointsUsed, 38);
      expect(w.coupon('F10').used, 1);
      await (byShop ? shop : ride1).failDelivery(o.id, 'Nobody was home.');
      return w.order(o.id);
    }

    test('puts everything back for the customer', () async {
      final o = await failed();
      expect(w.wallet('cust'), Money.of(500));
      expect(w.points('cust'), 100);
      expect(w.coupon('F10').used, 0);
      expect(w.product('para').stockOn(w.time), 20);
      expect((o.payStatus, o.refunded), (PayStatus.refunded, o.bill.total));
      expect(w.notices('cust').last.title, 'We could not deliver ${o.number}');
      expect(
        w.notices('cust').last.body,
        '${o.bill.total} is back in your wallet. Nobody was home.',
      );
      expect(w.product('para').sold, 0);
      expect(w.entries('cust', LedgerKind.points), hasLength(3));
    });

    test('still pays the rider for the trip, but not a tip that went back', () async {
      final o = await failed();
      expect(balanceOf(w.db, 'ride1', LedgerKind.earning), o.riderPay.minor);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 0);
      expect(w.notices('shop1').last.title, '${o.number} is coming back');
      await ride1.setOnline(false);
    });

    test('of a cash order moves no money but the rider’s', () async {
      final o = await w.orderAt(OrderStatus.returned);
      expect(w.wallet('cust'), Money.zero);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), 0);
      expect(balanceOf(w.db, 'ride1', LedgerKind.earning), o.riderPay.minor);
      expect(w.notices('cust').last.body, 'Nobody was home');
    });

    test('can be closed by the shop when the rider cannot', () async {
      final stuck = await w.orderAt(OrderStatus.pickedUp);
      w.db.put(Col.users, w.user('ride1').copyWith(status: UserStatus.blocked));
      await w.refuses('blocked', () => ride1.failDelivery(stuck.id, 'Help'));
      final fault = await w.refuses('wrong-step', () => shop.cancelOrder(stuck.id, 'Stuck'));
      expect(fault.message, contains('has left the shop'));
      await w.refuses('wrong-step', () => shop.assignRider(stuck.id, 'ride2'));
      await w.as('boss').failDelivery(stuck.id, 'The rider is gone');
      expect(w.order(stuck.id).status, OrderStatus.returned);
      expect(w.product('para').stockOn(w.time), 20);
      expect(w.db.all(Col.audit).last.action, 'Closed a delivery');
    });

    test('closed by the shop settles exactly as if the rider had done it', () async {
      final o = await failed(byShop: true);
      expect(w.wallet('cust'), Money.of(500));
      expect(w.points('cust'), 100);
      expect(balanceOf(w.db, 'ride1', LedgerKind.earning), o.riderPay.minor);
      expect(w.entries('shop1', LedgerKind.earning), isEmpty);
      expect(w.notices('ride1').last.title, 'The shop closed ${o.number}');
      expect(w.notices('ride1').last.body, contains('still paid'));
      expect(w.notices('shop1').last.title, isNot(contains('is coming back')));
      await w.refuses('wrong-step', () => ride1.failDelivery(o.id, 'Again'));
    });

    test('is not how to stop one that never left the shop', () async {
      final o = await w.orderAt(OrderStatus.packed);
      final rider = await w.refuses('wrong-step', () => ride1.failDelivery(o.id, 'No'));
      expect(rider.message, contains('You can still pass on it'));
      final staff = await w.refuses('wrong-step', () => shop.failDelivery(o.id, 'No'));
      expect(staff.message, contains('cancel it instead'));
    });
  });

  group('points and rewards', () {
    test('are earned on goods really paid for, when they arrive', () async {
      final o = await cust.placeOrder(w.draft({'para': 5, 'soap': 1}, tip: Money.of(500)));
      await w.advance(o.id, OrderStatus.arrived);
      expect(w.points('cust'), 0);
      await w.advance(o.id, OrderStatus.delivered);
      expect(w.points('cust'), 4, reason: '₹260 of goods is two full hundreds');
      final entry = w.entries('cust', LedgerKind.points).single;
      expect((entry.title, entry.orderId), ('Earned on ${o.number}', o.id));
    });

    test('count units sold only when delivered', () async {
      final o = await w.orderAt(OrderStatus.arrived);
      expect(w.product('para').sold, 0);
      await w.advance(o.id, OrderStatus.delivered);
      expect(w.product('para').sold, 2);
    });

    test('for an invitation come once, to both, with the first delivery', () async {
      w.db
        ..put(Col.users, w.user('other').copyWith(referredBy: () => 'cust'))
        ..put(
          Col.addresses,
          w.db.get(Col.addresses, 'home').copyWith(id: 'theirs', userId: 'other'),
        );
      final draft = w.draft({'para': 1}, address: 'theirs');
      await w.orderAt(OrderStatus.cancelled, of: draft, by: 'other');
      await w.orderAt(OrderStatus.returned, of: draft, by: 'other');
      expect((w.wallet('other'), w.wallet('cust')), (Money.zero, Money.zero));
      await w.orderAt(OrderStatus.delivered, of: draft, by: 'other');
      expect((w.wallet('other'), w.wallet('cust')), (Money.of(50), Money.of(50)));
      final welcome = w.notices('other').firstWhere((n) => n.kind == NoticeKind.wallet);
      expect(welcome.title, '₹50 welcome reward');
      expect(w.notices('cust').last.title, '₹50 for inviting Person');
      await w.orderAt(OrderStatus.delivered, of: draft, by: 'other');
      expect((w.wallet('other'), w.wallet('cust')), (Money.of(50), Money.of(50)));
    });

    test('for an invitation do not break when the inviter has left', () async {
      w.db
        ..put(Col.users, w.user('cust').copyWith(referredBy: () => 'gone'))
        ..remove(Col.users, 'other');
      await w.orderAt(OrderStatus.delivered);
      expect(w.wallet('cust'), Money.of(50));
      expect(w.entries('gone', LedgerKind.wallet), isEmpty);
    });

    test('are nothing when the shop gives no rewards', () async {
      w
        ..setShop((s) => s.copyWith(referralReward: Money.zero, pointsPer100: 0))
        ..db.put(Col.users, w.user('cust').copyWith(referredBy: () => 'other'));
      await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 5}));
      expect(w.entries('cust', LedgerKind.wallet), isEmpty);
      expect(w.entries('cust', LedgerKind.points), isEmpty);
    });
  });

  test('pretend top-ups work in demo mode only, within limits', () async {
    final fault = await w.refuses('no-gateway', () => cust.addTestMoney(Money.of(100)));
    expect(fault.message, contains('ask at the pharmacy'));
    w = World(testMoney: true);
    cust = w.as('cust');
    for (final bad in [Money.zero, Money.of(-5), Money.of(0.99), Money.of(10000.01)]) {
      await w.refuses('bad-input', () => cust.addTestMoney(bad));
    }
    await cust.addTestMoney(Money.of(10000));
    expect(w.wallet('cust'), Money.of(10000));
  });
}
