import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/remote_backend.dart';
import 'package:pillion_core/pillion_core.dart';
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

  test('notices a connection that died in silence', () async {
    final line = await network();
    final phone = Phone(
      line.address,
      timing: const RemoteTiming(
        heartbeat: Duration(milliseconds: 100),
        dial: Duration(milliseconds: 300),
        firstRetry: Duration(milliseconds: 20),
        lastRetry: Duration(milliseconds: 100),
      ),
    );
    await phone.signIn('cust');
    // Long enough to see that a healthy one is left alone.
    await pause(350);
    expect(phone.app.link.value, Link.online);
    expect(server.asked('GET /v1/live'), 1);

    line.isDark = true;
    final time = Stopwatch()..start();
    await until(() => phone.app.link.value != Link.online);
    expect(time.elapsedMilliseconds, lessThan(300));
    await until(() => phone.app.link.value == Link.offline);
    line.isDark = false;
    await until(() => phone.app.link.value == Link.online);
  });

  test('does not wait its turn when someone does something', () async {
    final phone = await server.phoneOf(
      'cust',
      timing: const RemoteTiming(breather: Duration(milliseconds: 20)),
    );
    await server.stop();
    await until(() => phone.app.link.value == Link.offline);
    await server.start();
    // The next try by itself is seconds away.
    final time = Stopwatch()..start();
    await phone.app.toggleFavourite('p1');
    expect(phone.me.favourites, ['p1']);
    expect(phone.app.link.value, Link.online);
    expect(time.elapsedMilliseconds, lessThan(900));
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
    expect(phone.app.link.value, Link.connecting);
    line.isDown = false;
    await until(() => phone.app.link.value == Link.online);
  });

  group('in the background', () {
    const timing = RemoteTiming(
      sleepAfter: Duration(milliseconds: 150),
      firstRetry: Duration(milliseconds: 20),
    );

    test('a short absence changes nothing', () async {
      final phone = await server.phoneOf('cust', timing: timing);
      phone.app.setActive(false);
      await pause(50);
      phone.app.setActive(true);
      await pause(200);
      expect(phone.app.link.value, Link.online);
      expect(server.asked('GET /v1/live'), 1);
    });

    test('the live link rests, and catches up on return', () async {
      final phone = await server.phoneOf('cust', timing: timing);
      phone.app.setActive(false);
      await until(() => server.liveCount == 0);
      await server.as('shop1').setShopOpen(false);

      // Commands still get through, and leave the live link at rest.
      await phone.app.toggleFavourite('p1');
      await pause(100);
      expect(server.asked('GET /v1/live'), 1);
      expect(phone.me.favourites, isEmpty);

      final link = watchLink(phone.app.link);
      phone.app.setActive(true);
      await until(() => link.last == Link.online && link.length > 1);
      expect(link, [Link.online, Link.connecting, Link.online]);
      expect(phone.app.db.shop.open, isFalse);
      expect(phone.me.favourites, ['p1']);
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
    phone.timing = const RemoteTiming();
    final unreachable = Phone(
      server.address,
      timing: const RemoteTiming(),
      clock: () => now,
      files: phone.files,
      connect: (_) {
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
