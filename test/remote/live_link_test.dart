import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:web_socket_channel/io.dart';

import 'fake_server.dart';
import 'support.dart';

void main() {
  late FakeServer server;
  setUp(() async => server = await openShop());

  Future<FakeNetwork> network() async {
    final network = await FakeNetwork.to(server);
    addTearDown(network.close);
    return network;
  }

  test('finds its way back after the server restarted', () async {
    final phone = await server.phoneOf('cust');
    final link = watchLink(phone.app.link);
    await server.stop();
    await until(() => phone.app.link.value == Link.offline);
    await server.as('shop1').setShopOpen(false);
    expect(phone.app.db.shop.open, isTrue);
    await server.start();
    await until(() => phone.app.link.value == Link.online);
    // Offline stays offline through all the tries in between, so the screen does not flicker.
    expect(link, [Link.online, Link.connecting, Link.offline, Link.online]);
    expect(phone.app.db.shop.open, isFalse);
    await phone.app.toggleFavourite('p1');
    expect(phone.me.favourites, ['p1']);
  });

  test('finds its way back when the connection breaks', () async {
    final line = await network();
    final phone = Phone(line.address);
    await phone.signIn('cust');
    final link = watchLink(phone.app.link);
    line.cut();
    await until(() => link.length == 3);
    expect(link, [Link.online, Link.connecting, Link.online]);
  });

  test('comes back whatever reason the server gives for hanging up', () async {
    final phone = await server.phoneOf('cust');
    final session = phone.app.session.value;
    final link = watchLink(phone.app.link);
    // The server is stopped, it made a mistake, or this app does not know what it means.
    for (final code in [1001, 1011, 4403, 4999]) {
      link.clear();
      server.hangUp('cust', code);
      await until(() => link.lastOrNull == Link.online);
      expect(link, [Link.connecting, Link.online], reason: '$code');
      expect(phone.app.session.value, same(session));
      server.expectLikeNew(phone);
    }
  });

  test('notices a connection that died in silence', () async {
    final line = await network();
    server.beat = const Duration(milliseconds: 100);
    final phone = Phone(
      line.address,
      timing: const RemoteTiming(
        quiet: Duration(milliseconds: 700),
        dial: Duration(milliseconds: 700),
        firstRetry: Duration(milliseconds: 20),
        lastRetry: Duration(milliseconds: 100),
      ),
    );
    await phone.signIn('cust');
    // Long enough to see that a healthy one is left alone.
    await pause(1000);
    expect(phone.app.link.value, Link.online);
    expect(server.asked('GET /v1/live'), 1);

    line.isDark = true;
    await until(() => phone.app.link.value == Link.connecting);
    await until(() => phone.app.link.value == Link.offline);
    line.isDark = false;
    await until(() => phone.app.link.value == Link.online);
  });

  test('gives a slow connection the time it needs', () async {
    final big = await openShop(products: 1500);
    final line = await FakeNetwork.to(big);
    addTearDown(line.close);
    line.isSlow = true;
    final phone = Phone(line.address, timing: const RemoteTiming(quiet: Duration(seconds: 1)));
    final time = Stopwatch()..start();
    await phone.signIn('cust');
    // Longer than it may be silent, and it was not: there was always a little coming in.
    expect(time.elapsedMilliseconds, greaterThan(1200));
    expect(big.asked('GET /v1/live'), 1);
    expect(phone.app.db.all(Col.products), hasLength(1500));
  });

  test('does not wait its turn when someone does something', () async {
    final phone = await server.phoneOf(
      'cust',
      timing: const RemoteTiming(firstRetry: Duration(seconds: 15)),
    );
    await server.stop();
    await until(() => phone.app.link.value == Link.connecting);
    await server.start();
    final time = Stopwatch()..start();
    await phone.app.toggleFavourite('p1');
    expect(phone.me.favourites, ['p1']);
    expect(phone.app.link.value, Link.online);
    expect(time.elapsedMilliseconds, lessThan(5000));
  });

  test('is not trusted when a command finds no connection', () async {
    final line = await network();
    final phone = Phone(line.address);
    await phone.signIn('cust');
    line
      ..isDown = true
      ..cut(live: false);
    expect(phone.app.link.value, Link.online);
    await expectLater(phone.app.toggleFavourite('p1'), throwsFault('offline'));
    expect(phone.app.link.value, isNot(Link.online));
    line.isDown = false;
    await until(() => phone.app.link.value == Link.online);
  });

  group('in the background', () {
    const timing = RemoteTiming(
      sleepAfter: Duration(seconds: 1),
      firstRetry: Duration(milliseconds: 20),
    );

    test('a short absence changes nothing', () async {
      final phone = await server.phoneOf('cust', timing: timing);
      phone.app.setActive(false);
      await pause(100);
      phone.app.setActive(true);
      await pause(1200);
      expect(phone.app.link.value, Link.online);
      expect(server.asked('GET /v1/live'), 1);
    });

    test('the live link rests, and catches up on return', () async {
      final phone = await server.phoneOf('cust', timing: timing);
      phone.app.setActive(false);
      await until(() => server.liveCount == 0);
      await server.as('shop1').setShopOpen(false);

      await pause(100);
      expect(server.asked('GET /v1/live'), 1);
      expect(phone.app.db.shop.open, isTrue);

      final link = watchLink(phone.app.link);
      phone.app.setActive(true);
      await until(() => link.last == Link.online && link.length > 1);
      expect(link, [Link.online, Link.connecting, Link.online]);
      expect(phone.app.db.shop.open, isFalse);
    });

    test('commands keep the live link awake', () async {
      final phone = await server.phoneOf('cust', timing: timing);
      phone.app.setActive(false);
      await until(() => server.liveCount == 0);
      for (var i = 0; i < 12; i++) {
        await phone.app.toggleFavourite('p1');
        await pause(100);
      }
      expect(server.asked('GET /v1/live'), 2);
      expect(server.liveCount, 1);
      // Whoever comes back now has not missed anything.
      final link = watchLink(phone.app.link);
      phone.app.setActive(true);
      await pause(50);
      expect(link, [Link.online]);
      phone.app.setActive(false);
      await until(() => server.liveCount == 0);
    });

    group('goes on for somebody who waits for news,', () {
      /// Long after a phone of nobody in particular would have gone to rest.
      Future<void> later() => pause(sleepy.sleepAfter.inMilliseconds * 10);

      test('in the shop until it closes', () async {
        final phone = await server.phoneOf('shop1', timing: sleepy);
        phone.app.setActive(false);
        await later();
        final order = await server.as('cust').placeOrder(server.draft());
        await until(() => phone.app.db.find(Col.orders, order.id) != null);
        expect(phone.app.db.all(Col.notices).single.title, contains(order.number));
        expect(server.asked('GET /v1/live'), 1);
        await server.as('shop1').setShopOpen(false);
        await until(() => server.liveCount == 0);
      });

      test('on the road until the rider goes offline', () async {
        final phone = await server.phoneOf('ride1', timing: sleepy);
        await phone.app.setOnline(true);
        phone.app.setActive(false);
        await later();
        final order = await server.as('cust').placeOrder(server.draft());
        await server.as('shop1').acceptOrder(order.id);
        await until(() => phone.app.db.all(Col.notices).isNotEmpty);
        expect(server.asked('GET /v1/live'), 1);
        await server.as('ride1').setOnline(false);
        await until(() => server.liveCount == 0);
      });

      test('at home until the order is over', () async {
        final phone = await server.phoneOf('cust', timing: sleepy);
        final order = await phone.app.placeOrder(server.draft());
        phone.app.setActive(false);
        await later();
        await server.as('shop1').acceptOrder(order.id);
        OrderStatus status() => phone.app.db.get(Col.orders, order.id).status;
        await until(() => status() == OrderStatus.accepted);
        expect(server.asked('GET /v1/live'), 1);
        await server.as('shop1').cancelOrder(order.id, 'It is not there.');
        await until(() => status() == OrderStatus.cancelled);
        await until(() => server.liveCount == 0);
      });

      test('and finds its way back out there, when the line drops', () async {
        final phone = await server.phoneOf('shop1', timing: sleepy);
        phone.app.setActive(false);
        await later();
        await server.stop();
        await until(() => phone.app.link.value == Link.offline);
        await server.start();
        final order = await server.as('cust').placeOrder(server.draft());
        await until(() => phone.app.db.find(Col.orders, order.id) != null);
      });
    });

    test('a phone that slept through its timers starts afresh', () async {
      var now = DateTime(2026, 6, 15, 11);
      final phone = Phone(server.address, clock: () => now);
      await phone.signIn('cust');
      phone.app.setActive(false);
      now = now.add(const Duration(minutes: 5));
      phone.app.setActive(true);
      expect(phone.app.link.value, Link.connecting);
      await until(() => phone.app.link.value == Link.online);
      expect(server.asked('GET /v1/live'), 2);
      await until(() => server.liveCount == 1);
    });
  });

  group('messages', () {
    test('that make no sense change nothing, and the link starts again', () async {
      final phone = await server.phoneOf('cust');
      final before = jsonEncode(phone.app.db.toJson());
      for (final nonsense in [
        'hello?',
        '[]',
        '{"delta":{"puts":{}}}',
        // The first record is fine and the second one is not.
        '{"seq":9,"delta":{"puts":{"categories":[{"id":"new","name":"New"},{"id":7}]}}}',
      ]) {
        final tries = server.asked('GET /v1/live');
        server.say(nonsense);
        await until(() => server.asked('GET /v1/live') > tries);
        await until(() => phone.app.link.value == Link.online);
        expect(jsonEncode(phone.app.db.toJson()), before, reason: nonsense);
        // The two no longer agree, so everything has to come again.
        expect(server.links.last.hello.keys, ['token'], reason: nonsense);
      }
    });

    test('with a new snapshot replace everything', () async {
      final phone = await server.phoneOf('cust');
      final all = Db.fromJson(server.rowsFor('cust'))..remove(Col.products, 'p0');
      final puts = {
        for (final col in Col.values) col: [for (final row in all.all<Entity>(col)) row.toJson()],
      };
      final seen = <Set<Col<Entity>>>[];
      phone.app.changes.listen(seen.add);
      server.say(jsonEncode({'seq': 50, 'delta': Delta(reset: true, puts: puts).toJson()}));
      await until(() => seen.isNotEmpty);
      expect(seen, [Col.values.toSet()]);
      expect(phone.app.db.all(Col.products).map((p) => p.id), ['p1']);
    });

    test('from a big shop stay in order', () async {
      final big = await openShop(products: 1200);
      final phone = big.phone();
      final app = await phone.start();
      // The snapshot takes a while to read, and these are right behind it.
      final gate = big.frameGate = Completer<void>();
      final entering = app.signIn(people['shop1']!, password);
      await until(() => big.liveCount == 1);
      for (final (i, name) in ['One', 'Two', 'Three'].indexed) {
        await big.as('shop1').saveProduct(big.db.get(Col.products, 'p7').copyWith(name: name));
        await big.as('shop1').setProductActive('p${i + 10}', false);
      }
      gate.complete();
      await entering;
      await until(() => app.db.get(Col.products, 'p12').active == false);
      expect(app.db.get(Col.products, 'p7').name, 'Three');
      expect(jsonEncode(app.db.toJson()), jsonEncode(big.rowsFor('shop1')));
    });
  });

  test('the pauses between tries grow to half a minute, and never line up', () async {
    var now = DateTime(2026, 6, 15, 11);
    final pauses = <Duration>[];
    final done = Completer<void>();
    // Runs the pauses at once and writes down how long they would have been.
    final fast = ZoneSpecification(
      createTimer: (self, parent, zone, duration, run) {
        if (duration < const Duration(milliseconds: 900) || duration.inSeconds == 10) {
          return parent.createTimer(zone, duration, run);
        }
        pauses.add(duration);
        now = now.add(duration);
        if (pauses.length == 12) done.complete();
        return parent.createTimer(zone, pauses.length < 12 ? Duration.zero : duration, run);
      },
    );
    final phone = await server.phoneOf('cust');
    await phone.app.dispose();
    final unreachable = Phone(
      server.address,
      timing: const RemoteTiming(),
      clock: () => now,
      files: phone.files,
      connect: (_, _) {
        final channel = IOWebSocketChannel(Future.error('unreachable'));
        return (channel: channel, drop: () {});
      },
    );
    unreachable.secrets.all.addAll(phone.secrets.all);
    await runZoned(unreachable.start, zoneSpecification: fast);
    await done.future;
    expect(pauses.first, greaterThanOrEqualTo(const Duration(seconds: 1)));
    expect(pauses.first, lessThanOrEqualTo(const Duration(seconds: 2)));
    for (var i = 1; i < pauses.length; i++) {
      expect(pauses[i], lessThanOrEqualTo(const Duration(seconds: 30)));
    }
    for (final late in pauses.skip(6)) {
      expect(late, greaterThanOrEqualTo(const Duration(seconds: 15)));
    }
    expect(pauses.toSet(), hasLength(greaterThan(8)));
  });
}
