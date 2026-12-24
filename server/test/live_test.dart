import 'dart:async';
import 'dart:io';

import 'package:pillion_core/pillion_core.dart';
import 'package:pillion_server/pillion_server.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestServer server;
  setUp(() async => server = await TestServer.start());

  group('what a phone is told', () {
    test('starts with everything this person may see', () async {
      final cust = await server.phone('cust');
      final live = await cust.live();
      await live.reach(0);
      expect(live.frames, hasLength(1));
      expect(asJson(live.frames.single['delta'])['reset'], isTrue);
      expect(live.db.all(Col.users).map((u) => u.id), ['cust']);
      expect(live.db.all(Col.products), hasLength(2));
      expect(live.db.shop.name, 'Test Pharmacy');
    });

    test('starts that way even when others are first in line and things change', () async {
      // So many that it takes a while to send them all.
      final server = await TestServer.start(
        fill: (books) {
          final para = books.db.get(Col.products, 'para');
          for (var i = 0; i < 2000; i++) {
            books.db.put(Col.products, para.copyWith(id: 'more$i'));
          }
        },
      );
      final cust = await server.phone('cust');
      final shop1 = await server.phone('shop1');
      final lives = [for (var i = 0; i < 8; i++) await (i.isEven ? cust : shop1).live()];
      final orders = [for (var i = 0; i < 5; i++) await cust.order()];
      for (final live in lives) {
        await live.reach(cust.seq);
        expect(live.db.all(Col.orders).map((o) => o.id).toSet(), {for (final o in orders) o.id});
        expect(asJson(live.frames.first['delta'])['reset'], isTrue);
        final seqs = [for (final frame in live.frames) frame.integer('seq')];
        expect(seqs, [for (var seq = seqs.first; seq <= cust.seq; seq++) seq]);
      }
    });

    test('goes on with every change that this person may see', () async {
      final cust = await server.phone('cust');
      final [mine, shop, other] = [
        await cust.live(),
        await (await server.phone('shop1')).live(),
        await (await server.phone('other')).live(),
      ];
      final order = await cust.order();
      for (final live in [mine, shop, other]) {
        await live.reach(cust.seq);
        expect(live.frames.last.keys, ['seq', 'delta']);
        expect(asJson(live.frames.last['delta']).containsKey('reset'), isFalse);
      }
      expect(mine.db.get(Col.orders, order.id).pickupCode, isNull);
      expect(shop.db.get(Col.orders, order.id).pickupCode, isNotNull);
      expect(shop.db.get(Col.orders, order.id).deliveryCode, isNull);

      // Everybody sees how many are left, and nobody else hears about the order.
      expect(other.db.get(Col.products, 'para').stockOn(server.time), 19);
      expect('${other.frames.last}', isNot(contains(order.id)));
    });

    test('is nothing at all when a change is none of their business', () async {
      final cust = await server.phone('cust');
      final other = await (await server.phone('other')).live();
      await other.reach(0);
      await cust.toggleFavourite('para');
      final watcher = await cust.live();
      await watcher.reach(cust.seq);
      expect(other.frames, hasLength(1));
    });

    test('takes away what this person may no longer see', () async {
      final cust = await server.phone('cust');
      final [shop1, ride1, ride2] = [
        await server.phone('shop1'),
        await server.phone('ride1'),
        await server.phone('ride2'),
      ];
      final offered = await ride2.live();
      final order = await cust.order();
      await shop1.acceptOrder(order.id);
      await offered.reach(shop1.seq);
      expect(offered.db.find(Col.orders, order.id), isNotNull);

      await ride1.takeJob(order.id);
      await offered.reach(ride1.seq);
      expect(offered.db.find(Col.orders, order.id), isNull);
      expect(asJson(asJson(offered.frames.last['delta'])['removes']), {
        'orders': [order.id],
      });
    });

    test('always reaches the seq of their own calls', () async {
      final cust = await server.phone('cust');
      final [first, second] = [await cust.live(), await cust.live()];

      // Marking nothing as read changes nothing, so there is nothing to show either.
      final answer = await cust.tryCall('readNotices');
      await first.reach(answer.json.integer('seq'));
      await cust.toggleFavourite('para');
      for (final live in [first, second]) {
        await live.reach(cust.seq);
        expect(live.db.get(Col.users, 'cust').favourites, ['para']);
      }
      expect(first.frames.map((f) => f.keys), [
        ['seq', 'run', 'delta'],
        ['seq'],
        ['seq', 'delta'],
      ]);
    });

    test('includes much more once an account is approved', () async {
      await (await server.phone('cust')).order();
      final newcomer = await server.applicant();
      final live = await newcomer.live();
      await live.reach(0);
      expect(live.db.all(Col.orders), isEmpty, reason: 'anybody can say that they work here');
      expect(live.db.all(Col.users), hasLength(1));

      final boss = await server.phone('boss');
      await boss.setUserStatus(newcomer.id, UserStatus.active);
      await live.reach(boss.seq);
      expect(asJson(live.frames.last['delta'])['reset'], isTrue);
      expect(live.db.all(Col.orders), hasLength(1));
    });

    test('includes, every minute, what is due without anybody asking', () async {
      final everyMinute = <void Function()>[];
      final server = await runZoned(
        TestServer.start,
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (_, parent, zone, period, work) {
            final timer = parent.createPeriodicTimer(zone, period, work);
            if (period == const Duration(minutes: 1)) everyMinute.add(() => work(timer));
            return timer;
          },
        ),
      );
      final cust = await server.phone('cust');
      final shop1 = await server.phone('shop1');
      await cust.order();
      final live = await shop1.live();
      await live.reach(cust.seq);
      final notices = live.db.all(Col.notices).length;

      server.pass(const Duration(minutes: 4));
      everyMinute.single();
      server.pass(const Duration(minutes: 1));
      everyMinute.single();
      // The next change is that the shop hears of an order that has waited for five minutes.
      await live.reach(cust.seq + 1);
      expect(live.db.all(Col.notices), hasLength(notices + 1));
    });

    test('adds up to what the shared rules say, for everybody', () async {
      final phones = {for (final who in phoneOf.keys) who: await server.phone(who)};
      final newcomer = await server.applicant();
      phones[newcomer.id] = newcomer;
      final lives = {for (final MapEntry(:key, :value) in phones.entries) key: await value.live()};
      final Phone(:order) = phones['cust']!;
      final shop1 = phones['shop1']!, ride1 = phones['ride1']!, cust = phones['cust']!;

      Future<void> compare() async {
        for (final MapEntry(key: who, value: live) in lives.entries) {
          server.pass(const Duration(seconds: 1));
          // What this phone has not heard of after its own call, it was not told.
          await phones[who]!.clearNotices();
          await live.reach(phones[who]!.seq);
          final all = (await server.onDisk()).books.db;
          final Role role = all.get(Col.users, who).role;
          final right = Db()
            ..apply(snapshotFor((id: who, role: role), all, from: server.phonesFrom));
          expect(sorted(live.db), sorted(right), reason: who);
          final fresh = await phones[who]!.live();
          await fresh.reach(phones[who]!.seq);
          expect(sorted(fresh.db), sorted(right), reason: '$who on a new phone');
          await fresh.socket.close();
        }
      }

      final first = await order(packs: 3);
      await compare();
      await shop1.acceptOrder(first.id);
      await shop1.setLinePacked(first.id, 'para', true);
      await shop1.packOrder(first.id);
      await ride1.takeJob(first.id);
      await compare();
      final pickupCode = lives['shop1']!.db.get(Col.orders, first.id).pickupCode!;
      await ride1.pickUp(first.id, pickupCode);
      await ride1.moveRider(const GeoPoint(12.975, 77.642), heading: 40);
      await compare();
      await ride1.arrive(first.id);
      final deliveryCode = lives['cust']!.db.get(Col.orders, first.id).deliveryCode!;
      await ride1.deliver(first.id, deliveryCode);
      await compare();

      final second = await order();
      final chat = await cust.orderChat(second.id);
      await cust.call('sendMessage', {'id': chat.id, 'text': 'Please ring twice'});
      await cust.cancelOrder(second.id, 'Changed my mind');
      await cust.deleteAddress('home');
      final boss = phones['boss']!;
      await boss.broadcast(title: 'Hello', body: 'We are open', roles: {...Role.values});
      await boss.setUserStatus(newcomer.id, UserStatus.active);
      await compare();
    });
  });

  group('the server hangs up', () {
    test('when the token is not valid', () async {
      for (final message in ['{"token":"x"}', '{"token":7}', '{}', '[]', 'hello']) {
        final live = LivePhone(await server.socket())..socket.add(message);
        expect(await live.closed, LiveClose.signedOut, reason: message);
      }
      final live = LivePhone(await server.socket())..socket.add([1, 2, 3]);
      expect(await live.closed, LiveClose.signedOut);
    });

    test('when no token comes in time', () async {
      final live = LivePhone(await server.socket());
      expect(await live.closed, LiveClose.noToken);
    });

    test('when somebody signs out, on that device only', () async {
      final [phone, tablet] = [await server.phone('cust'), await server.phone('cust')];
      final [onPhone, onTablet] = [await phone.live(), await tablet.live()];
      await onTablet.reach(0);
      await phone.send('POST', '/v1/signout');
      expect(await onPhone.closed, LiveClose.signedOut);
      await tablet.toggleFavourite('para');
      await onTablet.reach(tablet.seq);
    });

    test('when somebody is blocked, and refuses their calls at once', () async {
      final rider = await server.phone('ride1');
      final live = await rider.live();
      await live.reach(0);
      final boss = await server.phone('boss');
      await boss.setUserStatus('ride1', UserStatus.blocked);
      expect(await live.closed, LiveClose.blocked);
      expect(live.seq, lessThan(boss.seq), reason: 'nothing more was said');
      expect((await rider.tryCall('clearNotices')).outcome, '401 signed-out');

      await boss.setUserStatus('ride1', UserStatus.active);
      expect((await rider.tryCall('clearNotices')).outcome, '401 signed-out');
      expect((await server.signInAs(phoneOf['ride1']!)).outcome, '200');
    });

    test('when somebody deletes their account', () async {
      final cust = await server.phone('cust');
      final live = await cust.live();
      await live.reach(0);
      await cust.deleteAccount(secret);
      expect(await live.closed, LiveClose.signedOut);
      expect((await cust.tryCall('clearNotices')).outcome, '401 signed-out');
    });

    test('when the password was changed on another device', () async {
      final [phone, tablet] = [await server.phone('cust'), await server.phone('cust')];
      final [onPhone, onTablet] = [await phone.live(), await tablet.live()];
      await onTablet.reach(0);
      await phone.changePassword(current: secret, next: 'blue kite');
      expect(await onTablet.closed, LiveClose.signedOut);
      await onPhone.reach(phone.seq);
      expect((await tablet.tryCall('clearNotices')).outcome, '401 signed-out');
      expect((await phone.tryCall('clearNotices')).outcome, '200');
    });

    test('when an admin set another password, on every device', () async {
      final [phone, tablet] = [await server.phone('ride1'), await server.phone('ride1')];
      final [onPhone, onTablet] = [await phone.live(), await tablet.live()];
      await onTablet.reach(0);
      final boss = await server.phone('boss');
      await boss.resetPassword('ride1', 'blue kite');
      expect(await onPhone.closed, LiveClose.signedOut);
      expect(await onTablet.closed, LiveClose.signedOut);
      expect((await boss.tryCall('clearNotices')).outcome, '200');
    });

    test('when one person has too many connections, on the oldest', () async {
      final cust = await server.phone('cust');
      final lives = [for (var i = 0; i < 11; i++) await cust.live()];
      expect(await lives.first.closed, LiveClose.policy);
      await cust.toggleFavourite('para');
      await Future.wait(lives.skip(1).map((l) => l.reach(cust.seq)));
    });

    test('when a phone says anything but its token', () async {
      final live = await (await server.phone('cust')).live();
      await live.reach(0);
      live.socket.add('{"token":"again"}');
      expect(await live.closed, LiveClose.policy);
    });

    test('when it stops, and phones can go on after it is back', () async {
      final cust = await server.phone('cust');
      final live = await cust.live();
      await live.reach(0);
      await server.close();
      expect(await live.closed, LiveClose.goingAway);

      await server.open();
      final again = await cust.live();
      await again.reach(live.seq);
      expect(again.seq, live.seq);
    });
  });

  group('a phone that', () {
    test('answers every ping stays, and one that does not is cut off', () async {
      final server = await TestServer.start(beat: const Duration(milliseconds: 100));
      final cust = await server.phone('cust');
      final live = await cust.live();
      final silent = await RudePhone.connect(server)
        ..show(cust.token);
      await silent.gone;
      await Future<void>.delayed(const Duration(seconds: 1));
      await cust.toggleFavourite('para');
      await live.reach(cust.seq);
    });

    test('does not keep up is cut off, and the others go on', () async {
      final cust = await server.phone('cust');
      final shop1 = await server.phone('shop1');
      final chat = await cust.orderChat((await cust.order()).id);
      final live = await shop1.live();
      final slow = await RudePhone.connect(server)
        ..show(cust.token);
      await live.reach(cust.seq);
      slow.stopReading();
      // Each message sends the whole conversation again, so this is about 20 MB.
      for (var i = 0; i < 200; i++) {
        server.pass(const Duration(seconds: 1));
        await cust.call('sendMessage', {'id': chat.id, 'text': 'x' * 1000});
      }
      await live.reach(cust.seq);
      slow.readOn();
      await slow.gone;
      expect(slow.received, lessThan(12 << 20));
      expect(live.db.get(Col.threads, chat.id).messages, hasLength(200));
    });

    test('never stops talking is cut off', () async {
      final cust = await server.phone('cust');
      final pinging = await RudePhone.connect(server)
        ..show(cust.token);
      for (var i = 0; i < 100; i++) {
        pinging.send(RudePhone.ping, List.filled(100, 1));
      }
      await pinging.gone;

      // A message in endless parts never becomes a message.
      final rambling = await RudePhone.connect(server)
        ..send(RudePhone.text, [123], isLast: false);
      for (var i = 0; i < 100; i++) {
        rambling.send(0, List.filled(100, 32), isLast: false);
      }
      await rambling.gone;
    });

    test('is gone does not matter to anybody', () async {
      final cust = await server.phone('cust');
      (await RudePhone.connect(server)).leave();
      (await RudePhone.connect(server)
            ..show(cust.token))
          .leave();
      await cust.toggleFavourite('para');
      await (await cust.live()).reach(cust.seq);
      expect(server.said, isEmpty);
    });
  });

  test('messages are packed when the phone can unpack them', () async {
    final cust = await server.phone('cust');
    final request = await HttpClient().open('GET', '127.0.0.1', server.server.port, '/v1/live');
    request.headers
      ..set('connection', 'Upgrade')
      ..set('upgrade', 'websocket')
      ..set('sec-websocket-version', '13')
      ..set('sec-websocket-key', 'AQEBAQEBAQEBAQEBAQEBAQ==')
      ..set('sec-websocket-extensions', 'permessage-deflate');
    final response = await request.close();
    expect(response.statusCode, 101);
    expect(response.headers.value('sec-websocket-extensions'), contains('permessage-deflate'));
    (await response.detachSocket()).destroy();
    await (await cust.live()).reach(0);
  });
}
