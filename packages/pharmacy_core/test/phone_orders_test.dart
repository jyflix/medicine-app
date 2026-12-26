import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Orders that somebody gives the shop by phone, or at the counter to have them brought home.
void main() {
  late World w;
  late Rpc cust, shop, ride1;
  setUp(() {
    w = World();
    cust = w.as('cust');
    shop = w.as('shop1');
    ride1 = w.as('ride1');
    w.addProduct('soap', price: 30, mrp: 30, stock: 5);
  });

  const onePara = {'para': 1};
  Address door({
    String name = 'Mrs. Pinto',
    String phone = '55501 40001',
    GeoPoint at = const GeoPoint(12.99, 77.64),
  }) => Address(
    id: '',
    userId: '',
    label: 'Home',
    recipient: name,
    phone: phone,
    line1: '9 Temple Road',
    city: 'Bengaluru',
    pincode: '560038',
    at: at,
  );

  /// [of] for the account [customer], or else for whoever is on [to].
  Future<Order> ring(
    Map<String, int> of, {
    Rpc? by,
    String customer = '',
    String saved = '',
    Address? to,
    PayMethod pay = PayMethod.cash,
    DeliverySlot? slot,
    bool paper = false,
    String patient = '',
    String doctor = '',
    String note = '',
    num? with_,
    bool packed = false,
  }) => (by ?? shop).phoneOrder(
    items: [for (final e in of.entries) CartItem(productId: e.key, qty: e.value)],
    payMethod: pay,
    slot: slot ?? w.express,
    customerId: customer,
    addressId: saved,
    address: to ?? (saved.isEmpty ? door() : null),
    rxChecked: paper,
    patientName: patient,
    doctorName: doctor,
    note: note,
    payWith: with_ == null ? null : Money.of(with_),
    packed: packed,
  );

  Order? seen(String user, Order o) =>
      viewOf((id: user, role: w.user(user).role), Col.orders, w.order(o.id)) as Order?;
  List<String> titles(String user) => [for (final n in w.notices(user)) n.title];

  test('it costs what an order from the app costs, and the shop has said yes', () async {
    w.setShop(
      (s) => s.copyWith(
        expressFee: Money.of(20),
        handlingFee: Money.of(5),
        minOrder: Money.of(500),
        open: false,
      ),
    );
    w.addUser('shop2', Role.shopkeeper, '5550120002');
    final o = await ring({'para': 2, 'soap': 1}, note: ' Ring twice ');
    expect((o.channel, o.byPhone, o.isCounter), (OrderChannel.phone, true, false));
    expect((o.customer.id, o.customer.name, o.customer.phone), ('', 'Mrs. Pinto', '55501 40001'));
    expect(o.hasAccount, isFalse);
    expect(o.bill.total, Money.of(110 + 30 + 20 + 5), reason: 'no smallest order, also at night');
    expect((o.payMethod, o.payStatus), (PayMethod.cash, PayStatus.due));
    expect(o.customerNote, 'Ring twice');
    expect(o.address!.line1, '9 Temple Road');
    expect(
      [for (final e in o.events) (e.status, e.byUserId)],
      [(OrderStatus.placed, 'shop1'), (OrderStatus.accepted, 'shop1')],
    );
    expect(o.lines.any((l) => l.packed), isFalse);
    expect(o.eta, w.time.add(Duration(minutes: etaMinutes(o.distanceKm))));
    expect(w.product('para').stockOn(w.time), 18);

    expect(titles('shop1'), isEmpty);
    final n = w.notices('shop2').single;
    expect(
      (n.title, n.body, n.route),
      (
        'New order ${o.number}',
        'Person took it by phone. 3 packs for ₹165. para and soap',
        Paths.shopOrder(o.id),
      ),
    );
    expect(titles('ride1').single, startsWith('New delivery'));
    expect(w.db.all(Col.ledger), isEmpty);
    expect(Order.fromJson(o.toJson()).toJson(), o.toJson());
  });

  test('it reaches the door like every other, with the code that the shop told them', () async {
    final o = await ring({'para': 2}, packed: true);
    expect((o.status, o.allPacked, o.isOpenJob), (OrderStatus.packed, true, true));
    expect(o.deliveryCode, w.order(o.id).deliveryCode);
    await ride1.takeJob(o.id);
    await ride1.pickUp(o.id, o.pickupCode!);
    await ride1.arrive(o.id);
    await w.refuses('bad-code', () => ride1.deliver(o.id, '0'));
    await ride1.deliver(o.id, o.deliveryCode!);
    final done = w.order(o.id);
    expect((done.status, done.payStatus), (OrderStatus.delivered, PayStatus.paid));
    expect(w.entries('ride1', LedgerKind.cash).single.amount, 11000);
    expect(w.entries('ride1', LedgerKind.earning).single.amount, o.riderPay.minor);
    expect({for (final e in w.db.all(Col.ledger)) e.userId}, {'ride1'});
    expect(w.product('para').sold, 2);
  });

  test('the rider brings change when they said what they pay with', () async {
    final o = await ring({'para': 2}, with_: 500, packed: true);
    expect(o.changeToBring, Money.of(390));
    expect((await ring(onePara, with_: 1, pay: PayMethod.upi)).payWith, null);
    await w.refuses('bad-input', () => ring({'para': 2}, with_: 100));
    await ride1.takeJob(o.id);
    await w.advance(o.id, OrderStatus.arrived);
    final fault = await w.refuses(
      'no-wallet',
      () => ride1.deliver(o.id, o.deliveryCode!, given: Money.of(500)),
    );
    expect(fault.message, 'Mrs. Pinto has no wallet with us. Give ₹390 back in cash.');
  });

  test('only the shop sees the code for the door, and only for these', () async {
    final o = await ring(onePara, by: w.as('boss'));
    expect(o.deliveryCode, isNotNull);
    for (final (user, isSeen) in [('shop1', true), ('boss', true), ('ride1', false)]) {
      expect(seen(user, o)!.deliveryCode, isSeen ? isNotNull : isNull, reason: user);
    }
    expect(seen('help', o)!.deliveryCode, isNull);
    expect(seen('cust', o), isNull);
    final app = await w.orderAt(OrderStatus.accepted, rider: null);
    expect(seen('shop1', app)!.deliveryCode, isNull);
  });

  group('for an account', () {
    test('it is theirs like any other', () async {
      w
        ..setShop((s) => s.copyWith(pointsPer100: 2))
        ..addCoupon('HELLO', CouponKind.flat, value: 1000, firstOrderOnly: true);
      final o = await ring({'para': 4}, customer: 'cust', saved: 'home');
      expect((o.customer.id, o.customer.name, o.address!.id), ('cust', 'Cust', 'home'));
      final n = w.notices('cust').single;
      expect(
        (n.title, n.body, n.route),
        (
          'We have your order ${o.number}',
          'We wrote it down for you. It comes to ₹190.',
          Paths.customerOrder(o.id),
        ),
      );
      final theirs = seen('cust', o)!;
      expect((theirs.deliveryCode, theirs.customerCanCancel), (o.deliveryCode, true));
      await cust.orderChat(o.id);
      await w.advance(o.id, OrderStatus.packed);
      await w.refuses('wrong-step', () => cust.cancelOrder(o.id, 'Changed my mind'));
      await ride1.takeJob(o.id);
      await w.advance(o.id, OrderStatus.delivered);
      expect(w.points('cust'), 2);
      expect(usualOf(w.db.all(Col.orders), 'cust'), ['para']);
      await cust.rateOrder(o.id, shopStars: 5, riderStars: 5);
      await w.refuses('coupon', () => cust.placeOrder(w.draft(onePara, coupon: 'HELLO')));
    });

    test('it can go somewhere else', () async {
      final o = await ring(
        onePara,
        customer: 'cust',
        to: door(name: '', phone: '55501 40002'),
      );
      expect(
        (o.customer.id, o.customer.name, o.customer.phone),
        ('cust', w.user('cust').name, '55501 40002'),
      );
      expect(w.db.all(Col.addresses), hasLength(1), reason: 'they did not ask to keep it');
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.order(o.id).status, OrderStatus.cancelled);
      expect(w.product('para').stockOn(w.time), 20);
    });

    test('their places can be looked up by whoever takes the call', () async {
      await cust.saveAddress(door(name: 'Amma').copyWith(label: 'Amma'));
      await cust.saveAddress(door(name: 'Me').copyWith(label: 'Work', isDefault: true));
      final places = await shop.addressesOf('cust');
      expect([for (final a in places) a.label], ['Work', 'Home', 'Amma']);
      expect(await w.as('boss').addressesOf('other'), isEmpty);
      w.addUser('shut', Role.customer, '5550100077', status: UserStatus.blocked);
      for (final id in ['shut', 'ride1', 'made-up']) {
        await w.refuses('no-account', () => shop.addressesOf(id));
      }
      await w.refuses('not-found', () => shop.addressesOf(''));
      await w.refuses('denied', () => ride1.addressesOf('cust'));
      await w.refuses('denied', () => w.as('help').addressesOf('cust'));
    });
  });

  // Anybody can sign up with the number of a neighbour, and save their own door.
  group('for a number that nobody has confirmed', () {
    late AppUser who;
    late String trap;
    setUp(() async {
      w.setShop((s) => s.copyWith(pointsPer100: 2));
      who = w.engine.signUp(
        const SignUp(name: 'Maria Pinto', phone: '55501 40001', password: 'mango tree'),
      );
      trap = (await w.as(who.id).saveAddress(door())).id;
    });

    Future<Order> sell() => shop.counterSale(
      items: const [CartItem(productId: 'para', qty: 3)],
      method: PayMethod.cash,
      customerId: who.id,
    );

    test('it has a name and a number, and shows up on no phone', () async {
      expect(who.isConfirmed, isFalse);
      expect(await shop.addressesOf(who.id), isEmpty);
      await w.refuses('no-address', () => ring({'para': 2}, customer: who.id, saved: trap));
      for (final o in [
        await ring({'para': 2}, customer: who.id),
        await sell(),
      ]) {
        expect((o.customer.id, o.customer.phone, o.hasAccount), ('', '55501 40001', false));
        expect(o.customer.name, o.isCounter ? 'Maria Pinto' : 'Mrs. Pinto');
        expect(seen(who.id, o), isNull, reason: o.number);
      }
      expect(w.points(who.id), 0);
      expect(titles(who.id), isEmpty);
    });

    test('it is theirs once the shop has made sure', () async {
      await shop.confirmNumber(who.id, who.phone);
      await w.as('boss').confirmNumber(who.id, who.phone);
      expect(w.user(who.id).confirmedAt, w.time);
      final kept = w.db.all(Col.audit).single;
      expect(
        (kept.actorId, kept.action, kept.details, kept.subjectId),
        ('shop1', 'Confirmed a phone number', 'Maria Pinto', who.id),
      );
      expect((await shop.addressesOf(who.id)).single.id, trap);
      final sent = await ring({'para': 2}, customer: who.id, saved: trap);
      expect([seen(who.id, sent)?.id, seen(who.id, await sell())?.id], everyElement(isNotNull));
      expect(w.points(who.id), 2);
      expect(titles(who.id), hasLength(2));
    });

    test('it starts over with another number', () async {
      final them = w.as(who.id);
      await shop.confirmNumber(who.id, who.phone);
      await them.updateProfile(name: 'Mary Pinto', phone: '+91 55501 40001');
      expect(w.user(who.id).isConfirmed, isTrue, reason: 'the same number');
      await them.updateProfile(phone: '55501 40009');
      expect(w.user(who.id).isConfirmed, isFalse);
      final fault = await w.refuses('wrong-step', () => shop.confirmNumber(who.id, who.phone));
      expect(fault.message, 'Mary has another number now. Check that one.');
      expect((await sell()).hasAccount, isFalse);
    });

    test('only that of a customer can be confirmed', () async {
      await w.refuses('no-account', () => shop.confirmNumber('ride1', w.user('ride1').phone));
      await w.refuses('not-found', () => shop.confirmNumber('', who.phone));
      await w.refuses('denied', () => w.as(who.id).confirmNumber(who.id, who.phone));
    });
  });

  test('it is refused where it could not be brought', () async {
    final far = door(at: const GeoPoint(13.5, 77.6));
    final fault = await w.refuses('too-far', () => ring(onePara, to: far));
    expect(fault.message, contains('outside our'));
    await w.refuses(
      'no-address',
      () => shop.call('phoneOrder', {
        'items': [const CartItem(productId: 'para', qty: 1).toJson()],
        'payMethod': 'cash',
        'slot': w.express.toJson(),
      }),
    );
    await w.refuses('no-address', () => ring(onePara, saved: 'home'));
    await w.refuses('no-address', () => ring(onePara, customer: 'other', saved: 'home'));
    await w.refuses('no-account', () => ring(onePara, customer: 'shop1'));
    final nobody = await w.refuses('bad-input', () => ring(onePara, to: door(name: ' ')));
    expect(nobody.message, 'Add who it is for.');
    await w.refuses('bad-input', () => ring(onePara, to: door(phone: 'ask me')));
    await w.refuses('bad-input', () => ring(onePara, pay: PayMethod.wallet));
    await w.refuses('bad-input', () => ring(onePara, note: 'x' * 301));
    await w.refuses('empty', () => ring({}));
    await w.refuses('out-of-stock', () => ring({'para': 21}));
    final later = slotsFrom(w.db.shop, w.time).last;
    final gone = DeliverySlot(kind: SlotKind.scheduled, start: w.time, end: later.end);
    await w.refuses('slot-gone', () => ring(onePara, slot: gone));
    w.setShop((s) => s.copyWith(at: const GeoPoint(0, 0)));
    await w.refuses('not-ready', () => ring(onePara));
  });

  test('it may be as large as the pharmacist finds right', () async {
    w.db.put(Col.products, w.product('para').copyWith(maxPerOrder: 2));
    expect((await ring({'para': 12})).units, 12);
  });

  test('one for later is only offered to riders once it is packed', () async {
    final later = slotsFrom(w.db.shop, w.time).last;
    final o = await ring(onePara, slot: later);
    expect((o.isScheduled, o.isOpenJob, o.eta), (true, false, later.end));
    expect(titles('ride1'), isEmpty);
    expect((await ring(onePara, slot: later, packed: true)).isOpenJob, isTrue);
    expect(titles('ride1'), hasLength(1));
  });

  group('with something on prescription', () {
    test('it needs a pharmacist who saw the paper, and goes into the register', () async {
      final fault = await w.refuses('needs-rx', () => ring({'amox': 1}));
      expect(fault.message, 'Confirm that you checked the paper prescription.');
      final o = await ring({'amox': 1}, paper: true, doctor: 'Dr. Mehta');
      expect(
        (o.patientName, o.doctorName, o.checkedBy),
        ('Mrs. Pinto', 'Dr. Mehta', w.user('shop1').name),
      );
      expect((await ring({'amox': 1}, paper: true, patient: 'Leo')).patientName, 'Leo');
      expect((await ring(onePara, paper: true, patient: 'Leo')).patientName, '');
      // Nobody looks for a prescription in the app, also not those who may not see the register.
      for (final user in ['shop1', 'boss', 'help', 'ride1']) {
        final theirs = seen(user, o)!;
        expect([theirs.onRx.length, w.rxNeed(theirs)], [0, RxNeed.nothing], reason: user);
      }
      expect((seen('help', o)!.patientName, seen('ride1', o)!.checkedBy), ('', ''));
      await w.advance(o.id, OrderStatus.packed);
      await ride1.takeJob(o.id);
      await w.advance(o.id, OrderStatus.delivered);
      final kept = w.order(o.id);
      expect((kept.patientName, kept.checkedBy), ('Mrs. Pinto', w.user('shop1').name));
    });

    test('it leaves the register when nothing was sold', () async {
      final o = await ring({'amox': 1}, paper: true, doctor: 'Dr. Mehta');
      await shop.cancelOrder(o.id, 'They rang again');
      final kept = w.order(o.id);
      expect([kept.patientName, kept.doctorName, kept.checkedBy], everyElement(isEmpty));
    });

    test('what stays in the shop cannot go by phone either', () async {
      w.addProduct('cefi', price: 90, mrp: 99, stock: 9, schedule: Schedule.h1);
      final fault = await w.refuses('counter-only', () => ring({'cefi': 1}, paper: true));
      expect(fault.message, 'cefi is only handed over in the shop. Take it off the bill.');
    });
  });

  group('without an account', () {
    test('there is nobody to write to', () async {
      final o = await ring(onePara);
      await ride1.takeJob(o.id);
      for (final user in ['shop1', 'ride1', 'help']) {
        final fault = await w.refuses('no-account', () => w.as(user).orderChat(o.id));
        expect(
          fault.message,
          'Mrs. Pinto ordered by phone and has no account. Please call them.',
          reason: user,
        );
      }
    });

    test('what was paid ahead goes back by hand', () async {
      w.addUser('shop2', Role.shopkeeper, '5550120002');
      Future<Order> paid(PayMethod how) async {
        final o = await ring({'para': 1, 'soap': 1});
        await shop.markPaid(o.id, how);
        w.db.all(Col.notices).toList().forEach((n) => w.db.remove(Col.notices, n.id));
        return o;
      }

      final o = await paid(PayMethod.cash);
      final fault = await w.refuses('wrong-step', () => shop.dropLine(o.id, 'soap'));
      expect(fault.message, contains('there is no wallet for the ₹30 that go back'));
      expect(w.order(o.id).backBy, RefundWay.cash);
      await shop.cancelOrder(o.id, 'We ran out');
      final gone = w.order(o.id);
      expect((gone.payStatus, gone.refunded), (PayStatus.refunded, Money.of(100)));
      expect(
        (gone.refunds.single.how, gone.refunds.single.byName),
        (RefundWay.cash, w.user('shop1').name),
      );
      for (final id in ['shop1', 'shop2']) {
        final n = w.notices(id).single;
        expect(
          (n.title, n.body),
          (
            '${o.number} was cancelled',
            'Mrs. Pinto has paid and gets ₹100 back in cash. We ran out',
          ),
          reason: id,
        );
      }

      final lost = await paid(PayMethod.upi);
      await w.advance(lost.id, OrderStatus.packed);
      await ride1.takeJob(lost.id);
      await w.advance(lost.id, OrderStatus.returned);
      expect(w.order(lost.id).refunds.single.how, RefundWay.upi);
      expect(w.notices('shop1').last.body, contains('₹100 back by UPI. Nobody was home'));
      expect({for (final e in w.db.all(Col.ledger)) e.userId}, {'ride1'});

      // Nobody has paid for this one, so nothing goes back.
      final due = await ring({'para': 1, 'soap': 1});
      await shop.dropLine(due.id, 'soap');
      await shop.cancelOrder(due.id, 'They rang again');
      expect(w.order(due.id).refunds, isEmpty);
      expect(w.notices('shop2').last.body, 'They rang again');
    });

    test('the counter gives money back when something was wrong', () async {
      final o = await ring({'para': 2}, packed: true);
      await ride1.takeJob(o.id);
      await w.advance(o.id, OrderStatus.delivered);
      expect(w.order(o.id).refundWays(Role.shopkeeper), [RefundWay.cash, RefundWay.upi]);
      expect(w.order(o.id).refundWays(Role.admin), isNot(contains(RefundWay.wallet)));
      await shop.refundOrder(o.id, Money.of(40), 'Broken', how: RefundWay.cash);
      expect(w.notices('boss').last.title, 'Person refunded ${o.number}');
      final theirs = await ring(onePara, customer: 'cust', saved: 'home');
      await w.advance(theirs.id, OrderStatus.packed);
      await ride1.takeJob(theirs.id);
      await w.advance(theirs.id, OrderStatus.delivered);
      expect(w.order(theirs.id).refundWays(Role.shopkeeper), isEmpty);
    });

    test('two callers are two stops, and two bags for one caller are one', () async {
      Future<Order> out(Address to) async {
        final o = await ring(onePara, to: to, packed: true);
        await ride1.takeJob(o.id);
        await ride1.pickUp(o.id, o.pickupCode!);
        w.time = w.time.add(const Duration(minutes: 1));
        return o;
      }

      await out(door());
      final next = await out(door(name: 'Mr. Das', phone: '55501 40002'));
      final again = await out(door(name: 'Mr. Das', phone: '55501 40002'));
      expect([w.order(next.id).stopsBefore, w.order(again.id).stopsBefore], [1, 1]);
    });

    test('it is forgotten with the account of whoever had the number', () async {
      w.addUser('late', Role.customer, '5550140001');
      final o = await ring({'amox': 1}, paper: true, packed: true);
      final fault = await w.refuses('busy', () => w.as('late').deleteAccount('secret1'));
      expect(fault.message, 'Please wait until your open orders are finished.');
      await ride1.takeJob(o.id);
      await w.advance(o.id, OrderStatus.delivered);
      final other = await ring(
        onePara,
        to: door(name: 'Mr. Das', phone: '55501 40002'),
      );
      await w.as('late').deleteAccount('secret1');
      final kept = w.order(o.id);
      expect((kept.customer.name, kept.customer.phone), (formerCustomer, ''));
      expect([kept.address, kept.path.length, kept.customerNote], [null, 0, '']);
      expect(kept.patientName, 'Mrs. Pinto', reason: 'the register has to say who it was for');
      expect(w.order(other.id).customer.name, 'Mr. Das');
    });
  });
}
