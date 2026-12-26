import 'dart:convert';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Sends a change the way a server does, as text.
Delta _wire(Delta delta) => Delta.fromJson(asJson(jsonDecode(jsonEncode(delta.toJson()))));

/// Where [word] is written anywhere in [value], such as `orders.events.note`.
Set<String> _places(Object? value, String word, [String at = '']) => switch (value) {
  final Db db => _places(db.toJson(), word),
  final Map<String, Object?> m => {
    for (final e in m.entries) ..._places(e.value, word, at.isEmpty ? e.key : '$at.${e.key}'),
  },
  final List<Object?> l => {for (final v in l) ..._places(v, word, at)},
  final String s when s.contains(word) => {at},
  _ => const {},
};

void main() {
  late World w;
  setUp(() => w = World());

  Actor actor(String id) => (id: id, role: w.db.find(Col.users, id)?.role ?? Role.customer);
  Db device(String id) => Db()..apply(_wire(w.engine.snapshot(actor(id))));

  /// The phone of [id], which hears of everything that happens from now on.
  Db follow(String id) {
    final phone = device(id);
    w.engine.changes.listen((t) => phone.apply(_wire(w.engine.delta(actor(id), t))));
    return phone;
  }

  group('a rider', () {
    test('does not keep what people wrote about an order that is over', () async {
      final phone = follow('ride1');
      final cancelled = await w.orderAt(OrderStatus.accepted);
      await w.as('cust').cancelOrder(cancelled.id, 'Kavya is in hospital');
      final rated = await w.orderAt(OrderStatus.delivered);
      await w
          .as('cust')
          .rateOrder(rated.id, shopStars: 4, riderStars: 5, comment: 'The insulin for Kavya');
      expect(phone.get(Col.orders, rated.id).rating!.riderStars, 5, reason: 'This is for them');
      expect(_places(phone, 'Kavya'), isEmpty);
    });

    test('reads no more than a first name in an offer, whichever space comes after it', () async {
      final home = w.db.get(Col.addresses, 'home');
      await w.as('cust').saveAddress(home.copyWith(recipient: 'Asha\u00A0Rao'));
      final o = await w.orderAt(OrderStatus.accepted, rider: null);
      expect(device('ride1').get(Col.orders, o.id).customer.name, 'Asha');
    });

    test('cannot tell the medicine from the sums on the bill', () async {
      final rx = await w.prescription();
      final o = await w.orderAt(
        OrderStatus.accepted,
        of: w.draft({'amox': 1}, rx: rx),
        rider: null,
      );
      final bill = device('ride2').get(Col.orders, o.id).bill;
      final fitting = [
        for (final p in w.db.all(Col.products))
          if (p.price == bill.subtotal || p.mrp == bill.mrpTotal) p.name,
      ];
      expect(fitting, isEmpty, reason: 'The price list is public');
      expect(bill.payable, w.order(o.id).bill.payable, reason: 'The cash to collect');
    });

    test('cannot tell the medicine from what just left the shelf', () async {
      w.addProduct('insulin', price: 900, mrp: 999, stock: 500);
      final phone = follow('ride1');
      Map<String, int> shelf() => {
        for (final p in phone.all(Col.products)) p.id: p.stockOn(w.time),
      };
      final before = shelf();
      final o = await w.orderAt(OrderStatus.accepted, of: w.draft({'insulin': 1}), rider: null);
      expect(phone.get(Col.orders, o.id).summary, 'Tablet', reason: 'All that an offer says');
      expect(shelf(), before);
    });

    test('loses the messages of a chat together with the chat', () async {
      final phone = follow('ride1');
      final passed = await w.orderAt(OrderStatus.accepted);
      final done = await w.orderAt(OrderStatus.arrived);
      for (final o in [passed, done]) {
        final chat = await w.as('cust').orderChat(o.id);
        await w.as('cust').sendMessage(chat.id, text: 'Kavya has a fever, please ring twice');
      }
      expect(_places(phone, 'Kavya'), {'threads.messages.text', 'notices.body'});
      await w.as('ride1').passJob(passed.id);
      await w.advance(done.id, OrderStatus.delivered);
      expect(phone.all(Col.threads), isEmpty);
      expect(_places(phone, 'Kavya'), isEmpty);
    });
  });

  test('who said no to a job is between the rider and the shop', () async {
    final o = await w.orderAt(OrderStatus.accepted, rider: null);
    await w.as('ride1').passJob(o.id);
    expect(device('shop1').get(Col.orders, o.id).declinedBy, ['ride1']);
    for (final id in ['cust', 'ride2']) {
      expect(device(id).get(Col.orders, o.id).declinedBy, isEmpty, reason: id);
    }
  });

  test('a customer cannot work out what the rider earns', () async {
    final o = await w.orderAt(OrderStatus.accepted);
    final phone = device('cust'), it = phone.get(Col.orders, o.id);
    expect(it.riderPay, Money.zero);
    final guess = phone.shop.riderBase + phone.shop.riderPerKm * it.distanceKm;
    expect(guess, isNot(w.order(o.id).riderPay));
    expect(device('boss').shop.riderBase, w.db.shop.riderBase);
  });

  test('a customer does not see at whose door the rider stops first', () async {
    final home = w.db.get(Col.addresses, 'home');
    const farther = GeoPoint(12.99, 77.66);
    w.db.put(Col.addresses, home.copyWith(id: 'theirs', userId: 'other', at: farther));
    final first = await w.orderAt(OrderStatus.pickedUp);
    final draft = w.draft({'para': 1}, address: 'theirs');
    final next = await w.orderAt(OrderStatus.pickedUp, of: draft, by: 'other');
    await w.as('ride1').moveRider(home.at);
    await w.as('ride1').arrive(first.id);
    await w.as('ride1').moveRider(home.at);
    Order seen() => device('other').get(Col.orders, next.id);
    void isHidden() => expect(
      seen().riderAt?.kmTo(home.at) ?? 1,
      greaterThan(0.1),
      reason: 'Somebody else lives there',
    );
    isHidden();
    expect(seen().eta!.difference(w.time).inMinutes, greaterThan(5), reason: 'It is still true');
    // They stay at the door for a moment after handing over the bag.
    await w.advance(first.id, OrderStatus.delivered);
    w.time = w.time.add(const Duration(minutes: 5));
    await w.as('ride1').moveRider(home.at);
    isHidden();
    final onTheWay = home.at.lerp(farther, 0.5);
    await w.as('ride1').moveRider(onTheWay);
    expect(seen().riderAt, onTheWay);
  });

  test('two orders for one door both show how close the rider is', () async {
    final trips = [
      for (var i = 0; i < 2; i++) await w.orderAt(OrderStatus.pickedUp, of: w.draft({'para': 1})),
    ];
    final corner = w.db.shop.at.lerp(w.db.get(Col.addresses, 'home').at, 0.95);
    await w.as('ride1').moveRider(corner);
    for (final o in trips) {
      expect(device('cust').get(Col.orders, o.id).riderAt, corner);
    }
  });

  test('support hears nothing of sales over the counter, where the buyer is the patient', () async {
    final sale = await w
        .as('shop1')
        .counterSale(
          items: const [CartItem(productId: 'amox', qty: 1)],
          method: PayMethod.cash,
          customerName: 'Kavya',
          customerPhone: '55501 22333',
          rxChecked: true,
        );
    expect(w.order(sale.id).patientName, 'Kavya');
    expect(_places(device('help'), 'Kavya'), isEmpty);
    const day = Duration(days: 1);
    final past = await w.as('help').pastOrders(from: w.time.subtract(day), to: w.time.add(day));
    expect(_places([for (final o in past) o.toJson()], 'Kavya'), isEmpty);
  });

  test('a customer is not told that the team lets their ticket wait', () async {
    final t = await w.as('cust').openTicket(subject: 'Late', text: 'Where is it?');
    await w.as('help').updateTicket(t.id, priority: TicketPriority.low);
    expect(device('help').get(Col.threads, t.id).priority, TicketPriority.low);
    expect(device('cust').get(Col.threads, t.id).priority, TicketPriority.normal);
  });

  test('a driving licence is for the rider and the admin who checks it', () async {
    await w.as('ride1').updateVehicle(VehicleType.scooter, licenceNo: 'KA-2020-42');
    String shown(String id) => device(id).get(Col.users, 'ride1').rider!.licenceNo;
    expect([shown('ride1'), shown('boss')], everyElement('KA-2020-42'));
    expect([shown('shop1'), shown('help')], everyElement(isEmpty));
    await w.as('ride1').moveRider(w.db.shop.at);
    expect(device('shop1').get(Col.users, 'ride1').rider!.at, w.db.shop.at);
    expect(device('help').get(Col.users, 'ride1').rider!.at, isNull, reason: 'Only the shop');
  });

  test('a prescription turned down today is on a new phone of the shop', () async {
    final rx = await w.as('cust').addPrescription(patientName: 'Asha', photos: ['p']);
    await w.as('shop1').reviewPrescription(rx.id, approve: true, validDays: 365);
    w.time = w.time.add(const Duration(days: Engine.daysOnPhones + 20));
    final o = await w.orderAt(OrderStatus.placed, of: w.draft({'amox': 1}, rx: rx.id));
    await w.as('shop1').reviewPrescription(rx.id, approve: false, note: 'It was changed by hand');
    final phone = device('shop1');
    expect(phone.get(Col.orders, o.id).prescriptionId, rx.id, reason: 'It waits for a new one');
    expect(phone.find(Col.prescriptions, rx.id), isNotNull);
  });

  group('after somebody has left', () {
    String join({
      String name = 'Asha Rao',
      String phone = '55501 12345',
      Role role = Role.customer,
    }) => w.engine.signUp(SignUp(name: name, phone: phone, password: 'mango tree', role: role)).id;
    Future<void> leave(String id) => w.as(id).deleteAccount('mango tree');

    /// Brings [id] an order at 7 Palm Grove, with a prescription for Kavya.
    Future<Order> orderFor(String id, OrderStatus status) async {
      final home = w.db.get(Col.addresses, 'home').copyWith(id: '', line1: '7 Palm Grove');
      final address = await w.as(id).saveAddress(home.copyWith(recipient: 'Asha Rao'));
      final rx = await w.as(id).addPrescription(patientName: 'Kavya', photos: ['pic_kavya']);
      await w.as('shop1').reviewPrescription(rx.id, approve: true);
      final draft = w.draft({'amox': 1}, rx: rx.id, address: address.id);
      return w.orderAt(status, of: draft, by: id);
    }

    test('the trail still says whom everything else was about', () async {
      await w.as('help').creditWallet('other', Money.of(20), 'Late order');
      await w.as('boss').setUserStatus('shop1', UserStatus.blocked);
      await w.as('boss').setUserStatus('shop1', UserStatus.active);
      List<String> trail() => [
        for (final a in w.db.all(Col.audit))
          if (a.actorRole != Role.customer) '${a.action}: ${a.details}',
      ];
      final before = trail();
      final namesake = join(name: 'Person other');
      await w.as(namesake).updateProfile(name: 'Person shop1');
      await leave(namesake);
      expect(trail(), before);
    });

    test('no notice is left about a prescription that went before them', () async {
      final me = join();
      final rx = await w.as(me).addPrescription(patientName: 'Kavya', photos: ['p']);
      await w.as(me).deletePrescription(rx.id);
      expect(_places(device('shop1'), 'Kavya'), isEmpty, reason: 'There is nothing left to check');
      await leave(me);
      expect(_places(w.db, 'Kavya'), isEmpty);
    });

    test('no ticket still shows the photo of their prescription', () async {
      final me = join();
      final o = await orderFor(me, OrderStatus.delivered);
      await w
          .as('shop1')
          .openTicket(subject: 'Is it real?', text: 'See here', photo: 'pic_kavya', orderId: o.id);
      await w.as('shop1').openTicket(subject: 'And this?', text: '', photo: 'pic_kavya');
      await w.as('shop1').openTicket(subject: 'My till', text: '', photo: 'pic_till');
      await leave(me);
      expect(_places(w.db, 'pic_kavya'), isEmpty);
      final said = [for (final t in w.db.all(Col.threads)) t.messages.single];
      expect(
        [for (final m in said) (m.text, m.photo)],
        [('See here', null), ('Photo removed', null), ('', 'pic_till')],
      );
    });

    test('nothing written about their order names the patient or the house', () async {
      final me = join();
      final o = await orderFor(me, OrderStatus.arrived);
      await w
          .as('ride1')
          .openTicket(subject: 'Kavya', text: 'Nobody opens at 7 Palm Grove', orderId: o.id);
      await w.as('shop1').failDelivery(o.id, 'Kavya of 7 Palm Grove was out');
      // The order remembers the house when it is gone from their own list.
      await w.as(me).deleteAddress(w.db.all(Col.addresses).last.id);
      await leave(me);
      expect({..._places(w.db, 'Kavya'), ..._places(w.db, 'Palm Grove')}, isEmpty);
      expect(
        w.db.all(Col.audit).firstWhere((a) => a.action == 'Closed a delivery').details,
        '${o.number}. Former customer of their address was out',
      );
    });

    Future<Order> counterSale(String name, String phone) => w
        .as('shop1')
        .counterSale(
          items: const [CartItem(productId: 'para', qty: 1)],
          method: PayMethod.cash,
          customerName: name,
          customerPhone: phone,
        );

    test('a number and an email address they had before are gone as well', () async {
      final me = join();
      await w.as(me).updateProfile(email: 'asha@example.com');
      w.time = w.time.add(const Duration(hours: 1));
      await counterSale('Asha Rao', '55501 12345');
      const hint = 'She is on 55501 12345, or Asha@example.com';
      await w.as('ride1').openTicket(subject: 'A customer', text: hint);
      w.time = w.time.add(const Duration(days: 1));
      await w.as(me).updateProfile(phone: '55501 99999', email: 'rao@example.com');
      await leave(me);
      expect({
        for (final word in ['Asha', '55501 12345', 'asha@']) ..._places(w.db, word),
      }, isEmpty);
    });

    test('a bill from after they gave the number up stays, whoever has it now', () async {
      final me = join();
      w.time = w.time.add(const Duration(days: 30));
      await w.as(me).updateProfile(phone: '55501 99999');
      w.time = w.time.add(const Duration(days: 30));
      final sale = await counterSale('Lata Shah', '55501 12345');
      await leave(me);
      expect(w.order(sale.id).customer.name, 'Lata Shah');
    });

    test('the bills of a stranger stay, though they once gave that number as theirs', () async {
      final sale = await counterSale('Lata Shah', '55501 22333');
      w.time = w.time.add(const Duration(days: 30));
      final me = join();
      await w.as(me).updateProfile(phone: '55501 22333');
      await leave(me);
      final buyer = w.order(sale.id).customer;
      expect((buyer.name, buyer.phone), ('Lata Shah', '55501 22333'));
    });

    test('their number is gone from notes on the prescriptions of others', () async {
      final me = join();
      await w
          .as('other')
          .addPrescription(patientName: 'Lata', photos: ['p'], note: 'Ring Asha on 55501 12345');
      await leave(me);
      expect(_places(w.db, '55501 12345'), isEmpty);
    });

    test('a sale that was undone does not name their doctor', () async {
      final me = join();
      final sale = await w
          .as('shop1')
          .counterSale(
            items: const [CartItem(productId: 'amox', qty: 1)],
            method: PayMethod.cash,
            customerName: 'Asha Rao',
            customerPhone: '55501 12345',
            doctorName: 'Dr. Mehta',
            rxChecked: true,
          );
      await w.as('shop1').cancelOrder(sale.id, 'Rung up twice');
      await leave(me);
      expect({..._places(w.db, 'Asha'), ..._places(w.db, 'Mehta')}, isEmpty);
    });

    /// A rider who was approved and is at work.
    Future<String> hire(String name) async {
      final rider = join(name: name, role: Role.rider);
      await w.as('boss').setUserStatus(rider, UserStatus.active);
      await w.as(rider).setOnline(true);
      return rider;
    }

    test('a rider who lost the job is not named to the customer', () async {
      final rider = await hire('Ravi Kumar');
      final o = await w.orderAt(OrderStatus.accepted, rider: rider);
      await w.as('shop1').assignRider(o.id, 'ride1');
      await leave(rider);
      expect(_places(device('cust'), 'Ravi'), isEmpty);
    });

    test('a rider who had the job again and lost it again is not named to the shop', () async {
      final rider = await hire('Ravi Kumar');
      final o = await w.orderAt(OrderStatus.accepted, rider: rider);
      await w.as(rider).passJob(o.id);
      expect(w.notices('shop1').last.body, startsWith('Ravi passed on it.'));
      await w.as('shop1').assignRider(o.id, rider);
      await w.advance(o.id, OrderStatus.packed);
      w
        ..time = w.time.add(const Duration(hours: 2))
        ..engine.tick();
      expect(w.notices('shop1').last.body, startsWith('Call Ravi Kumar'));
      await w.as('shop1').assignRider(o.id, 'ride1');
      await leave(rider);
      expect(_places(w.db, 'Ravi').difference({'audit.actorName', 'audit.details'}), isEmpty);
    });

    test('a shopkeeper is not named where others wrote about an order they worked on', () async {
      final lata = join(name: 'Lata Shah', role: Role.shopkeeper);
      await w.as('boss').setUserStatus(lata, UserStatus.active);
      final o = await w.orderAt(OrderStatus.placed);
      await w.as(lata).acceptOrder(o.id);
      await w.as('shop1').cancelOrder(o.id, 'Lata found the last strip broken');
      await leave(lata);
      expect(_places(w.db, 'Lata').difference({'audit.actorName', 'audit.details'}), isEmpty);
      expect(w.order(o.id).cancelReason, 'Former team member found the last strip broken');
    });

    test('a rider takes the numbers of their licence along', () async {
      final rider = await hire('Ravi Kumar');
      for (final no in ['KA-42', 'KA-43']) {
        await w.as(rider).updateVehicle(VehicleType.scooter, licenceNo: no);
      }
      expect(w.db.all(Col.audit).last.details, 'KA-42 to KA-43');
      await leave(rider);
      expect(_places(w.db, 'KA-4'), isEmpty);
    });

    test('a name in what the pharmacist wrote goes only when it is written out', () async {
      final rider = await hire('May Kumar');
      final draft = w.draft({'para': 1}, pay: PayMethod.upi);
      final o = await w.orderAt(OrderStatus.accepted, of: draft, rider: rider);
      final chat = await w.as('cust').orderChat(o.id);
      const note = 'May cause sleep. May Kumar has a spoon for you.';
      await w.as('shop1').setShopNote(o.id, note);
      await w.as('shop1').sendMessage(chat.id, text: note);
      await w.as('cust').sendMessage(chat.id, text: 'May is very kind. I may ride too.');
      await w.advance(o.id, OrderStatus.delivered);
      await w.as('shop1').payRider(rider, o.riderPay);
      await leave(rider);
      const left = 'May cause sleep. Former team member has a spoon for you.';
      expect(w.order(o.id).shopNote, left);
      expect(
        [for (final m in w.db.get(Col.threads, chat.id).messages) m.text],
        [left, 'Former team member is very kind. I may ride too.'],
      );
    });

    for (final name in ['A Kumar', 'May']) {
      test('what the pharmacist wrote still reads the same, though $name brought it', () async {
        const advice = 'A spoon is in the bag. It may make you sleepy, so take one at night.';
        final rider = await hire(name);
        final draft = w.draft({'para': 1}, pay: PayMethod.upi);
        final o = await w.orderAt(OrderStatus.accepted, of: draft, rider: rider);
        final chat = await w.as('cust').orderChat(o.id);
        await w.as('shop1').setShopNote(o.id, advice);
        await w.as('shop1').sendMessage(chat.id, text: advice);
        await w.advance(o.id, OrderStatus.delivered);
        await w.as('shop1').payRider(rider, o.riderPay);
        await leave(rider);
        expect(_places(w.db, advice), {'orders.shopNote', 'threads.messages.text', 'notices.body'});
      });
    }
  });

  group('without a shopkeeper', () {
    setUp(() => w.as('boss').setUserStatus('shop1', UserStatus.blocked));
    Future<Prescription> send() =>
        w.as('cust').addPrescription(patientName: 'Kavya', photos: ['p']);

    test('a prescription is announced to nobody who may not open it', () async {
      await send();
      expect(_places(device('boss'), 'Kavya'), isEmpty);
    });

    test('the owner hears once that somebody is needed, and again after reading it', () async {
      final first = await send();
      final o = await w.orderAt(OrderStatus.placed, of: w.draft({'amox': 1}, rx: first.id));
      await w.as('cust').swapPrescription(o.id, (await send()).id);
      Iterable<Notice> heard() => w.notices('boss').where((n) => n.route == Paths.newStaff);
      expect(heard().single.title, 'A prescription is waiting');
      expect(Paths.allowed(Role.admin, heard().single.route), isTrue);
      await w.as('boss').readNotices();
      await send();
      await send();
      expect(heard(), hasLength(2));
      w.addUser('shop2', Role.shopkeeper, '55501 00008');
      await send();
      expect(heard(), hasLength(2));
      expect(w.notices('shop2').single.title, 'New prescription to check');
    });

    test('an order that waits for the check tells the owner the same', () async {
      final draft = w.draft({'amox': 1}, rx: (await send()).id);
      final o = await w.orderAt(OrderStatus.placed, of: draft);
      await w.as('boss').readNotices();
      for (var i = 0; i < 3; i++) {
        w
          ..time = w.time.add(const Duration(minutes: 6))
          ..engine.tick();
      }
      expect(w.notices('boss').where((n) => !n.read).single.title, 'A prescription is waiting');
      final fault = await w.refuses('needs-rx', () => w.as('boss').acceptOrder(o.id));
      expect(fault.message, 'A shopkeeper has to check the prescription first.');
    });
  });

  test('what somebody was called before is on nobody’s phone', () async {
    await w.as('cust').updateProfile(name: 'New Name', phone: '55501 99999', email: 'a@b.in');
    await w.as('cust').updateProfile(email: '');
    expect(w.user('cust').past, hasLength(2));
    for (final id in ['cust', 'shop1', 'boss', 'help']) {
      expect(device(id).get(Col.users, 'cust').past, isEmpty, reason: id);
    }
  });

  test('staff who may not work here read only news about their account', () async {
    final o = await w.orderAt(OrderStatus.placed);
    await w.as('cust').sendMessage((await w.as('cust').orderChat(o.id)).id, text: 'For Kavya');
    const heard = {Role.shopkeeper, Role.customer};
    await w.as('boss').broadcast(title: 'We close early', body: 'At six.', roles: heard);
    await w.as('boss').resetPassword('shop1', 'mango tree');
    final all = {for (final n in w.notices('shop1')) n.title};
    expect(all, hasLength(4));
    final phone = follow('shop1'), customer = follow('cust');
    await w.as('boss').setUserStatus('shop1', UserStatus.blocked);
    expect(
      {for (final n in phone.all(Col.notices)) n.title},
      {'We close early', 'Your password was reset'},
    );
    await w.as('boss').setUserStatus('shop1', UserStatus.active);
    expect({for (final n in phone.all(Col.notices)) n.title}, all);
    await w.as('boss').setUserStatus('cust', UserStatus.blocked);
    expect(customer.all(Col.notices), hasLength(w.notices('cust').length));
  });

  test('a customer learns that there is enough, and what sells best, but no figures', () async {
    w
      ..addProduct('insulin', price: 900, mrp: 999, stock: 500)
      ..addProduct('strips', price: 9, mrp: 9, stock: 400)
      ..addProduct('soap', price: 9, mrp: 9, stock: 3)
      ..addCoupon('SAVE', CouponKind.flat, value: 100);
    void change(String id, Product Function(Product p) to) =>
        w.db.put(Col.products, to(w.product(id)));
    change('strips', (p) => p.copyWith(maxPerOrder: 50, sold: 9));
    change('insulin', (p) => p.copyWith(sold: 1873));
    change('soap', (p) => p.copyWith(sold: 10));
    w.db.put(Col.coupons, w.coupon('SAVE').copyWith(used: 31));
    final phone = device('cust');
    ({int stock, int buy, int sold}) shown(String id) {
      final p = phone.get(Col.products, id), stock = p.stockOn(w.time);
      return (stock: stock, buy: min(stock, p.maxPerOrder), sold: p.sold);
    }

    expect(shown('insulin'), (stock: 20, buy: 10, sold: 1000));
    expect(shown('strips'), (stock: 50, buy: 50, sold: 9));
    expect(shown('soap'), (stock: 3, buy: 3, sold: 10));
    expect(phone.get(Col.coupons, 'coupon-SAVE').used, 0);
    expect(device('shop1').get(Col.products, 'insulin').sold, 1873);
  });

  test('a product does not show the photo of a prescription or a chat to everybody', () async {
    final shop = w.as('shop1');
    await w.as('cust').addPrescription(patientName: 'Kavya', photos: ['pic_rx']);
    await w.as('cust').openTicket(subject: 'Broken', text: '', photo: 'pic_chat');
    final soap = await shop.saveProduct(
      w.product('para').copyWith(id: '', name: 'Soap', photo: () => 'pic_soap'),
    );
    for (final photo in ['pic_rx', 'pic_chat']) {
      final fault = await w.refuses(
        'bad-input',
        () => shop.saveProduct(soap.copyWith(photo: () => photo)),
      );
      expect(fault.message, startsWith('That photo is from a prescription or a chat'));
    }
    // Somebody who sends us our own photo must not keep us from changing the price.
    await w.as('cust').addPrescription(patientName: 'Kavya', photos: ['pic_soap']);
    await shop.saveProduct(soap.copyWith(price: Money.of(39)));
  });
}
