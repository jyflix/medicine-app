import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// A delivery failed, and the bag has to come back to the shop.
void main() {
  late World w;
  late Rpc shop, rider;
  setUp(() {
    w = World()
      ..addProduct('insulin', price: 167, mrp: 178, stock: 6, needsRx: true, cold: true)
      ..addProduct('soap', price: 60, mrp: 70, stock: 10);
    shop = w.as('shop1');
    rider = w.as('ride1');
  });

  int left(String id) => w.product(id).stockOn(w.time);
  List<String> titles(String id) => [for (final n in w.notices(id)) n.title];
  Order seenBy(String id, String order) =>
      (Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role)))).get(Col.orders, order);

  /// Two of soap, one of insulin and one of para that nobody took.
  Future<Order> failed({Rpc? by}) async {
    final rx = await w.prescription();
    final o = await w.orderAt(
      OrderStatus.arrived,
      of: w.draft({'soap': 2, 'insulin': 1, 'para': 1}, rx: rx),
    );
    await (by ?? rider).failDelivery(o.id, 'Nobody was home');
    return w.order(o.id);
  }

  test('nobody can buy what is still in the rider’s box', () async {
    final o = await failed();
    expect((o.status, o.comingBack, o.backAt), (OrderStatus.returned, true, null));
    expect((left('soap'), left('insulin'), left('para')), (8, 5, 19));
    expect(titles('shop1'), contains('${o.number} is coming back'));
  });

  test('every item goes back on the shelf or is thrown away', () async {
    final o = await failed();
    expect(notForShelf(o, w.time), ['insulin'], reason: 'It was out of the fridge');
    w.time = w.time.add(const Duration(minutes: 25));
    await shop.bagIsBack(o.id, waste: notForShelf(o, w.time));
    expect((left('soap'), left('insulin'), left('para')), (10, 5, 20));
    final back = w.order(o.id);
    expect((back.comingBack, back.backAt), (false, w.time));
    expect((back.status, back.lines.length), (OrderStatus.returned, 3));
    expect(titles('shop1').where((t) => t.contains('coming back')), isEmpty);
    final entry = w.db.all(Col.audit).last;
    expect(
      (entry.action, entry.details, entry.subjectId, entry.actorId),
      ('Unpacked a bag that came back', '${o.number}. Thrown away: 1 × insulin', o.id, 'shop1'),
    );
  });

  test('what is fine needs no word about waste', () async {
    final o = await w.orderAt(OrderStatus.returned);
    await shop.bagIsBack(o.id);
    expect(left('para'), 20);
    expect(w.db.all(Col.audit).last.details, o.number);
  });

  test('what went out of date on the way is not for the shelf either', () async {
    w.addProduct('short', price: 60, mrp: 70, stock: 4, expiry: DateTime(2026, 6, 16));
    final o = await w.orderAt(OrderStatus.returned, of: w.draft({'short': 1, 'soap': 1}));
    expect(notForShelf(o, w.time), isEmpty);
    expect(notForShelf(o, w.time.add(const Duration(days: 2))), ['short']);
  });

  test('a bag is unpacked once, by whoever is quicker', () async {
    final o = await failed();
    await shop.bagIsBack(o.id);
    final late = await w.refuses('wrong-step', () => w.as('boss').bagIsBack(o.id));
    expect(late.message, '${o.number} is already unpacked.');
    expect((left('soap'), left('insulin')), (10, 6));
  });

  test('only a bag that went out can come back', () async {
    Future<String> why(OrderStatus status) async {
      final o = await w.orderAt(status);
      final fault = await w.refuses('wrong-step', () => shop.bagIsBack(o.id));
      return fault.message.replaceAll(o.number, 'It');
    }

    expect(await why(OrderStatus.accepted), 'It has not left the shop yet.');
    expect(await why(OrderStatus.pickedUp), 'It is still on its way to the customer.');
    expect(await why(OrderStatus.delivered), 'It was already delivered.');
    expect(await why(OrderStatus.cancelled), 'It was cancelled.');
    final o = await failed();
    await w.refuses('not-found', () => shop.bagIsBack(o.id, waste: ['amox']));
    await w.refuses('not-found', () => shop.bagIsBack('gone'));
    for (final id in ['ride1', 'cust', 'help']) {
      await w.refuses('denied', () => w.as(id).bagIsBack(o.id));
    }
  });

  test('the rider sees when it is done, and the customer has no part in it', () async {
    final o = await failed();
    expect((seenBy('ride1', o.id).comingBack, seenBy('shop1', o.id).comingBack), (true, true));
    expect((seenBy('cust', o.id).comingBack, seenBy('cust', o.id).backAt), (false, null));
    await shop.bagIsBack(o.id);
    expect(seenBy('ride1', o.id).comingBack, isFalse);
    expect(seenBy('ride1', o.id).backAt, w.time);
    expect(seenBy('cust', o.id).backAt, null);
    // They can start on the next one either way.
    expect(w.user('ride1').rider!.online, isTrue);
  });

  test('a rider hears that the shop closed the trip, until the bag is here', () async {
    final o = await failed(by: shop);
    expect(titles('ride1'), contains('The shop closed ${o.number}'));
    expect(titles('shop1').where((t) => t.contains('coming back')), isEmpty, reason: 'They did it');
    await shop.bagIsBack(o.id);
    expect(titles('ride1').where((t) => t.contains(o.number)), isEmpty);
  });

  test('the shop is reminded of it once, after two hours', () async {
    w.addUser('shop2', Role.shopkeeper, '9000000077');
    final o = await failed();
    void tickAfter(int minutes) {
      w.time = w.time.add(Duration(minutes: minutes));
      w.engine.tick();
    }

    Iterable<Notice> asked(String id) =>
        w.notices(id).where((n) => n.title == '${o.number} is not back yet');
    tickAfter(119);
    expect(asked('shop1'), isEmpty);
    tickAfter(2);
    expect(asked('shop1').single.body, 'Ask Person ride1 for the bag. If it is here, unpack it.');
    expect(asked('shop1').single.route, Paths.shopOrder(o.id));
    tickAfter(300);
    expect((asked('shop1').length, asked('shop2').length), (1, 1));
    await shop.bagIsBack(o.id);
    expect([...asked('shop1'), ...asked('shop2')], isEmpty);
    tickAfter(300);
    expect(asked('shop1'), isEmpty);
  });

  test('no reminder at night', () async {
    w.setShop((s) => s.copyWith(opensAt: 480, closesAt: 1260));
    final o = await failed();
    w.time = DateTime(2026, 6, 15, 23);
    w.engine.tick();
    expect(titles('shop1'), isNot(contains('${o.number} is not back yet')));
    w.time = DateTime(2026, 6, 16, 8, 5);
    w.engine.tick();
    expect(titles('shop1'), contains('${o.number} is not back yet'));
  });

  test('recalled packs in it join the others that may not be sold', () async {
    final o = await failed();
    await shop.recallBatch('para', 'B1', 'Wrong label');
    expect(w.order(o.id).hasRecalled, isTrue, reason: 'Whoever unpacks it can see that');
    await shop.bagIsBack(o.id);
    final row = w.product('para').batches.single;
    expect((row.qty, row.recalled != null), (20, true));
    expect(left('para'), 0);
  });

  test('a rider brings the bag back before they leave for good', () async {
    final o = await failed();
    await shop.payRider('ride1', o.riderPay);
    final fault = await w.refuses('busy', () => rider.deleteAccount('secret1'));
    expect(fault.message, 'Please bring ${o.number} back to the shop first.');
    await shop.bagIsBack(o.id);
    await rider.deleteAccount('secret1');
    expect(w.db.find(Col.users, 'ride1'), null);
  });

  test('a customer who left does not keep it from the shelf', () async {
    final o = await failed();
    await w.as('cust').deleteAccount('secret1');
    await shop.bagIsBack(o.id, waste: ['insulin']);
    expect((left('soap'), left('insulin')), (10, 5));
  });

  test('is on the shop’s phones for as long as it is out', () async {
    final o = await failed();
    w.time = w.time.add(const Duration(days: 200));
    expect(seenBy('shop1', o.id).comingBack, isTrue);
  });

  test('orders from before the change are not waited for', () async {
    final o = await failed();
    final old = Order.fromJson(o.toJson()..remove('comingBack'));
    expect((old.comingBack, old.backAt), (false, null));
    w.db.put(Col.orders, old);
    await w.refuses('wrong-step', () => shop.bagIsBack(o.id));
    w.time = w.time.add(const Duration(hours: 5));
    w.engine.tick();
    expect(titles('shop1'), isNot(contains('${o.number} is not back yet')));
  });
}
