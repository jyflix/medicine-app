import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// All or nothing: a command either happens completely or not at all.
void main() {
  late World w;
  setUp(() => w = World());

  group('a command that fails half-way', () {
    test('undoes everything before it, down to the order of the rows', () async {
      final o = await w.orderAt(OrderStatus.accepted);
      final home = w.db.get(Col.addresses, 'home');
      await w.as('cust').saveAddress(home.copyWith(id: '', label: 'Work'));
      final run = w.engine.run;
      final before = w.everything;
      var news = 0;
      w.engine.changes.listen((_) => news++);
      for (final stop in <Object>[const AppFault('stop', 'Stop.'), StateError('stop')]) {
        expect(
          () => w.engine.transact(() {
            run('cust', 'placeOrder', w.draft({'para': 3}).toJson());
            run('shop1', 'cancelOrder', {'id': o.id, 'reason': 'Out of stock'});
            run('cust', 'saveAddress', {...home.toJson(), 'id': '', 'label': 'Gym'});
            // The first row. Putting it back at the end would change the order.
            run('cust', 'deleteAddress', {'id': 'home'});
            run('cust', 'changePassword', {'current': 'secret1', 'next': 'secret2x'});
            throw stop;
          }),
          throwsA(same(stop)),
        );
        expect(w.everything, before);
        expect(news, 0);
      }
      // The engine is ready for the next command.
      await w.as('cust').cancelOrder(o.id, 'Changed my mind');
      expect(news, 1);
      expect(w.order(o.id).status, OrderStatus.cancelled);
    });

    test('keeps the reason a person can read', () async {
      final fault = await w.refuses('bad-input', () => w.as('cust').call('cancelOrder'));
      expect(
        fault.message,
        'The shop could not read that request (Missing "id"). Update the app and try again.',
      );
    });
  });

  group('news about changes', () {
    test('comes once for each command, with everything it touched', () async {
      final news = <Touched>[];
      w.engine.changes.listen(news.add);
      final o = await w.as('cust').placeOrder(w.draft({'para': 1}));
      expect(news, hasLength(1));
      expect(news.single.keys, {Col.products, Col.orders, Col.notices});
      expect(news.single[Col.orders], {o.id});
      expect(news.single[Col.products], {'para'});
    });

    test('comes once for several commands in one go', () {
      final news = <Touched>[];
      w.engine.changes.listen(news.add);
      w.engine.transact(() {
        w.engine.run('ride1', 'setOnline', {'online': false});
        w.engine.run('ride2', 'setOnline', {'online': false});
      });
      expect(news.single, {
        Col.users: {'ride1', 'ride2'},
      });
    });

    test('does not come when nothing changed', () async {
      final o = await w.orderAt(OrderStatus.packed);
      final before = w.everything;
      final heard = <Touched>[];
      w.engine.changes.listen(heard.add);
      await w.as('ride1').takeJob(o.id);
      expect(w.everything, before, reason: 'It was already theirs');
      expect(heard, isEmpty);
    });

    test('is about passwords too, or they would not be saved', () async {
      final news = <Touched>[];
      w.engine.changes.listen(news.add);
      await w.as('cust').changePassword(current: 'secret1', next: 'secret2x');
      expect(news, hasLength(1));
    });

    test('can be answered with another command', () async {
      // The way a demo shop answers by itself: it accepts as soon as an order comes in.
      w.engine.changes.listen((touched) {
        for (final id in touched[Col.orders] ?? const <String>{}) {
          if (w.order(id).status == OrderStatus.placed) {
            w.engine.run('shop1', 'acceptOrder', {'id': id});
          }
        }
      });
      final heard = <OrderStatus>[];
      w.engine.changes.listen((touched) {
        for (final id in touched[Col.orders] ?? const <String>{}) {
          heard.add(w.order(id).status);
        }
      });
      final o = await w.as('cust').placeOrder(w.draft({'para': 1}));
      expect(w.order(o.id).status, OrderStatus.accepted);
      expect(heard, hasLength(2), reason: 'Everyone hears about both changes');
    });

    test('reaches the others even when one listener breaks', () async {
      var heard = 0;
      final broken = <Object>[];
      runZonedGuarded(
        () => w.engine.changes.listen((_) => throw StateError('broken screen')),
        (error, _) => broken.add(error),
      );
      w.engine.changes.listen((_) => heard++);
      await w.as('ride1').setOnline(false);
      await w.as('ride1').setOnline(true);
      expect(heard, 2);
      expect(broken, hasLength(2));
      expect(w.user('ride1').rider!.online, isTrue);
    });
  });

  test('an unknown request is refused', () async {
    await w.refuses('unknown', () => w.as('cust').call('dropTables'));
  });

  test('nonsense is refused and never leaves a mark', () async {
    final random = Random(11);
    w.addProduct('soap', price: 30, mrp: 30, stock: 50);
    final open = await w.orderAt(OrderStatus.accepted, of: w.draft({'para': 1, 'soap': 1}));
    final packed = await w.orderAt(OrderStatus.packed, of: w.draft({'para': 1}));
    final done = await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 1}));
    final valid = <String, (String, Json)>{
      'placeOrder': (
        'cust',
        {
          ...w.draft({'para': 1, 'soap': 2}, tip: Money.of(5)).toJson(),
          'couponCode': 'X',
          'prescriptionId': 'x',
          'note': 'Ring twice',
          'expectedTotal': 100,
        },
      ),
      'cancelOrder': ('cust', {'id': open.id, 'reason': 'No'}),
      'swapPrescription': ('cust', {'id': open.id, 'prescriptionId': 'x'}),
      'pastOrders': (
        'shop1',
        {
          'from': DateTime(2026, 6).millisecondsSinceEpoch,
          'to': DateTime(2026, 7).millisecondsSinceEpoch,
          'onlyRx': true,
        },
      ),
      'rateOrder': ('cust', {'id': done.id, 'shopStars': 5, 'riderStars': 5, 'comment': ''}),
      'reviewProduct': ('cust', {'id': 'para', 'stars': 4, 'text': ''}),
      'addTestMoney': ('cust', {'amount': 100}),
      'acceptOrder': ('shop1', {'id': open.id}),
      'setLinePacked': ('shop1', {'id': open.id, 'productId': 'para', 'packed': true}),
      'dropLine': ('shop1', {'id': open.id, 'productId': 'soap'}),
      'offerInstead': (
        'shop1',
        {'id': open.id, 'productId': 'para', 'insteadId': 'soap', 'qty': 1},
      ),
      'answerOffer': ('cust', {'id': open.id, 'yes': true}),
      'swapBatch': ('shop1', {'id': open.id, 'productId': 'para'}),
      'packOrder': ('shop1', {'id': open.id}),
      'assignRider': ('shop1', {'id': open.id, 'riderId': 'ride2'}),
      'markPaid': ('shop1', {'id': open.id, 'method': 'upi'}),
      'setShopNote': ('shop1', {'id': open.id, 'note': 'Hello'}),
      'counterSale': (
        'shop1',
        {
          'items': [
            {'productId': 'para', 'qty': 1},
          ],
          'method': 'cash',
          'customerName': '',
          'customerPhone': '',
          'rxChecked': false,
        },
      ),
      'phoneOrder': (
        'shop1',
        {
          'items': [
            {'productId': 'para', 'qty': 1},
          ],
          'payMethod': 'cash',
          'slot': w.express.toJson(),
          'customerId': 'cust',
          'addressId': '',
          'address': w.db.get(Col.addresses, 'home').toJson(),
          'rxChecked': false,
          'note': 'Ring twice',
          'payWith': 50000,
          'packed': true,
        },
      ),
      'addressesOf': ('shop1', {'customerId': 'cust'}),
      'setOnline': ('ride1', {'online': true}),
      'updateVehicle': ('ride1', {'vehicle': 'scooter', 'plate': 'A', 'licenceNo': 'B'}),
      'takeJob': ('ride2', {'id': open.id}),
      'passJob': ('ride2', {'id': open.id}),
      'pickUp': ('ride1', {'id': packed.id, 'code': packed.pickupCode}),
      'moveRider': (
        'ride1',
        {
          'at': {'lat': 12.97, 'lng': 77.64},
          'heading': 10,
        },
      ),
      'arrive': ('ride1', {'id': packed.id}),
      'deliver': ('ride1', {'id': packed.id, 'code': packed.deliveryCode, 'paidBy': 'cash'}),
      'failDelivery': ('ride1', {'id': packed.id, 'reason': 'No'}),
    };
    const nonsense = <Object?>[
      null,
      '',
      'x',
      'para',
      'x\u0000y',
      -1,
      0,
      7,
      9223372036854775807,
      -9223372036854775808,
      1.5,
      double.nan,
      double.infinity,
      true,
      <Object?>[],
      <Object?>[1, 'x', null],
      <Object?>[<String, Object?>{}],
      <String, Object?>{},
      <String, Object?>{'id': 'x'},
    ];

    /// A copy of [value] with one thing in it, however deep, swapped for nonsense.
    Object? spoil(Object? value) {
      final inside = random.nextInt(3) > 0;
      if (value is Map && value.isNotEmpty && inside) {
        final keys = value.keys.toList();
        final key = keys[random.nextInt(keys.length)];
        return <String, Object?>{for (final e in value.entries) e.key as String: e.value}
          ..[key as String] = spoil(value[key]);
      }
      if (value is List && value.isNotEmpty && inside) {
        final at = random.nextInt(value.length);
        return [...value]..[at] = spoil(value[at]);
      }
      return nonsense[random.nextInt(nonsense.length)];
    }

    var refused = 0;
    var before = w.everything;
    for (var i = 0; i < 4400; i++) {
      final command = valid.keys.elementAt(i % valid.length);
      final (who, args) = valid[command]!;
      final spoiled = spoil(args);
      final sent = spoiled is Json ? spoiled : <String, Object?>{};
      try {
        w.engine.run(who, command, sent);
        before = w.everything;
      } on AppFault {
        refused++;
        expect(w.everything, before, reason: '$command $sent');
      }
      for (final o in w.db.all(Col.orders)) {
        expect(o.bill.total.isNegative, isFalse, reason: '$command $sent');
        expect(o.bill.subtotal, Money.sum(o.lines.map((l) => l.total)), reason: '$command $sent');
      }
    }
    expect(refused, greaterThan(2000));
    // Whatever went through must still be something that can be saved and loaded.
    final saved = jsonEncode(w.db.toJson());
    expect(jsonEncode(Db.fromJson(asJson(jsonDecode(saved))).toJson()), saved);
  });
}
