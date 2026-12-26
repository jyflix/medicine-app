import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestServer server;
  setUp(() async => server = await TestServer.start());

  /// Somebody whose phone is connected and has everything.
  Future<(Phone, LivePhone)> connected(String who) async {
    final phone = await server.phone(who);
    final live = await phone.live();
    await live.opening;
    return (phone, live);
  }

  /// Whether [live] has the same as a phone of this person that starts from nothing.
  Future<void> expectUpToDate(Phone phone, LivePhone live) async {
    final fresh = await phone.live();
    await fresh.opening;
    expect(sorted(live.db), sorted(fresh.db), reason: phone.id);
    fresh.drop();
  }

  bool isEverything(Json opening) => switch (opening['delta']) {
    {'reset': true} => true,
    _ => false,
  };

  group('a phone that comes back', () {
    test('only gets what changed while it was away', () async {
      final [cust, shop1, ride1, boss] = [
        for (final who in ['cust', 'shop1', 'ride1', 'boss']) await server.phone(who),
      ];
      final [taken, dropped] = [await cust.order(), await cust.order()];
      await shop1.prepare(taken);
      await shop1.prepare(dropped);
      await ride1.takeJob(dropped.id);
      await cust.toggleFavourite('para');
      await boss.saveCoupon(
        Coupon(
          id: '',
          code: 'TEN',
          title: 'Ten off',
          kind: CouponKind.flat,
          value: 1000,
          startsAt: server.time,
          endsAt: server.time.add(const Duration(days: 9)),
        ),
      );

      final people = {for (final who in phoneOf.keys) who: await connected(who)};
      for (final (_, live) in people.values) {
        live.drop();
      }
      final coupon = people['boss']!.$2.db.all(Col.coupons).single;
      expect(people['ride2']!.$2.db.all(Col.orders).map((o) => o.id), [taken.id]);

      await ride1.takeJob(taken.id);
      await ride1.passJob(dropped.id);
      await shop1.setProductActive('amox', false);
      await boss.deleteCoupon(coupon.id);
      await cust.clearNotices();
      final late = await cust.order(packs: 2);
      await cust.deleteAddress('home');

      final openings = <String, Json>{};
      for (final MapEntry(key: who, value: (phone, live)) in people.entries) {
        final back = await phone.live(before: live);
        openings[who] = await back.opening;
        expect(openings[who]!.keys, ['seq', 'run', 'protocol', 'delta'], reason: who);
        expect(asJson(openings[who]!['delta']).keys, ['puts', 'removes'], reason: who);
        await expectUpToDate(phone, back);
        people[who] = (phone, back);
      }
      // From here on they hear of everything as ever.
      await shop1.setShopOpen(false);
      for (final (_, back) in people.values) {
        await back.reach(shop1.seq);
        expect(back.db.shop.open, isFalse);
      }

      Iterable<String> orders(String who) => people[who]!.$2.db.all(Col.orders).map((o) => o.id);
      expect(orders('shop1'), unorderedEquals([taken.id, dropped.id, late.id]));
      expect(orders('ride2'), [dropped.id], reason: 'one job was taken and another one is free');
      // Somebody whom hardly any of it concerns is not sent the rest.
      final puts = asJson(asJson(openings['other']!['delta'])['puts']);
      expect(puts.keys, ['products']);
      expect('$puts', isNot(contains('amox')));
    });

    test('is told how far the shop is when nothing was for them', () async {
      final (other, live) = await connected('other');
      live.drop();
      var back = await other.live(before: live);
      expect(await back.opening, {'seq': live.seq, 'run': live.run, 'protocol': 1});

      back.drop();
      final cust = await server.phone('cust');
      await cust.toggleFavourite('para');
      back = await other.live(before: back);
      expect(await back.opening, {'seq': cust.seq, 'run': live.run, 'protocol': 1});
    });

    test('sees where the rider is by now', () async {
      final (cust, live) = await connected('cust');
      final shop1 = await server.phone('shop1'), ride1 = await server.phone('ride1');
      final order = await cust.order();
      await shop1.prepare(order);
      await ride1.takeJob(order.id);
      final stored = (await server.onDisk()).books.db.get(Col.orders, order.id);
      await ride1.pickUp(order.id, stored.pickupCode!);
      await live.reach(ride1.seq);

      live.drop();
      for (final lng in [77.641, 77.642, 77.643]) {
        await ride1.moveRider(GeoPoint(12.975, lng));
      }
      final back = await cust.live(before: live);
      expect(isEverything(await back.opening), isFalse);
      expect(back.db.get(Col.orders, order.id).riderAt, const GeoPoint(12.975, 77.643));
    });

    test('hears of what happens while it is being told', () async {
      // Each message to all customers is a record for each of them, and working out that none
      // of it is for the counter takes a while.
      final server = await TestServer.start(
        fill: (books) {
          final cust = books.db.get(Col.users, 'cust');
          for (var i = 0; i < 6000; i++) {
            books.db.put(Col.users, cust.copyWith(id: 'more$i', phone: '${8000000000 + i}'));
          }
        },
      );
      final cust = await server.phone('cust'), boss = await server.phone('boss');
      final shop1 = await server.phone('shop1');
      var live = await shop1.live();
      await live.opening;
      for (var round = 0; round < 3; round++) {
        live.drop();
        await boss.broadcast(title: 'Hello', body: '', roles: {Role.customer, Role.shopkeeper});
        final [back as LivePhone, ...] = await Future.wait([
          shop1.live(before: live),
          for (var i = 0; i < 3; i++) cust.order(),
        ]);
        expect(isEverything(await back.opening), isFalse);
        await back.reach(cust.seq);
        expect(back.db.all(Col.orders), hasLength(3 * (round + 1)));
        expect(back.db.all(Col.notices).where((n) => n.title == 'Hello'), hasLength(round + 1));
        live = back;
      }
    });
  });

  group('everything comes again', () {
    late Phone phone;
    late LivePhone live;
    setUp(() async => (phone, live) = await connected('shop1'));

    Future<void> expectEverything() async {
      final back = await phone.live(before: live);
      expect(isEverything(await back.opening), isTrue);
      await expectUpToDate(phone, back);
    }

    test('after the server started anew', () async {
      final run = live.run!;
      expect(run.length, greaterThanOrEqualTo(16));
      live.drop();
      await server.restart();
      await expectEverything();
      expect((await (await phone.live()).opening)['run'], isNot(run));
    });

    test('when the phone is ahead of the server', () async {
      live
        ..drop()
        ..seq += 1;
      await expectEverything();
    });

    test('when it asks for something that makes no sense', () async {
      live.drop();
      final LivePhone(run: id, :seq) = live;
      final right = '"$id"';
      for (final (run, seq) in [
        for (final run in ['7', 'null', '[]', '{}', 'true', '""', '"${id}x"', '"$seq"'])
          (run, '$seq'),
        for (final seq in ['null', '"$seq"', '$seq.5', '-1', '[]', '{}', 'true', '1e300'])
          (right, seq),
        (right, '9' * 30),
        ('{"$id":1}', '{"$seq":1}'),
      ]) {
        final back = LivePhone(await server.socket());
        back.socket.add('{"token":"${phone.token}","run":$run,"seq":$seq}');
        final opening = await back.opening;
        expect(isEverything(opening), isTrue, reason: '$run and $seq');
        expect(opening['run'], id);
        back.drop();
      }
      // One without the other is no better.
      for (final rest in ['"run":$right', '"seq":$seq']) {
        final back = LivePhone(await server.socket());
        back.socket.add('{"token":"${phone.token}",$rest}');
        expect(isEverything(await back.opening), isTrue, reason: rest);
        back.drop();
      }
    });

    test('for somebody who was approved while they were away', () async {
      await (await server.phone('cust')).order();
      phone = await server.applicant();
      live = await phone.live();
      await live.opening;
      expect(live.db.all(Col.orders), isEmpty);

      live.drop();
      await (await server.phone('boss')).setUserStatus(phone.id, UserStatus.active);
      await expectEverything();
      expect(live.db.all(Col.orders), hasLength(1));
    });

    test('for somebody who was away for so long that the server has forgotten', () async {
      final server = await TestServer.start(
        fill: (books) {
          final cust = books.db.get(Col.users, 'cust');
          for (var i = 0; i < 7000; i++) {
            books.db.put(Col.users, cust.copyWith(id: 'more$i', phone: '${8000000000 + i}'));
          }
        },
      );
      phone = await server.phone('other');
      live = await phone.live();
      await live.opening;
      live.drop();
      await (await server.phone('cust')).order();
      final boss = await server.phone('boss');
      for (var i = 0; i < 3; i++) {
        final back = await phone.live(before: live);
        expect(isEverything(await back.opening), isFalse);
        back.drop();
        await boss.broadcast(title: 'Hello', body: '', roles: {Role.customer});
      }
      // More than 20,000 records have changed since the order, and that is what it remembers.
      await expectEverything();
    });

    test('when that is less than all that came and went meanwhile', () async {
      live.drop();
      final other = await server.phone('other');
      final home = (await server.onDisk()).books.db.get(Col.addresses, 'home');
      for (var i = 0; i < 30; i++) {
        final Address(:id) = await other.saveAddress(home.copyWith(id: ''));
        await other.deleteAddress(id);
      }
      await expectEverything();
    });
  });
}
