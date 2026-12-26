import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('an order travels from basket to doorstep', () async {
    final w = World();
    final placed = await w.as('cust').placeOrder(w.draft({'para': 3}, tip: Money.of(10)));

    expect(placed.number, 'P-1001');
    expect(placed.bill.subtotal, Money.of(120));
    expect(placed.bill.total, Money.of(160), reason: '120 + 30 delivery + 10 tip');
    expect(w.product('para').stockOn(w.time), 17, reason: 'stock is held when ordering');

    await w.as('shop1').acceptOrder(placed.id);
    await w.as('shop1').setLinePacked(placed.id, 'para', true);
    await w.as('shop1').packOrder(placed.id);
    await w.as('ride1').takeJob(placed.id);
    await w.as('ride1').pickUp(placed.id, w.order(placed.id).pickupCode!);
    await w.as('ride1').moveRider(const GeoPoint(12.975, 77.642), heading: 40);
    expect(w.order(placed.id).riderAt, const GeoPoint(12.975, 77.642));
    await w.as('ride1').arrive(placed.id);
    await w.as('ride1').deliver(placed.id, w.order(placed.id).deliveryCode!);

    final done = w.order(placed.id);
    expect(done.status, OrderStatus.delivered);
    expect(done.payStatus, PayStatus.paid);
    expect(done.events.map((e) => e.status), [
      OrderStatus.placed,
      OrderStatus.accepted,
      OrderStatus.packed,
      OrderStatus.pickedUp,
      OrderStatus.arrived,
      OrderStatus.delivered,
    ]);
    expect(Money(balanceOf(w.db, 'ride1', LedgerKind.cash)), Money.of(160));
    expect(Money(balanceOf(w.db, 'ride1', LedgerKind.earning)), done.riderPay + Money.of(10));
    expect(w.points('cust'), 2);
    expect(w.product('para').sold, 3);

    await w.as('cust').rateOrder(placed.id, shopStars: 5, riderStars: 4);
    expect(w.user('ride1').rider!.rating, 4);
  });

  test('a fault part-way leaves nothing behind', () async {
    final w = World();
    final before = w.db.toJson().toString();
    await expectLater(
      w.as('cust').placeOrder(w.draft({'para': 2, 'amox': 1})),
      throwsA(isA<AppFault>().having((f) => f.code, 'code', 'needs-rx')),
    );
    await expectLater(
      w.as('cust').placeOrder(w.draft({'para': 2}, expected: Money.of(1))),
      throwsA(isA<AppFault>().having((f) => f.code, 'code', 'price-changed')),
    );
    expect(w.db.toJson().toString(), before);
  });

  test('every record survives a save and a load', () async {
    final w = World();
    await w.as('cust').placeOrder(w.draft({'para': 1}));
    final copy = Db.fromJson(w.db.toJson());
    expect(copy.toJson().toString(), w.db.toJson().toString());
  });

  test('devices only receive what their user may see', () async {
    final w = World();
    final o = await w.as('cust').placeOrder(w.draft({'para': 1}));
    await w.as('shop1').acceptOrder(o.id);

    Order? seenBy(String id) {
      final copy = Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role)));
      return copy.find(Col.orders, o.id);
    }

    expect(seenBy('cust')!.deliveryCode, isNotNull);
    expect(seenBy('cust')!.pickupCode, isNull);
    expect(seenBy('shop1')!.pickupCode, isNotNull);
    expect(seenBy('shop1')!.deliveryCode, isNull);
    expect(seenBy('other'), isNull);

    final offer = seenBy('ride1')!;
    expect(offer.customer.phone, isEmpty, reason: 'no contact details before taking the job');
    expect(offer.address!.line1, isEmpty);
    expect(offer.deliveryCode, isNull);

    await w.as('ride2').takeJob(o.id);
    expect(seenBy('ride1'), isNull, reason: 'taken by someone else');
    expect(seenBy('ride2')!.address!.line1, '12 Lake View');
    expect(seenBy('ride2')!.deliveryCode, isNull, reason: 'the customer must share it');
  });
}
