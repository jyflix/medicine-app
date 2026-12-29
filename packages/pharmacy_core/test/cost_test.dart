import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// What the shop paid for its goods, and what they leave.
void main() {
  late World w;
  late Rpc shop;
  setUp(() {
    w = World()
      ..addProduct('soap', price: 60, mrp: 70, stock: 0)
      ..addProduct('cream', price: 105, mrp: 120, stock: 10);
    shop = w.as('shop1');
  });

  StockBatch batch(String no, int qty, [num? cost]) => StockBatch(
    batchNo: no,
    expiry: DateTime(2027, 12, 31),
    qty: qty,
    cost: cost == null ? null : Money.of(cost),
  );
  StockBatch row(String no, [String id = 'soap']) =>
      w.product(id).batches.singleWhere((b) => b.batchNo == no);
  List<Money?> costs(Order o) => [
    for (final l in o.lines)
      for (final b in l.batches) b.cost,
  ];

  group('the buying price', () {
    test('goes with every pack from the shelf to the customer and back', () async {
      await shop.addStock('soap', batch('N1', 2, 31.5));
      await shop.addStock('soap', batch('N2', 5).copyWith(expiry: DateTime(2028)));
      expect((row('N1').cost, row('N2').cost), (Money.of(31.5), null));

      final o = await w.orderAt(OrderStatus.packed, of: w.draft({'soap': 3}));
      expect(costs(o), [Money.of(31.5), null]);
      expect(w.product('soap').batches.map((b) => b.batchNo), isNot(contains('N1')));
      await shop.cancelOrder(o.id, 'Changed their mind');
      expect((row('N1').qty, row('N1').cost), (2, Money.of(31.5)), reason: 'It is known again');

      final sale = await shop.counterSale(
        items: const [CartItem(productId: 'soap', qty: 2)],
        method: PayMethod.cash,
      );
      await shop.refundOrder(
        sale.id,
        Money.of(60),
        'One too many',
        how: RefundWay.cash,
        items: const [CartItem(productId: 'soap', qty: 1)],
        restock: true,
      );
      expect((row('N1').qty, row('N1').cost), (1, Money.of(31.5)));
    });

    test('is the average when more of a batch comes for another price', () async {
      await shop.addStock('soap', batch('N1', 3, 30));
      await shop.addStock('soap', batch('N1', 1, 34));
      expect((row('N1').qty, row('N1').cost), (4, Money.of(31)));
      await shop.addStock('soap', batch('N1', 4));
      expect(row('N1').cost, Money.of(31), reason: 'Nobody said anything else');
      await shop.addStock('soap', batch('N2', 4));
      await shop.receiveStock([('soap', batch('N2', 4, 28))]);
      expect(row('N2').cost, Money.of(28), reason: 'The best there is');
    });

    test('of the last time is still known when the shelf is empty', () async {
      expect(w.product('soap').lastCost, isNull);
      await shop.receiveStock([('soap', batch('N1', 1, 30))]);
      await shop.addStock('soap', batch('N2', 1));
      expect(w.product('soap').lastCost, Money.of(30));
      await shop.adjustStock('soap', 'N1', 0, 'Broken');
      await shop.adjustStock('soap', 'N2', 0, 'Broken');
      await shop.saveProduct(w.product('soap').copyWith(name: 'Soap', lastCost: () => Money.of(1)));
      expect((w.product('soap').name, w.product('soap').lastCost), ('Soap', Money.of(30)));
      final added = await shop.saveProduct(
        w.product('soap').copyWith(id: '', name: 'Soap 2', batches: [batch('N1', 2, 29)]),
      );
      expect((added.lastCost, added.batches.single.cost), (Money.of(29), Money.of(29)));
    });

    test('has to make sense', () async {
      await w.refuses('bad-input', () => shop.addStock('soap', batch('N1', 1, -1)));
      await w.refuses('bad-input', () => shop.addStock('soap', batch('N1', 1, 10000001)));
      await shop.addStock('soap', batch('N1', 1, 0));
      expect(row('N1').cost, Money.zero, reason: 'The eleventh pack can be free');
    });

    test('is left out of records that do not know it', () {
      expect(batch('N1', 1).toJson().keys, isNot(contains('cost')));
      expect(w.product('para').toJson().keys, isNot(contains('lastCost')));
      final b = batch('N1', 1, 12.5);
      expect(StockBatch.fromJson(b.toJson()).cost, Money.of(12.5));
      final p = w.product('para').copyWith(lastCost: () => Money.of(12.5));
      expect(Product.fromJson(p.toJson()).lastCost, Money.of(12.5));
      final use = BatchUse(batchNo: 'N1', expiry: b.expiry, qty: 1, cost: b.cost);
      expect(BatchUse.fromJson(use.toJson()).cost, Money.of(12.5));
    });

    test('is for the shop and its admins only, whatever happens', () async {
      final w = World(testMoney: true), crowd = Crowd(w, 3);
      final priced = <String>{};
      for (var step = 0; step < 900; step++) {
        await crowd.step();
        if (step % 30 > 0) continue;
        for (final u in w.db.all(Col.users)) {
          final seen = jsonEncode(w.engine.snapshot((id: u.id, role: u.role)).toJson());
          final isTold = seen.contains('"cost"') || seen.contains('"lastCost"');
          if (isTold) priced.add(u.id);
          final may = u.role == Role.shopkeeper || u.role == Role.admin;
          expect(isTold && !may, isFalse, reason: '${u.id} at step $step');
        }
      }
      expect(priced, containsAll(['shop1', 'boss']));
      final all = [for (final o in w.db.all(Col.orders)) ...costs(o)];
      expect(all.nonNulls, isNotEmpty);
    });
  });

  group('a wrong buying price', () {
    List<String> audit() => [
      for (final a in w.db.all(Col.audit))
        if (a.action == 'Corrected what a pack cost') a.details,
    ];
    Map<String, String> phone(String id) {
      final seen = Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role)));
      return {for (final o in seen.all(Col.orders)) o.id: jsonEncode(o.toJson())};
    }

    test('is put right on the shelf and on what was sold for it', () async {
      await shop.addStock('soap', batch('N1', 9, 300));
      await shop.addStock('cream', batch('N1', 5, 300));
      final done = await w.orderAt(OrderStatus.delivered, of: w.draft({'soap': 2, 'cream': 1}));
      final open = await w.orderAt(OrderStatus.accepted, of: w.draft({'soap': 1}));
      final before = {
        for (final id in ['cust', 'ride1']) id: phone(id),
      };
      w.time = w.time.add(const Duration(hours: 1));

      await shop.setCost('soap', ' n1', Money.of(30));
      expect((row('N1').cost, row('N1').qty), (Money.of(30), 6));
      expect((w.product('soap').lastCost, row('N1', 'cream').cost), (Money.of(30), Money.of(300)));
      expect(costs(w.order(open.id)), [Money.of(30)]);
      final line = w.order(done.id).lineOf('soap')!;
      expect([for (final b in line.batches) b.cost], [Money.of(30)]);
      expect(audit(), ['soap, batch N1: ₹300 to ₹30']);
      // Nothing happened to the orders, and nobody else sees a difference.
      expect(w.order(done.id).updatedAt, done.updatedAt);
      for (final id in ['cust', 'ride1']) {
        expect(phone(id), before[id], reason: id);
      }

      // The answer got lost, or a colleague was at it too.
      await shop.setCost('soap', 'N1', Money.of(30));
      await w.as('boss').setCost('soap', 'N1', Money.of(30));
      expect(audit(), hasLength(1));
    });

    test('is only put right where it stands', () async {
      await shop.addStock('soap', batch('N1', 3, 30));
      final early = await w.orderAt(OrderStatus.packed, of: w.draft({'soap': 1}));
      await shop.addStock('soap', batch('N1', 2, 340));
      expect((row('N1').cost, w.product('soap').lastCost), (Money.of(185), Money.of(340)));
      final late = await w.orderAt(OrderStatus.packed, of: w.draft({'soap': 1}));
      await shop.setCost('soap', 'N1', Money.of(32));
      expect((costs(w.order(early.id)), costs(w.order(late.id))).toString(), '([₹30], [₹32])');
      expect(w.product('soap').lastCost, Money.of(32), reason: 'It came from this batch');

      await shop.addStock('soap', batch('N2', 2, 28));
      await shop.setCost('soap', 'N1', Money.of(33));
      expect(w.product('soap').lastCost, Money.of(28), reason: 'That is the newer batch');
    });

    test('can be written down later, or taken away', () async {
      await shop.addStock('soap', batch('N1', 2));
      final sale = await shop.counterSale(
        items: const [CartItem(productId: 'soap', qty: 1)],
        method: PayMethod.cash,
      );
      expect(earnedOn([w.order(sale.id)]).known, 0);
      await shop.setCost('soap', 'N1', Money.of(30));
      expect(earnedOn([w.order(sale.id)]).known, 1);
      expect(w.product('soap').lastCost, Money.of(30));
      await shop.setCost('soap', 'N1', null);
      expect((row('N1').cost, w.product('soap').lastCost), (null, null));
      expect(earnedOn([w.order(sale.id)]).known, 0);
      expect(audit(), ['soap, batch N1: unknown to ₹30', 'soap, batch N1: ₹30 to unknown']);
    });

    test('is put right when the batch is sold out, too', () async {
      await shop.addStock('soap', batch('N1', 1, 300));
      final o = await w.orderAt(OrderStatus.packed, of: w.draft({'soap': 1}));
      expect(w.product('soap').batches.where((b) => b.batchNo == 'N1'), isEmpty);
      await shop.setCost('soap', 'N1', Money.of(30));
      expect(
        (costs(w.order(o.id)).single, w.product('soap').lastCost),
        (Money.of(30), Money.of(30)),
      );
      await shop.cancelOrder(o.id, 'Changed their mind');
      expect(row('N1').cost, Money.of(30));
    });

    test('has to be one, of a batch that was here', () async {
      await w.refuses('bad-input', () => shop.setCost('para', 'B1', Money(-1)));
      await w.refuses('bad-input', () => shop.setCost('para', 'B1', Money(1000000001)));
      await w.refuses('not-found', () => shop.setCost('para', 'B7', Money.of(1)));
      await w.refuses('not-found', () => shop.setCost('para', 'B' * 41, Money.of(1)));
      await w.refuses('not-found', () => shop.setCost('made-up', 'B1', Money.of(1)));
      for (final id in ['cust', 'ride1', 'help']) {
        await w.refuses('denied', () => w.as(id).setCost('para', 'B1', Money.of(1)));
      }
    });
  });

  group('what is earned on goods', () {
    Future<Order> sell(Map<String, int> packs) => shop.counterSale(
      items: [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value)],
      method: PayMethod.cash,
    );
    Earned earned() => earnedOn(w.db.all(Col.orders));

    test('is known for orders with a buying price for every pack', () async {
      w.db.put(
        Col.products,
        w.product('soap').copyWith(gstPercent: 5, batches: [batch('N1', 20, 40)]),
      );
      expect(earned(), (sales: Money.zero, cost: Money.zero, known: 0, orders: 0));
      await sell({'soap': 1});
      // ₹60 with 5% tax inside is ₹57.14 without.
      expect(earned(), (sales: Money.of(57.14), cost: Money.of(40), known: 1, orders: 1));
      await sell({'soap': 1, 'cream': 1});
      expect(earned(), (sales: Money.of(57.14), cost: Money.of(40), known: 1, orders: 2));
      final wrong = await sell({'soap': 3});
      expect((earned().known, earned().cost), (2, Money.of(160)));
      await shop.cancelOrder(wrong.id, 'Rung up wrongly');
      expect(earned(), (sales: Money.of(57.14), cost: Money.of(40), known: 1, orders: 2));
      await w.orderAt(OrderStatus.arrived, of: w.draft({'soap': 1}));
      expect(earned().orders, 2, reason: 'Not handed over yet');
    });

    test('goes down with a refund, and with what a coupon takes off', () async {
      await shop.addStock('soap', batch('N1', 20, 40));
      w.db.put(Col.products, w.product('soap').copyWith(gstPercent: 0));
      final sale = await sell({'soap': 4});
      expect(earned(), (sales: Money.of(240), cost: Money.of(160), known: 1, orders: 1));
      // Thrown away: it cost the shop its price.
      await shop.refundOrder(sale.id, Money.of(60), 'Broken', how: RefundWay.cash);
      expect(earned(), (sales: Money.of(180), cost: Money.of(160), known: 1, orders: 1));
      // Sealed, so somebody else can have it.
      await shop.refundOrder(
        sale.id,
        Money.of(60),
        'One too many',
        how: RefundWay.cash,
        items: const [CartItem(productId: 'soap', qty: 1)],
        restock: true,
      );
      expect(earned(), (sales: Money.of(120), cost: Money.of(120), known: 1, orders: 1));

      w.addCoupon('F50', CouponKind.flat, value: 5000);
      await w.orderAt(OrderStatus.delivered, of: w.draft({'soap': 5}, coupon: 'F50'));
      expect(earned(), (sales: Money.of(370), cost: Money.of(320), known: 2, orders: 2));
    });

    test('is said for one pack before it is on the shelf', () {
      String words(num price, num cost, [int gst = 5]) =>
          leftWords(Money.of(price), cost: Money.of(cost), gstPercent: gst);
      expect(words(105, 78), 'Profit ₹22 per pack, 22%');
      expect(words(60, 48, 0), 'Profit ₹12 per pack, 20%');
      expect(words(60, 60, 0), 'No profit');
      expect(words(60, 60), 'Loss ₹2.86 per pack');
      expect(words(60, 0, 0), 'Profit ₹60 per pack, 100%');
      final left = leftOf(Money.of(60), cost: Money.of(60), gstPercent: 5);
      expect(left, Money.of(-2.86));
    });
  });
}
