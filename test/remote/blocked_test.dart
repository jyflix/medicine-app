import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/remote_backend.dart';
import 'package:pillion_core/pillion_core.dart';

import 'fake_server.dart';
import 'photos_test.dart' show photo;
import 'support.dart';

void main() {
  late FakeServer server;
  late Reminder reminder;

  /// Somebody with an order and a bill to go with it, who also takes a medicine every day.
  setUp(() async {
    server = await openShop();
    final cust = server.as('cust');
    reminder = await cust.saveReminder(
      Reminder(
        id: '',
        userId: '',
        medicine: 'Iron syrup',
        times: const [480],
        startsOn: server.now,
        createdAt: server.now,
      ),
    );
    await cust.logDose(reminder.id, server.now, DoseState.taken);
    final order = await cust.placeOrder(server.draft());
    await server.as('shop1').acceptOrder(order.id);
  });

  /// They are still there with what they need to take their medicines, and with nothing else.
  void expectBlocked(Phone phone) {
    expect(phone.app.session.value?.userId, 'cust');
    expect(phone.me.status, UserStatus.blocked);
    final db = phone.app.db;
    expect(db.shop.name, 'Test Pharmacy');
    expect(db.all(Col.reminders).single.id, reminder.id);
    expect(db.all(Col.doses), hasLength(1));
    expect(
      {
        for (final col in Col.values)
          if (db.all<Entity>(col).isNotEmpty) col,
      },
      {Col.settings, Col.users, Col.notices, Col.reminders, Col.doses},
    );
    expect(db.all(Col.users), hasLength(1));
    expect(phone.secrets.all, isNotEmpty);
  }

  Future<void> blocked(Phone phone) => until(() => phone.me.status == UserStatus.blocked);

  /// Everything is back, and nobody had to sign in for it.
  Future<void> expectLetIn(Phone phone) async {
    await until(() => phone.me.status == UserStatus.active);
    server.expectLikeNew(phone);
    expect(phone.app.db.all(Col.orders), hasLength(1));
    await phone.app.toggleFavourite('p1');
    expect(phone.me.favourites, ['p1']);
  }

  test('a blocked account stays signed in, with its reminders and without the rest', () async {
    final shop = await server.phoneOf('shop1');
    final id = await shop.app.putPhoto(photo());
    await shop.app.saveProduct(server.db.get(Col.products, 'p0').copyWith(photo: () => id));
    final phone = await server.phoneOf('cust');
    final session = phone.app.session.value;
    expect(await phone.app.photo(id), isNotNull);
    await phone.saved();
    await until(() => phone.files.all.containsKey('server/photos/$id'));

    await server.block('cust');
    await blocked(phone);
    expectBlocked(phone);
    server.expectLikeNew(phone);
    expect(phone.app.link.value, Link.online);
    // What is gone from the screen is soon gone from the disk as well.
    await until(() => !phone.copy.contains('Medicine 0'));
    await until(() => !phone.files.all.containsKey('server/photos/$id'));
    expect(phone.copy, contains('Iron syrup'));

    // Nothing works, but that is all that happens.
    Future<void> refuse(Future<Object?> command) => expectLater(
      command,
      throwsA(
        isFault('blocked').having((f) => f.message, 'message', contains('contact the pharmacy')),
      ),
    );
    await refuse(phone.app.toggleFavourite('p1').then((_) => null));
    await refuse(phone.app.putPhoto(photo()));
    expect(await phone.app.photo(id), isNull);
    await pause(100);
    expectBlocked(phone);
    expect(phone.app.link.value, Link.online);

    await server.unblock('cust');
    await expectLetIn(phone);
    expect(await phone.app.photo(id), isNotNull);
    expect(phone.app.session.value, same(session));
    // All of that came over one and the same live link.
    expect(server.links.where((l) => l.hello['token'] == session!.token), hasLength(1));
  });

  test('a command may bring the news first', () async {
    final phone = await server.phoneOf('cust');
    await phone.saved();
    final seen = <Set<Col<Entity>>>[];
    phone.app.changes.listen(seen.add);
    final gate = server.frameGate = Completer();
    await server.block('cust');
    await expectLater(phone.app.toggleFavourite('p1'), throwsFault('blocked'));
    expectBlocked(phone);
    expect(seen, [Col.values.toSet()]);
    await until(() => !phone.copy.contains('Medicine 0'));

    // What the phone made of it is not what the server said, so it asks for everything.
    await until(() => server.links.length == 2);
    expect(server.links.last.hello.keys, ['token']);
    gate.complete();
    await until(() => seen.length == 2);
    expectBlocked(phone);
    server.expectLikeNew(phone);
    await server.unblock('cust');
    await expectLetIn(phone);
    expect(server.links, hasLength(2));
  });

  test('a refusal that is old news by now is soon put right', () async {
    final phone = await server.phoneOf('cust');
    const body = '{"code":"blocked","message":"This account is blocked."}';
    server.instead.add((status: 403, body: body, headers: const {}));
    await expectLater(phone.app.toggleFavourite('p0'), throwsFault('blocked'));
    expectBlocked(phone);
    await expectLetIn(phone);
  });

  test('coming back to the app changes nothing about it', () async {
    final phone = await server.phoneOf('cust', timing: sleepy);
    await server.block('cust');
    await blocked(phone);
    await phone.away();
    expect(server.links.last.hello.keys, ['token', 'run', 'seq']);
    expect(server.links.last.opening.keys, ['seq', 'run']);
    expectBlocked(phone);
    await phone.away(() => server.unblock('cust'));
    await expectLetIn(phone);
  });

  test('a server that hangs up on blocked people is asked again and again', () async {
    server.turnsBlockedAway = true;
    final phone = await server.phoneOf('cust');
    await server.block('cust');
    await blocked(phone);
    expectBlocked(phone);
    final link = watchLink(phone.app.link);
    final tries = server.asked('GET /v1/live');
    await until(() => server.asked('GET /v1/live') > tries + 2);
    await expectLater(phone.app.toggleFavourite('p1'), throwsFault('blocked'));
    expectBlocked(phone);
    // It does answer, so there is nothing wrong with the connection.
    expect(link, [Link.online]);

    await server.unblock('cust');
    await expectLetIn(phone);
    expect(server.links.last.hello.keys, ['token']);
  });

  for (final byCommand in [false, true]) {
    test('the reminders are there after a restart without a connection, '
        '${byCommand ? 'also when a command brought the news' : 'too'}', () async {
      final phone = await server.phoneOf('cust');
      await phone.saved();
      if (byCommand) {
        final gate = server.frameGate = Completer();
        addTearDown(gate.complete);
        await server.block('cust');
        await expectLater(phone.app.toggleFavourite('p1'), throwsFault('blocked'));
      } else {
        await server.block('cust');
        await blocked(phone);
      }
      await until(() => !phone.copy.contains('Medicine 0'));
      await phone.kill();
      await server.stop();
      await phone.start();
      expectBlocked(phone);
      await until(() => phone.app.link.value == Link.offline);
      expectBlocked(phone);

      server.frameGate = null;
      await server.start();
      await phone.online();
      expectBlocked(phone);
      server.expectLikeNew(phone);
      await server.unblock('cust');
      await expectLetIn(phone);
    });
  }

  group('signing in to it', () {
    void expectNothing(Phone phone) {
      expect(phone.app.session.value, isNull);
      expect(phone.app.db.hasShop, isFalse);
      expect(phone.files.all, isEmpty);
      expect(phone.secrets.all, isEmpty);
    }

    test('is refused', () async {
      await server.block('cust');
      final phone = server.phone();
      await phone.start();
      await expectLater(phone.app.signIn(people['cust']!, password), throwsFault('blocked'));
      expectNothing(phone);
      expect(server.asked('GET /v1/live'), 0);
    });

    for (final isTurnedAway in [false, true]) {
      test('while it is being blocked ${isTurnedAway ? 'may be too' : 'shows that'}', () async {
        server
          ..turnsBlockedAway = isTurnedAway
          ..isLive = false;
        final phone = server.phone();
        await phone.start();
        final entering = phone.app.signIn(people['cust']!, password);
        final entered = isTurnedAway
            ? expectLater(entering, throwsFault('blocked'))
            : entering.then((_) => expectBlocked);
        await until(() => server.sessionCount == 1);
        await server.block('cust');
        server.isLive = true;
        await entered;
        if (!isTurnedAway) {
          await phone.saved();
          return expectBlocked(phone);
        }
        expectNothing(phone);
        await until(() => server.sessionCount == 0);
      });
    }

    test('is not needed when the app starts with a copy that cannot be used', () async {
      server.turnsBlockedAway = true;
      final phone = await server.phoneOf('cust');
      await server.block('cust');
      await blocked(phone);
      await phone.app.dispose();
      phone.copy = 'nonsense';
      final time = Stopwatch()..start();
      await phone.start();
      expect(time.elapsed, lessThan(const RemoteTiming().start));
      expect(phone.app.session.value, isNull);
      await server.unblock('cust');
      await until(() => phone.app.session.value != null);
      await expectLetIn(phone);
    });
  });

  test('a blocked shopkeeper no longer has the shop on the phone', () async {
    final phone = await server.phoneOf('shop1');
    expect(phone.app.db.all(Col.orders), hasLength(1));
    await server.block('shop1');
    await blocked(phone);
    expect(phone.app.db.all(Col.users).map((u) => u.id), ['shop1']);
    expect(phone.app.db.all(Col.orders), isEmpty);
    expect(phone.app.db.all(Col.reminders), isEmpty);
    server.expectLikeNew(phone);
    await until(() => !phone.copy.contains('Person cust'));
  });
}
