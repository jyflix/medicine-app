import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Somebody counts the cash in the shop at the end of the day.
void main() {
  late World w;
  late Rpc shop;
  setUp(() {
    w = World()..addProduct('soap', price: 60, mrp: 70, stock: 50);
    shop = w.as('shop1');
  });

  /// What should be in it, worked out from what [on] has on their phone.
  DayClose drawer({String on = 'shop1', Money? opening}) {
    final phone = Db()..apply(w.engine.snapshot((id: on, role: w.user(on).role)));
    return drawerSince(
      phone.all(Col.dayCloses),
      shop: phone.shop,
      orders: phone.all(Col.orders),
      ledger: phone.all(Col.ledger),
      now: w.time,
      opening: opening,
    );
  }

  Future<Order> sell(int packs, [PayMethod method = PayMethod.cash]) => shop.counterSale(
    items: [CartItem(productId: 'soap', qty: packs)],
    method: method,
  );
  void later({int days = 0, int hours = 0, int minutes = 1}) =>
      w.time = w.time.add(Duration(days: days, hours: hours, minutes: minutes));
  List<String> audit() => [
    for (final a in w.db.all(Col.audit))
      if (a.action == 'Counted the drawer') a.details,
  ];

  test('knows of sales that the first version took back, which did not write down how', () async {
    final sale = await sell(2);
    w.db.put(Col.orders, sale.copyWith(status: OrderStatus.cancelled, refunded: Money.of(120)));
    later();
    expect(
      (drawer().sales, drawer().back, drawer().expected),
      (Money.of(120), Money.of(120), Money.zero),
    );
  });

  test('knows every way that cash comes in and goes out', () async {
    final first = await sell(4);
    await sell(3, PayMethod.upi);
    expect(drawer().sales, Money.of(240));

    // Collected at the door, and handed in. Before that it is with the rider.
    final o = await w.orderAt(OrderStatus.delivered, of: w.draft({'soap': 2}));
    later();
    expect(drawer().expected, Money.of(240));
    final collected = Money(balanceOf(w.db, 'ride1', LedgerKind.cash));
    expect(collected, o.bill.payable);
    await shop.settleCash('ride1', collected);
    later();
    expect(drawer().fromRiders, collected);

    // Half of what the rider earned comes out of the drawer, the rest goes by UPI.
    final earned = balanceOf(w.db, 'ride1', LedgerKind.earning);
    await shop.payRider('ride1', Money(earned ~/ 2));
    await shop.payRider('ride1', Money(earned - earned ~/ 2), by: PayMethod.upi);
    later();
    expect(drawer().toRiders, Money(earned ~/ 2));

    // One pack comes back for cash, another refund goes into the wallet, and a sale was a mistake.
    await shop.refundOrder(first.id, Money.of(60), 'Broken', how: RefundWay.cash);
    await w.as('help').refundOrder(o.id, Money.of(60), 'Broken');
    later();
    expect(drawer().back, Money.of(60));
    final wrong = await sell(5);
    await shop.cancelOrder(wrong.id, 'Rung up wrongly');
    later();
    expect((drawer().sales, drawer().back), (Money.of(540), Money.of(360)));

    final due = Money.of(180) + collected - Money(earned ~/ 2);
    expect(drawer().expected, due);
    expect(drawer(on: 'boss').toJson(), drawer().toJson());
    final close = await shop.closeDay(counted: due, expected: due);
    expect(close.toJson(), {...drawer().toJson(), 'byName': 'Person shop1'});
    expect(close.verdict, 'It fits');
    expect(audit(), ['$due. It fits']);
  });

  test('holds what somebody brought to the shop for a delivery', () async {
    final o = await w.orderAt(OrderStatus.accepted, of: w.draft({'soap': 2, 'para': 1}));
    final due = o.bill.payable;
    await shop.markPaid(o.id, PayMethod.cash);
    later();
    expect(drawer().sales, due);
    // The difference goes into the wallet, so all of it is still there.
    await shop.dropLine(o.id, 'para');
    expect(w.order(o.id).bill.payable, lessThan(due));
    expect(drawer().sales, due);
    final other = await w.orderAt(OrderStatus.accepted, of: w.draft({'soap': 1}));
    await shop.markPaid(other.id, PayMethod.upi);
    later();
    expect(drawer().sales, due);

    for (final (id, sees) in [('shop1', true), ('boss', true), ('cust', false), ('ride1', false)]) {
      final phone = Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role)));
      expect(phone.get(Col.orders, o.id).tillCash != null, sees, reason: id);
    }
    expect(Order.fromJson(w.order(o.id).toJson()).tillCash, (at: o.createdAt, amount: due));
    expect(o.toJson().keys, isNot(contains('tillCash')));
  });

  test('goes on where the last count left off', () async {
    await sell(1);
    later(hours: 11);
    var close = await shop.closeDay(counted: Money.of(1060), opening: Money.of(1000));
    expect((close.expected, close.since), (Money.of(1060), DateTime(2026, 6, 15)));

    // Nobody counts on the next day.
    later(days: 1);
    await sell(2);
    later(days: 1);
    final next = drawer();
    expect((next.day, next.since), (DateTime(2026, 6, 17), close.at));
    expect((next.opening, next.expected), (Money.of(1060), Money.of(1180)));

    // Some of it went to the bank.
    expect(drawer(opening: Money.of(500)).expected, Money.of(620));
    close = await shop.closeDay(
      counted: Money.of(600),
      opening: Money.of(500),
      note: 'Wrong change',
    );
    expect((close.difference, close.verdict), (Money.of(-20), '₹20 short'));
    expect(w.db.all(Col.dayCloses), hasLength(2));
    expect(audit().last, '₹600. ₹20 short. Wrong change');
    later(days: 1);
    expect(drawer().opening, Money.of(600), reason: 'What is there, not what should be');
  });

  test('counted again on the same day is one count', () async {
    await shop.closeDay(counted: Money.of(480), opening: Money.of(500));
    later(hours: 3);
    await sell(1);
    later();
    final again = drawer();
    expect((again.opening, again.expected), (Money.of(500), Money.of(560)));
    final close = await w.as('boss').closeDay(counted: Money.of(565));
    expect(w.db.all(Col.dayCloses).single.toJson(), close.toJson());
    expect((close.verdict, close.byName), ('₹5 too much', 'Person boss'));
    expect(audit(), ['₹480. ₹20 short', '₹565. ₹5 too much']);
  });

  test('sent again because the answer got lost is one line in the log', () async {
    await sell(4);
    final first = await shop.closeDay(counted: Money.of(700), note: 'A note got wet');
    later();
    final again = await shop.closeDay(counted: Money.of(700), note: 'A note got wet');
    expect(again.toJson(), first.toJson());
    expect((audit().length, w.db.all(Col.dayCloses).length), (1, 1));

    // A colleague who counts after them is somebody else, and so is a new count after a sale.
    await w.as('boss').closeDay(counted: Money.of(700), note: 'A note got wet');
    expect((audit().length, w.db.all(Col.dayCloses).single.byName), (2, w.user('boss').name));
    await sell(1);
    await w.as('boss').closeDay(counted: Money.of(700), note: 'A note got wet');
    expect((audit().length, w.db.all(Col.dayCloses).length), (3, 1));
  });

  test('after midnight belongs to the evening before', () async {
    w.setShop((s) => s.copyWith(opensAt: 480, closesAt: 1320));
    await sell(1);
    w.time = DateTime(2026, 6, 16, 0, 20);
    expect(drawer().day, DateTime(2026, 6, 15));
    await shop.closeDay(counted: Money.of(60));
    w.time = DateTime(2026, 6, 16, 8);
    expect((drawer().day, drawer().since), (DateTime(2026, 6, 16), DateTime(2026, 6, 16, 0, 20)));
    expect((drawer().opening, drawer().sales), (Money.of(60), Money.zero));
  });

  test('that nobody counted for a month starts from nothing', () async {
    await shop.closeDay(counted: Money.of(900));
    later(days: 20);
    await sell(1);
    later(days: 11);
    expect(drawer().expected, Money.of(960));
    later(days: 1);
    expect((drawer().opening, drawer().sales), (Money.zero, Money.zero));
    expect(drawer().since, DateTime(2026, 7, 17));
  });

  test('is counted again when something was sold in between', () async {
    await sell(1);
    later();
    final seen = drawer().expected;
    await w
        .as('boss')
        .counterSale(
          items: const [CartItem(productId: 'soap', qty: 1)],
          method: PayMethod.cash,
        );
    later();
    final late = await w.refuses('changed', () => shop.closeDay(counted: seen, expected: seen));
    expect(
      late.message,
      'Money came or went while you counted. It should be ₹120 now. Count again.',
    );
    expect(w.db.all(Col.dayCloses), isEmpty);
    await shop.closeDay(counted: Money.of(120), expected: drawer().expected);
  });

  test('fits on a phone whose clock is behind', () async {
    await sell(1);
    DayClose at(DateTime now, {DateTime? until}) => drawerSince(
      const [],
      shop: w.db.shop,
      orders: w.db.all(Col.orders),
      ledger: const [],
      now: now,
      until: until,
    );
    final early = w.time.subtract(const Duration(minutes: 5));
    expect(at(early).sales, Money.of(60));
    expect(at(w.time, until: early).sales, Money.zero, reason: 'as it was five minutes ago');
    await shop.closeDay(counted: Money.of(60), expected: at(early).expected);
  });

  test('can be empty, but never hold less than nothing', () async {
    await shop.closeDay(counted: Money.zero);
    expect(drawer().verdict, 'It fits');
    for (final (counted, opening) in [
      (Money(-1), null),
      (Money(1000000001), null),
      (Money.zero, Money(-1)),
      (Money.zero, Money(1000000001)),
    ]) {
      await w.refuses('bad-input', () => shop.closeDay(counted: counted, opening: opening));
    }
    await w.refuses('bad-input', () => shop.closeDay(counted: Money.zero, note: 'x' * 201));
  });

  test('is the business of the shop alone', () async {
    await shop.closeDay(counted: Money.of(5));
    for (final id in ['cust', 'ride1', 'help']) {
      final phone = Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role)));
      expect(phone.all(Col.dayCloses), isEmpty, reason: id);
      await w.refuses('denied', () => w.as(id).closeDay(counted: Money.zero));
    }
  });

  test('forgets who counted it when they leave', () async {
    await shop.closeDay(counted: Money.of(5), note: 'Ask 90000 00003');
    later(days: 1);
    await w.as('boss').closeDay(counted: Money.of(5), note: 'All there');
    await shop.deleteAccount('secret1');
    expect(
      [for (final c in w.db.all(Col.dayCloses)) (c.byName, c.note)],
      [('Former team member', 'Ask Former team member'), ('Person boss', 'All there')],
    );
  });

  test('takes entries from before the shop wrote down how it paid as cash', () {
    LedgerEntry entry(String id, LedgerKind kind, int amount, [PayMethod? by]) => LedgerEntry(
      id: id,
      userId: 'ride1',
      kind: kind,
      amount: amount,
      title: 'T',
      paidBy: by,
      at: w.time,
    );
    final due = drawerSince(
      const [],
      shop: w.db.shop,
      orders: const [],
      ledger: [
        entry('a', LedgerKind.cash, 5000),
        entry('b', LedgerKind.cash, -4000),
        entry('c', LedgerKind.earning, 3000),
        entry('d', LedgerKind.earning, -300),
        entry('e', LedgerKind.earning, -50, PayMethod.cash),
        entry('f', LedgerKind.earning, -7, PayMethod.upi),
        entry('g', LedgerKind.wallet, -900),
      ],
      now: w.time,
    );
    expect((due.fromRiders, due.toRiders), (const Money(4000), const Money(350)));
    expect(DayClose.fromJson(due.toJson()).toJson(), due.toJson());
  });

  test('always holds every coin that a crowd put in and took out', () async {
    var moves = 0, counts = 0;
    for (var story = 1; story <= 3; story++) {
      final w = World(testMoney: true), crowd = Crowd(w, story), seen = <String>{};
      final moved = <(DateTime, int)>[];
      void once(String what, DateTime at, int amount) {
        if (seen.add(what)) moved.add((at, amount));
      }

      w.engine.changes.listen((touched) {
        for (final o
            in w.db.all(Col.orders).where((o) => touched[Col.orders]?.contains(o.id) ?? false)) {
          final due = o.bill.payable.minor;
          if (o.isCounter && o.payMethod == PayMethod.cash) once(o.id, w.time, due);
          if (o.tillCash != null) once('${o.id} till', w.time, due);
          for (final (i, r) in o.refunds.indexed) {
            if (r.how == RefundWay.cash) once('${o.id} back $i', w.time, -r.amount.minor);
          }
        }
        for (final id in touched[Col.ledger] ?? const <String>{}) {
          final e = w.db.find(Col.ledger, id);
          if (e == null || e.amount >= 0) continue;
          if (e.kind == LedgerKind.cash) once(id, w.time, -e.amount);
          final paid = e.kind == LedgerKind.earning && e.paidBy == PayMethod.cash;
          if (paid) once(id, w.time, e.amount);
        }
      });
      for (var step = 0; step < 1200; step++) {
        await crowd.step();
        if (step % 20 > 0) continue;
        final due = drawerSince(
          w.db.all(Col.dayCloses),
          shop: w.db.shop,
          orders: w.db.all(Col.orders),
          ledger: w.db.all(Col.ledger),
          now: w.time,
        );
        final sum = moved.where((m) => m.$1.isAfter(due.since)).fold(0, (t, m) => t + m.$2);
        expect((due.expected - due.opening).minor, sum, reason: 'step $step of story $story');
      }
      moves += moved.length;
      counts += crowd.done['closeDay'] ?? 0;
    }
    expect((moves > 20, counts > 3), (true, true), reason: '$moves moves and $counts counts');
  });
}
