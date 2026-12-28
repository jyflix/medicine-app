import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late World w;
  late Rpc cust, shop;
  setUp(() {
    w = World();
    cust = w.as('cust');
    shop = w.as('shop1');
  });

  StockBatch batch(String no, DateTime expiry, int qty) =>
      StockBatch(batchNo: no, expiry: expiry, qty: qty);
  void stock(List<StockBatch> batches, {int lowAt = 3}) =>
      w.db.put(Col.products, w.product('para').copyWith(batches: batches, lowAt: lowAt));

  /// What is on the shelf, by batch number.
  Map<String, int> shelf([String id = 'para']) => {
    for (final b in w.product(id).batches) b.batchNo: b.qty,
  };
  List<String> taken(Order o) => [
    for (final b in w.order(o.id).lines.first.batches) '${b.qty} ${b.batchNo}',
  ];
  int lowNotices() => w.notices('shop1').where((n) => n.kind == NoticeKind.stock).length;

  group('selling', () {
    test('takes the batch that expires first, then the next', () async {
      stock([
        batch('LATE', DateTime(2028), 5),
        batch('SOON', DateTime(2026, 8), 3),
        batch('MID', DateTime(2027), 4),
      ]);
      final o = await cust.placeOrder(w.draft({'para': 5}));
      expect(taken(o), ['3 SOON', '2 MID']);
      expect(shelf(), {'MID': 2, 'LATE': 5});
      expect(w.order(o.id).lines.single.batches.first.expiry, DateTime(2026, 8));
    });

    test('never touches an expired batch', () async {
      stock([batch('OLD', DateTime(2026, 6, 14), 9), batch('TODAY', DateTime(2026, 6, 15), 2)]);
      await w.refuses('out-of-stock', () => cust.placeOrder(w.draft({'para': 3})));
      final o = await cust.placeOrder(w.draft({'para': 2}));
      expect(taken(o), ['2 TODAY']);
      expect(shelf(), {'OLD': 9});
      await w.refuses('out-of-stock', () => cust.placeOrder(w.draft({'para': 1})));
    });

    test('for a later slot skips packs that would expire first', () async {
      final slot = slotsFrom(w.db.shop, w.time).firstWhere((s) => s.start.day == 17);
      stock([batch('SOON', DateTime(2026, 6, 16), 8), batch('LATER', DateTime(2027), 3)]);
      final o = await cust.placeOrder(w.draft({'para': 3}, slot: slot));
      expect(taken(o), ['3 LATER']);
      final fault = await w.refuses(
        'out-of-stock',
        () => cust.placeOrder(w.draft({'para': 1}, slot: slot)),
      );
      expect(
        fault.message,
        'Our para expires before that delivery. Pick an earlier slot or leave it out.',
      );
      // Today it is still perfectly good.
      expect(taken(await cust.placeOrder(w.draft({'para': 1}))), ['1 SOON']);
    });

    test('never tells a customer how many packs expire before their slot', () async {
      final slot = slotsFrom(w.db.shop, w.time).firstWhere((s) => s.start.day == 17);
      stock([batch('SOON', DateTime(2026, 6, 16), 437)]);
      final answers = <String>{};
      for (final qty in [w.product('para').maxPerOrder, 437, 438]) {
        final fault = await w.refuses(
          'out-of-stock',
          () => cust.placeOrder(w.draft({'para': qty}, slot: slot)),
        );
        answers.add(fault.message);
      }
      expect(answers, {
        'Our para expires before that delivery. Pick an earlier slot or leave it out.',
      });
    });

    test('over the counter follows the same order', () async {
      stock([batch('LATE', DateTime(2028), 5), batch('SOON', DateTime(2026, 8), 3)]);
      final sale = await shop.counterSale(
        items: const [CartItem(productId: 'para', qty: 4)],
        method: PayMethod.cash,
      );
      expect(taken(sale), ['3 SOON', '1 LATE']);
    });
  });

  group('an order that does not go through', () {
    test('puts every unit back in the batch it came from', () async {
      stock([batch('SOON', DateTime(2026, 8), 3), batch('MID', DateTime(2027), 4)]);
      final o = await cust.placeOrder(w.draft({'para': 5}));
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(shelf(), {'MID': 4, 'SOON': 3});
      expect(
        w.product('para').batches.firstWhere((b) => b.batchNo == 'SOON').expiry,
        DateTime(2026, 8),
      );
    });

    test('brings the medicine back after a failed delivery once the bag is here', () async {
      final o = await w.orderAt(OrderStatus.returned, of: w.draft({'para': 5}));
      expect(shelf(), {'B1': 15}, reason: 'The bag is still on the road');
      await w.as('shop1').bagIsBack(o.id);
      expect(shelf(), {'B1': 20});
      expect(w.order(o.id).lines.single.qty, 5, reason: 'What was ordered stays on record');
    });

    test('puts units back even when the shelf counted that batch out meanwhile', () async {
      stock([batch('SOON', DateTime(2026, 8), 3), batch('MID', DateTime(2027), 4)]);
      final o = await cust.placeOrder(w.draft({'para': 2}));
      stock([batch('MID', DateTime(2027), 4)]);
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(shelf(), {'MID': 4, 'SOON': 2});
    });

    test('adds to a batch whose expiry was corrected instead of doubling it', () async {
      final o = await cust.placeOrder(w.draft({'para': 5}));
      stock([batch('B1', DateTime(2027, 5, 31), 15)]);
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(shelf(), {'B1': 20});
      expect(w.product('para').batches, hasLength(1));
      // A second row with the same number could never be counted or thrown away.
      expect(w.product('para').batches.single.expiry, DateTime(2027, 5, 31));
    });

    test('does not mind when the product itself is gone', () async {
      final o = await cust.placeOrder(w.draft({'para': 5}));
      w.db.remove(Col.products, 'para');
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.order(o.id).status, OrderStatus.cancelled);
      expect(w.db.find(Col.products, 'para'), isNull);
    });

    test('returns an expired pack as expired, not as stock', () async {
      stock([batch('SOON', DateTime(2026, 6, 15), 3)]);
      final o = await cust.placeOrder(w.draft({'para': 2}));
      w.time = w.time.add(const Duration(days: 1));
      await shop.cancelOrder(o.id, 'Nobody came');
      expect(shelf(), {'SOON': 3});
      expect(w.product('para').stockOn(w.time), 0);
    });
  });

  group('the low stock notice', () {
    test('comes once, when the last units above the mark are sold', () async {
      stock([batch('B1', DateTime(2027), 9)]);
      await cust.placeOrder(w.draft({'para': 5}));
      expect(lowNotices(), 0, reason: '4 left, and the mark is 3');
      await cust.placeOrder(w.draft({'para': 1}));
      expect(lowNotices(), 1);
      expect(w.notices('shop1').last.kind, NoticeKind.order);
      final notice = w.notices('shop1').firstWhere((n) => n.kind == NoticeKind.stock);
      expect((notice.title, notice.body), ('para is running low', '3 left on the shelf.'));
      expect(notice.route, Paths.shopProduct('para'));
      await cust.placeOrder(w.draft({'para': 1}));
      expect(lowNotices(), 1, reason: 'It was already low');
    });

    test('comes when one sale takes everything', () async {
      stock([batch('B1', DateTime(2027), 9)]);
      await cust.placeOrder(w.draft({'para': 9}));
      expect(lowNotices(), 1);
      final notice = w.notices('shop1').firstWhere((n) => n.kind == NoticeKind.stock);
      expect(notice.body, '0 left on the shelf.');
    });

    test('ignores expired packs on the shelf', () async {
      stock([batch('OLD', DateTime(2026), 50), batch('B1', DateTime(2027), 4)]);
      await cust.placeOrder(w.draft({'para': 1}));
      expect(lowNotices(), 1);
    });

    test('comes again after stock went up and down', () async {
      stock([batch('B1', DateTime(2027), 4)]);
      final o = await cust.placeOrder(w.draft({'para': 2}));
      await cust.cancelOrder(o.id, 'Changed my mind');
      await cust.placeOrder(w.draft({'para': 2}));
      expect(lowNotices(), 2);
    });
  });

  test('two customers cannot both buy the last one', () async {
    stock([batch('B1', DateTime(2027), 1)]);
    w.db.put(
      Col.addresses,
      w.db.get(Col.addresses, 'home').copyWith(id: 'theirs', userId: 'other'),
    );
    await cust.placeOrder(w.draft({'para': 1}));
    await w.refuses(
      'out-of-stock',
      () => w.as('other').placeOrder(w.draft({'para': 1}, address: 'theirs')),
    );
    expect(shelf(), isEmpty);
  });
}
