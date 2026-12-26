import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/src/journal.dart';
import 'package:test/test.dart';

import 'support.dart';

final _files = asJson(firstVersion['files']).cast<String, String>();
final _phones = asJson(firstVersion['phones']);

void main() {
  late TestServer server;
  setUp(() async {
    server = await TestServer.start(files: _files);
    server.pass(const Duration(minutes: 30));
    await server.server.remind();
  });

  /// The phone of somebody who has been signed in all the time.
  Phone phone(String who) {
    final role = switch (who) {
      'shop1' => Role.shopkeeper,
      'ride1' || 'ride2' => Role.rider,
      'boss' => Role.admin,
      'help' => Role.support,
      _ => Role.customer,
    };
    return Phone(
      server,
      Session(userId: who, role: role, token: asJson(_phones[who]).str('token')),
    );
  }

  test('nothing is lost', () async {
    final folder = Directory.systemTemp.createTempSync('pharmacy_first_');
    addTearDown(() => folder.deleteSync(recursive: true));
    _files.forEach((name, text) => File('${folder.path}/$name').writeAsStringSync(text));
    final journal = Journal(folder, warn: fail);
    final saved = (await journal.open((table, id, row) => row))!;
    await journal.close();

    final db = (await server.onDisk()).books.db;
    for (final col in Col.values) {
      for (final MapEntry(key: id, value: row) in (saved.tables[col.name] ?? {}).entries) {
        expect(
          _lostFrom(row, db.get<Entity>(col, id).toJson()),
          isEmpty,
          reason: '${col.name} $id',
        );
      }
    }
  });

  test('everybody is still signed in, and gets all of theirs', () async {
    for (final who in _phones.keys) {
      final live = await phone(who).live();
      expect((await live.opening)['delta'], isNotNull, reason: who);
      // Riders and support do not get as much as they once did.
      if (const {'ride1', 'ride2', 'help'}.contains(who)) continue;
      final had = Db()..apply(asJson(asJson(_phones[who])['opening']).obj('delta', Delta.fromJson));
      for (final col in Col.values) {
        final ids = {for (final row in had.all<Entity>(col)) row.id};
        final has = {for (final row in live.db.all<Entity>(col)) row.id};
        expect(ids.difference(has), isEmpty, reason: '$who has lost ${col.name}');
      }
    }
  });

  test('and the work goes on, with what is new since then', () async {
    final cust = phone('cust'), shop = phone('shop1'), ride = phone('ride1');
    final boss = phone('boss');
    Db db = (await server.onDisk()).books.db;
    Order only(bool Function(Order) test) => db.all(Col.orders).where(test).single;

    // The bag on the road: change for a note goes into the wallet.
    final road = only((o) => o.status == OrderStatus.pickedUp);
    await ride.arrive(road.id);
    final given = road.bill.payable + Money.of(30);
    await ride.deliver(road.id, road.deliveryCode!, paidBy: PayMethod.cash, given: given);

    // The open bag: something else for what is missing, and then nothing any more.
    final open = only((o) => o.status == OrderStatus.accepted);
    await expectLater(
      shop.offerInstead(open.id, 'para', 'amox', 1),
      throwsA(isA<AppFault>()),
      reason: 'it needs a prescription',
    );
    await shop.packOrder(open.id);
    await shop.reopenBag(open.id);

    // The failed one was unpacked at once in those days.
    final failed = only((o) => o.status == OrderStatus.returned);
    expect(failed.comingBack, isFalse);
    await expectLater(shop.bagIsBack(failed.id), throwsA(isA<AppFault>()));

    // Money: one refund more, settling up with the rider, and the first count of the drawer.
    final rated = only((o) => o.rating != null);
    expect(rated.refunded, Money.of(20));
    await boss.refundOrder(rated.id, Money.of(5), 'And the box was wet');
    db = (await server.onDisk()).books.db;
    Money sum(LedgerKind kind) => Money(
      db
          .all(Col.ledger)
          .where((e) => e.userId == 'ride1' && e.kind == kind)
          .fold(0, (sum, e) => sum + e.amount),
    );
    await shop.settleRider('ride1', cash: sum(LedgerKind.cash), pay: sum(LedgerKind.earning));
    final close = await shop.closeDay(counted: Money.of(500));
    expect(close.sales - close.back, Money.of(40), reason: 'the sale that was not taken back');

    // Everybody who got packs of the first batch, also from the orders of then.
    await boss.recallBatch('para', 'B1', 'The label is wrong.');
    final buyers = await shop.whoGotBatch('para', 'B1');
    expect(buyers.map((b) => b.orderId), containsAll([rated.id, road.id]));

    await shop.savePurchase({'para': 10});
    // Nobody asked for that in those days.
    expect(await shop.addressesOf('cust'), isEmpty);
    await shop.confirmNumber('cust', phoneOf['cust']!);
    await shop.phoneOrder(
      items: const [CartItem(productId: 'amox', qty: 1)],
      payMethod: PayMethod.cash,
      slot: cust.orderFor(const {'amox': 1}).slot,
      customerId: 'cust',
      addressId: 'home',
      rxChecked: true,
      patientName: 'Leela',
      doctorName: 'Dr. Rao',
    );

    final before = sorted((await server.onDisk()).books.db);
    await server.restart();
    expect(sorted((await server.onDisk()).books.db), before);
  });
}

/// What [old] says and [now] does not, or says differently.
Iterable<String> _lostFrom(Object? old, Object? now, [String at = '']) sync* {
  switch ((old, now)) {
    case (final Map<Object?, Object?> a, final Map<Object?, Object?> b):
      for (final MapEntry(:key, :value) in a.entries) {
        yield* _lostFrom(value, b[key], '$at/$key');
      }
    case (final List<Object?> a, final List<Object?> b) when a.length == b.length:
      for (final (i, value) in a.indexed) {
        yield* _lostFrom(value, b[i], '$at/$i');
      }
    default:
      if (old != now) yield '$at was $old, and is $now';
  }
}
