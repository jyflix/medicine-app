import 'dart:convert';

import 'package:pillion_core/pillion_core.dart';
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
    final shown = device('other').get(Col.orders, next.id).riderAt;
    expect(shown?.kmTo(home.at) ?? 1, greaterThan(0.1), reason: 'Somebody else lives there');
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
      await leave(me);
      expect(_places(w.db, 'pic_kavya'), isEmpty);
    });

    test('nothing written about their order names the patient or the house', () async {
      final me = join();
      final o = await orderFor(me, OrderStatus.arrived);
      await w
          .as('ride1')
          .openTicket(subject: 'Kavya', text: 'Nobody opens at 7 Palm Grove', orderId: o.id);
      await w.as('shop1').failDelivery(o.id, 'Kavya of 7 Palm Grove was out');
      await leave(me);
      expect({..._places(w.db, 'Kavya'), ..._places(w.db, 'Palm Grove')}, isEmpty);
    });

    Future<Order> counterSale(String name, String phone) => w
        .as('shop1')
        .counterSale(
          items: const [CartItem(productId: 'para', qty: 1)],
          method: PayMethod.cash,
          customerName: name,
          customerPhone: phone,
        );

    test('a number they had before is gone as well', () async {
      final me = join();
      w.time = w.time.add(const Duration(hours: 1));
      await counterSale('Asha Rao', '55501 12345');
      await w.as('ride1').openTicket(subject: 'A customer', text: 'She is on 55501 12345');
      w.time = w.time.add(const Duration(days: 1));
      await w.as(me).updateProfile(phone: '55501 99999');
      await leave(me);
      expect({..._places(w.db, 'Asha'), ..._places(w.db, '55501 12345')}, isEmpty);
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

  test('a prescription is announced to nobody who may not open it', () async {
    await w.as('boss').setUserStatus('shop1', UserStatus.blocked);
    await w.as('cust').addPrescription(patientName: 'Kavya', photos: ['p']);
    expect(_places(device('boss'), 'Kavya'), isEmpty);
  });
}
