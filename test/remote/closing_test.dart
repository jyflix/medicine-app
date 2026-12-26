import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'fake_server.dart';
import 'photos_test.dart' show photo;
import 'support.dart';

const Actor cust = (id: 'cust', role: Role.customer);

void main() {
  late FakeServer server;
  late FakeNetwork network;
  late Phone phone;
  setUp(() async {
    server = await openShop();
    network = await FakeNetwork.to(server);
    addTearDown(network.close);
    phone = Phone(network.address);
  });

  /// Runs [life], closes the app in the middle of whatever is going on, and checks that a
  /// moment later nothing is left: a timer or a socket would keep the whole backend alive.
  void closing(String when, Future<void> Function() life) => test(when, () async {
    final timers = <Timer>[];
    final counting = ZoneSpecification(
      createTimer: (self, parent, zone, duration, run) {
        final timer = parent.createTimer(zone, duration, run);
        timers.add(timer);
        return timer;
      },
      createPeriodicTimer: (self, parent, zone, duration, run) {
        final timer = parent.createPeriodicTimer(zone, duration, run);
        timers.add(timer);
        return timer;
      },
    );
    await runZoned(() async {
      await life();
      await phone.app.dispose();
    }, zoneSpecification: counting);
    expect(timers, isNotEmpty);
    await until(() => !timers.any((t) => t.isActive));
    await until(() => network.connections == 0);
    await until(() => server.connections == 0);
  });

  group('nothing keeps running when the app closes', () {
    closing('while nobody is signed in', () async {
      await phone.start();
      await expectLater(phone.app.signIn('5550000001', 'wrong'), throwsFault('bad-login'));
    });

    closing('while everything is fine', () async {
      await phone.signIn('cust');
      await phone.app.toggleFavourite('p0');
    });

    closing('during sign-in', () async {
      await phone.start();
      server.frameGate = Completer();
      final entering = expectLater(
        phone.app.signIn(people['cust']!, password),
        throwsFault('offline'),
      );
      await until(() => server.liveCount == 1);
      await phone.app.dispose();
      await entering;
      server.frameGate!.complete();
    });

    closing('during a command', () async {
      await phone.signIn('cust');
      server.work = const Duration(milliseconds: 100);
      final command = expectLater(phone.app.toggleFavourite('p0'), throwsA(isA<AppFault>()));
      await until(() => server.asked('POST /v1/call/toggleFavourite') == 1);
      await phone.app.dispose();
      await command;
    });

    closing('while a command waits for the live link', () async {
      await phone.signIn('cust');
      final gate = server.frameGate = Completer();
      final command = phone.app.toggleFavourite('p0');
      await until(() => server.ran.isNotEmpty);
      await pause(50);
      await phone.app.dispose();
      await command;
      gate.complete();
    });

    closing('while a photo is on its way', () async {
      await phone.signIn('cust');
      final other = await server.phoneOf('cust');
      final id = await other.app.putPhoto(photo());
      await other.app.dispose();
      server.replyDelay = const Duration(milliseconds: 100);
      final coming = phone.app.photo(id);
      await until(() => server.asked('GET /v1/photos/$id') == 1);
      await phone.app.dispose();
      expect(await coming, isNull);
    });

    closing('without a connection', () async {
      await phone.signIn('cust');
      network
        ..isDown = true
        ..cut();
      await until(() => phone.app.link.value == Link.offline);
      final command = expectLater(phone.app.toggleFavourite('p0'), throwsA(isA<AppFault>()));
      await phone.app.dispose();
      await command;
    });

    closing('while nothing answers', () async {
      await phone.signIn('cust');
      network
        ..isDark = true
        ..cut();
      await until(() => phone.app.link.value == Link.connecting);
      await until(() => network.connections > 0);
      final command = expectLater(phone.app.toggleFavourite('p0'), throwsA(isA<AppFault>()));
      await pause(50);
      await phone.app.dispose();
      await command;
    });

    closing('in the background', () async {
      phone.timing = const RemoteTiming(sleepAfter: Duration(milliseconds: 50));
      await phone.signIn('cust');
      phone.app.setActive(false);
      await until(() => server.liveCount == 0);
      await phone.app.toggleFavourite('p0');
    });

    closing('while a big message is being read', () async {
      await phone.signIn('cust');
      final all = jsonEncode({'seq': 9, 'delta': server.engine.snapshot(cust).toJson()});
      server.say(all.padRight(200000));
      await pause(5);
    });
  });

  test('a closed app stays closed', () async {
    await phone.signIn('cust');
    await phone.app.dispose();
    await phone.app.dispose();
    phone.app
      ..setActive(false)
      ..setActive(true);
    await expectLater(phone.app.toggleFavourite('p0'), throwsFault('signed-out'));
    await expectLater(phone.app.signIn(people['cust']!, password), throwsA(isA<AppFault>()));
    expect(await phone.app.photo('pic_1'), isNull);
    await pause(50);
    expect(server.connections, 0);
  });
}
