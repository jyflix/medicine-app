import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

const _staff = {Role.shopkeeper, Role.admin};

/// Who may use each command about an order.
const _roles = {
  'placeOrder': {Role.customer},
  'cancelOrder': {Role.customer, ..._staff},
  'swapPrescription': {Role.customer},
  'rateOrder': {Role.customer},
  'reviewProduct': {Role.customer},
  'addTestMoney': {Role.customer},
  'acceptOrder': _staff,
  'setLinePacked': _staff,
  'dropLine': _staff,
  'offerInstead': _staff,
  'answerOffer': {Role.customer},
  'swapBatch': _staff,
  'packOrder': _staff,
  'reopenBag': _staff,
  'bagIsBack': _staff,
  'assignRider': _staff,
  'markPaid': _staff,
  'setShopNote': _staff,
  'counterSale': _staff,
  'phoneOrder': _staff,
  'addressesOf': _staff,
  'pastOrders': {..._staff, Role.support},
  'setOnline': {Role.rider},
  'updateVehicle': {Role.rider},
  'takeJob': {Role.rider},
  'passJob': {Role.rider},
  'atCounter': {Role.rider},
  'pickUp': {Role.rider},
  'moveRider': {Role.rider},
  'arrive': {Role.rider},
  'deliver': {Role.rider, ..._staff},
  'failDelivery': {Role.rider, ..._staff},
};

