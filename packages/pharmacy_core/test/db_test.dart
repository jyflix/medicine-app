import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('typed reads', () {
    const Json row = {
      'text': 'hi',
      'whole': 3,
      'part': 2.5,
      'yes': true,
      'when': 1750000000000,
      'paid': 4550,
      'names': ['a', 'b'],
      'counts': {'x': 1},
      'at': {'lat': 1, 'lng': 2},
      'nothing': null,
      'role': 'rider',
    };

    test('return what is there', () {
      expect(row.str('text'), 'hi');
      expect(row.integer('whole'), 3);
      expect(row.number('whole'), 3.0);
      expect(row.number('part'), 2.5);
      expect(row.flag('yes'), isTrue);
      expect(row.date('when'), DateTime.fromMillisecondsSinceEpoch(1750000000000));
      expect(row.money('paid'), Money.of(45.5));
      expect(row.strings('names'), ['a', 'b']);
      expect(row.intMap('counts'), {'x': 1});
      expect(row.obj('at', GeoPoint.fromJson), const GeoPoint(1, 2));
      expect(row.pick('role', Role.values), Role.rider);
    });

    test('fall back only when a value is missing', () {
      for (final key in ['nothing', 'gone']) {
        expect(row.str(key, or: 'x'), 'x');
        expect(row.strOrNull(key), isNull);
        expect(row.integer(key, or: 7), 7);
        expect(row.dateOrNull(key), isNull);
        expect(row.moneyOrNull(key), isNull);
        expect(row.strings(key), isEmpty);
        expect(row.objOrNull(key, GeoPoint.fromJson), isNull);
        expect(row.pickOrNull(key, Role.values), isNull);
        expect(row.pick(key, Role.values, or: Role.admin), Role.admin);
      }
      expect(() => row.str('whole', or: 'x'), throwsFormatException);
      expect(() => row.pick('text', Role.values, or: Role.admin), throwsFormatException);
    });

    test('fail with a FormatException and nothing else on bad input', () {
      final bad = <String, void Function()>{
        'missing text': () => row.str('gone'),
        'text for a number': () => row.integer('text'),
        'fraction for a whole number': () => row.integer('part'),
        'number for a flag': () => row.flag('whole'),
        'text for a date': () => row.date('text'),
        'a date past any calendar': () => const {'d': 9000000000000000000}.date('d'),
        'a date before any calendar': () => const {'d': -9000000000000000000}.dateOrNull('d'),
        'not a number': () => const {'n': double.nan}.number('n'),
        'text for a list': () => row.strings('text'),
        'a list with something else in it': () => const {
          'l': ['a', 1],
        }.strings('l'),
        'text for an object': () => row.obj('text', GeoPoint.fromJson),
        'missing object': () => row.obj('gone', GeoPoint.fromJson),
        'text in a list of objects': () => row.list('names', GeoPoint.fromJson),
        'text for a count': () => const {
          'm': {'x': '1'},
        }.intMap('m'),
        'unknown choice': () => row.pick('text', Role.values),
        'a list as the whole thing': () => asJson(const [1]),
      };
      bad.forEach((what, read) => expect(read, throwsFormatException, reason: what));
    });

    test('mend text that was cut through the middle of an emoji', () {
      const pill = '💊', gone = '\uFFFD';
      final row = <String, Object?>{
        'start': 'Take ${pill[0]}',
        'end': '${pill[1]} daily',
        'whole': 'Take $pill daily',
        'list': [pill, pill[0]],
      };
      expect(row.str('start'), 'Take $gone');
      expect(row.strOrNull('end'), '$gone daily');
      expect(row.str('whole'), 'Take $pill daily');
      expect(row.strings('list'), [pill, gone]);
    });

    test('accept the map type that jsonDecode gives for nested objects', () {
      final loose = <Object?, Object?>{'lat': 1, 'lng': 2};
      expect(GeoPoint.fromJson(asJson(loose)), const GeoPoint(1, 2));
    });
  });

  group('records', () {
    late World w;
    setUp(() => w = World());

    test('are found, replaced and removed by id', () {
      expect(w.db.find(Col.products, 'para')!.name, 'para');
      expect(w.db.find(Col.products, 'gone'), isNull);
      expect(w.db.find(Col.products, null), isNull);
      expect(
        () => w.db.get(Col.products, 'gone'),
        throwsA(isA<AppFault>().having((f) => f.code, 'code', 'not-found')),
      );
      w.db.put(Col.products, w.product('para').copyWith(name: 'Paracetamol'));
      expect(w.product('para').name, 'Paracetamol');
      expect(w.db.all(Col.products), hasLength(2));
      w.db.remove(Col.products, 'para');
      expect(w.db.all(Col.products).single.id, 'amox');
      w.db.remove(Col.products, 'para');
      expect(w.db.hasShop, isTrue);
      w.db.clear();
      expect(w.db.hasShop, isFalse);
    });

    test('survive being saved and loaded, down to the last byte', () async {
      // A little of everything, so every kind of record goes through its own reader.
      await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 2}, tip: Money.of(20)));
      final cust = w.as('cust');
      final order = w.db.all(Col.orders).single.id;
      await cust.rateOrder(order, shopStars: 5, riderStars: 4, comment: 'Quick');
      await cust.reviewProduct('para', stars: 4, text: 'Works');
      await cust.openTicket(subject: 'Hello', text: 'A question', orderId: order);
      final chat = await cust.orderChat(order);
      await cust.sendMessage(chat.id, text: 'Hello?');
      final (said, review) = (
        w.db.get(Col.threads, chat.id).last!.id,
        w.db.all(Col.reviews).single.id,
      );
      await w.as('shop1').report(said, threadId: chat.id, reason: ReportReason.rude);
      await w.as('shop1').report(review, reason: ReportReason.advertising);
      await w.prescription();
      final late = await w.orderAt(OrderStatus.placed);
      await w.as('shop1').markPaid(late.id, PayMethod.upi);
      await w.advance(late.id, OrderStatus.returned);
      await w.as('shop1').bagIsBack(late.id);
      await w.orderAt(OrderStatus.returned, of: w.draft({'para': 2}, payWith: Money.of(500)));
      w.addCoupon('TEN', CouponKind.percent, value: 10, maxOff: Money.of(50));
      final saved = jsonEncode(w.db.toJson());
      final loaded = Db.fromJson(asJson(jsonDecode(saved)));
      expect(jsonEncode(loaded.toJson()), saved);
      expect(loaded.counters, w.db.counters);
      for (final col in [Col.orders, Col.threads, Col.reviews, Col.ledger, Col.audit]) {
        expect(loaded.all(col), isNotEmpty, reason: col.name);
      }
    });

    test('a saved copy does not change when the shop moves on', () {
      final saved = w.db.toJson();
      final counters = jsonEncode(saved['counters']);
      w.db.counters['order'] = 5000;
      expect(jsonEncode(saved['counters']), counters);
    });

    test('a damaged file fails with a FormatException', () {
      final good = w.db.toJson();
      for (final bad in <Json>[
        {...good, 'products': 'none'},
        {
          ...good,
          'products': ['para'],
        },
        {
          ...good,
          'users': [
            {'id': 'x'},
          ],
        },
        {
          ...good,
          'counters': {'order': 'many'},
        },
        {...good, 'orders': 4},
      ]) {
        expect(() => Db.fromJson(bad), throwsFormatException);
      }
      expect(Db.fromJson(const {}).hasShop, isFalse);
    });

    test('a damaged file says which record it is about', () async {
      final o = await w.orderAt(OrderStatus.placed);
      final row = o.toJson();
      for (final damaged in <Json>[
        {...row, 'status': 'teleported'},
        {...row}..remove('number'),
        {...row, 'createdAt': 'yesterday'},
      ]) {
        expect(
          () => Db.fromJson({
            ...w.db.toJson(),
            'orders': [damaged],
          }),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(contains('orders'), contains(o.id)),
            ),
          ),
        );
      }
    });

    test('go back to their place when a command that removed them fails', () {
      final ids = [for (final p in w.db.all(Col.products)) p.id];
      expect(
        () => w.engine.transact(() {
          w.engine.run('boss', 'deleteProduct', {'id': ids.first});
          expect(w.db.find(Col.products, ids.first), isNull);
          expect(w.db.all(Col.products), hasLength(ids.length - 1));
          throw const AppFault.denied();
        }),
        throwsA(isA<AppFault>()),
      );
      expect([for (final p in w.db.all(Col.products)) p.id], ids);
    });
  });

  group('changes', () {
    late World w;
    late Db phone;
    setUp(() {
      w = World();
      phone = Db.fromJson(w.db.toJson());
    });
    String contents() => jsonEncode(phone.toJson());

    test('report only the kinds that really changed', () {
      final para = w.product('para').copyWith(name: 'New name').toJson();
      expect(
        phone.apply(
          Delta(
            puts: {
              Col.products: [para],
            },
          ),
        ),
        {Col.products},
      );
      expect(phone.get(Col.products, 'para').name, 'New name');
      expect(
        phone.apply(
          const Delta(
            removes: {
              Col.products: ['para'],
              Col.orders: ['never-had-it'],
            },
          ),
        ),
        {Col.products},
      );
      expect(phone.find(Col.products, 'para'), isNull);
      expect(phone.apply(const Delta()), isEmpty);
    });

    test('a fresh start drops everything that is not in it', () {
      final touched = phone.apply(
        Delta(
          reset: true,
          puts: {
            Col.settings: [w.db.shop.toJson()],
          },
        ),
      );
      expect(touched, Col.values.toSet(), reason: 'Screens of emptied kinds must redraw too');
      expect(phone.hasShop, isTrue);
      expect(phone.all(Col.products), isEmpty);
      expect(phone.all(Col.users), isEmpty);
    });

    test('one bad row leaves everything as it was', () {
      final before = contents();
      expect(
        () => phone.apply(
          Delta(
            reset: true,
            puts: {
              Col.products: [w.product('para').copyWith(name: 'Half').toJson()],
              Col.users: [
                const {'id': 'broken'},
              ],
            },
          ),
        ),
        throwsFormatException,
      );
      expect(contents(), before);
    });

    test('keep their meaning on the wire', () {
      final delta = Delta(
        puts: {
          Col.products: [w.product('para').toJson()],
        },
        removes: const {
          Col.orders: ['a', 'b'],
        },
      );
      final back = Delta.fromJson(asJson(jsonDecode(jsonEncode(delta.toJson()))));
      expect(jsonEncode(back.toJson()), jsonEncode(delta.toJson()));
      expect(back.reset, isFalse);
      expect(back.isEmpty, isFalse);
      expect(Delta.fromJson(const {}).isEmpty, isTrue);
      expect(Delta.fromJson(const {'reset': true}).isEmpty, isFalse);
    });

    test('from a newer server are read as far as this app understands them', () {
      final delta = Delta.fromJson({
        'puts': {
          'products': [w.product('para').toJson()],
          'drones': [
            {'id': 'd1'},
          ],
        },
        'removes': {
          'drones': ['d2'],
        },
      });
      expect(delta.puts.keys, [Col.products]);
      expect(delta.removes, isEmpty);
    });

    test('that make no sense fail with a FormatException', () {
      for (final bad in const <Json>[
        {'reset': 'yes'},
        {'puts': 3},
        {
          'puts': {'products': 'para'},
        },
        {
          'puts': {
            'products': ['para'],
          },
        },
        {
          'removes': {
            'orders': [1],
          },
        },
      ]) {
        expect(() => Delta.fromJson(bad), throwsFormatException, reason: '$bad');
      }
    });
  });
}
