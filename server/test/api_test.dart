import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestServer server;
  setUp(() async => server = await TestServer.start());

  test('says hello to anybody', () async {
    final answer = await server.send('GET', '/v1/hello');
    expect(answer.outcome, '200');
    expect(answer.json, {
      'app': 'medicine-app',
      'protocol': 1,
      'name': 'Test Pharmacy',
      'open': true,
    });

    server.time = DateTime(2026, 6, 15, 23);
    expect((await server.send('GET', '/v1/hello')).json['open'], isFalse);
  });

  test('tells anybody where to read about privacy', () async {
    const page = 'https://example.com/privacy';
    final boss = await server.signIn('boss@example.com', secret);
    await boss.saveSettings(
      (await server.onDisk()).books.db.shop.copyWith(privacyUrl: 'example.com/privacy'),
    );
    expect((await server.send('GET', '/v1/hello')).json['privacy'], page);
  });

  group('signing in', () {
    test('works with a phone number in any form and with an email address', () async {
      for (final login in ['9000000001', '+91 90000 00001', ' CUST@example.com ']) {
        final answer = await server.signInAs(login);
        expect(answer.outcome, '200');
        expect(Session.fromJson(answer.json).userId, 'cust');
        expect(Session.fromJson(answer.json).role, Role.customer);
        // 32 random bytes in base64.
        expect(answer.json.str('token'), hasLength(43));
      }
    });

    test('answers the same for a wrong password and an unknown account', () async {
      final wrong = await server.signInAs('9000000001', password: 'nope123');
      final unknown = await server.signInAs('9111111111', password: 'nope123');
      expect(wrong.outcome, '409 bad-login');
      expect(unknown.outcome, wrong.outcome);
      expect(unknown.json, wrong.json);
    });

    test('tells a blocked person so, but only with the right password', () async {
      final boss = await server.phone('boss');
      await boss.setUserStatus('cust', UserStatus.blocked);
      expect((await server.signInAs('9000000001')).outcome, '403 blocked');
      expect((await server.signInAs('9000000001', password: 'x')).outcome, '409 bad-login');
    });

    test('needs both fields', () async {
      final answer = await server.send('POST', '/v1/signin', body: {'login': '9000000001'});
      expect(answer.outcome, '400 bad-input');
    });
  });

  group('signing up', () {
    Future<Answer> signUp({String phone = '9222222222', Role role = Role.customer}) => server.send(
      'POST',
      '/v1/signup',
      body: SignUp(name: 'New Person', phone: phone, password: 'blue kite', role: role).toJson(),
    );

    test('makes a customer who can go on right away', () async {
      final answer = await signUp();
      expect(answer.outcome, '200');
      final phone = Phone(server, Session.fromJson(answer.json));
      expect((await phone.tryCall('clearNotices')).outcome, '200');
      expect((await server.signInAs('9222222222', password: 'blue kite')).outcome, '200');
    });

    test('makes staff who wait for an admin', () async {
      final phone = Phone(server, Session.fromJson((await signUp(role: Role.rider)).json));
      expect((await phone.tryCall('setOnline', {'online': true})).outcome, '403 pending');
      expect((await phone.tryCall('updateProfile', {'name': 'Better Name'})).outcome, '200');
    });

    test('needs a yes to the terms, about which older apps say nothing', () async {
      Future<String> signUp(Json also) async => (await server.send(
        'POST',
        '/v1/signup',
        body: {'name': 'New Person', 'phone': '9222222222', 'password': 'blue kite', ...also},
      )).outcome;
      expect(await signUp({'acceptsTerms': false}), '400 bad-input');
      expect(await signUp({}), '200');
    });

    test('is refused by the rules of the shop', () async {
      expect((await signUp(phone: '90000 00001')).outcome, '409 taken');
      expect((await signUp(phone: 'x')).outcome, '400 bad-input');
      expect((await signUp(role: Role.admin)).outcome, '403 denied');
    });
  });

  test('a token stops working after signing out', () async {
    final phone = await server.phone('cust');
    final answer = await phone.send('POST', '/v1/signout');
    expect(answer.outcome, '200');
    expect(answer.json, isEmpty);
    expect((await phone.tryCall('clearNotices')).outcome, '401 signed-out');
    expect((await phone.send('POST', '/v1/signout')).outcome, '401 signed-out');
  });

  group('calls', () {
    test('answer with the result and count up', () async {
      final phone = await server.phone('cust');
      final first = await phone.tryCall('toggleFavourite', {'id': 'para'});
      expect(first.outcome, '200');
      expect(first.json.keys, unorderedEquals(['result', 'seq']));

      final second = await phone.tryCall('placeOrder', phone.orderFor({'para': 2}).toJson());
      expect(second.json.integer('seq'), first.json.integer('seq') + 1);
      final order = Order.fromJson(asJson(second.json['result']));
      expect(order.customer.id, 'cust');
      expect(order.lines.single.qty, 2);
    });

    test('that change nothing do not count', () async {
      final phone = await server.phone('cust');
      await phone.clearNotices();
      final seq = phone.seq;
      await phone.clearNotices();
      expect(phone.seq, seq);
    });

    test('are refused with a status and a code that the app knows', () async {
      final cust = await server.phone('cust');
      Future<String> outcome(String method, [Object? args = const <String, Object?>{}]) async =>
          (await cust.send('POST', '/v1/call/$method', body: args)).outcome;

      expect(await outcome('fly'), '404 unknown');
      expect(await outcome('createStaff'), '403 denied');
      expect(await outcome('cancelOrder', {'id': 'none', 'reason': 'x'}), '404 not-found');
      expect(await outcome('toggleFavourite'), '400 bad-input');
      expect(await outcome('toggleFavourite', 'not json'), '400 bad-input');
      expect(await outcome('toggleFavourite', [1]), '400 bad-input');
      expect(await outcome('placeOrder', cust.orderFor({'para': 21}).toJson()), startsWith('409 '));
    });

    test('need a token', () async {
      for (final header in <String?>[null, 'Bearer', 'Bearer x', 'Bearer x y', 'Basic x']) {
        final answer = await server.send(
          'POST',
          '/v1/call/clearNotices',
          body: <String, Object?>{},
          headers: {'authorization': ?header},
        );
        expect(answer.outcome, '401 signed-out', reason: header);
      }
    });

    test('may not be too long', () async {
      final phone = await server.phone('cust');
      final answer = await phone.tryCall('toggleFavourite', {'id': 'x' * 300000});
      expect(answer.outcome, '413 too-large');
    });
  });

  test('long answers are packed for phones that can unpack them', () async {
    final cust = await server.phone('cust'), help = await server.phone('help');
    final shop1 = await server.phone('shop1');
    for (var i = 0; i < 40; i++) {
      server.pass(const Duration(seconds: 1));
      final order = await cust.order();
      await shop1.cancelOrder(order.id, 'We ran out');
    }
    final month = {
      'from': server.time.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
      'to': server.time.add(const Duration(days: 1)).millisecondsSinceEpoch,
    };
    final open = await cust.order();
    final chat = await cust.orderChat(open.id);
    for (var i = 0; i < 9; i++) {
      await cust.sendMessage(chat.id, text: 'Ring ₹$i. ' * 50);
    }

    for (final (phone, method, args) in [
      (help, 'pastOrders', month),
      (cust, 'orderChat', {'id': open.id}),
    ]) {
      final packed = await phone.tryCall(method, args);
      expect(packed.headers.value('content-encoding'), 'gzip', reason: method);
      final plain = await phone.send(
        'POST',
        '/v1/call/$method',
        body: args,
        headers: {'accept-encoding': 'identity'},
      );
      expect(plain.headers.value('content-encoding'), isNull, reason: method);
      expect(plain.bytes.length, greaterThan(4096), reason: method);
      expect(plain.json, packed.json, reason: method);
    }

    // For the others it is not worth it.
    final short = await cust.tryCall('clearNotices');
    expect(short.headers.value('content-encoding'), isNull);
    expect(short.headers.contentLength, short.bytes.length);
    final picture = [...jpeg, ...List.filled(20000, 7)];
    final photo = await cust.send('GET', '/v1/photos/${await cust.addPhoto(picture)}');
    expect(photo.headers.value('content-encoding'), isNull);
    expect(photo.headers.contentLength, picture.length);
    expect(photo.bytes, picture);
  });

  test('knows nothing else', () async {
    for (final (method, path) in [
      ('GET', '/'),
      ('GET', '/v1'),
      ('GET', '/v1/signin'),
      ('DELETE', '/v1/photos/pic_x'),
      ('POST', '/v1/call/a/b'),
      ('GET', '/v1/%ff'),
      ('GET', '/v1/hello?%ff'),
    ]) {
      expect((await server.send(method, path)).outcome, '404 unknown', reason: '$method $path');
    }
    expect((await server.send('GET', '/v1/live')).outcome, '400 bad-input');
  });

  test('hides what went wrong inside, and logs it without saying what was sent', () async {
    final phone = await server.phone('cust');
    final folder = Directory('${server.folder.path}/photos')..deleteSync();
    final answer = await phone.send('POST', '/v1/photos', body: jpeg);
    expect(answer.outcome, '500 server');
    expect(answer.json['message'], 'Something went wrong on the server. Please try again.');
    // The server also looks after its photos by itself, and may miss the folder in the same moment.
    final failed = server.said.where((line) => line.startsWith('A request '));
    expect(failed.single, startsWith('A request failed with PathNotFoundException.\n#0'));
    folder.createSync();
  });

  group('browsers', () {
    test('are told not to guess, show or link to anything', () async {
      final headers = (await server.send('GET', '/v1/hello')).headers;
      expect(headers.value('x-content-type-options'), 'nosniff');
      expect(headers.value('content-security-policy'), contains("default-src 'none'"));
      expect(headers.value('cache-control'), 'no-store');
      expect(headers.value('server'), isNull);
      expect(headers.value('x-powered-by'), isNull);
      expect(headers.value('access-control-allow-origin'), isNull);
    });

    test('may only call from the one website that was set', () async {
      const site = 'https://app.example.com';
      final server = await TestServer.start(webOrigin: site);
      Future<String?> allowed(String method, String origin) async => (await server.send(
        method,
        '/v1/hello',
        headers: {'origin': origin},
      )).headers.value('access-control-allow-origin');

      expect(await allowed('GET', site), site);
      expect(await allowed('OPTIONS', site), site);
      expect(await allowed('GET', 'https://evil.example.com'), isNull);
      expect(await allowed('OPTIONS', 'https://evil.example.com'), isNull);

      final asked = await server.send('OPTIONS', '/v1/call/x', headers: {'origin': site});
      expect(asked.status, 204);
      expect(asked.headers.value('access-control-allow-headers'), contains('idempotency-key'));
      // Refusals have to be readable for the website too.
      final refused = await server.send('POST', '/v1/call/x', headers: {'origin': site});
      expect(refused.outcome, '401 signed-out');
      expect(refused.headers.value('access-control-allow-origin'), site);
    });
  });
}