void main() {
  late World w;
  late Rpc cust, shop, ride1, ride2;
  void reset() {
    w = World();
    cust = w.as('cust');
    shop = w.as('shop1');
    ride1 = w.as('ride1');
    ride2 = w.as('ride2');
    w
      ..addProduct('soap', price: 30, mrp: 30, stock: 5)
      ..addProduct('foam', price: 25, mrp: 30, stock: 5);
  }

  setUp(reset);
  Future<Order> at(OrderStatus status, {String? rider = 'ride1'}) =>
      w.orderAt(status, of: w.draft({'para': 2, 'soap': 1}), rider: rider);

  test('each command is open to the right roles and nobody else', () async {
    final all = w.engine.permissions;
    final o = await at(OrderStatus.accepted, rider: null);
    final args = {
      ...w.draft({'para': 1}).toJson(),
      'id': o.id,
      'productId': 'para',
      'insteadId': 'soap',
      'qty': 1,
      'yes': true,
      'packed': true,
      'riderId': 'ride1',
      'method': 'upi',
      'note': '',
      'reason': 'Because',
      'code': '1234',
      'online': true,
      'vehicle': 'scooter',
      'at': const GeoPoint(12.97, 77.64).toJson(),
      'stars': 5,
      'shopStars': 5,
      'riderStars': 5,
      'amount': 10000,
    };
    const ids = {
      Role.customer: 'cust',
      Role.shopkeeper: 'shop1',
      Role.rider: 'ride1',
      Role.admin: 'boss',
      Role.support: 'help',
    };
    for (final MapEntry(key: command, value: roles) in _roles.entries) {
      expect(all[command], roles, reason: command);
      for (final role in Role.values.toSet().difference(roles)) {
        await w.refuses('denied', () => w.as(ids[role]!).call(command, args));
      }
      await w.refuses('signed-out', () => w.as('nobody').call(command, args));
    }
  });

  test('pending and blocked accounts can do nothing with orders', () async {
    final o = await at(OrderStatus.accepted, rider: null);
    for (final (status, code) in [
      (UserStatus.pending, 'pending'),
      (UserStatus.blocked, 'blocked'),
    ]) {
      w
        ..addUser('s-$code', Role.shopkeeper, 's$code', status: status)
        ..addUser('r-$code', Role.rider, 'r$code', status: status);
      await w.refuses(code, () => w.as('s-$code').packOrder(o.id));
      await w.refuses(code, () => w.as('r-$code').takeJob(o.id));
    }
    // A new rider may still correct their vehicle while they wait.
    await w.as('r-pending').updateVehicle(VehicleType.bicycle);
    await w.refuses('blocked', () => w.as('r-blocked').updateVehicle(VehicleType.bicycle));
  });

  group('from every status', () {
    /// What the right person sends, and the status it leads to. Everything that is not
    /// listed must be refused.
    final commands =
        <
          String,
          ({
            String by,
            Future<void> Function(Order o) call,
            Map<OrderStatus, OrderStatus> leads,
            Map<OrderStatus, String> codes,
          })
        >{
          'accept': (
            by: 'the shop',
            call: (o) => shop.acceptOrder(o.id),
            leads: {OrderStatus.placed: OrderStatus.accepted},
            codes: {},
          ),
          'tick an item': (
            by: 'the shop',
            call: (o) => shop.setLinePacked(o.id, 'para', true),
            leads: {OrderStatus.accepted: OrderStatus.accepted},
            codes: {},
          ),
          'drop an item': (
            by: 'the shop',
            call: (o) => shop.dropLine(o.id, 'soap'),
            leads: {
              OrderStatus.placed: OrderStatus.placed,
              OrderStatus.accepted: OrderStatus.accepted,
              OrderStatus.packed: OrderStatus.packed,
            },
            codes: {},
          ),
          'offer something else': (
            by: 'the shop',
            call: (o) => shop.offerInstead(o.id, 'soap', 'foam', 1),
            leads: {OrderStatus.accepted: OrderStatus.accepted},
            codes: {},
          ),
          'pack': (
            by: 'the shop',
            call: (o) => shop.packOrder(o.id),
            leads: {},
            codes: {OrderStatus.accepted: 'not-packed'},
          ),
          'open the bag again': (
            by: 'the shop',
            call: (o) => shop.reopenBag(o.id),
            leads: {OrderStatus.packed: OrderStatus.accepted},
            codes: {},
          ),
          'give to a rider': (
            by: 'the shop',
            call: (o) => shop.assignRider(o.id, 'ride2'),
            leads: {
              OrderStatus.accepted: OrderStatus.accepted,
              OrderStatus.packed: OrderStatus.packed,
            },
            codes: {},
          ),
          'mark as paid': (
            by: 'the shop',
            call: (o) => shop.markPaid(o.id, PayMethod.upi),
            leads: {
              for (final s in OrderStatus.values)
                if (s.isOpen) s: s,
            },
            codes: {},
          ),
          'write a note': (
            by: 'the shop',
            call: (o) => shop.setShopNote(o.id, 'Leave with the guard'),
            leads: {for (final s in OrderStatus.values) s: s},
            codes: {},
          ),
          'cancel as the shop': (
            by: 'the shop',
            call: (o) => shop.cancelOrder(o.id, 'Out of stock'),
            leads: {
              OrderStatus.placed: OrderStatus.cancelled,
              OrderStatus.accepted: OrderStatus.cancelled,
              OrderStatus.packed: OrderStatus.cancelled,
            },
            codes: {},
          ),
          'cancel as an admin': (
            by: 'an admin',
            call: (o) => w.as('boss').cancelOrder(o.id, 'Out of stock'),
            leads: {
              OrderStatus.placed: OrderStatus.cancelled,
              OrderStatus.accepted: OrderStatus.cancelled,
              OrderStatus.packed: OrderStatus.cancelled,
            },
            codes: {},
          ),
          'cancel as the customer': (
            by: 'the customer',
            call: (o) => cust.cancelOrder(o.id, 'Changed my mind'),
            leads: {
              OrderStatus.placed: OrderStatus.cancelled,
              OrderStatus.accepted: OrderStatus.cancelled,
            },
            codes: {},
          ),
          'rate': (
            by: 'the customer',
            call: (o) => cust.rateOrder(o.id, shopStars: 5, riderStars: 5),
            leads: {OrderStatus.delivered: OrderStatus.delivered},
            codes: {},
          ),
          'collect': (
            by: 'the rider',
            call: (o) => ride1.pickUp(o.id, o.pickupCode!),
            leads: {OrderStatus.packed: OrderStatus.pickedUp},
            codes: {OrderStatus.placed: 'not-found', OrderStatus.accepted: 'not-packed'},
          ),
          'arrive': (
            by: 'the rider',
            call: (o) => ride1.arrive(o.id),
            leads: {OrderStatus.pickedUp: OrderStatus.arrived},
            codes: {OrderStatus.placed: 'not-found'},
          ),
          'hand over': (
            by: 'the rider',
            call: (o) => ride1.deliver(o.id, o.deliveryCode!),
            leads: {OrderStatus.arrived: OrderStatus.delivered},
            codes: {OrderStatus.placed: 'not-found'},
          ),
          'give up': (
            by: 'the rider',
            call: (o) => ride1.failDelivery(o.id, 'Nobody was home'),
            leads: {
              OrderStatus.pickedUp: OrderStatus.returned,
              OrderStatus.arrived: OrderStatus.returned,
            },
            codes: {OrderStatus.placed: 'not-found'},
          ),
          'close it from the shop': (
            by: 'the shop',
            call: (o) => shop.failDelivery(o.id, 'The rider fell ill'),
            leads: {
              OrderStatus.pickedUp: OrderStatus.returned,
              OrderStatus.arrived: OrderStatus.returned,
            },
            codes: {},
          ),
          'unpack what came back': (
            by: 'the shop',
            call: (o) => shop.bagIsBack(o.id),
            leads: {OrderStatus.returned: OrderStatus.returned},
            codes: {},
          ),
        };

    for (final MapEntry(key: name, value: c) in commands.entries) {
      test('${c.by} can $name only when it makes sense', () async {
        for (final from in OrderStatus.values) {
          reset();
          final o = await at(from);
          w.time = w.time.add(const Duration(minutes: 3));
          final to = c.leads[from];
          if (to == null) {
            final fault = await w.refuses(c.codes[from] ?? 'wrong-step', () => c.call(o));
            if (from.isDone && name != 'rate' && name != 'give to a rider') {
              final why = switch (from) {
                OrderStatus.cancelled => 'cancelled',
                OrderStatus.returned => 'brought back',
                _ => name == 'mark as paid' ? 'settled' : 'delivered',
              };
              expect(fault.message, contains(why), reason: '$name from ${from.name}');
            }
            continue;
          }
          await c.call(o);
          final after = w.order(o.id);
          expect(after.status, to, reason: '$name from ${from.name}');
          expect(after.updatedAt, w.time);
          if (to.index < from.index) {
            expect(after.events, hasLength(o.events.length - 1));
            expect(after.events.last.status, to);
            continue;
          }
          expect(after.events, hasLength(o.events.length + (from == to ? 0 : 1)));
          if (from != to) {
            expect(after.events.last.status, to);
            expect(after.events.last.at, w.time);
            expect(after.events.last.byUserId, isNotEmpty);
          }
        }
      });
    }
  });

  test('the shop packs only after ticking every item, and can untick', () async {
    final o = await at(OrderStatus.accepted);
    await shop.setLinePacked(o.id, 'para', true);
    await w.refuses('not-packed', () => shop.packOrder(o.id));
    await shop.setLinePacked(o.id, 'soap', true);
    await shop.setLinePacked(o.id, 'para', false);
    await w.refuses('not-packed', () => shop.packOrder(o.id));
    await w.refuses('not-found', () => shop.setLinePacked(o.id, 'gone', true));
    await shop.setLinePacked(o.id, 'para', true);
    await shop.packOrder(o.id);
    expect(w.order(o.id).status, OrderStatus.packed);
  });

  test('two people at the counter do not trip over each other', () async {
    final o = await at(OrderStatus.placed);
    await shop.acceptOrder(o.id);
    final late = await w.refuses('wrong-step', () => w.as('boss').acceptOrder(o.id));
    expect(late.message, '${o.number} is already accepted.');
    await cust.cancelOrder(o.id, 'Changed my mind');
    final gone = await w.refuses('wrong-step', () => shop.packOrder(o.id));
    expect(gone.message, '${o.number} was cancelled.');
    await w.refuses('gone', () => ride1.takeJob(o.id));
  });

  test('a note from the shop reaches the customer once', () async {
    final o = await at(OrderStatus.accepted);
    final before = w.notices('cust').length;
    const note = 'Keep the drops in the fridge.';
    await shop.setShopNote(o.id, ' $note ');
    expect(w.order(o.id).shopNote, note);
    final told = w.notices('cust').last;
    expect((told.title, told.body), ('Pharmacy note for ${o.number}', note));
    expect(told.route, Paths.customerOrder(o.id));
    await shop.setShopNote(o.id, note);
    await shop.setShopNote(o.id, '');
    expect(w.order(o.id).shopNote, '');
    expect(w.notices('cust'), hasLength(before + 1), reason: 'Taking it back is no news');
  });

  test('the customer hears how far it is and what to do', () async {
    final o = await at(OrderStatus.delivered);
    final told = [
      for (final n in w.notices('cust'))
        if (n.route == Paths.customerOrder(o.id)) n.title,
    ];
    expect(told, [
      'Order ${o.number} accepted',
      'Person will bring ${o.number}',
      'Order ${o.number} is on the way',
      'Person is at your door',
      'Order ${o.number} delivered',
    ]);
  });

  group('codes', () {
    test('the shop’s code opens the bag for the rider', () async {
      final o = await at(OrderStatus.packed);
      final wrong = o.pickupCode == '1111' ? '2222' : '1111';
      for (final bad in [wrong, '', o.pickupCode!.substring(1), '${o.pickupCode}0']) {
        await w.refuses('bad-code', () => ride1.pickUp(o.id, bad));
      }
      await ride1.pickUp(o.id, ' ${o.pickupCode} ');
      expect(w.order(o.id).status, OrderStatus.pickedUp);
    });

    test('the customer’s code closes the delivery', () async {
      final o = await at(OrderStatus.arrived);
      final wrong = o.deliveryCode == '1111' ? '2222' : '1111';
      for (final bad in [wrong, '', o.pickupCode!]) {
        if (bad == o.deliveryCode) continue;
        await w.refuses('bad-code', () => ride1.deliver(o.id, bad));
      }
      await ride1.deliver(o.id, o.deliveryCode!);
      expect(w.order(o.id).status, OrderStatus.delivered);
    });

    test('are only checked when it is time for them', () async {
      final o = await at(OrderStatus.pickedUp);
      final fault = await w.refuses('wrong-step', () => ride1.deliver(o.id, 'x'));
      expect(fault.message, contains('Mark that you have arrived'));
    });
  });

  test('other people’s orders are out of reach', () async {
    var o = await at(OrderStatus.accepted);
    await w.refuses('not-found', () => w.as('other').cancelOrder(o.id, 'Not mine'));
    await w.refuses('not-found', () => cust.cancelOrder('gone', 'Not there'));
    await w.advance(o.id, OrderStatus.packed);
    await w.refuses('not-found', () => ride2.pickUp(o.id, o.pickupCode!));
    await w.advance(o.id, OrderStatus.pickedUp);
    await w.refuses('not-found', () => ride2.arrive(o.id));
    await w.refuses('not-found', () => ride2.failDelivery(o.id, 'Not mine'));
    await w.advance(o.id, OrderStatus.arrived);
    await w.refuses('not-found', () => ride2.deliver(o.id, o.deliveryCode!));
    await w.advance(o.id, OrderStatus.delivered);
    o = w.order(o.id);
    await w.refuses('not-found', () => w.as('other').rateOrder(o.id, shopStars: 1, riderStars: 1));
  });

  test('cancelling and giving up need a reason', () async {
    final o = await at(OrderStatus.accepted);
    await w.refuses('bad-input', () => cust.cancelOrder(o.id, '  '));
    await w.refuses('bad-input', () => shop.cancelOrder(o.id, 'x' * 201));
    await w.advance(o.id, OrderStatus.arrived);
    await w.refuses('bad-input', () => ride1.failDelivery(o.id, ''));
    await ride1.failDelivery(o.id, ' Nobody was home ');
    final done = w.order(o.id);
    expect(done.cancelReason, 'Nobody was home');
    expect(done.events.last.note, 'Nobody was home');
  });

  group('prescriptions', () {
    test('hold an order until the pharmacist says yes', () async {
      final rx = await w.prescription(approve: null);
      final o = await cust.placeOrder(w.draft({'amox': 1}, rx: rx));
      await w.refuses('needs-rx', () => shop.acceptOrder(o.id));
      await shop.reviewPrescription(rx, approve: true);
      await shop.acceptOrder(o.id);
      await shop.setLinePacked(o.id, 'amox', true);
      // Somebody took a second look before the bag was closed.
      w.db.put(
        Col.prescriptions,
        w.db.get(Col.prescriptions, rx).copyWith(status: RxStatus.rejected),
      );
      await w.refuses('needs-rx', () => shop.packOrder(o.id));
      w.db.remove(Col.prescriptions, rx);
      await w.refuses('needs-rx', () => shop.packOrder(o.id));
    });

    test('no longer matter once the only medicine that needed one is dropped', () async {
      final rx = await w.prescription(approve: null);
      final o = await cust.placeOrder(w.draft({'amox': 1, 'para': 1}, rx: rx));
      await w.refuses('needs-rx', () => shop.acceptOrder(o.id));
      await shop.dropLine(o.id, 'amox');
      await shop.acceptOrder(o.id);
    });

    test('that cannot be used are swapped for another one', () async {
      final blurry = await w.prescription(approve: null);
      final o = await cust.placeOrder(w.draft({'amox': 1}, rx: blurry));
      await shop.reviewPrescription(blurry, approve: false, note: 'Too blurry to read.');
      final told = w.notices('cust').last;
      expect(
        (told.title, told.body),
        ('${o.number} needs another prescription', 'Too blurry to read.'),
      );
      expect(told.route, Paths.customerOrder(o.id), reason: 'that is where it can be fixed');

      final sharp = await w.prescription(approve: null);
      await cust.swapPrescription(o.id, sharp);
      expect(w.order(o.id).prescriptionId, sharp);
      final heard = w.notices('shop1').last;
      expect(
        (heard.title, heard.route),
        ('New prescription for ${o.number}', Paths.shopOrder(o.id)),
      );
      await w.refuses('needs-rx', () => shop.acceptOrder(o.id));
      await shop.reviewPrescription(sharp, approve: true);
      await shop.acceptOrder(o.id);

      // The first one is of no use to anybody now.
      await cust.deletePrescription(blurry);
      await w.refuses('in-use', () => cust.deletePrescription(sharp));
    });

    test(
      'are only swapped for one that would do, and only while the shop has not said yes',
      () async {
        final rx = await w.prescription();
        final o = await cust.placeOrder(w.draft({'amox': 1}, rx: rx));
        final rejected = await w.prescription(approve: false);
        final theirs = await w.prescription(by: 'other');
        final before = w.everything;
        await cust.swapPrescription(o.id, rx);
        expect(w.everything, before, reason: 'it already has that one');
        await w.refuses('needs-rx', () => cust.swapPrescription(o.id, rejected));
        await w.refuses('needs-rx', () => cust.swapPrescription(o.id, theirs));
        await w.refuses('needs-rx', () => cust.swapPrescription(o.id, 'made-up'));
        await w.refuses('not-found', () => w.as('other').swapPrescription(o.id, theirs));
        await shop.acceptOrder(o.id);
        final spare = await w.prescription();
        await w.refuses('wrong-step', () => cust.swapPrescription(o.id, spare));

        final plain = await cust.placeOrder(w.draft({'para': 1}));
        await cust.swapPrescription(plain.id, spare);
        expect(w.order(plain.id).prescriptionId, isNull, reason: 'nothing in it needs one');
      },
    );
  });

  test('a yes from one colleague clears the news for the others', () async {
    w.addUser('shop2', Role.shopkeeper, '7');
    final o = await at(OrderStatus.placed);
    expect(w.notices('shop2').single.read, isFalse);
    await shop.acceptOrder(o.id);
    expect(
      [for (final n in w.notices('shop2')) (n.route, n.read)],
      [(Paths.shopOrder(o.id), true)],
    );
    expect(w.notices('cust').last.read, isFalse, reason: 'theirs is news about the yes itself');
  });

  group('arrival times', () {
    test('restart when the shop says yes, and follow the rider', () async {
      final o = await at(OrderStatus.placed);
      w.time = w.time.add(const Duration(minutes: 50));
      await shop.acceptOrder(o.id);
      expect(w.order(o.id).eta, w.time.add(Duration(minutes: etaMinutes(o.distanceKm))));
      await w.advance(o.id, OrderStatus.packed, rider: null);
      await ride1.takeJob(o.id);
      await ride1.pickUp(o.id, w.order(o.id).pickupCode!);
      final start = w.order(o.id);
      expect(start.riderAt, w.db.shop.at);
      final whole = start.eta!.difference(w.time);
      expect(whole.inSeconds, (o.distanceKm * 210).round() + 60);
      await ride1.moveRider(w.db.shop.at.lerp(o.address!.at, 0.5), heading: 450);
      final half = w.order(o.id);
      expect(half.eta!.difference(w.time), lessThan(whole));
      expect(half.riderHeading, 90);
      await ride1.arrive(o.id);
      expect(w.order(o.id).eta, w.time);
      expect(w.order(o.id).riderAt, o.address!.at);
    });

    test('of a chosen slot stay as promised', () async {
      final slot = slotsFrom(w.db.shop, w.time)[2];
      final o = await cust.placeOrder(w.draft({'para': 1}, slot: slot));
      await shop.acceptOrder(o.id);
      expect(w.order(o.id).eta, slot.end);
    });
  });

  group('riders', () {
    Future<List<Order>> jobs(int n) async => [
      for (var i = 0; i < n; i++)
        await w.orderAt(OrderStatus.accepted, of: w.draft({'para': 1}), rider: null),
    ];

    test('are offered a job when it is accepted and again when it is packed', () async {
      final o = await at(OrderStatus.accepted, rider: null);
      final offer = w.notices('ride1').single;
      expect(offer.title, 'New delivery, ${o.distanceKm.toStringAsFixed(1)} km');
      expect(offer.body, 'Earn ${o.riderPay}.');
      expect(offer.route, Paths.riderHome);
      await ride1.readNotices();
      w.time = w.time.add(const Duration(minutes: 5));
      await w.advance(o.id, OrderStatus.packed);
      for (final id in ['ride1', 'ride2']) {
        final again = w.notices(id).single;
        expect((again.title, again.read, again.at), (offer.title, false, w.time));
      }
    });

    test('are not asked about a job that is gone', () async {
      List<int> offers() => [
        for (final id in ['ride1', 'ride2']) w.notices(id).length,
      ];
      final [a, b] = await jobs(2);
      expect(offers(), [2, 2]);
      await ride1.passJob(a.id);
      expect(offers(), [1, 2], reason: 'They have answered');
      await ride2.takeJob(b.id);
      expect(offers(), [0, 1]);
      await shop.cancelOrder(a.id, 'We ran out');
      expect(offers(), [0, 0]);
    });

    test('are offered an order for later once it is packed, not a day ahead', () async {
      final o = await w.orderAt(
        OrderStatus.accepted,
        of: w.draft({'para': 1}, slot: slotsFrom(w.db.shop, w.time).last),
        rider: null,
      );
      expect(w.notices('ride1'), isEmpty);
      await w.refuses('gone', () => ride1.takeJob(o.id));
      await w.advance(o.id, OrderStatus.packed);
      expect(w.notices('ride1'), hasLength(1));
      await ride1.takeJob(o.id);
      expect(w.order(o.id).rider?.id, 'ride1');
    });

    test('are not offered anything while offline, blocked or waiting', () async {
      await ride2.setOnline(false);
      w.db
        ..put(Col.users, w.user('ride1').copyWith(status: UserStatus.blocked))
        ..put(Col.users, w.user('ride1').copyWith(id: 'ride3', status: UserStatus.pending));
      await at(OrderStatus.accepted, rider: null);
      for (final id in ['ride1', 'ride2', 'ride3']) {
        expect(w.notices(id), isEmpty, reason: id);
      }
    });

    test('get the job if they are first', () async {
      final [o] = await jobs(1);
      await ride1.takeJob(o.id);
      final fault = await w.refuses('gone', () => ride2.takeJob(o.id));
      expect(fault.message, 'Another rider got there first.');
      final job = w.order(o.id);
      expect(job.rider!.id, 'ride1');
      expect(job.rider!.phone, '9000000004');
      expect(job.rider!.detail, 'Scooter');
    });

    test('may tap twice', () async {
      final [o] = await jobs(1);
      await ride1.takeJob(o.id);
      final before = w.everything;
      await ride1.takeJob(o.id);
      expect(w.everything, before);
    });

    test('have to be online', () async {
      final [o] = await jobs(1);
      await ride1.setOnline(false);
      await w.refuses('off-duty', () => ride1.takeJob(o.id));
    });

    test('carry three at a time', () async {
      final [a, b, c, d] = await jobs(4);
      for (final o in [a, b, c]) {
        await ride1.takeJob(o.id);
      }
      await w.refuses('too-many', () => ride1.takeJob(d.id));
      final fault = await w.refuses('too-many', () => shop.assignRider(d.id, 'ride1'));
      expect(fault.message, 'Person already has 3 orders.');
      await w.advance(a.id, OrderStatus.delivered);
      await ride1.takeJob(d.id);
      expect(w.order(d.id).rider!.id, 'ride1');
    });

    test('can say no before taking a job, without anyone else losing it', () async {
      final [o] = await jobs(1);
      await ride1.passJob(o.id);
      expect(w.order(o.id).declinedBy, ['ride1']);
      expect(w.notices('shop1').where((n) => n.title.contains('needs a')), isEmpty);
      final before = w.everything;
      w.time = w.time.add(const Duration(minutes: 1));
      await ride1.passJob(o.id);
      expect(w.everything, before, reason: 'Saying no twice changes nothing');
      await ride2.takeJob(o.id);
      await ride1.passJob(o.id);
      expect(w.order(o.id).rider!.id, 'ride2', reason: 'It is not theirs to give up');
    });

    test('that all say no leave the shop to choose', () async {
      final [o] = await jobs(1);
      await ride1.passJob(o.id);
      await ride2.passJob(o.id);
      final told = w.notices('shop1').last;
      expect(told.title, '${o.number} needs a rider');
      expect(told.body, contains('Choose a rider yourself'));
      expect(told.route, Paths.shopOrder(o.id));
      await ride2.passJob(o.id);
      expect(w.notices('shop1').last.id, told.id, reason: 'Once is enough');
      await shop.assignRider(o.id, 'ride1');
      expect(w.order(o.id).rider!.id, 'ride1');
      expect(w.order(o.id).declinedBy, ['ride2']);
      expect(w.notices('ride1').last.title, 'The shop gave you ${o.number}');
    });

    test('can hand a job back until they collect it', () async {
      final o = await at(OrderStatus.packed);
      int offers(String id) =>
          w.notices(id).where((n) => n.title.startsWith('New delivery')).length;
      final before = (offers('ride1'), offers('ride2'));
      await ride1.passJob(o.id);
      final free = w.order(o.id);
      expect((free.rider, free.riderAt), (null, null));
      expect(free.declinedBy, ['ride1']);
      expect(offers('ride2'), before.$2 + 1, reason: 'The others hear about it again');
      expect(offers('ride1'), before.$1, reason: 'Nobody asks them twice');
      expect(w.notices('shop1').last.title, '${o.number} needs a new rider');
      await ride2.takeJob(o.id);
      await ride2.pickUp(o.id, o.pickupCode!);
      final fault = await w.refuses('wrong-step', () => ride2.passJob(o.id));
      expect(fault.message, 'You already collected this order.');
    });

    test('cannot hand back a job that is over', () async {
      final o = await at(OrderStatus.cancelled);
      final fault = await w.refuses('wrong-step', () => ride1.passJob(o.id));
      expect(fault.message, '${o.number} was cancelled.');
    });

    test('are told when the shop gives their job to someone else', () async {
      final o = await at(OrderStatus.packed);
      await shop.assignRider(o.id, 'ride2');
      expect(w.order(o.id).rider!.id, 'ride2');
      expect(w.notices('ride1').last.title, '${o.number} went to another rider');
      expect(w.notices('ride2').last.title, 'The shop gave you ${o.number}');
      await w.refuses('not-found', () => ride1.pickUp(o.id, o.pickupCode!));
      final before = w.everything;
      await shop.assignRider(o.id, 'ride2');
      expect(w.everything, before);
      await w.refuses('not-found', () => shop.assignRider(o.id, 'cust'));
      await w.refuses('not-found', () => shop.assignRider(o.id, 'gone'));
      w.db.put(Col.users, w.user('ride1').copyWith(status: UserStatus.blocked));
      await w.refuses('not-found', () => shop.assignRider(o.id, 'ride1'));
    });

    test('cannot go offline with a job, and hear what to do about it', () async {
      final o = await at(OrderStatus.packed);
      final waiting = await w.refuses('busy', () => ride1.setOnline(false));
      expect(waiting.message, contains('decline it'));
      await w.advance(o.id, OrderStatus.pickedUp);
      final riding = await w.refuses('busy', () => ride1.setOnline(false));
      expect(riding.message, isNot(contains('decline it')));
      await w.advance(o.id, OrderStatus.delivered);
      await ride1.setOnline(false);
      expect(w.user('ride1').rider!.online, isFalse);
    });

    test('can end their day with an order for tomorrow', () async {
      final slot = slotsFrom(w.db.shop, w.time).last;
      final o = await w.orderAt(
        OrderStatus.accepted,
        of: w.draft({'para': 1}, slot: slot),
        rider: null,
      );
      await shop.assignRider(o.id, 'ride1');
      await ride1.setOnline(false);
      expect(w.order(o.id).rider?.id, 'ride1', reason: 'It is still theirs');
      await ride1.setOnline(true);
      w.time = slot.start.subtract(const Duration(hours: 1));
      await w.refuses('busy', () => ride1.setOnline(false));
      // Collected early, it cannot be left lying around until tomorrow.
      w.time = w.time.subtract(const Duration(hours: 12));
      await w.advance(o.id, OrderStatus.pickedUp);
      await w.refuses('busy', () => ride1.setOnline(false));
    });

    test('that change vehicle show the customer the new plate', () async {
      final o = await at(OrderStatus.pickedUp);
      final old = await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 1}));
      await ride1.updateVehicle(VehicleType.motorbike, plate: ' ka01ab1234 ');
      expect(w.order(o.id).rider!.detail, 'Motorbike · KA01AB1234');
      expect(w.order(old.id).rider!.detail, 'Scooter', reason: 'That is what they rode then');
      expect(w.user('ride1').rider!.online, isTrue);
    });

    test('that change their licence number are checked again', () async {
      for (final no in ['ka-42', 'KA-42 ', '']) {
        await ride1.updateVehicle(VehicleType.scooter, plate: 'A', licenceNo: no);
      }
      final trail = w.db.all(Col.audit).where((a) => a.actorId == 'ride1');
      expect(
        [for (final a in trail) (a.action, a.details)],
        [
          ('Changed their licence number', 'none to KA-42'),
          ('Changed their licence number', 'KA-42 to none'),
        ],
      );
      final told = w.notices('boss').single;
      expect(
        (told.title, told.body, told.route),
        ('Person changed their licence number', 'There is none now.', Paths.adminPerson('ride1')),
      );
      // Nobody has looked at theirs yet.
      w.addUser('new', Role.rider, '55501 00001', status: UserStatus.pending);
      await w.as('new').updateVehicle(VehicleType.scooter, licenceNo: 'KA-43');
      expect(w.notices('boss'), hasLength(1));
      // Every change is kept, so there is an end to it.
      for (var i = 2; i < 10; i++) {
        await ride1.updateVehicle(VehicleType.scooter, licenceNo: 'KA-$i');
      }
      await w.refuses(
        'too-many',
        () => ride1.updateVehicle(VehicleType.scooter, licenceNo: 'KA-1'),
      );
      expect(w.user('ride1').rider!.licenceNo, 'KA-9');
      await ride1.updateVehicle(VehicleType.motorbike, licenceNo: 'KA-9');
    });

    test('are only announced for as long as the job is theirs', () async {
      final o = await at(OrderStatus.accepted);
      Iterable<String> heard() =>
          w.notices('cust').where((n) => n.title.contains('will bring')).map((n) => n.title);
      expect(heard(), ['Person will bring ${o.number}']);
      await ride1.passJob(o.id);
      expect(heard(), isEmpty);
      await shop.assignRider(o.id, 'ride1');
      await shop.assignRider(o.id, 'ride2');
      expect(heard(), hasLength(1));
      await w.as('boss').setUserStatus('ride2', UserStatus.blocked);
      expect(heard(), isEmpty);
      Iterable<Notice> asked() => w.notices('shop1').where((n) => n.title.contains('needs a'));
      expect(asked().single.body, 'The rider can no longer deliver it.');
      await shop.assignRider(o.id, 'ride1');
      expect(asked(), isEmpty, reason: 'It has one');
    });

    test('are followed on the map only between the shop and the door', () async {
      await ride1.moveRider(const GeoPoint(12.99, 77.6));
      final waiting = await at(OrderStatus.packed);
      expect(waiting.riderAt, isNull, reason: 'The customer has no business knowing yet');
      final riding = await w.orderAt(OrderStatus.pickedUp, of: w.draft({'para': 1}));
      expect(riding.riderAt, w.db.shop.at);
      const here = GeoPoint(12.975, 77.642);
      await ride1.moveRider(here, heading: -90);
      expect(w.user('ride1').rider!.at, here);
      expect(w.user('ride1').rider!.heading, 270);
      expect(w.order(riding.id).riderAt, here);
      expect(w.order(waiting.id).riderAt, isNull);
      final off = await w.refuses(
        'bad-input',
        () => ride1.call('moveRider', {
          'at': {'lat': 200, 'lng': 0},
        }),
      );
      expect(off.message, contains('(Bad coordinates). Update the app'));
    });
  });

  group('the chat about an order', () {
    List<String> members(String id) => w.db
        .all(Col.threads)
        .singleWhere((t) => t.orderId == id && t.kind == ThreadKind.order)
        .members;

    test('always includes the rider who has the job now, and no other', () async {
      final o = await at(OrderStatus.packed);
      await cust.orderChat(o.id);
      expect(members(o.id), ['cust', 'ride1']);
      await ride1.passJob(o.id);
      expect(members(o.id), ['cust']);
      await ride2.takeJob(o.id);
      expect(members(o.id), ['cust', 'ride2']);
      await shop.assignRider(o.id, 'ride1');
      expect(members(o.id), ['cust', 'ride1']);
      await w.advance(o.id, OrderStatus.delivered);
      expect(members(o.id), ['cust']);
    });

    test('closes to the rider when the order fails', () async {
      for (final end in [OrderStatus.cancelled, OrderStatus.returned]) {
        final o = await at(OrderStatus.accepted);
        await cust.orderChat(o.id);
        await w.advance(o.id, end);
        expect(members(o.id), ['cust'], reason: end.name);
      }
    });
  });
}
