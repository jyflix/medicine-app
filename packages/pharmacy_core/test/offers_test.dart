import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Something else for an item that the shop does not have.
void main() {
  late World w;
  late Rpc cust, shop;
  setUp(() {
    w = World();
    cust = w.as('cust');
    shop = w.as('shop1');
    w
      ..addProduct('soap', price: 30, mrp: 35, stock: 5)
      ..addProduct('foam', price: 25, mrp: 40, stock: 6)
      ..addProduct('gel', price: 90, mrp: 95, stock: 6);
  });

  /// An order that the shop has said yes to.
  Future<Order> take(
    Map<String, int> of, {
    PayMethod pay = PayMethod.cash,
    bool wallet = false,
    num? with_,
    String? coupon,
  }) async {
    final o = await cust.placeOrder(
      w.draft(
        of,
        pay: pay,
        useWallet: wallet,
        coupon: coupon,
        payWith: with_ == null ? null : Money.of(with_),
      ),
    );
    await shop.acceptOrder(o.id);
    w.db.all(Col.notices).toList().forEach((n) => w.db.remove(Col.notices, n.id));
    return w.order(o.id);
  }

  Future<void> offer(Order o, String instead, {String of = 'soap', int qty = 1}) =>
      shop.offerInstead(o.id, of, instead, qty);
  List<(String, int)> bag(Order o) => [for (final l in w.order(o.id).lines) (l.productId, l.qty)];
  int left(String id) => w.product(id).stockOn(w.time);

  test('the customer is asked, and the bag waits', () async {
    final o = await take({'para': 1, 'soap': 2});
    await shop.setLinePacked(o.id, 'soap', true);
    await offer(o, 'foam', qty: 2);
    final asked = w.order(o.id).offer!;
    expect((asked.productId, asked.insteadId, asked.qty), ('soap', 'foam', 2));
    expect((asked.price, asked.until), (Money.of(25), w.time.add(offerOpenFor)));
    expect(Order.fromJson(w.order(o.id).toJson()).toJson(), w.order(o.id).toJson());
    final n = w.notices('cust').single;
    expect(
      (n.title, n.body, n.route),
      (
        'Something else for soap?',
        'We do not have it. We can send 2 × foam for ₹50 instead. Tell us within 10 minutes, or '
            'we leave it out.',
        Paths.customerOrder(o.id),
      ),
    );
    expect(left('foam'), 6, reason: 'nothing is promised before they say yes');
    final log = w.db.all(Col.audit).last;
    expect((log.action, log.details), ('Offered another item', '2 × foam for soap, ${o.number}'));

    await shop.setLinePacked(o.id, 'para', true);
    expect(w.order(o.id).lineOf('soap')!.packed, isFalse);
    final fault = await w.refuses('offer-open', () => shop.packOrder(o.id));
    expect(
      fault.message,
      'Cust has not answered yet what to do about soap. Wait a little, or take it off the order.',
    );
    await w.refuses('offer-open', () => shop.markPaid(o.id, PayMethod.upi));
    await w.refuses('offer-open', () => offer(o, 'gel', of: 'para'));
    // Put in another way, it is still one question.
    await offer(o, 'gel');
    expect(w.order(o.id).offer!.insteadId, 'gel');
    expect(w.notices('cust').single.body, contains('1 × gel for ₹90'));
  });

  test('with yes it takes the place of the other', () async {
    final o = await take({'soap': 2, 'para': 1}, with_: 200);
    await offer(o, 'gel', qty: 2);
    final preview = offerPreview(
      w.order(o.id),
      o.lineOf('soap')!,
      w.product('gel'),
      2,
      shop: w.db.shop,
    );
    expect((preview.bill.total, preview.more), (Money.of(250), Money.of(120)));
    w.db.put(Col.products, w.product('gel').copyWith(price: Money.of(99)));
    await cust.answerOffer(o.id, yes: true);
    final now = w.order(o.id);
    expect(bag(o), [('gel', 2), ('para', 1)]);
    expect(now.bill.toJson(), preview.bill.toJson(), reason: 'for the price they said yes to');
    expect((now.offer, now.payStatus), (null, PayStatus.due));
    expect(now.payWith, null, reason: '₹200 is not enough any more');
    expect((left('gel'), left('soap')), (4, 3), reason: 'the soap was not there');
    expect(now.lines.first.packed, isFalse);
    expect(w.notices('cust'), isEmpty);
    final n = w.notices('shop1').single;
    expect(
      (n.title, n.body, n.route),
      (
        'Cust takes gel',
        '2 × gel instead of soap on ${o.number}. The total is ₹250.',
        Paths.shopOrder(o.id),
      ),
    );
    await shop.assignRider(o.id, 'ride1');
    await w.advance(o.id, OrderStatus.delivered);
    expect(w.entries('ride1', LedgerKind.cash).single.amount, 25000);
    expect((w.product('gel').sold, w.product('soap').sold), (2, 0));
  });

  test('with no it is left out', () async {
    final o = await take({'para': 1, 'soap': 2});
    await offer(o, 'foam');
    await cust.answerOffer(o.id, yes: false);
    expect(bag(o), [('para', 1)]);
    expect((w.order(o.id).offer, w.order(o.id).bill.total), (null, Money.of(70)));
    final n = w.notices('cust').single;
    expect(
      (n.title, n.body),
      ('soap is out of stock', 'We took it off ${o.number}. Your new total is ₹70.'),
    );
    final told = w.notices('shop1').single;
    expect(
      (told.title, told.body),
      ('Cust does not want foam', 'soap is off ${o.number} now. The total is ₹70.'),
    );
    await w.advance(o.id, OrderStatus.packed);
    final fault = await w.refuses('wrong-step', () => cust.answerOffer(o.id, yes: true));
    expect(fault.message, 'That is settled already. Your order shows what is in it.');
  });

  test('after ten minutes the bag goes on without it', () async {
    final o = await take({'para': 1, 'soap': 2});
    await offer(o, 'foam');
    w.time = w.time.add(offerOpenFor - const Duration(seconds: 1));
    w.engine.tick();
    expect(w.order(o.id).offer, isNotNull);
    w.time = w.time.add(const Duration(seconds: 1));
    w.engine.tick();
    expect((bag(o).length, w.order(o.id).offer), (1, null));
    expect(w.notices('shop1').single.title, 'No answer from Cust');
    expect(w.notices('cust').single.title, 'soap is out of stock');
    w.engine.tick();
    expect(w.notices('shop1'), hasLength(1));
  });

  test('when it is the only item, somebody has to call', () async {
    final o = await take({'soap': 2});
    await offer(o, 'foam');
    expect(w.notices('cust').single.body, endsWith('within 10 minutes, or we call you.'));
    await cust.answerOffer(o.id, yes: false);
    expect(bag(o), [('soap', 2)]);
    expect(w.order(o.id).offer, isNull);
    expect(w.notices('cust'), isEmpty);
    expect(
      w.notices('shop1').single.body,
      'soap is all there is on ${o.number}. Call them, or cancel it.',
    );
    await offer(o, 'gel');
    await cust.answerOffer(o.id, yes: true);
    expect(bag(o), [('gel', 1)]);
  });

  group('when it is paid', () {
    test('it may not cost more, and what is over goes back', () async {
      w.give('cust', LedgerKind.wallet, 50000);
      final o = await take({'para': 1, 'soap': 2}, pay: PayMethod.wallet);
      expect(w.wallet('cust'), Money.of(370));
      final fault = await w.refuses('bad-offer', () => offer(o, 'gel'));
      expect(
        fault.message,
        '${o.number} is paid already, and this would cost ₹30 more. Choose one that does not.',
      );
      await offer(o, 'foam', qty: 2);
      await cust.answerOffer(o.id, yes: true);
      expect((w.wallet('cust'), w.order(o.id).bill.total), (Money.of(380), Money.of(120)));
      expect(w.entries('cust', LedgerKind.wallet).last.title, 'foam instead of soap');
      expect(w.order(o.id).payStatus, PayStatus.paid);
    });

    test('a coupon and points keep what they were worth', () async {
      w
        ..addCoupon('TEN', CouponKind.percent, value: 10)
        ..give('cust', LedgerKind.points, 20);
      final o = await cust.placeOrder(w.draft({'para': 2, 'soap': 4}, coupon: 'TEN', points: 20));
      expect(o.bill.couponOff, Money.of(20));
      await shop.acceptOrder(o.id);
      await offer(o, 'gel', qty: 4);
      await cust.answerOffer(o.id, yes: true);
      final dear = w.order(o.id).bill;
      expect((dear.couponOff, dear.pointsUsed), (Money.of(20), 20), reason: 'as promised');
      expect(dear.total, Money.of(80 + 360 - 20 - 20 + 30));
    });
  });

  test('it is only offered where the shop may choose', () async {
    w.addProduct('amox2', price: 100, mrp: 150, stock: 10, needsRx: true);
    final o = await take({'para': 1, 'soap': 1});
    Future<String> no(String code, String instead, {String of = 'soap', int qty = 1}) async =>
        (await w.refuses(code, () => offer(o, instead, of: of, qty: qty))).message;
    expect(await no('bad-offer', 'para'), 'para is on ${o.number} already. Choose another one.');
    expect(await no('bad-offer', 'soap'), 'soap is on ${o.number} already. Choose another one.');
    expect(await no('bad-offer', 'amox2'), 'amox2 needs a prescription. Choose one that does not.');
    expect(await no('out-of-stock', 'foam', qty: 7), 'Only 6 of foam left.');
    await no('out-of-stock', 'made-up');
    await no('bad-input', 'foam', qty: 0);
    await no('not-found', 'foam', of: 'gel');

    final rx = await w.prescription();
    final strict = await cust.placeOrder(w.draft({'amox': 1}, rx: rx));
    await w.refuses('wrong-step', () => shop.offerInstead(strict.id, 'amox', 'foam', 1));
    await shop.acceptOrder(strict.id);
    final fault = await w.refuses('bad-offer', () => offer(strict, 'foam', of: 'amox'));
    expect(
      fault.message,
      'amox is on prescription, so another one is for the doctor to choose. Please call Cust.',
    );

    final rang = await shop.phoneOrder(
      items: const [CartItem(productId: 'soap', qty: 1)],
      payMethod: PayMethod.cash,
      slot: w.express,
      address: w.db.get(Col.addresses, 'home').copyWith(recipient: 'Mrs. Pinto'),
    );
    final nobody = await w.refuses('bad-offer', () => offer(rang, 'foam'));
    expect(nobody.message, 'Mrs. Pinto has no account to ask. Please call them.');

    await w.advance(o.id, OrderStatus.packed);
    await w.refuses('wrong-step', () => offer(o, 'foam'));
  });

  test('only they can answer, and riders hear nothing of it', () async {
    final o = await take({'para': 1, 'soap': 1});
    await shop.assignRider(o.id, 'ride1');
    await offer(o, 'foam');
    await w.refuses('not-found', () => w.as('other').answerOffer(o.id, yes: true));
    Order? seen(String user) =>
        viewOf((id: user, role: w.user(user).role), Col.orders, w.order(o.id)) as Order?;
    for (final id in ['cust', 'shop1', 'boss', 'help']) {
      expect(seen(id)!.offer, isNotNull, reason: id);
    }
    expect(seen('ride1')!.offer, isNull);
  });

  test('the question is over when the item turns up, goes, or the order ends', () async {
    Future<Order> asked() async {
      final o = await take({'para': 1, 'soap': 1});
      await offer(o, 'foam');
      expect(w.notices('cust'), hasLength(1));
      return o;
    }

    final found = await asked();
    await shop.setLinePacked(found.id, 'soap', true);
    expect(w.order(found.id).offer, isNull);
    expect(w.notices('cust'), isEmpty);
    final gone = await asked();
    await shop.dropLine(gone.id, 'para');
    expect(w.order(gone.id).offer, isNotNull, reason: 'that was about something else');
    final dropped = await asked();
    await shop.dropLine(dropped.id, 'soap');
    expect(w.order(dropped.id).offer, isNull);
    expect(w.notices('cust').single.title, 'soap is out of stock');
    final over = await asked();
    await cust.cancelOrder(over.id, 'Never mind');
    expect(w.order(over.id).offer, isNull);
    expect(w.notices('cust'), isEmpty);
    expect(left('foam'), 6);
  });

  test('yes comes too late for the last one', () async {
    final o = await take({'para': 1, 'soap': 1});
    await offer(o, 'foam', qty: 3);
    await shop.counterSale(
      items: const [CartItem(productId: 'foam', qty: 5)],
      method: PayMethod.cash,
    );
    final fault = await w.refuses('out-of-stock', () => cust.answerOffer(o.id, yes: true));
    expect(fault.message, 'Only 1 of foam left.');
    await cust.answerOffer(o.id, yes: false);
    expect(bag(o), [('para', 1)]);
  });

  test('two makers with one name are told apart', () async {
    final soap = w.product('soap');
    w.db.put(Col.products, w.product('foam').copyWith(name: soap.name, maker: 'Suryanil'));
    final o = await take({'para': 1, 'soap': 1});
    await offer(o, 'foam');
    expect(w.notices('cust').single.body, contains('1 × soap by Suryanil for ₹25'));
  });
}
