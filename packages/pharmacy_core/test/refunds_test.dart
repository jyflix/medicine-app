import 'dart:convert';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Money that goes back: how much, how, for what, and who hears of it.
void main() {
  late World w;
  late Rpc boss, help, shop, cust;
  void reset() {
    w = World();
    boss = w.as('boss');
    help = w.as('help');
    shop = w.as('shop1');
    cust = w.as('cust');
  }

  setUp(reset);

  List<String> audit() => [for (final a in w.db.all(Col.audit)) '${a.action}: ${a.details}'];
  Notice news(String userId) => w.notices(userId).last;

  Future<Order> delivered([Map<String, int> items = const {'para': 2}]) =>
      w.orderAt(OrderStatus.delivered, of: w.draft(items));
  Future<Order> sold([
    Map<String, int> items = const {'para': 2},
    PayMethod method = PayMethod.cash,
  ]) => shop.counterSale(
    items: [
      for (final MapEntry(key: id, value: qty) in items.entries) CartItem(productId: id, qty: qty),
    ],
    method: method,
    rxChecked: true,
  );
  List<CartItem> packs(String id, int qty) => [CartItem(productId: id, qty: qty)];
  Map<String, int> shelf(String id) => {for (final b in w.product(id).batches) b.batchNo: b.qty};

  group('a refund to the wallet', () {
    /// What the customer is out of pocket for one order, at the door and from the wallet.
    Money paid(Order o) {
      final door = o.status == OrderStatus.delivered ? o.bill.payable : Money.zero;
      final wallet = w.db
          .all(Col.ledger)
          .where((e) => e.orderId == o.id && e.userId == 'cust' && e.kind == LedgerKind.wallet)
          .fold(0, (t, e) => t + e.amount);
      return door - Money(wallet);
    }

    test('can come in parts but never adds up to more than was paid', () async {
      final o = await cust.placeOrder(w.draft({'para': 2}));
      final total = o.bill.total;
      await w.refuses('wrong-step', () => help.refundOrder(o.id, Money.of(10), 'Late'));
      await w.advance(o.id, OrderStatus.delivered);
      await help.refundOrder(o.id, Money.of(10), ' Torn strip ');
      expect((w.order(o.id).refunded, w.order(o.id).payStatus), (Money.of(10), PayStatus.paid));
      expect(
        (news('cust').title, news('cust').body, news('cust').route),
        ('₹10 refunded for ${o.number}', 'Torn strip', Paths.customerWallet),
      );
      expect(audit().last, 'Refunded an order: ₹10 on ${o.number}. Torn strip');

      final rest = total - Money.of(10);
      await w.refuses('bad-input', () => boss.refundOrder(o.id, rest + const Money(1), 'More'));
      await w.refuses('bad-input', () => boss.refundOrder(o.id, Money.zero, 'More'));
      await w.refuses('bad-input', () => boss.refundOrder(o.id, Money.of(-5), 'More'));
      await w.refuses('bad-input', () => boss.refundOrder(o.id, Money.of(5), ' '));
      w.time = w.time.add(const Duration(days: 1));
      await boss.refundOrder(o.id, rest, 'All of it');
      final done = w.order(o.id);
      expect(
        (done.refunded, done.payStatus, done.refundLeft),
        (total, PayStatus.refunded, Money.zero),
      );
      expect(
        [for (final r in done.refunds) (r.at, r.amount, r.how, r.reason, r.byUserId, r.byName)],
        [
          (
            w.time.subtract(const Duration(days: 1)),
            Money.of(10),
            RefundWay.wallet,
            'Torn strip',
            'help',
            'Person help',
          ),
          (w.time, rest, RefundWay.wallet, 'All of it', 'boss', 'Person boss'),
        ],
      );
      expect(w.wallet('cust'), total);
      expect(paid(done), Money.zero);
      final fault = await w.refuses(
        'bad-input',
        () => boss.refundOrder(o.id, const Money(1), 'More'),
      );
      expect(fault.message, contains('in full'));
    });

    test('takes back the points that were earned and returns those used', () async {
      await boss.saveSettings(w.db.shop.copyWith(pointsPer100: 5));
      final first = await cust.placeOrder(w.draft({'para': 10}));
      await w.advance(first.id, OrderStatus.delivered);
      expect(w.points('cust'), 20);
      final second = await cust.placeOrder(w.draft({'para': 5}, points: 15));
      expect(second.bill.pointsUsed, 15);
      await w.advance(second.id, OrderStatus.delivered);
      expect(w.points('cust'), 10, reason: '20 - 15 + 5');
      await help.refundOrder(second.id, second.bill.total - Money.of(1), 'Most of it');
      expect(w.points('cust'), 10, reason: 'they kept something');
      expect(w.order(second.id).refundPoints, 15);
      await help.refundOrder(second.id, Money.of(1), 'The rest');
      expect(w.points('cust'), 20);
      expect([for (final r in w.order(second.id).refunds) r.points], [0, 15]);
    });

    test('never leaves someone with fewer than no points', () async {
      await boss.saveSettings(w.db.shop.copyWith(pointsPer100: 5));
      final first = await cust.placeOrder(w.draft({'para': 10}));
      await w.advance(first.id, OrderStatus.delivered);
      await cust.placeOrder(w.draft({'para': 5}, points: 18));
      expect(w.points('cust'), 2);
      await help.refundOrder(first.id, first.bill.total, 'Wrong medicine');
      expect(w.points('cust'), 0);
    });

    test('adds up however an order was paid, changed and refunded', () async {
      final random = Random(5);
      for (var round = 0; round < 60; round++) {
        reset();
        for (var i = 0; i < 4; i++) {
          w.addProduct('p$i', price: 7 + random.nextInt(9000) / 100, mrp: 200, stock: 50);
        }
        await help.creditWallet('cust', Money(1 + random.nextInt(60000)), 'Hello');
        final start = w.wallet('cust');
        final o = await cust.placeOrder(
          w.draft(
            {for (var i = 0; i < 4; i++) 'p$i': 1 + random.nextInt(3)},
            pay: random.nextBool() ? PayMethod.cash : PayMethod.upi,
            useWallet: random.nextBool(),
            tip: Money.of(random.nextInt(3) * 10),
          ),
        );
        await w.advance(o.id, OrderStatus.accepted);
        final drops = random.nextInt(4);
        for (var i = 0; i < drops; i++) {
          await shop.dropLine(o.id, 'p$i');
        }
        await w.advance(o.id, OrderStatus.delivered);
        final bill = w.order(o.id).bill;
        expect(paid(w.order(o.id)), bill.total, reason: 'round $round');

        var left = bill.total;
        while (left.isPositive) {
          final part = random.nextInt(3) == 0 ? left : Money(1 + random.nextInt(left.minor));
          await help.refundOrder(o.id, part, 'Part');
          left -= part;
          expect(paid(w.order(o.id)), left, reason: 'round $round');
          expect(w.order(o.id).payStatus, left.isZero ? PayStatus.refunded : PayStatus.paid);
          await w.refuses(
            'bad-input',
            () => help.refundOrder(o.id, left + const Money(1), 'Too much'),
          );
        }
        expect(w.wallet('cust'), start + bill.payable, reason: 'round $round');
      }
    });
  });

  group('how it goes back', () {
    test('depends on the order and on who gives it', () async {
      const wallet = RefundWay.wallet, cash = RefundWay.cash, upi = RefundWay.upi;
      List<List<RefundWay>> ways(Order o) => [
        for (final role in [Role.shopkeeper, Role.support, Role.admin, Role.customer, Role.rider])
          w.order(o.id).refundWays(role),
      ];

      final o = await cust.placeOrder(w.draft({'para': 1}, pay: PayMethod.card));
      expect(ways(o), everyElement(isEmpty), reason: 'nobody has it yet');
      await w.advance(o.id, OrderStatus.delivered);
      const all = [wallet, RefundWay.card, cash, upi];
      expect(ways(o), [<RefundWay>[], all, all, <RefundWay>[], <RefundWay>[]]);

      final sale = await sold(const {'para': 1}, PayMethod.upi);
      expect(ways(sale), [
        [upi, cash],
        <RefundWay>[],
        [upi, cash],
        <RefundWay>[],
        <RefundWay>[],
      ]);

      await cust.deleteAccount('secret1');
      expect(ways(o)[2], [RefundWay.card, cash, upi], reason: 'the wallet is gone');
      await boss.refundOrder(o.id, w.order(o.id).refundLeft, 'Broken', how: cash);
      expect(ways(o), everyElement(isEmpty), reason: 'nothing is left');
    });

    test('by hand leaves the wallet alone, and says so', () async {
      final o = await delivered();
      await help.refundOrder(o.id, Money.of(40), 'One was torn', how: RefundWay.cash);
      expect(w.wallet('cust'), Money.zero);
      final n = news('cust');
      expect(
        (n.kind, n.title, n.body, n.route),
        (
          NoticeKind.wallet,
          '₹40 refunded in cash for ${o.number}',
          'One was torn',
          Paths.customerOrder(o.id),
        ),
      );
      final told = news('shop1');
      expect(
        (told.title, told.body, told.route),
        (
          'Person refunded ${o.number}',
          '₹40 went back in cash. One was torn',
          Paths.shopOrder(o.id),
        ),
        reason: 'the drawer is short of it',
      );
      expect(audit().last, 'Refunded an order: ₹40 in cash on ${o.number}. One was torn');

      final before = w.notices('shop1').length;
      await help.refundOrder(o.id, Money.of(40), 'So was the other', how: RefundWay.upi);
      expect(news('cust').title, '₹40 refunded by UPI for ${o.number}');
      expect(w.notices('shop1'), hasLength(before), reason: 'the drawer has nothing to do with it');
      expect(w.order(o.id).refunded, Money.of(80));
    });

    test('is refused in words that help', () async {
      final o = await delivered(), sale = await sold();
      Future<String> why(String code, Rpc by, Order o, RefundWay how) async => (await w.refuses(
        code,
        () => by.refundOrder(o.id, Money.of(10), 'Late', how: how),
      )).message;
      expect(
        await why('wrong-step', shop, o, RefundWay.cash),
        'Only support and admins can refund ${o.number}. Ask one of them.',
      );
      expect(
        await why('bad-input', shop, sale, RefundWay.wallet),
        'There is no account behind ${sale.number}. Give it back in cash or by UPI.',
      );
      expect(
        await why('bad-input', help, o, RefundWay.card),
        '${o.number} was not paid by card. Give it back in cash or by UPI.',
      );
      await why('not-found', help, sale, RefundWay.cash);

      final cancelled = await w.orderAt(OrderStatus.placed);
      await cust.cancelOrder(cancelled.id, 'Changed my mind');
      await why('wrong-step', help, cancelled, RefundWay.wallet);
      await w.refuses('not-found', () => help.refundOrder('made-up', Money.of(1), 'Late'));
      await w.refuses('denied', () => cust.refundOrder(o.id, Money.of(1), 'Late'));
      await cust.deleteAccount('secret1');
      expect(
        await why('bad-input', help, o, RefundWay.wallet),
        'There is no account behind ${o.number}. Give it back in cash or by UPI.',
      );
    });

    test('is points alone when they paid for everything', () async {
      w.setShop(
        (s) => s.copyWith(deliveryFee: Money.zero, pointValue: Money.of(1), pointsPer100: 0),
      );
      w
        ..addCoupon('FREE', CouponKind.percent, value: 80)
        ..give('cust', LedgerKind.points, 100);
      final o = await cust.placeOrder(w.draft({'para': 1}, coupon: 'FREE', points: 100));
      expect(o.bill.pointsUsed, 1, reason: 'a fifth of what the coupon leaves');
      final free = o.bill.copyWith(pointsUsed: 8, pointsOff: Money.of(8), total: Money.zero);
      w.db.put(Col.orders, w.order(o.id).copyWith(bill: free));
      await w.advance(o.id, OrderStatus.delivered);
      expect(w.order(o.id).refundWays(Role.admin), [RefundWay.wallet]);
      final fault = await w.refuses(
        'bad-input',
        () => help.refundOrder(o.id, Money.zero, 'Broken', how: RefundWay.cash),
      );
      expect(fault.message, 'Points paid for all of ${o.number}, so only points go back.');
      await help.refundOrder(o.id, Money.zero, 'Broken');
      expect(news('cust').title, '8 points refunded for ${o.number}');
      final refund = w.order(o.id).refunds.single;
      expect((refund.amount, refund.points), (Money.zero, 8));
    });
  });

  group('a sale over the counter', () {
    test('can be refunded pack by pack, long after it was made', () async {
      final sale = await sold(const {'para': 3});
      expect(
        [shelf('para'), w.product('para').sold],
        [
          {'B1': 17},
          3,
        ],
      );
      w.time = w.time.add(const Duration(days: 200));
      Future<void> bring(int qty, {bool restock = true, RefundWay how = RefundWay.cash}) {
        final o = w.order(sale.id), items = packs('para', qty);
        return shop.refundOrder(
          sale.id,
          refundFor(o, items, shop: w.db.shop),
          'Wrong size',
          how: how,
          items: items,
          restock: restock,
        );
      }

      await bring(1);
      var o = w.order(sale.id);
      expect((o.refunded, o.packsLeft(o.lines.single)), (Money.of(40), 2));
      expect(
        [shelf('para'), w.product('para').sold],
        [
          {'B1': 18},
          2,
        ],
      );
      expect(o.lines.single.batches.single.back, 1);
      expect(
        audit().last,
        'Refunded an order: ₹40 in cash on ${o.number}. Back on the shelf: 1 × para. Wrong size',
      );
      final told = news('boss');
      expect(
        (told.title, told.body, told.route),
        (
          'Person refunded ${o.number}',
          '₹40 went back in cash. Wrong size',
          Paths.adminOrder(o.id),
        ),
      );
      expect(w.db.all(Col.ledger), isEmpty, reason: 'nobody has a wallet here');

      final fault = await w.refuses(
        'too-many',
        () => shop.refundOrder(
          sale.id,
          Money.of(1),
          'More',
          how: RefundWay.cash,
          items: packs('para', 3),
        ),
      );
      expect(fault.message, 'Only 2 of para can still go back.');

      // The second one was opened, so it is thrown away.
      await bring(1, restock: false, how: RefundWay.upi);
      await bring(1);
      o = w.order(sale.id);
      expect([o.payStatus, o.refunded, o.itemsLeft], [PayStatus.refunded, Money.of(120), isEmpty]);
      expect(
        [shelf('para'), w.product('para').sold],
        [
          {'B1': 19},
          1,
        ],
      );
      expect(
        [for (final r in o.refunds) (r.how, r.items.single.qty, r.restocked)],
        [(RefundWay.cash, 1, true), (RefundWay.upi, 1, false), (RefundWay.cash, 1, true)],
      );
    });

    test('that nobody wants any more comes back with the cash and the packs', () async {
      w.addProduct('soap', price: 60, mrp: 70, stock: 5);
      final sale = await sold(const {'para': 2, 'soap': 1});
      await shop.refundOrder(
        sale.id,
        Money.of(40),
        'Torn',
        how: RefundWay.cash,
        items: packs('para', 1),
      );
      await shop.cancelOrder(sale.id, 'Rung up for the wrong person');
      final o = w.order(sale.id);
      expect(
        (o.status, o.payStatus, o.refunded),
        (OrderStatus.cancelled, PayStatus.refunded, o.bill.total),
      );
      final last = o.refunds.last;
      expect((last.amount, last.how, last.restocked), (Money.of(100), RefundWay.cash, true));
      expect([for (final i in last.items) (i.productId, i.qty)], [('para', 1), ('soap', 1)]);
      expect(
        [shelf('para'), shelf('soap')],
        [
          {'B1': 19},
          {'B1': 5},
        ],
        reason: 'one was torn',
      );
      expect(news('boss').body, '₹100 went back in cash. Rung up for the wrong person');

      final gone = await sold(const {'para': 1}, PayMethod.card);
      await shop.refundOrder(gone.id, Money.of(40), 'Torn', how: RefundWay.card);
      final fault = await w.refuses('wrong-step', () => shop.cancelOrder(gone.id, 'Oops'));
      expect(fault.message, '${gone.number} is already refunded in full.');
    });

    test('of a recalled batch can be made good', () async {
      final sale = await sold();
      w.time = w.time.add(const Duration(days: 40));
      await shop.recallBatch('para', 'B1', 'Wrong label');
      expect((await shop.whoGotBatch('para', 'B1')).single.qty, 2);
      Future<void> bring() => shop.refundOrder(
        sale.id,
        Money.of(40),
        'Recalled',
        how: RefundWay.upi,
        items: packs('para', 1),
        restock: true,
      );
      await bring();
      expect(shelf('para'), {'B1': 19}, reason: 'to be sent back to the maker');
      expect(w.product('para').stockOn(w.time), 0, reason: 'and never sold');
      expect((await shop.whoGotBatch('para', 'B1')).single.qty, 1);
      await bring();
      expect(await shop.whoGotBatch('para', 'B1'), isEmpty);
      expect(w.order(sale.id).hasRecalled, isFalse, reason: 'they have none of it any more');
    });
  });

  group('packs that go back on the shelf', () {
    test('go back into the batches they came from, recalled ones first', () async {
      await shop.addStock('para', StockBatch(batchNo: 'B0', expiry: DateTime(2026, 12), qty: 1));
      final sale = await sold(const {'para': 4});
      expect(
        {for (final b in w.order(sale.id).lines.single.batches) b.batchNo: b.qty},
        {'B0': 1, 'B1': 3},
      );
      expect(shelf('para'), {'B1': 17});
      Future<void> bring(int qty) => shop.refundOrder(
        sale.id,
        Money.of(1),
        'Not needed',
        how: RefundWay.cash,
        items: packs('para', qty),
        restock: true,
      );
      await bring(1);
      expect(shelf('para'), {'B1': 17, 'B0': 1}, reason: 'the one that runs out first');
      await shop.recallBatch('para', 'B1', 'Wrong label');
      await bring(2);
      expect(shelf('para'), {'B1': 19, 'B0': 1});
      await bring(1);
      expect(shelf('para'), {'B1': 20, 'B0': 1});
      expect(w.product('para').sold, 0);
    });

    test('have to be named', () async {
      final sale = await sold();
      final fault = await w.refuses(
        'bad-input',
        () => shop.refundOrder(sale.id, Money.of(40), 'Torn', how: RefundWay.cash, restock: true),
      );
      expect(fault.message, 'Choose the packs that go back on the shelf.');
      await w.refuses(
        'not-found',
        () => shop.refundOrder(
          sale.id,
          Money.of(40),
          'Torn',
          how: RefundWay.cash,
          items: packs('amox', 1),
        ),
      );
    });

    test('are never those that were delivered', () async {
      final o = await delivered();
      for (final by in [help, boss]) {
        final fault = await w.refuses(
          'bad-input',
          () => by.refundOrder(
            o.id,
            Money.of(40),
            'Not needed',
            items: packs('para', 1),
            restock: true,
          ),
        );
        expect(fault.message, 'What was delivered cannot be sold again.');
      }
      await help.refundOrder(o.id, Money.of(40), 'Not needed', items: packs('para', 1));
      expect(shelf('para'), {'B1': 18});
    });

    test('may be of something that is not sold any more', () async {
      final sale = await sold();
      w.db.remove(Col.products, 'para');
      await shop.refundOrder(
        sale.id,
        Money.of(80),
        'Not needed',
        how: RefundWay.cash,
        items: packs('para', 2),
        restock: true,
      );
      expect(w.order(sale.id).payStatus, PayStatus.refunded);
    });
  });

  group('what some packs come to', () {
    test('is what was paid for them, in whole rupees', () async {
      w.addProduct('zinc', price: 10.4, mrp: 12, stock: 9);
      final sale = await sold(const {'zinc': 3});
      expect(sale.bill.total, Money.of(31));
      Money next(int qty) => refundFor(w.order(sale.id), packs('zinc', qty), shop: w.db.shop);
      expect([next(1), next(2), next(3)], [Money.of(10), Money.of(21), Money.of(31)]);
      final given = <Money>[];
      for (var i = 0; i < 3; i++) {
        given.add(next(1));
        await shop.refundOrder(
          sale.id,
          given.last,
          'Not needed',
          how: RefundWay.cash,
          items: packs('zinc', 1),
        );
      }
      expect(given, [Money.of(10), Money.of(11), Money.of(10)]);
      expect(w.order(sale.id).payStatus, PayStatus.refunded);
      expect(next(1), Money.zero, reason: 'nothing is left');
    });

    test('adds up to the goods, whatever goes back first', () async {
      final random = Random(3);
      for (var round = 0; round < 80; round++) {
        reset();
        for (var i = 0; i < 4; i++) {
          w.addProduct('p$i', price: (100 + random.nextInt(9000)) / 100, mrp: 200, stock: 50);
        }
        w
          ..setShop((s) => s.copyWith(wholeBills: random.nextInt(4) > 0, pointValue: Money.of(0.5)))
          ..addCoupon('P15', CouponKind.percent, value: 15)
          ..give('cust', LedgerKind.points, 200);
        final placed = await w.orderAt(
          OrderStatus.delivered,
          of: w.draft(
            {for (var i = 0; i < 4; i++) 'p$i': 1 + random.nextInt(3)},
            coupon: random.nextBool() ? 'P15' : null,
            points: random.nextBool() ? 40 : 0,
            tip: Money.of(random.nextInt(2) * 10),
          ),
        );
        final bill = placed.bill;
        var goods = bill.subtotal - bill.couponOff - bill.pointsOff;
        if (w.db.shop.wholeBills) goods = goods.round();
        while (w.order(placed.id).itemsLeft.isNotEmpty) {
          final o = w.order(placed.id), some = o.itemsLeft..shuffle(random);
          final items = [
            for (final i in some.take(1 + random.nextInt(some.length)))
              i.copyWith(qty: 1 + random.nextInt(i.qty)),
          ];
          final sum = refundFor(o, items, shop: w.db.shop);
          if (w.db.shop.wholeBills) expect(sum, sum.round(), reason: 'round $round');
          await boss.refundOrder(o.id, sum, 'Not needed', items: items);
        }
        expect(w.order(placed.id).refunded, goods, reason: 'round $round');
      }
    });

    test('is never more than is left', () async {
      final o = await delivered();
      await help.refundOrder(o.id, o.bill.total - Money.of(5), 'Two hours late');
      expect(refundFor(w.order(o.id), packs('para', 1), shop: w.db.shop), Money.of(5));
    });
  });

  test('whatever goes back is written down', () async {
    w.give('cust', LedgerKind.wallet, 10000);
    w.give('cust', LedgerKind.points, 100);
    w.setShop((s) => s.copyWith(pointValue: Money.of(1)));
    final early = await cust.placeOrder(w.draft({'para': 1}, useWallet: true, points: 5));
    await cust.cancelOrder(early.id, 'Changed my mind');
    final lost = await w.orderAt(OrderStatus.returned, of: w.draft({'para': 1}, useWallet: true));
    final unpaid = await cust.placeOrder(w.draft({'para': 1}, points: 5));
    await shop.cancelOrder(unpaid.id, 'We ran out');
    final nothing = await cust.placeOrder(w.draft({'para': 1}));
    await cust.cancelOrder(nothing.id, 'Changed my mind');
    final sale = await sold(const {'para': 1}, PayMethod.upi);
    await shop.cancelOrder(sale.id, 'Rung up twice');

    List<Object> told(Order o) => [
      for (final r in w.order(o.id).refunds) (r.amount, r.points, r.how, r.reason, r.byUserId),
    ];
    expect(told(early), [(early.bill.total, 5, RefundWay.wallet, 'Changed my mind', 'cust')]);
    expect(told(lost), [(lost.bill.total, 0, RefundWay.wallet, 'Nobody was home', 'ride1')]);
    expect(told(unpaid), [(Money.zero, 5, RefundWay.wallet, 'We ran out', 'shop1')]);
    expect(told(nothing), isEmpty);
    expect(told(sale), [(Money.of(40), 0, RefundWay.upi, 'Rung up twice', 'shop1')]);
  });

  test('orders from before this was written down count as one refund', () async {
    final o = await delivered();
    await help.refundOrder(o.id, Money.of(10), 'Late');
    await help.refundOrder(o.id, Money.of(20), 'Very late');
    final sale = await sold(const {'para': 1}, PayMethod.card);
    await shop.cancelOrder(sale.id, 'Rung up twice');
    Order old(Order o) =>
        Order.fromJson(asJson(jsonDecode(jsonEncode(w.order(o.id).toJson()..remove('refunds')))));
    final loaded = old(o), undone = old(sale);
    expect(
      [for (final r in loaded.refunds) (r.at, r.amount, r.how, r.reason, r.byName)],
      [(w.time, Money.of(30), RefundWay.wallet, '', '')],
    );
    expect(undone.refunds.single.how, RefundWay.card);
    expect(old(await delivered()).refunds, isEmpty);

    w.db.put(Col.orders, loaded);
    await help.refundOrder(o.id, Money.of(5), 'Still late');
    final next = w.order(o.id);
    expect((next.refunded, next.refunds.length), (Money.of(35), 2));
  });

  test('customers see how much, how and why, but not who', () async {
    final o = await delivered();
    await help.refundOrder(o.id, Money.of(40), 'Torn', how: RefundWay.upi, items: packs('para', 1));
    final row = w.order(o.id);
    Refund? seen(String userId) {
      final role = w.user(userId).role;
      final view = viewOf((id: userId, role: role), Col.orders, row)! as Order;
      expect(view.refunded, role == Role.rider ? Money.zero : Money.of(40), reason: userId);
      return view.refunds.firstOrNull;
    }

    final theirs = seen('cust')!;
    expect(
      (theirs.at, theirs.amount, theirs.how, theirs.reason, theirs.items.single.qty),
      (w.time, Money.of(40), RefundWay.upi, 'Torn', 1),
    );
    expect((theirs.byUserId, theirs.byName), ('', ''));
    for (final id in ['shop1', 'boss', 'help']) {
      expect((seen(id)!.byUserId, seen(id)!.byName), ('help', 'Person help'), reason: id);
    }
    expect(seen('ride1'), isNull, reason: 'the amount would tell what was in the bag');
  });

  test('forget whoever left', () async {
    final o = await delivered();
    await w.as('help').updateProfile(name: 'Meera Nair');
    await help.refundOrder(o.id, Money.of(10), 'Meera Nair spoke to Cust');
    final mine = await cust.placeOrder(w.draft({'para': 1}, points: 0));
    w.give('cust', LedgerKind.wallet, 10000);
    await cust.cancelOrder(mine.id, 'Cust changed her mind');
    await help.deleteAccount('secret1');
    var refund = w.order(o.id).refunds.single;
    expect((refund.byName, refund.amount), ('Former team member', Money.of(10)));
    expect(refund.reason, isNot(contains('Meera')));
    await cust.deleteAccount('secret1');
    refund = w.order(o.id).refunds.single;
    expect((refund.reason, refund.amount, refund.how), ('', Money.of(10), RefundWay.wallet));
  });

  test('older orders come along when money went back for them in that time', () async {
    final o = await delivered(), other = await delivered(const {'para': 1});
    final then = w.time;
    w.time = w.time.add(const Duration(days: 45));
    await help.refundOrder(o.id, Money.of(10), 'Expired too soon');
    final to = w.time.add(const Duration(minutes: 1)), from = to.subtract(const Duration(days: 30));
    expect(await boss.pastOrders(from: from, to: to), isEmpty);
    final found = await boss.pastOrders(from: from, to: to, refunds: true);
    expect([for (final o in found) o.number], [o.number]);
    final before = await boss.pastOrders(
      from: then.subtract(const Duration(days: 1)),
      to: then.add(const Duration(days: 1)),
      refunds: true,
    );
    expect([for (final o in before) o.number], [o.number, other.number]);
  });
}
