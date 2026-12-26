import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestServer server;
  late Phone cust;
  setUp(() async {
    server = await TestServer.start();
    cust = await server.phone('cust');
  });

  Future<List<Order>> orders() async {
    final live = await cust.live();
    await live.reach(0);
    return live.db.all(Col.orders).toList();
  }

  group('a call that is sent again with the same key', () {
    test('gets the first answer and does not run again', () async {
      final first = await cust.tryCall('placeOrder', cust.orderFor({'para': 2}).toJson(), 'k1');
      final again = await cust.tryCall('placeOrder', cust.orderFor({'para': 2}).toJson(), 'k1');
      expect(first.outcome, '200');
      expect(again.json, first.json);
      expect(await orders(), hasLength(1));
    });

    test('waits for the first one while that is still running', () async {
      final answers = await Future.wait([
        for (var i = 0; i < 10; i++)
          cust.tryCall('placeOrder', cust.orderFor({'para': 1}).toJson(), 'k1'),
      ]);
      expect(answers.map((a) => a.outcome).toSet(), {'200'});
      expect(answers.map((a) => a.json.integer('seq')).toSet(), hasLength(1));
      expect(await orders(), hasLength(1));
    });

    test('waits even for a slow one', () async {
      final args = {'current': secret, 'next': 'blue kite'};
      final answers = await Future.wait([
        for (var i = 0; i < 5; i++) cust.tryCall('changePassword', args, 'k1'),
      ]);
      // Run twice, it would fail: the current password is another one by then.
      expect(answers.map((a) => a.outcome).toSet(), {'200'});
    });

    test('is refused again when the rules said no', () async {
      final tooMany = cust.orderFor({'para': 21}).toJson();
      final first = await cust.tryCall('placeOrder', tooMany, 'k1');
      expect(first.status, 409);
      final shop1 = await server.phone('shop1');
      await shop1.addStock(
        'para',
        StockBatch(batchNo: 'B2', expiry: DateTime(2027, 6, 30), qty: 500),
      );
      expect((await cust.tryCall('placeOrder', tooMany, 'k1')).json, first.json);
      expect(await orders(), isEmpty);
    });

    test('is known after a restart, and forgotten after ten minutes', () async {
      final args = cust.orderFor({'para': 1}).toJson();
      final first = await cust.tryCall('placeOrder', args, 'k1');
      await server.restart();
      server.pass(const Duration(minutes: 10));
      expect((await cust.tryCall('placeOrder', args, 'k1')).json, first.json);

      server.pass(const Duration(seconds: 1));
      final later = await cust.tryCall('placeOrder', cust.orderFor({'para': 1}).toJson(), 'k1');
      expect(later.outcome, '200');
      expect(later.json, isNot(first.json));
      expect(await orders(), hasLength(2));
    });

    // Nothing in what they say tells a second box, or a second payment, from the first one.
    test('brings in goods, orders them and pays riders only once', () async {
      final shop1 = await server.phone('shop1');
      final box = {
        'items': [
          {
            'productId': 'para',
            'batch': {
              'batchNo': 'B7',
              'expiry': DateTime(2027, 6, 30).millisecondsSinceEpoch,
              'qty': 5,
              'cost': 2000,
            },
          },
        ],
      };
      final wanted = {
        'lines': [
          {'productId': 'para', 'qty': 9},
        ],
      };
      for (final restart in [false, true]) {
        if (restart) await server.restart();
        for (var i = 0; i < 2; i++) {
          expect((await shop1.tryCall('receiveStock', box, 'k1')).outcome, '200');
          expect((await shop1.tryCall('savePurchase', wanted, 'k2')).outcome, '200');
        }
      }
      final live = await shop1.live();
      await live.reach(0);
      final para = live.db.get(Col.products, 'para');
      expect(
        [
          for (final b in para.batches)
            if (b.batchNo == 'B7') b.qty,
        ],
        [5],
      );
      expect(live.db.all(Col.purchases), hasLength(1));
    });

    test('may be tried again when it did not get as far as the rules', () async {
      final phone = await server.phone('cust');
      await phone.send('POST', '/v1/signout');
      final args = {'id': 'para'};
      expect((await phone.tryCall('toggleFavourite', args, 'k1')).outcome, '401 signed-out');
      expect((await cust.tryCall('toggleFavourite', args, 'k1')).outcome, '200');
    });
  });

  test('a key is only good for one person and one kind of call', () async {
    final other = await server.phone('other');
    await cust.tryCall('toggleFavourite', {'id': 'para'}, 'k1');
    await other.tryCall('toggleFavourite', {'id': 'amox'}, 'k1');
    final live = await other.live();
    await live.reach(0);
    expect(live.db.get(Col.users, 'other').favourites, ['amox']);

    expect((await cust.tryCall('clearNotices', {}, 'k1')).outcome, '400 bad-input');
    expect((await cust.tryCall('clearNotices', {}, 'k' * 101)).outcome, '400 bad-input');
  });

  test('looking up old orders is done anew each time and leaves no trace', () async {
    final help = await server.phone('help');
    final live = await help.live();
    await live.opening;
    final order = await cust.order();
    await cust.cancelOrder(order.id, 'Changed my mind');
    final month = {
      'from': server.time.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
      'to': server.time.add(const Duration(days: 1)).millisecondsSinceEpoch,
    };
    int written() =>
        server.folder.listSync().whereType<File>().fold(0, (sum, file) => sum + file.lengthSync());

    final before = written();
    final first = await help.tryCall('pastOrders', month, 'k1');
    expect(first.outcome, '200');
    expect(first.json.keys, unorderedEquals(['result', 'seq']));
    expect(first.json.list('result', Order.fromJson).single.id, order.id);
    // The phone waits until its live connection got that far, as after any call.
    expect(first.json.integer('seq'), cust.seq);
    await live.reach(cust.seq);
    expect((await help.tryCall('pastOrders', month, 'k1')).json, first.json);
    expect(written(), before);
    expect(live.frames.last, {'seq': cust.seq});

    final another = await cust.order();
    await cust.cancelOrder(another.id, 'Changed my mind');
    final later = await help.tryCall('pastOrders', month, 'k1');
    expect(later.json.list('result', Order.fromJson).map((o) => o.id), [order.id, another.id]);
    expect((await cust.tryCall('pastOrders', month, 'k1')).outcome, '403 denied');
  });

  test('without a key every call runs', () async {
    await cust.order();
    await cust.order();
    expect(await orders(), hasLength(2));
  });
}
