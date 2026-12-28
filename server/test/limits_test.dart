import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/pharmacy_server.dart';
import 'package:pharmacy_server/src/limits.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('on their own', () {
    var time = DateTime(2026);
    DateTime now() => time;
    void pass(Duration some) => time = time.add(some);

    /// How long [work] says to wait, or null when it went through.
    Duration? waitFor(void Function() work) {
      try {
        work();
        return null;
      } on SlowDown catch (e) {
        return e.wait;
      }
    }

    test('an allowance is used up at once and comes back bit by bit', () {
      final calls = Allowance(now, burst: 3, every: const Duration(seconds: 10));
      Duration? take([String key = 'a']) => waitFor(() => calls.take(key));

      expect([take(), take(), take()], [null, null, null]);
      expect(take(), const Duration(seconds: 10));
      expect(take('b'), isNull, reason: 'everybody has their own');
      pass(const Duration(seconds: 4));
      expect(take(), const Duration(seconds: 6));
      pass(const Duration(seconds: 6));
      expect([take(), take()], [null, const Duration(seconds: 10)]);
      pass(const Duration(hours: 1));
      expect([take(), take(), take(), take()], [null, null, null, isNotNull]);
    });

    test('guessing takes longer and longer', () {
      final guesses = Guesses(now, free: 5);
      Duration? guess() => waitFor(() => guesses.start('a'));

      for (var i = 0; i < 6; i++) {
        expect(guess(), isNull);
      }
      final waits = <int>[];
      while (waits.length < 12) {
        final wait = guess()!;
        waits.add(wait.inSeconds);
        pass(wait - const Duration(milliseconds: 1));
        expect(guess(), const Duration(milliseconds: 1));
        pass(const Duration(milliseconds: 1));
        expect(guess(), isNull);
      }
      expect(waits, [2, 4, 8, 16, 32, 64, 128, 256, 512, 900, 900, 900]);

      // Somebody else is not held up, and a quiet hour makes up for everything.
      expect(waitFor(() => guesses.start('b')), isNull);
      pass(const Duration(hours: 1));
      expect(guess(), isNull);
      expect(guess(), isNull);
    });

    test('a right password clears the slate, or takes back one try', () {
      final guesses = Guesses(now, free: 1);
      guesses
        ..start('a')
        ..start('a');
      expect(waitFor(() => guesses.start('a')), const Duration(seconds: 2));
      guesses.clear('a');
      expect(waitFor(() => guesses.start('a')), isNull);

      guesses.start('a');
      expect(waitFor(() => guesses.start('a')), const Duration(seconds: 2));
      guesses.takeBack('a');
      expect(waitFor(() => guesses.start('a')), isNull);
      expect(waitFor(() => guesses.start('a')), const Duration(seconds: 2));
    });

    test('five mistakes in a quarter of an hour are enough', () {
      final codes = Mistakes(now, most: 5, span: const Duration(minutes: 15));
      Duration? check([String key = 'a']) => waitFor(() => codes.check(key));

      // One every three minutes, at 0, 3, 6, 9 and 12.
      for (var i = 0; i < 5; i++) {
        expect(check(), isNull);
        codes.add('a');
        pass(const Duration(minutes: 3));
      }
      expect(check(), isNull, reason: 'the first one is a quarter of an hour ago by now');
      codes.add('a');
      expect(check(), const Duration(minutes: 3), reason: 'when the second one is');
      expect(check('b'), isNull, reason: 'everybody has their own');
      pass(const Duration(minutes: 3));
      expect(check(), isNull);

      pass(const Duration(hours: 1));
      for (var i = 0; i < 5; i++) {
        expect(check(), isNull);
        codes.add('a');
      }
      expect(check(), const Duration(minutes: 15));
    });

    test('the wait is told in words, and never too short', () {
      expect(const SlowDown(Duration(milliseconds: 1)).seconds, 1);
      expect(const SlowDown(Duration(milliseconds: 2001)).seconds, 3);
      String words(Duration wait) => SlowDown.afterGuesses(wait).message;
      expect(words(const Duration(seconds: 1)), contains('wait 1 second and'));
      expect(words(const Duration(milliseconds: 63500)), contains('wait 64 seconds and'));
      expect(words(const Duration(seconds: 121)), contains('wait 3 minutes and'));
    });

    test('one home counts as one address', () {
      String network(String address) => networkOf(InternetAddress(address));
      expect(network('203.0.113.7'), '203.0.113.7');
      expect(network('::ffff:203.0.113.7'), '203.0.113.7');
      expect(network('2001:db8:1:2:aaaa::1'), network('2001:db8:1:2:bbbb::2'));
      expect(network('2001:db8:1:2::1'), isNot(network('2001:db8:1:3::1')));
    });
  });

  group('signing in', () {
    late TestServer server;
    setUp(() async => server = await TestServer.start(isBehindProxy: true));

    /// Tries [login] with a wrong password [times] times.
    Future<List<String>> guess(String login, int times, {String from = '198.51.100.1'}) async => [
      for (var i = 0; i < times; i++)
        (await server.signInAs(login, password: 'wrong$i', from: from)).outcome,
    ];

    test('is slowed down for an account, whoever tries and however it is written', () async {
      expect(await guess('9000000001', 3), everyElement('409 bad-login'));
      expect(
        await guess('+91 90000 00001', 3, from: '198.51.100.2'),
        everyElement('409 bad-login'),
      );

      final right = await server.signInAs('090000-00001', from: '198.51.100.3');
      expect(right.outcome, '429 slow-down', reason: 'or the answer would give it away');
      expect(right.headers.value('retry-after'), '2');
      expect(right.json.str('message'), 'Too many tries. Please wait 2 seconds and try again.');
      expect((await server.signInAs(phoneOf['other']!, from: '198.51.100.1')).status, 200);

      server.pass(const Duration(seconds: 2));
      expect((await server.signInAs('9000000001')).status, 200);
      expect(await guess('9000000001', 6), everyElement('409 bad-login'), reason: 'starts again');
    });

    test('is slowed down for an email address, whatever is hidden in it', () async {
      // The shop reads all of these as the same address.
      for (final mark in ['\u200B', '\u200D', '\u2060', '\uFEFF', '\u202A', '\u00AD']) {
        expect(await guess('cust$mark@example.com', 1), ['409 bad-login']);
      }
      expect(await guess('Cust@example.com ', 1), ['429 slow-down']);
    });

    test('is slowed down just the same when nobody has that number', () async {
      expect(await guess('9555555555', 7), [...List.filled(6, '409 bad-login'), '429 slow-down']);
    });

    test('is slowed down for an address that tries many accounts', () async {
      for (var i = 0; i < 31; i++) {
        expect(await guess('95555555${i + 10}', 1), ['409 bad-login']);
      }
      expect(await guess('9444444444', 1), ['429 slow-down']);
      expect((await server.signInAs(phoneOf['cust']!, from: '198.51.100.1')).status, 429);
      expect((await server.signInAs(phoneOf['cust']!, from: '198.51.100.2')).status, 200);
    });

    test('goes by the address that the proxy adds, not by what the caller says', () async {
      for (var i = 0; i < 31; i++) {
        final from = '10.0.0.$i, 198.51.100.1';
        expect(await guess('95555555${i + 10}', 1, from: from), ['409 bad-login']);
      }
      expect(await guess('9444444444', 1, from: '10.9.9.9, 198.51.100.1'), ['429 slow-down']);
    });

    test('goes by the real address when there is no proxy', () async {
      final server = await TestServer.start();
      Future<Answer> guess(int i) =>
          server.signInAs('95555555${i + 10}', password: 'wrong', from: '198.51.100.$i');
      for (var i = 0; i < 31; i++) {
        expect((await guess(i)).outcome, '409 bad-login');
      }
      expect((await guess(31)).outcome, '429 slow-down');
    });

    test('uses up no try of an account when the address has to wait', () async {
      for (var i = 0; i < 31; i++) {
        await guess('95555555${i + 10}', 1);
      }
      expect(await guess('9000000001', 10), everyElement('429 slow-down'));
      expect(await guess('9000000001', 6, from: '198.51.100.2'), everyElement('409 bad-login'));
    });

    test('forgets no wrong try because too many others sign in at that moment', () async {
      final hasher = Hasher(strong: cheap, atOnce: 1);
      final server = await TestServer.start(hasher: hasher);
      Future<String> guess() async =>
          (await server.signInAs('9000000001', password: 'wrong')).outcome;
      for (var i = 0; i < 6; i++) {
        expect(await guess(), '409 bad-login');
      }
      server.pass(const Duration(seconds: 2));

      // One that takes a while, and behind it as many as may wait.
      final others = [
        hasher.matches(secret, const Passwords(rounds: 200000).decoy),
        for (var i = 0; i < 40; i++) hasher.matches(secret, null),
      ];
      final turnedAway = await server.signInAs('9000000001');
      expect(turnedAway.outcome, '429 slow-down');
      expect(turnedAway.json.str('message'), startsWith('That was a lot at once.'));
      await Future.wait(others);

      expect(await guess(), '409 bad-login');
      expect(await guess(), '429 slow-down', reason: 'that was the seventh wrong one');
    });

    test('is not held up by many people signing in at one place', () async {
      for (var i = 0; i < 60; i++) {
        expect((await server.signInAs(phoneOf['cust']!, from: '198.51.100.1')).status, 200);
      }
    });
  });

  group('everything else', () {
    late TestServer server;
    setUp(() async => server = await TestServer.start(isBehindProxy: true));

    test('new accounts are limited for each address', () async {
      Future<Answer> signUp(int i, String from) => server.send(
        'POST',
        '/v1/signup',
        body: SignUp(name: 'Person', phone: '95555555${i + 10}', password: 'blue kite').toJson(),
        headers: {'x-forwarded-for': from},
      );
      for (var i = 0; i < 20; i++) {
        expect((await signUp(i, '198.51.100.1')).outcome, '200');
      }
      final refused = await signUp(20, '198.51.100.1');
      expect(refused.outcome, '429 slow-down');
      expect(refused.headers.value('retry-after'), '180');
      expect((await signUp(20, '198.51.100.2')).outcome, '200');
      server.pass(const Duration(minutes: 3));
      expect((await signUp(21, '198.51.100.1')).outcome, '200');
    });

    test('calls are limited for each device, and positions apart from them', () async {
      final ride1 = await server.phone('ride1');
      final tablet = await server.phone('ride1');
      Future<List<int>> many(int times, String method, Json args) async => [
        for (var i = 0; i < times; i++) (await ride1.tryCall(method, args)).status,
      ];
      expect(await many(120, 'clearNotices', {}), everyElement(200));
      final refused = await ride1.tryCall('clearNotices');
      expect(refused.outcome, '429 slow-down');
      expect(refused.headers.value('retry-after'), '1');

      final here = {'at': const GeoPoint(12.98, 77.64).toJson(), 'heading': 0};
      expect(await many(30, 'moveRider', here), everyElement(200));
      expect((await ride1.tryCall('moveRider', here)).outcome, '429 slow-down');
      expect((await tablet.tryCall('clearNotices')).status, 200);
      server.pass(const Duration(seconds: 1));
      expect(await many(5, 'clearNotices', {}), [200, 200, 200, 200, 429]);
    });

    test('pickup and door codes cannot be guessed', () async {
      final cust = await server.phone('cust');
      final shop1 = await server.phone('shop1');
      final ride1 = await server.phone('ride1');
      Future<Order> stored(Order o) async => (await server.onDisk()).books.db.get(Col.orders, o.id);
      Future<String> enter(Phone rider, String method, Order o, String code) async =>
          (await rider.tryCall(method, {'id': o.id, 'code': code})).outcome;

      /// Uses up every try that [rider] has for [o], and returns the right code.
      Future<String> miss(Phone rider, String method, Order o) async {
        final order = await stored(o);
        final right = method == 'pickUp' ? order.pickupCode! : order.deliveryCode!;
        final wrong = right == '1234' ? '4321' : '1234';
        for (var i = 0; i < 5; i++) {
          expect(await enter(rider, method, o, wrong), '409 bad-code');
        }
        return right;
      }

      final [order, second] = [await cust.order(), await cust.order()];
      for (final o in [order, second]) {
        await shop1.acceptOrder(o.id);
        await shop1.setLinePacked(o.id, 'para', true);
        await shop1.packOrder(o.id);
        await ride1.takeJob(o.id);
      }

      // At the counter.
      final pickupCode = await miss(ride1, 'pickUp', order);
      final tablet = await server.phone('ride1');
      final refused = await tablet.tryCall('pickUp', {'id': order.id, 'code': pickupCode});
      expect(refused.outcome, '429 slow-down', reason: 'or the answer would give it away');
      expect(refused.headers.value('retry-after'), '900');
      expect(refused.json.str('message'), 'Too many tries. Please wait 15 minutes and try again.');
      // Nothing else is held up: the other order, or somebody else who takes over this one.
      expect(await enter(ride1, 'pickUp', second, (await stored(second)).pickupCode!), '200');
      await shop1.assignRider(order.id, 'ride2');
      final ride2 = await server.phone('ride2');
      expect(await enter(ride2, 'pickUp', order, 'wrong'), '409 bad-code');
      await shop1.assignRider(order.id, 'ride1');
      server.pass(const Duration(minutes: 14, seconds: 59));
      expect(await enter(ride1, 'pickUp', order, pickupCode), '429 slow-down');
      server.pass(const Duration(seconds: 1));
      expect(await enter(ride1, 'pickUp', order, pickupCode), '200');

      // At the door.
      await ride1.arrive(order.id);
      final deliveryCode = await miss(ride1, 'deliver', order);
      expect(await enter(ride1, 'deliver', order, deliveryCode), '429 slow-down');
      server.pass(const Duration(minutes: 15));
      expect(await enter(ride1, 'deliver', order, deliveryCode), '200');
      expect((await stored(order)).status, OrderStatus.delivered);
    });

    test('photos and passwords are limited for each person', () async {
      final cust = await server.phone('cust');
      final tablet = await server.phone('cust');
      for (var i = 0; i < 30; i++) {
        await (i.isEven ? cust : tablet).addPhoto();
      }
      expect((await tablet.send('POST', '/v1/photos', body: jpeg)).outcome, '429 slow-down');

      final wrong = {'current': 'wrong', 'next': 'blue kite'};
      for (var i = 0; i < 20; i++) {
        final phone = i.isEven ? cust : tablet;
        expect((await phone.tryCall('changePassword', wrong)).status, 409);
      }
      expect((await tablet.tryCall('changePassword', wrong)).outcome, '429 slow-down');
    });

    test('live connections are limited for each address', () async {
      for (var i = 0; i < 60; i++) {
        await (await server.socket()).close();
      }
      final refused = await server.send(
        'GET',
        '/v1/live',
        headers: {
          'connection': 'Upgrade',
          'upgrade': 'websocket',
          'sec-websocket-version': '13',
          'sec-websocket-key': 'AQEBAQEBAQEBAQEBAQEBAQ==',
        },
      );
      expect(refused.outcome, '429 slow-down');
      expect(refused.headers.value('retry-after'), '1');
    });
  });
}
