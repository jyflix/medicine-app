import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// What the shop orders from a wholesaler, and what comes of it.
void main() {
  late World w;
  late Rpc shop, boss;
  setUp(() {
    w = World()
      ..addProduct('soap', price: 60, mrp: 70, stock: 2)
      ..addProduct('syrup', price: 90, mrp: 99, stock: 0);
    shop = w.as('shop1');
    boss = w.as('boss');
  });

  StockBatch batch(String no, int qty, [DateTime? expiry]) =>
      StockBatch(batchNo: no, expiry: expiry ?? DateTime(2027, 12, 31), qty: qty);
  Map<String, int> shelf(String id) => {for (final b in w.product(id).batches) b.batchNo: b.qty};
  Purchase order(String id) => w.db.get(Col.purchases, id);
  Map<String, int> awaited() => onTheWay(w.db.all(Col.purchases));
  List<String> audit() => [for (final a in w.db.all(Col.audit)) '${a.action}: ${a.details}'];

  group('an order to a wholesaler', () {
    test('is kept, so that a colleague can unpack it', () async {
      final p = await shop.savePurchase({'soap': 10, 'para': 5}, supplier: ' Peepul Tree ');
      expect((p.number, p.supplier, p.byName), ('S-101', 'Peepul Tree', 'Person shop1'));
      expect((p.createdAt, p.hasArrived), (w.time, false));
      expect(p.missing, isEmpty);
      expect(
        [for (final l in p.lines) (l.productId, l.name, l.pack, l.qty, l.came)],
        [
          ('soap', 'soap', 'Strip of 10 tablets', 10, 0),
          ('para', 'para', 'Strip of 10 tablets', 5, 0),
        ],
      );
      expect((await boss.savePurchase({'syrup': 3})).number, 'S-102');
      expect(awaited(), {'soap': 10, 'para': 5, 'syrup': 3});
      expect(shelf('soap'), {'B1': 2}, reason: 'Nothing has come yet');
      expect(audit(), isEmpty, reason: 'It changes neither money nor stock');
    });

    test('can be changed until it is here', () async {
      final p = await shop.savePurchase({'soap': 10}, supplier: 'Peepul Tree');
      w.time = w.time.add(const Duration(hours: 1));
      final next = await boss.savePurchase({'soap': 8, 'syrup': 4}, id: p.id);
      expect(next.toJson(), order(p.id).toJson());
      expect(
        (next.id, next.number, next.createdAt, next.byName),
        (p.id, 'S-101', p.createdAt, 'Person shop1'),
      );
      expect(next.supplier, isEmpty);
      expect(awaited(), {'soap': 8, 'syrup': 4});

      await shop.receiveStock([
        ('soap', batch('N1', 8)),
        ('syrup', batch('N1', 4)),
      ], purchaseId: p.id);
      final late = await w.refuses('wrong-step', () => shop.savePurchase({'soap': 1}, id: p.id));
      expect(late.message, 'S-101 is on the shelves already. Person shop1 unpacked it.');
      await w.refuses('wrong-step', () => shop.deletePurchase(p.id));
    });

    test('can be deleted when it is not coming', () async {
      final p = await shop.savePurchase({'soap': 10});
      await boss.deletePurchase(p.id);
      expect(w.db.all(Col.purchases), isEmpty);
      expect(awaited(), isEmpty);
      await w.refuses('not-found', () => shop.deletePurchase(p.id));
      await w.refuses('not-found', () => shop.savePurchase({'soap': 1}, id: p.id));
      expect((await shop.savePurchase({'soap': 1})).number, 'S-102', reason: 'Numbers stay unique');
    });

    test('needs products and sensible numbers', () async {
      Future<Object?> send(List<Json> lines, [Object? supplier = '']) =>
          shop.call('savePurchase', {'supplier': supplier, 'lines': lines});
      Json line(String id, int qty) => {'productId': id, 'qty': qty};
      await w.refuses('bad-input', () => send([]));
      for (final qty in [0, -3, 100001]) {
        await w.refuses('bad-input', () => send([line('soap', qty)]));
      }
      await w.refuses('not-found', () => send([line('made-up', 1)]));
      await w.refuses('bad-input', () => send([line('soap', 1)], 'x' * 61));
      await w.refuses('too-many', () => send([for (var i = 0; i < 501; i++) line('p$i', 1)]));
      await send([line('soap', 2), line('para', 1), line('soap', 3)]);
      expect(awaited(), {'soap': 5, 'para': 1}, reason: 'The same product twice is one line');
    });

    test('is nobody else’s business', () async {
      final p = await shop.savePurchase({'soap': 10}, supplier: 'Peepul Tree');
      List<Purchase> seen(String id) =>
          (Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role))))
              .all(Col.purchases)
              .toList();
      for (final id in ['shop1', 'boss']) {
        expect(seen(id).single.toJson(), p.toJson(), reason: id);
      }
      for (final id in ['cust', 'ride1', 'help']) {
        expect(seen(id), isEmpty, reason: id);
        await w.refuses('denied', () => w.as(id).savePurchase({'soap': 1}));
        await w.refuses('denied', () => w.as(id).deletePurchase(p.id));
        await w.refuses(
          'denied',
          () => w.as(id).receiveStock([('soap', batch('N1', 1))], purchaseId: p.id),
        );
      }
    });

    test('comes back from JSON as it was', () async {
      final p = await shop.savePurchase({'soap': 10, 'para': 5}, supplier: 'Peepul Tree');
      await shop.receiveStock([('soap', batch('N1', 4))], purchaseId: p.id);
      for (final p in [p, order(p.id)]) {
        expect(Purchase.fromJson(p.toJson()).toJson(), p.toJson());
      }
      expect(p.toJson().keys, isNot(contains('arrivedAt')));
      final bare = Purchase.fromJson({
        'id': 'pur_1',
        'number': 'S-7',
        'createdAt': 0,
        'lines': [
          {'productId': 'soap', 'name': 'Soap', 'qty': 2},
        ],
      });
      expect((bare.supplier, bare.byName, bare.hasArrived), ('', '', false));
      expect((bare.lines.single.pack, bare.lines.single.came), ('', 0));
    });

    test('forgets who it was when they leave', () async {
      final p = await shop.savePurchase({'soap': 1}, supplier: 'Ask 90000 00003');
      await boss.savePurchase({'soap': 2}, supplier: 'Peepul Tree');
      await shop.receiveStock([('soap', batch('N1', 1))], purchaseId: p.id);
      await shop.deleteAccount('secret1');
      final [mine, theirs] = [...w.db.all(Col.purchases)];
      expect(
        (mine.byName, mine.arrivedBy, mine.supplier),
        ('Former team member', 'Former team member', 'Ask Former team member'),
      );
      expect((theirs.byName, theirs.supplier), ('Person boss', 'Peepul Tree'));
    });
  });

  group('a box from a wholesaler', () {
    test('goes on the shelves at one go', () async {
      final p = await shop.savePurchase({
        'soap': 10,
        'para': 5,
        'syrup': 4,
      }, supplier: 'Peepul Tree');
      w.time = w.time.add(const Duration(days: 1));
      await boss.receiveStock([
        ('soap', batch('n1', 6)),
        ('soap', batch('N2', 1, DateTime(2026, 12, 31))),
        ('para', batch('B1', 5, DateTime(2027, 6, 30))),
      ], purchaseId: p.id);
      expect(shelf('soap'), {'B1': 2, 'N1': 6, 'N2': 1});
      expect(shelf('para'), {'B1': 25});
      expect(shelf('syrup'), {'B1': 0});

      final done = order(p.id);
      expect((done.hasArrived, done.arrivedAt, done.arrivedBy), (true, w.time, 'Person boss'));
      expect([for (final l in done.lines) (l.qty, l.came)], [(10, 7), (5, 5), (4, 0)]);
      expect([for (final l in done.missing) l.name], ['soap', 'syrup']);
      expect(awaited(), isEmpty, reason: 'What did not come has to be ordered again');
      expect(audit(), [
        'Unpacked new stock: S-101 from Peepul Tree, 2 products, 12 packs. '
            'Not in the box: 3 × soap and 4 × syrup',
      ]);
      expect(w.db.all(Col.audit).single.subjectId, p.id);
    });

    test('may hold something that nobody ordered', () async {
      final p = await shop.savePurchase({'soap': 1});
      await shop.receiveStock([
        ('soap', batch('N1', 1)),
        ('syrup', batch('N1', 2)),
      ], purchaseId: p.id);
      expect((shelf('soap')['N1'], shelf('syrup')['N1']), (1, 2));
      expect([for (final l in order(p.id).lines) l.productId], ['soap']);
      expect(audit().single, 'Unpacked new stock: S-101, 2 products, 3 packs');
    });

    test('needs no order', () async {
      await shop.receiveStock([('soap', batch('N1', 1))]);
      expect(shelf('soap'), {'B1': 2, 'N1': 1});
      expect(w.db.all(Col.purchases), isEmpty);
      expect(audit().single, 'Unpacked new stock: 1 product, 1 pack');
    });

    test('is all or nothing, and the refusal names the product', () async {
      final p = await shop.savePurchase({'soap': 1, 'syrup': 1});
      Future<AppFault> add(String code, String id, StockBatch b) => w.refuses(
        code,
        () => shop.receiveStock([('soap', batch('N1', 1)), (id, b)], purchaseId: p.id),
      );
      final old = await add('expired', 'syrup', batch('N1', 1, DateTime(2026, 6, 14)));
      expect(old.message, 'syrup: This batch has already expired.');
      await add('bad-input', 'syrup', batch(' ', 1));
      await add('bad-input', 'syrup', batch('N1', 0));
      await add('bad-input', 'syrup', batch('N1', 1, DateTime(2062)));
      await add('bad-input', 'para', batch('B1', 1, DateTime(2028)));
      await add('bad-input', 'soap', batch('N1', 1, DateTime(2028)));
      await add('not-found', 'made-up', batch('N1', 1));
      await shop.recallBatch('para', 'B1', 'Wrong label');
      await add('recalled', 'para', batch('b1', 1, DateTime(2027, 6, 30)));
      await w.refuses('bad-input', () => shop.receiveStock([], purchaseId: p.id));
      await w.refuses(
        'too-many',
        () => shop.receiveStock([for (var i = 0; i < 1001; i++) ('soap', batch('N$i', 1))]),
      );
      expect(order(p.id).hasArrived, isFalse);
      expect(shelf('soap'), {'B1': 2});
    });

    test('is unpacked once, by whoever is quicker', () async {
      final p = await shop.savePurchase({'soap': 5});
      Future<void> unpack(Rpc by) => by.receiveStock([('soap', batch('N1', 5))], purchaseId: p.id);
      await shop.receiveStock([('soap', batch('N1', 5))], purchaseId: p.id);
      for (final by in [shop, boss]) {
        final late = await w.refuses('wrong-step', () => unpack(by));
        expect(late.message, 'S-101 is on the shelves already. Person shop1 unpacked it.');
      }
      expect(shelf('soap')['N1'], 5);
      await shop.deletePurchase((await shop.savePurchase({'soap': 5})).id);
      await w.refuses(
        'not-found',
        () => shop.receiveStock([('soap', batch('N1', 5))], purchaseId: 'gone'),
      );
    });
  });

  test('a batch can be checked before it is sent', () {
    final shelf = [
      batch('B1', 2, DateTime(2027, 6, 30)),
      batch('B2', 0).copyWith(
        recalled: () => Recall(at: w.time, reason: 'Wrong label'),
      ),
    ];
    String? code(StockBatch b, [List<StockBatch>? on]) => batchFault(on ?? shelf, b, w.time)?.code;
    expect(code(batch('new', 1)), isNull);
    expect(code(batch('b1 ', 1, DateTime(2027, 6, 30))), isNull);
    expect(code(batch('B1', 1)), 'bad-input', reason: 'Another expiry');
    expect(code(batch('B2', 1)), 'recalled');
    expect(code(batch('N1', 1, DateTime(2026, 6, 15))), isNull, reason: 'Good until tonight');
    expect(code(batch('N1', 1, DateTime(2026, 6, 14))), 'expired');
    expect(code(batch('N' * 41, 1)), 'bad-input');
    final full = [for (var i = 0; i < 100; i++) batch('X$i', 1)];
    expect((code(batch('N1', 1), full), code(batch('X7', 1), full)), ('too-many', null));
  });
}
