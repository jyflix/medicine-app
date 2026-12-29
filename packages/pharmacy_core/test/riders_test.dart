import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// What happens between a packed bag and the doors it goes to.
void main() {
  late World w;
  late Rpc shop, rider;
  setUp(() {
    w = World();
    shop = w.as('shop1');
    rider = w.as('ride1');
  });

  void wait(num minutes) => w.time = w.time.add(Duration(seconds: (minutes * 60).round()));

  /// Another customer, whose door is [km] past the first one on the same road.
  void neighbour(String id, {required double km}) {
    final home = w.db.get(Col.addresses, 'home'), shop = w.db.shop.at;
    if (w.db.find(Col.users, id) == null) w.addUser(id, Role.customer, id);
    final there = shop.lerp(home.at, 1 + km / shop.kmTo(home.at));
    w.db.put(Col.addresses, home.copyWith(id: 'home-$id', userId: id, at: there));
  }

  Future<Order> bag(OrderStatus status, {String by = 'cust', String? rider = 'ride1'}) => w.orderAt(
    status,
    of: w.draft({'para': 1}, address: by == 'cust' ? 'home' : 'home-$by'),
    by: by,
    rider: rider,
  );

  group('a rider at the counter', () {
    List<Notice> here() => [
      for (final n in w.notices('shop1'))
        if (n.title.endsWith('is here')) n,
    ];

    test('says so once, for everything they have come for', () async {
      w.addUser('shop2', Role.shopkeeper, '9000000077');
      final packed = await bag(OrderStatus.packed), open = await bag(OrderStatus.accepted);
      final other = await bag(OrderStatus.packed, rider: 'ride2');
      await rider.atCounter();
      expect(w.order(packed.id).riderHereAt, w.time);
      expect(w.order(open.id).riderHereAt, w.time);
      expect(w.order(other.id).riderHereAt, isNull);
      final told = here().single;
      expect(told.title, 'Person is here');
      expect(told.body, '${packed.number} is packed. ${open.number} is not packed yet.');
      expect(told.route, Paths.shopOrder(packed.id), reason: 'they can have that one at once');
      expect(w.notices('shop2').last.title, 'Person is here');

      wait(3);
      final before = w.everything;
      await rider.atCounter();
      expect(w.everything, before, reason: 'They tapped again while they wait');
    });

    test('is news until they have it all, and never rings twice', () async {
      final a = await bag(OrderStatus.packed), b = await bag(OrderStatus.accepted);
      await rider.atCounter();
      await shop.readNotices();
      await rider.pickUp(a.id, a.pickupCode!);
      expect(w.order(a.id).riderHereAt, isNull);
      expect((here().single.body, here().single.read), ('${b.number} is not packed yet.', true));
      expect(here().single.route, Paths.shopOrder(b.id));
      await w.advance(b.id, OrderStatus.packed);
      expect((here().single.body, here().single.read), ('${b.number} is packed.', true));
      await rider.pickUp(b.id, b.pickupCode!);
      expect(here(), isEmpty);
      await w.refuses('wrong-step', rider.atCounter);
    });

    for (final (how, end) in <(String, Future<void> Function(Order o))>[
      ('passes on the job', (o) => w.as('ride1').passJob(o.id)),
      ('loses it to another rider', (o) => shop.assignRider(o.id, 'ride2')),
      ('hears that it was cancelled', (o) => shop.cancelOrder(o.id, 'We ran out')),
      ('is blocked', (o) => w.as('boss').setUserStatus('ride1', UserStatus.blocked)),
    ]) {
      test('is not waiting any more when he $how', () async {
        final o = await bag(OrderStatus.packed);
        await rider.atCounter();
        await end(o);
        expect(w.order(o.id).riderHereAt, isNull);
        expect(here(), isEmpty);
      });
    }

    for (final (how, go) in <(String, Future<void> Function(Order o))>[
      ('rides off', (o) => w.as('ride1').moveRider(w.db.shop.at.lerp(o.address!.at, 0.5))),
      ('stands at a door', (o) => w.as('ride1').arrive(o.id)),
    ]) {
      test('is not waiting for the bag they left there when he $how', () async {
        final taken = await bag(OrderStatus.packed), left = await bag(OrderStatus.accepted);
        await rider.atCounter();
        await rider.moveRider(w.db.shop.at.lerp(taken.address!.at, 0.5));
        expect(w.order(left.id).riderHereAt, isNotNull, reason: 'They have no bag to ride with');
        await rider.pickUp(taken.id, taken.pickupCode!);
        await rider.moveRider(w.db.shop.at);
        expect(here(), isNotEmpty);
        await go(taken);
        expect(w.order(left.id).riderHereAt, isNull);
        expect(w.order(left.id).rider?.id, 'ride1', reason: 'It is still their job');
        expect(here(), isEmpty);
      });
    }

    test('waits for one more when the shop gives them another', () async {
      await bag(OrderStatus.packed);
      await rider.atCounter();
      final since = w.time;
      wait(2);
      final more = await bag(OrderStatus.accepted, rider: null);
      await shop.assignRider(more.id, 'ride1');
      expect(w.order(more.id).riderHereAt, since);
      expect(here().single.body, contains('${more.number} is not packed yet.'));
    });

    test('is told when there is nothing to collect', () async {
      final fault = await w.refuses('wrong-step', rider.atCounter);
      expect(fault.message, 'There is nothing for you to collect right now.');
      await bag(OrderStatus.pickedUp);
      await w.refuses('wrong-step', rider.atCounter);
      // What is for tomorrow can wait until then, unless it is already packed.
      final slot = slotsFrom(w.db.shop, w.time).last;
      final later = await w.orderAt(
        OrderStatus.accepted,
        of: w.draft({'para': 1}, slot: slot),
        rider: null,
      );
      await shop.assignRider(later.id, 'ride1');
      await w.refuses('wrong-step', rider.atCounter);
      await w.advance(later.id, OrderStatus.packed);
      await rider.atCounter();
      expect(w.order(later.id).riderHereAt, w.time);
    });

    test('is the business of the shop alone', () async {
      final o = await bag(OrderStatus.packed);
      await rider.atCounter();
      DateTime? seen(String id) => (Db()..apply(w.engine.snapshot((id: id, role: w.user(id).role))))
          .get(Col.orders, o.id)
          .riderHereAt;
      expect(seen('cust'), isNull);
      expect((seen('shop1'), seen('boss'), seen('ride1')), (w.time, w.time, w.time));
      // An owner without a shopkeeper stands at the counter too.
      await w.as('boss').setUserStatus('shop1', UserStatus.blocked);
      final boss = w.as('boss'), next = await w.as('cust').placeOrder(w.draft({'para': 1}));
      await boss.acceptOrder(next.id);
      await boss.assignRider(next.id, 'ride2');
      await w.as('ride2').atCounter();
      expect(w.notices('boss').last.title, 'Person is here');
    });

    test('from before the change is simply not there', () {
      final o = Order.fromJson(
        Order(
            id: 'o',
            number: 'P-1',
            customer: const Contact(id: 'c', name: 'Asha', phone: ''),
            lines: const [],
            bill: Bill(mrpTotal: Money.zero, subtotal: Money.zero, total: Money.zero),
            payMethod: PayMethod.cash,
            createdAt: w.time,
            updatedAt: w.time,
          ).toJson()
          ..remove('riderHereAt')
          ..remove('stopsBefore'),
      );
      expect((o.riderHereAt, o.stopsBefore), (null, 0));
      expect(o.toJson().keys, isNot(anyElement(isIn(['riderHereAt', 'stopsBefore']))));
    });
  });

  group('two bags', () {
    const atDoor = Duration(minutes: 4);
    Duration ride(double km) => Duration(seconds: (km * 210).round() + 60);
    Duration between(Order a, Order b) => ride(b.kmFrom(a.address!.at));

    /// Two that are packed for the same rider, the second for a door further on.
    Future<(Order, Order)> both({double km = 1}) async {
      neighbour('zoya', km: km);
      return (await bag(OrderStatus.packed), await bag(OrderStatus.packed, by: 'zoya'));
    }

    Future<void> collect(Order o) => rider.pickUp(o.id, o.pickupCode!);

    test('arrive one after the other, in the order they were collected', () async {
      final (near, far) = await both();
      await collect(near);
      expect(w.order(near.id).eta, w.time.add(ride(near.distanceKm)));
      wait(1);
      await collect(far);
      Order first() => w.order(near.id);
      Order second() => w.order(far.id);
      // Both leave the shop now.
      expect(first().eta, w.time.add(ride(near.distanceKm)));
      expect(second().eta, first().eta!.add(atDoor).add(between(near, far)));
      expect((first().stopsBefore, second().stopsBefore), (0, 1));
      expect((first().stopsLabel, second().stopsLabel), (null, 'One stop before you'));
      expect(w.notices('zoya').last.body, 'Person picked up your order. One stop before you.');
      expect(w.notices('cust').last.body, 'Person picked up your order.');

      // Half way to the first door.
      wait(4);
      await rider.moveRider(w.db.shop.at.lerp(near.address!.at, 0.5));
      final left = near.kmFrom(w.db.shop.at.lerp(near.address!.at, 0.5));
      expect(left, inExclusiveRange(near.distanceKm * 0.3, near.distanceKm * 0.8));
      expect(first().eta, w.time.add(ride(left)));
      expect(second().eta, first().eta!.add(atDoor).add(between(near, far)));

      wait(4);
      await rider.arrive(near.id);
      final arrived = w.time;
      expect(second().eta, arrived.add(atDoor).add(between(near, far)));
      expect(second().stopsBefore, 1, reason: 'They are still with the first one');
      // Somebody who stands at a door for long is late for the next one, but not before.
      wait(3);
      await rider.moveRider(near.address!.at);
      expect(second().eta, arrived.add(atDoor).add(between(near, far)));
      wait(3);
      await rider.moveRider(near.address!.at);
      expect(second().eta, w.time.add(between(near, far)));

      await rider.deliver(near.id, near.deliveryCode!);
      expect(second().eta, w.time.add(between(near, far)));
      expect((second().stopsBefore, second().stopsLabel), (0, null));
    });

    test('are timed anew when the rider goes to the second door first', () async {
      final (near, far) = await both();
      await collect(near);
      await collect(far);
      await rider.arrive(far.id);
      expect((w.order(far.id).stopsBefore, w.order(near.id).stopsBefore), (0, 1));
      expect(w.order(far.id).eta, w.time);
      expect(w.order(near.id).eta, w.time.add(atDoor).add(between(far, near)));
      expect(stopsOf([w.order(near.id), w.order(far.id)]).first.id, far.id);
    });

    test('do not wait for one that could not be handed over', () async {
      final (near, far) = await both();
      await collect(near);
      await collect(far);
      await rider.arrive(near.id);
      await rider.failDelivery(near.id, 'Nobody was home');
      expect(w.order(far.id).eta, w.time.add(between(near, far)));
      expect(w.order(far.id).stopsBefore, 0);
    });

    test('for one house are one stop', () async {
      final a = await bag(OrderStatus.packed), b = await bag(OrderStatus.packed);
      await collect(a);
      await collect(b);
      expect((w.order(a.id).stopsBefore, w.order(b.id).stopsBefore), (0, 0));
      expect(w.order(b.id).eta, w.order(a.id).eta);
    });

    test('of three riders have nothing to do with each other', () async {
      neighbour('zoya', km: 1);
      final a = await bag(OrderStatus.pickedUp);
      final b = await bag(OrderStatus.pickedUp, by: 'zoya', rider: 'ride2');
      expect((w.order(a.id).stopsBefore, w.order(b.id).stopsBefore), (0, 0));
      expect(w.order(b.id).eta, w.time.add(ride(b.distanceKm)));
    });

    test('say how many doors come first', () async {
      neighbour('zoya', km: 1);
      neighbour('yash', km: 2);
      final bags = [
        await bag(OrderStatus.packed),
        await bag(OrderStatus.packed, by: 'zoya'),
        await bag(OrderStatus.packed, by: 'yash'),
      ];
      for (final o in bags) {
        await collect(o);
        wait(1);
      }
      final last = w.order(bags.last.id);
      expect(last.stopsLabel, '2 stops before you');
      expect(Order.fromJson(last.toJson()).stopsBefore, 2);
    });
  });

  test('the time to the door goes by the road, not by the straight line', () async {
    // Over the bridge and back: the door is near, but the way there is long.
    final o = await bag(OrderStatus.packed), at = w.db.shop.at, door = o.address!.at;
    final bridge = GeoPoint(at.lat, at.lng + 0.03);
    final road = [at, bridge, door];
    w.db.put(Col.orders, o.copyWith(path: road, distanceKm: pathKm(road)));
    await rider.pickUp(o.id, o.pickupCode!);
    final promised = w.order(o.id).eta!.difference(w.time);
    expect(promised, rideTime(pathKm(road)));

    // The first metres change nothing much.
    await rider.moveRider(at.lerp(bridge, 0.01));
    final after = w.order(o.id).eta!.difference(w.time);
    expect((promised - after).inSeconds, inInclusiveRange(0, 15));
    await rider.moveRider(bridge);
    expect(w.order(o.id).eta, w.time.add(rideTime(bridge.kmTo(door))));

    // Somebody who stands still gets no nearer, however long it takes.
    wait(20);
    final late = w.order(o.id);
    expect(late.eta!.isBefore(w.time), isTrue);
    expect(late.arrivesAt(w.time), w.time.add(rideTime(bridge.kmTo(door)) - rideTime(0)));
    await rider.arrive(o.id);
    expect(w.order(o.id).arrivesAt(w.time), w.time);
  });

  group('a bag that is opened again', () {
    test('goes back to packing with everything still ticked', () async {
      final o = await bag(OrderStatus.packed);
      await shop.reopenBag(o.id);
      final open = w.order(o.id);
      expect(open.status, OrderStatus.accepted);
      expect((open.allPacked, open.timeOf(OrderStatus.packed)), (true, null));
      expect(open.rider?.id, 'ride1', reason: 'It is still theirs to bring');
      final told = w.notices('ride1').last;
      expect(told.title, 'The shop opened ${o.number} again');
      expect(told.route, Paths.riderJob(o.id));
      expect(w.notices('ride1').where((n) => n.title.contains('ready')), isEmpty);
      final entry = w.db.all(Col.audit).last;
      expect(
        (entry.action, entry.details, entry.subjectId),
        ('Opened a bag again', o.number, o.id),
      );
      await w.refuses('not-packed', () => rider.pickUp(o.id, o.pickupCode!));

      // The customer is back where they were too: until it is closed they may change their mind.
      expect(open.customerCanCancel, isTrue);
      wait(2);
      await shop.packOrder(o.id);
      expect(w.order(o.id).timeOf(OrderStatus.packed), w.time);
      final bags = w.notices('ride1').where((n) => n.route == Paths.riderJob(o.id));
      expect(bags.single.title, '${o.number} is ready to collect');
      await w.advance(o.id, OrderStatus.delivered);
    });

    test('is not offered to riders until it is closed again', () async {
      final slot = slotsFrom(w.db.shop, w.time).first;
      final o = await w.orderAt(
        OrderStatus.packed,
        of: w.draft({'para': 1}, slot: slot),
        rider: null,
      );
      expect(w.notices('ride1'), hasLength(1));
      await shop.reopenBag(o.id);
      expect(w.notices('ride1'), isEmpty);
      await w.refuses('gone', () => rider.takeJob(o.id));
      await shop.packOrder(o.id);
      expect(w.notices('ride1'), hasLength(1));
    });

    test('has to be in the shop, and closed', () async {
      final o = await bag(OrderStatus.accepted);
      final open = await w.refuses('wrong-step', () => shop.reopenBag(o.id));
      expect(open.message, 'The bag of ${o.number} is still open.');
      await w.advance(o.id, OrderStatus.pickedUp);
      final gone = await w.refuses('wrong-step', () => shop.reopenBag(o.id));
      expect(gone.message, 'Person ride1 has already collected ${o.number}.');
      final other = await bag(OrderStatus.packed);
      await w.as('boss').reopenBag(other.id);
      // A colleague was quicker.
      await w.refuses('wrong-step', () => shop.reopenBag(other.id));
      await w.refuses('denied', () => rider.reopenBag(other.id));
    });

    test('tells the rider at the counter that it is not ready', () async {
      final o = await bag(OrderStatus.packed);
      await rider.atCounter();
      await shop.reopenBag(o.id);
      expect(w.order(o.id).riderHereAt, w.time);
      final here = w.notices('shop1').singleWhere((n) => n.title.endsWith('is here'));
      expect(here.body, '${o.number} is not packed yet.');
    });
  });
}
