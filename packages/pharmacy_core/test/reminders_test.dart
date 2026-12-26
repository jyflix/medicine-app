import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Orders that get stuck are brought up once, to the people who can do something about it.
void main() {
  late World w;
  setUp(() => w = World());

  /// What the shop was reminded of in the next [minutes], one tick a minute.
  List<String> reminders({int minutes = 1, String of = 'shop1'}) {
    final before = {for (final n in w.db.all(Col.notices)) n.id};
    for (var i = 0; i < minutes; i++) {
      w.time = w.time.add(const Duration(minutes: 1));
      w.engine.tick();
    }
    return [
      for (final n in w.db.all(Col.notices))
        if (n.userId == of && !before.contains(n.id)) n.title,
    ];
  }

  test('an order nobody has accepted', () async {
    final o = await w.orderAt(OrderStatus.placed);
    expect(reminders(minutes: 4), isEmpty);
    expect(reminders(minutes: 1), ['${o.number} is waiting for your yes']);
    expect(reminders(minutes: 60), isEmpty, reason: 'Once is enough');
    final notice = w.db.all(Col.notices).last;
    expect((notice.body, notice.route), (o.summary, Paths.shopOrder(o.id)));
    expect(notice.kind, NoticeKind.order);
  });

  test('a packed order that no rider takes', () async {
    final o = await w.orderAt(OrderStatus.packed, rider: null);
    expect(reminders(minutes: 9), isEmpty);
    expect(reminders(minutes: 1), ['Nobody has taken ${o.number} yet']);
    expect(reminders(minutes: 60), isEmpty);

    final taken = await w.orderAt(OrderStatus.packed);
    expect(taken.rider, isNotNull);
    expect(reminders(minutes: 60), isEmpty, reason: 'It has a rider');
  });

  test('an order for later, an hour before it leaves', () async {
    final slot = slotsFrom(w.db.shop, w.time).firstWhere((s) => s.start.hour >= 15);
    final o = await w.orderAt(
      OrderStatus.accepted,
      of: w.draft({'para': 2}, slot: slot),
      rider: null,
    );
    final untilPacking = slot.start.difference(w.time).inMinutes - 60;
    expect(reminders(minutes: untilPacking - 1), isEmpty);
    expect(reminders(minutes: 1), ['Time to pack ${o.number}']);
    expect(reminders(minutes: 10), isEmpty);

    // Packed well ahead: riders have until half an hour before.
    await w.advance(o.id, OrderStatus.packed, rider: null);
    expect(reminders(minutes: 19), isEmpty);
    expect(reminders(minutes: 1), ['Nobody has taken ${o.number} yet']);
  });

  test('a rider who has been out for very long', () async {
    final o = await w.orderAt(OrderStatus.pickedUp);
    expect(reminders(minutes: 89), isEmpty);
    expect(reminders(minutes: 1), ['${o.number} has been on the road for a long time']);
    expect(w.db.all(Col.notices).last.body, 'Call Person ride1 to ask how it is going.');
  });

  test('not at night, but first thing in the morning', () async {
    final o = await w.orderAt(OrderStatus.placed);
    final closes = w.db.shop.closesAt;
    w.time = DateTime(2026, 6, 15, closes ~/ 60, closes % 60);
    expect(reminders(minutes: 120), isEmpty);
    final opens = w.db.shop.opensAt;
    w.time = DateTime(2026, 6, 16, opens ~/ 60, opens % 60);
    expect(reminders(), ['${o.number} is waiting for your yes']);
  });

  test('nothing about orders that are over or sold at the counter', () async {
    await w.orderAt(OrderStatus.delivered);
    final o = await w.orderAt(OrderStatus.placed);
    await w.as('cust').cancelOrder(o.id, 'Changed my mind');
    await w
        .as('shop1')
        .counterSale(
          items: const [CartItem(productId: 'para', qty: 1)],
          method: PayMethod.cash,
        );
    expect(reminders(minutes: 200), isEmpty);
  });

  test('reach the owner when nobody else runs the shop', () async {
    final o = await w.orderAt(OrderStatus.placed);
    expect(reminders(minutes: 5, of: 'boss'), isEmpty, reason: 'There is a shopkeeper');
    await w.as('boss').setUserStatus('shop1', UserStatus.blocked);
    final next = await w.as('cust').placeOrder(w.draft({'para': 1}));
    expect(w.db.all(Col.notices).where((n) => n.userId == 'boss').map((n) => n.title), [
      'New order ${next.number}',
    ]);
    expect(reminders(minutes: 5, of: 'boss'), [
      '${o.number} is waiting for your yes',
      '${next.number} is waiting for your yes',
    ]);
  });

  test('push out old news: everybody keeps their latest hundred', () async {
    void tell(String who, int n) => w.db.put(
      Col.notices,
      Notice(
        id: '$who$n',
        userId: who,
        kind: NoticeKind.offer,
        title: '$n',
        at: w.time.add(Duration(minutes: n)),
      ),
    );
    // The oldest is not always the first in the list.
    for (var n = 0; n < 130; n++) {
      tell('cust', n * 37 % 130);
    }
    for (var n = 0; n < Engine.noticesKept; n++) {
      tell('other', n);
    }
    final phone = Db()..apply(w.engine.snapshot((id: 'cust', role: Role.customer)));
    final listening = w.engine.changes.listen(
      (touched) => phone.apply(w.engine.delta((id: 'cust', role: Role.customer), touched)),
    );
    w.engine.tick();
    await listening.cancel();
    expect({for (final n in w.notices('cust')) n.title}, {for (var n = 30; n < 130; n++) '$n'});
    expect(phone.all(Col.notices), hasLength(Engine.noticesKept));
    expect(w.notices('other'), hasLength(Engine.noticesKept));
  });

  test('cost nothing when nothing is due', () async {
    await w.orderAt(OrderStatus.accepted);
    final before = w.everything;
    var news = 0;
    final listening = w.engine.changes.listen((_) => news++);
    reminders(minutes: 30);
    expect(w.everything, before);
    expect(news, 0);
    await listening.cancel();
  });
}
