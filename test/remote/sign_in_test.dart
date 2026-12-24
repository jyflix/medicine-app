import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/remote_backend.dart';
import 'package:pillion_core/pillion_core.dart';

import 'fake_server.dart';
import 'support.dart';

void main() {
  late FakeServer server;
  setUp(() async => server = await openShop());

  /// Nothing of anyone is left, in memory or on the phone.
  void expectEmpty(Phone phone) {
    expect(phone.app.session.value, isNull);
    expect(jsonEncode(phone.app.db.toJson()), jsonEncode(Db().toJson()));
    expect(phone.app.link.value, Link.online);
    expect((phone.files as OpenFiles).all, isEmpty);
    expect(phone.secrets.all, isEmpty);
  }

  test('the data is there before the app is let in', () async {
    final phone = server.phone();
    final app = await phone.start();
    expect(app.isDemo, isFalse);
    expectEmpty(phone);

    final moments = <String>[];
    Json? seen;
    app.session.addListener(() {
      moments.add('session');
      seen = app.db.toJson();
    });
    app.changes.listen((cols) => moments.add('${cols.length} collections'));
    final session = await app.signIn(people['cust']!, password);
    expect(session.userId, 'cust');
    expect(session.role, Role.customer);
    expect(app.session.value, same(session));
    expect(moments, ['session', '${Col.values.length} collections']);
    expect(jsonEncode(seen), jsonEncode(server.rowsFor('cust')));
    expect(app.link.value, Link.online);
  });

  test('a wrong password says so and leaves nothing behind', () async {
    final phone = server.phone();
    final app = await phone.start();
    await expectLater(app.signIn(people['cust']!, 'wrong'), throwsFault('bad-login'));
    expectEmpty(phone);
    expect(server.asked('GET /v1/live'), 0);
  });

  test('a command needs someone who is signed in', () async {
    final app = await server.phone().start();
    await expectLater(app.toggleFavourite('p0'), throwsFault('signed-out'));
    expect(await app.photo('pic_1'), isNull);
  });

  test('new customers can start at once', () async {
    final phone = server.phone();
    final app = await phone.start();
    await app.signUp(const SignUp(name: 'Meera Nair', phone: '5550000021', password: 'chutney7'));
    expect(phone.me.name, 'Meera Nair');
    expect(app.db.all(Col.products), hasLength(2));
  });

  test('a new account is asked for only once, even when the reply is lost', () async {
    final app = await server.phone().start();
    server.losesReplies = 1;
    await expectLater(
      app.signUp(const SignUp(name: 'Meera Nair', phone: '5550000021', password: 'chutney7')),
      throwsFault('offline'),
    );
    expect(server.asked('POST /v1/signup'), 1);
    // The account is there, so signing in works.
    expect((await app.signIn('5550000021', 'chutney7')).role, Role.customer);
  });

  test('staff who wait for approval get everything the moment it comes', () async {
    final phone = server.phone();
    final app = await phone.start();
    const form = SignUp(
      name: 'Ravi Shetty',
      phone: '5550000022',
      password: 'chutney7',
      role: Role.shopkeeper,
    );
    final session = await app.signUp(form);
    expect(phone.me.status, UserStatus.pending);
    expect(app.db.all(Col.products), isEmpty);
    await server.as('boss').setUserStatus(session.userId, UserStatus.active);
    await until(() => phone.me.status == UserStatus.active);
    expect(jsonEncode(app.db.toJson()), jsonEncode(server.rowsFor(session.userId)));
  });

  group('without the data nobody is let in, and the server hears of it,', () {
    Future<void> refuse(RemoteTiming timing) async {
      final phone = server.phone(timing: timing);
      final app = await phone.start();
      await expectLater(app.signIn(people['cust']!, password), throwsFault('offline'));
      expectEmpty(phone);
      await until(() => server.sessionCount == 0);
    }

    test('when it takes too long', () async {
      final gate = server.frameGate = Completer();
      await refuse(const RemoteTiming(entry: Duration(milliseconds: 300)));
      expect(server.asked('GET /v1/live'), 1);
      gate.complete();
    });

    test('when the live link cannot be opened', () async {
      server.isLive = false;
      final time = Stopwatch()..start();
      await refuse(
        const RemoteTiming(
          reply: Duration(seconds: 1),
          firstRetry: Duration(milliseconds: 20),
          lastRetry: Duration(milliseconds: 200),
        ),
      );
      expect(time.elapsedMilliseconds, inInclusiveRange(1000, 8000));
      expect(server.asked('GET /v1/live'), greaterThan(3));
    });
  });

  test('the next person starts with nothing of the last one', () async {
    final phone = await server.phoneOf('cust');
    await phone.app.placeOrder(server.draft());
    await phone.app.signIn(people['other']!, password);
    expect(phone.me.id, 'other');
    expect(phone.app.db.all(Col.orders), isEmpty);
    expect(jsonEncode(phone.app.db.toJson()), jsonEncode(server.rowsFor('other')));
    expect(server.sessionCount, 1);
    await until(() => server.liveCount == 1);
  });

  group('signing out', () {
    test('empties the phone and ends the session on the server', () async {
      final phone = await server.phoneOf('cust');
      await until(() => phone.secrets.all.isNotEmpty);
      expect((phone.files as OpenFiles).all, isNotEmpty);
      final seen = <Set<Col<Entity>>>[];
      phone.app.changes.listen(seen.add);
      await phone.app.signOut();
      expectEmpty(phone);
      expect(seen, [Col.values.toSet()]);
      expect(server.sessionCount, 0);
      await until(() => server.liveCount == 0);
      await phone.start();
      expect(phone.app.session.value, isNull);
    });

    test('works without a connection too', () async {
      final phone = await server.phoneOf('cust');
      await server.stop();
      await phone.app.signOut();
      expectEmpty(phone);
    });
  });

  group('a session that ended', () {
    test('is noticed on the live link', () async {
      final phone = await server.phoneOf('cust');
      server.expire('cust');
      await until(() => phone.app.session.value == null);
      await until(() => phone.secrets.all.isEmpty && (phone.files as OpenFiles).all.isEmpty);
      expectEmpty(phone);
    });

    test('is noticed by the next command', () async {
      final phone = await server.phoneOf('cust');
      server.forget('cust');
      await expectLater(phone.app.toggleFavourite('p0'), throwsFault('signed-out'));
      expect(phone.app.session.value, isNull);
      expect(phone.app.db.hasShop, isFalse);
    });

    test('is noticed at the next start', () async {
      final phone = await server.phoneOf('cust');
      await phone.app.dispose();
      server.forget('cust');
      await phone.start();
      expect(phone.app.session.value?.userId, 'cust');
      await until(() => phone.app.session.value == null);
    });

    test('may also show in the data', () async {
      final phone = await server.phoneOf('cust');
      server.say('{"seq":9,"delta":{"removes":{"users":["cust"]}}}');
      await until(() => phone.app.session.value == null);
      expect(phone.app.db.hasShop, isFalse);
    });

    test('does not stop an account from being deleted', () async {
      final phone = await server.phoneOf('cust');
      await phone.app.deleteAccount(password);
      expect(server.db.find(Col.users, 'cust'), isNull);
      await until(() => phone.app.session.value == null);
      await until(() => phone.secrets.all.isEmpty && (phone.files as OpenFiles).all.isEmpty);
      expectEmpty(phone);
    });
  });

  group('a blocked account', () {
    void expectShut(Phone phone) {
      expect(phone.me.status, UserStatus.blocked);
      expect(phone.app.db.shop.name, 'Test Pharmacy');
      expect(phone.app.link.value, Link.online);
      for (final col in Col.values.toSet().difference({Col.settings, Col.users})) {
        expect(phone.app.db.all<Entity>(col), isEmpty, reason: col.name);
      }
    }

    test('sees why, and nothing else any more', () async {
      final phone = await server.phoneOf('cust');
      await phone.app.placeOrder(server.draft());
      await server.block('cust');
      await until(() => phone.app.db.all(Col.products).isEmpty);
      expectShut(phone);
      final files = phone.files as OpenFiles;
      await until(() => !'${files.all['server/copy.json']}'.contains('Medicine 0'));

      // Left alone it stays like that, so there is time to read it.
      final tries = server.asked('GET /v1/live');
      await pause(300);
      expectShut(phone);
      expect(server.asked('GET /v1/live'), tries);

      // The server has ended the session, which the phone finds out on return to the app.
      phone.app.setActive(false);
      phone.app.setActive(true);
      await until(() => phone.app.session.value == null);
      await expectLater(phone.app.signIn(people['cust']!, password), throwsFault('blocked'));
    });

    test('may also hear of it from a command, and gets everything back later', () async {
      final phone = await server.phoneOf('cust');
      const body = '{"code":"blocked","message":"This account is blocked."}';
      server.instead.add((status: 403, body: body, headers: const {}));
      await expectLater(phone.app.toggleFavourite('p0'), throwsFault('blocked'));
      expectShut(phone);
      phone.app.setActive(false);
      phone.app.setActive(true);
      await until(() => phone.me.status == UserStatus.active);
      expect(jsonEncode(phone.app.db.toJson()), jsonEncode(server.rowsFor('cust')));
    });

    test('cannot sign in', () async {
      await server.block('cust');
      final phone = server.phone();
      await phone.start();
      await expectLater(phone.app.signIn(people['cust']!, password), throwsFault('blocked'));
      expectEmpty(phone);
    });
  });
}
