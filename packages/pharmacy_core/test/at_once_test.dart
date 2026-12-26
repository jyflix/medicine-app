import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Two people do the same thing at the same moment, or a phone whose answer got lost sends it
/// again. The second time must neither move money nor stock.
void main() {
  late World w;
  setUp(
    () => w = World()
      ..addProduct('soap', price: 60, mrp: 70, stock: 50)
      ..addProduct('syrup', price: 90, mrp: 99, stock: 50),
  );

  final expiry = DateTime(2027, 12, 31).millisecondsSinceEpoch;
  Money has(LedgerKind kind) => Money(balanceOf(w.db, 'ride1', kind));
  final what = <String, Future<Json> Function()>{
    'bagIsBack': () async {
      final o = await w.orderAt(OrderStatus.returned, of: w.draft({'soap': 2, 'syrup': 1}));
      return {
        'id': o.id,
        'waste': ['syrup'],
      };
    },
    'settleRider': () async {
      await w.orderAt(OrderStatus.delivered, of: w.draft({'soap': 2}));
      return {
        'riderId': 'ride1',
        'cash': has(LedgerKind.cash).minor,
        'pay': has(LedgerKind.earning).minor,
        'by': 'cash',
      };
    },
    'receiveStock': () async {
      final order = await w.as('shop1').savePurchase({'soap': 5});
      return {
        'purchaseId': order.id,
        'items': [
          {
            'productId': 'soap',
            'batch': {'batchNo': 'N1', 'expiry': expiry, 'qty': 5, 'cost': 3000},
          },
        ],
      };
    },
    'savePurchase': () async {
      final order = await w.as('shop1').savePurchase({'soap': 5});
      return {...order.toJson(), 'supplier': 'Peepul Tree'};
    },
    'deletePurchase': () async => {
      'id': (await w.as('shop1').savePurchase({'soap': 5})).id,
    },
    'closeDay': () async => {'counted': 50000, 'opening': 50000, 'expected': 50000},
    'setCost': () async {
      await w.orderAt(OrderStatus.delivered, of: w.draft({'soap': 2}));
      return {'id': 'soap', 'batchNo': 'B1', 'cost': 3000};
    },
    'markPaid': () async {
      final o = await w.orderAt(OrderStatus.accepted, of: w.draft({'soap': 2}));
      return {'id': o.id, 'method': 'cash'};
    },
    'swapBatch': () async {
      final o = await w.orderAt(OrderStatus.packed, of: w.draft({'soap': 2}));
      await w
          .as('shop1')
          .addStock('soap', StockBatch(batchNo: 'N1', expiry: DateTime(2027, 12, 31), qty: 9));
      await w.as('shop1').recallBatch('soap', 'B1', 'Wrong label');
      return {'id': o.id, 'productId': 'soap'};
    },
    'reopenBag': () async => {
      'id': (await w.orderAt(OrderStatus.packed, of: w.draft({'soap': 2}))).id,
    },
  };

  /// Everything that is worth money. Who counted the drawer last may change, but not that there is
  /// one count.
  String books() => jsonEncode([
    for (final col in [Col.products, Col.orders, Col.ledger, Col.purchases])
      for (final row in w.db.all<Entity>(col)) row.toJson(),
    w.db.all(Col.dayCloses).length,
    for (final c in w.db.all(Col.dayCloses)) [c.expected.minor, c.counted.minor],
  ]);

  what.forEach((method, args) {
    test('$method counts once', () async {
      final sent = await args(), before = books();
      await w.as('shop1').call(method, sent);
      final after = books();
      expect(after, isNot(before), reason: 'the first one does something');
      for (final who in ['shop1', 'boss']) {
        try {
          await w.as(who).call(method, sent);
        } on AppFault catch (fault) {
          expect(fault.message, matches(r'^[^—]+[.?]$'), reason: who);
        }
        expect(books(), after, reason: 'and again by $who');
      }
    });
  });
}
