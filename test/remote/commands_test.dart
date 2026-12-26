import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'fake_server.dart';
import 'support.dart';

void main() {
  late FakeServer server;
  setUp(() async => server = await openShop());

  test('a change is in the data when the command returns', () async {
    final phone = await server.phoneOf('cust');
    final seen = <Set<Col<Entity>>>[];
    phone.app.changes.listen(seen.add);
    await phone.app.toggleFavourite('p1');
    expect(phone.me.favourites, ['p1']);
    expect(seen, [
      {Col.users},
    ]);
    final order = await phone.app.placeOrder(server.draft());
    expect(phone.app.db.get(Col.orders, order.id).number, order.number);
    expect(jsonEncode(phone.app.db.toJson()), jsonEncode(server.rowsFor('cust')));
  });

  test('two phones see what the other one does', () async {
    final customer = await server.phoneOf('cust');
    final counter = await server.phoneOf('shop1');
    final order = await customer.app.placeOrder(server.draft());
    await until(() => counter.app.db.find(Col.orders, order.id) != null);
    await counter.app.acceptOrder(order.id);
    await until(() => customer.app.db.get(Col.orders, order.id).status == OrderStatus.accepted);
    expect(jsonEncode(counter.app.db.toJson()), jsonEncode(server.rowsFor('shop1')));
    expect(jsonEncode(customer.app.db.toJson()), jsonEncode(server.rowsFor('cust')));
  });

  test('what is deleted disappears, on every phone', () async {
    final phone = await server.phoneOf('cust');
    final tablet = await server.phoneOf('cust');
    final seen = <Set<Col<Entity>>>[];
    tablet.app.changes.listen(seen.add);
    await phone.app.deleteAddress('home');
    expect(phone.app.db.all(Col.addresses), isEmpty);
    await until(() => seen.isNotEmpty);
    expect(seen, [
      {Col.addresses},
    ]);
    expect(tablet.app.db.all(Col.addresses), isEmpty);
  });

  test('a command that changes nothing returns at once', () async {
    final phone = await server.phoneOf('cust');
    final time = Stopwatch()..start();
    await phone.app.readNotices();
    expect(time.elapsedMilliseconds, lessThan(1800));
  });

  group('the reply and the live message', () {
    test('may come in this order', () async {
      final phone = await server.phoneOf('cust');
      final gate = server.frameGate = Completer();
      var isDone = false;
      final done = phone.app.toggleFavourite('p1').then((_) => isDone = true);
      await until(() => server.ran.isNotEmpty);
      await pause(100);
      expect(isDone, isFalse);
      expect(phone.me.favourites, isEmpty);
      gate.complete();
      await done;
      expect(phone.me.favourites, ['p1']);
    });

    test('or the other way round', () async {
      final phone = await server.phoneOf('cust');
      server.replyDelay = const Duration(milliseconds: 300);
      final time = Stopwatch()..start();
      final done = phone.app.toggleFavourite('p1');
      await until(() => phone.me.favourites.isNotEmpty);
      await done;
      expect(time.elapsedMilliseconds, inInclusiveRange(290, 1800));
    });

    test('are told apart when several commands are on their way', () async {
      final phone = await server.phoneOf('cust');
      server.frameDelay = const Duration(milliseconds: 40);
      await Future.wait([
        for (final id in ['p0', 'p1'])
          phone.app.toggleFavourite(id).then((_) => expect(phone.me.favourites, contains(id))),
      ]);
    });

    test('a live link that stays silent holds nobody up, and is replaced', () async {
      final phone = await server.phoneOf(
        'cust',
        timing: const RemoteTiming(
          catchUp: Duration(milliseconds: 100),
          silence: Duration(milliseconds: 200),
          firstRetry: Duration(milliseconds: 20),
        ),
      );
      final gate = server.frameGate = Completer();
      final time = Stopwatch()..start();
      await phone.app.toggleFavourite('p1');
      expect(time.elapsedMilliseconds, lessThan(1800));
      expect(phone.me.favourites, isEmpty);
      expect(phone.app.link.value, Link.online);
      await until(() => phone.app.link.value == Link.connecting);
      server.frameGate = null;
      await until(() => phone.me.favourites.isNotEmpty);
      expect(phone.app.link.value, Link.online);
      gate.complete();
    });
  });

  group('a reply that got lost', () {
    test('does not run the command twice', () async {
      final phone = await server.phoneOf('cust');
      server.losesReplies = 1;
      final order = await phone.app.placeOrder(server.draft());
      expect(server.asked('POST /v1/call/placeOrder'), 2);
      expect(server.ranTimes('placeOrder'), 1);
      expect(phone.app.db.all(Col.orders).map((o) => o.id), [order.id]);
    });

    test('is found again when the person tries once more', () async {
      final phone = await server.phoneOf('cust');
      server.losesReplies = 2;
      await expectLater(phone.app.placeOrder(server.draft()), throwsFault('offline'));
      final order = await phone.app.placeOrder(server.draft());
      expect(server.ranTimes('placeOrder'), 1);
      expect(server.db.all(Col.orders).map((o) => o.id), [order.id]);
      // After a clear answer the same order again is a new order.
      await phone.app.placeOrder(server.draft());
      expect(server.db.all(Col.orders), hasLength(2));
    });

    test('is found again even after being told to slow down', () async {
      final phone = await server.phoneOf('cust');
      server.losesReplies = 2;
      await expectLater(phone.app.placeOrder(server.draft()), throwsFault('offline'));
      for (final (status, code) in [(429, 'slow-down'), (500, 'server')]) {
        final body = '{"code":"$code","message":"Not now."}';
        server.instead.add((status: status, body: body, headers: const {}));
        await expectLater(phone.app.placeOrder(server.draft()), throwsFault(code));
      }
      await phone.app.placeOrder(server.draft());
      expect(server.ranTimes('placeOrder'), 1);
    });

    test('is not mixed up with another command', () async {
      final phone = await server.phoneOf('cust');
      server.losesReplies = 2;
      await expectLater(phone.app.placeOrder(server.draft()), throwsFault('offline'));
      final order = await phone.app.placeOrder(server.draft(qty: 2));
      expect(order.lines.single.qty, 2);
      expect(server.db.all(Col.orders), hasLength(2));
    });

    test('is waited for when the command is still running', () async {
      final network = await FakeNetwork.to(server);
      addTearDown(network.close);
      final phone = Phone(network.address);
      await phone.signIn('cust');
      server.work = const Duration(milliseconds: 200);
      final placed = phone.app.placeOrder(server.draft());
      await until(() => server.asked('POST /v1/call/placeOrder') == 1);
      network.cut();
      await until(() => server.asked('POST /v1/call/placeOrder') == 2);
      expect(server.ran, isEmpty);
      final order = await placed;
      expect(server.ran, ['placeOrder']);
      expect(phone.app.db.find(Col.orders, order.id), isNotNull);
    });
  });

  group('looking something up', () {
    late Order order;
    setUp(() async {
      final placed = await server.as('cust').placeOrder(server.draft());
      await server.as('cust').cancelOrder(placed.id, 'I found one at home.');
      order = server.db.get(Col.orders, placed.id);
    });

    Future<List<Order>> past(Phone phone) =>
        phone.app.pastOrders(from: DateTime(2026, 6), to: DateTime(2026, 7));

    test('needs no key, and is simply tried again when the reply got lost', () async {
      final phone = await server.phoneOf('shop1');
      server.losesReplies = 1;
      expect((await past(phone)).map((o) => o.id), [order.id]);
      expect(server.asked('POST /v1/call/pastOrders'), 2);

      // Nothing is held on to after a failure either.
      server.losesReplies = 2;
      await expectLater(past(phone), throwsFault('offline'));
      await past(phone);
      expect(server.ranTimes('pastOrders'), 5);
      await phone.app.setShopOpen(false);
      expect(server.keyless, List.filled(5, 'pastOrders'));
    });

    test('does not wait for the live link', () async {
      final phone = await server.phoneOf('shop1');
      final gate = server.frameGate = Completer();
      await server.as('shop1').setShopOpen(false);
      final time = Stopwatch()..start();
      expect(await past(phone), hasLength(1));
      expect(time.elapsedMilliseconds, lessThan(1800));
      expect(phone.app.db.shop.open, isTrue);
      gate.complete();
    });

    test('may take longer than a command, and bring a lot, which comes zipped', () async {
      final phone = await server.phoneOf(
        'shop1',
        timing: const RemoteTiming(reply: Duration(milliseconds: 300)),
      );
      for (var i = 0; i < 500; i++) {
        server.db.put(Col.orders, Order.fromJson({...order.toJson(), 'id': 'old $i'}));
      }
      server.work = const Duration(milliseconds: 600);
      final found = await past(phone);
      expect(found.map((o) => o.id), [order.id, for (var i = 0; i < 500; i++) 'old $i']);
      expect(jsonEncode([for (final o in found) o.toJson()]).length, greaterThan(200000));
      expect(server.zipped, greaterThan(0));
      await expectLater(phone.app.setShopOpen(false), throwsFault('no-answer'));
    });

    test('is refused in the words of the shop', () async {
      final phone = await server.phoneOf('cust');
      await expectLater(past(phone), throwsFault('denied'));
      server.expire('cust');
      await until(() => phone.app.session.value == null);
      await expectLater(past(phone), throwsFault('signed-out'));
    });
  });

  test('a slow server gets a limit, and asking again gets the same answer', () async {
    final phone = await server.phoneOf(
      'cust',
      timing: const RemoteTiming(reply: Duration(milliseconds: 500)),
    );
    server.work = const Duration(milliseconds: 1500);
    await expectLater(phone.app.placeOrder(server.draft()), throwsFault('no-answer'));
    expect(server.ran, isEmpty);
    await until(() => server.ran.isNotEmpty);
    final order = await phone.app.placeOrder(server.draft());
    expect(server.db.all(Col.orders).map((o) => o.id), [order.id]);
  });

  test('without a connection it says so soon', () async {
    final phone = await server.phoneOf('cust');
    await server.stop();
    final time = Stopwatch()..start();
    await expectLater(phone.app.toggleFavourite('p1'), throwsFault('offline'));
    expect(time.elapsedMilliseconds, lessThan(5000));
    expect(phone.app.link.value, isNot(Link.online));
  });

  group('refusals', () {
    void next(int status, String body, [Map<String, String> headers = const {}]) =>
        server.instead.add((status: status, body: body, headers: headers));

    test('come through in the words of the shop', () async {
      final phone = await server.phoneOf('cust');
      Future<AppFault> refusal(Future<void> command) async {
        try {
          await command;
        } on AppFault catch (e) {
          return e;
        }
        fail('It was not refused.');
      }

      expect(await refusal(phone.app.toggleFavourite('nope')), isFault('not-found'));
      expect(await refusal(phone.app.setShopOpen(false)), isFault('denied'));
      expect(await refusal(phone.app.placeOrder(server.draft(qty: 0))), isA<AppFault>());
      final wrong = await refusal(phone.app.changePassword(current: 'no', next: 'chutney7'));
      expect(wrong.message, 'Your current password is not right.');
      const sorry = 'Something went wrong on the server. Please try again.';
      next(500, '{"code":"server","message":"$sorry"}');
      final broken = await refusal(phone.app.toggleFavourite('p0'));
      expect(broken.code, 'server');
      expect(broken.message, sorry);
      expect(phone.app.session.value, isNotNull);
    });

    test('from anyone else are not taken for an answer', () async {
      final phone = await server.phoneOf('cust');
      const page = '<html><body>Please sign in to the guest network</body></html>';
      for (final (status, code) in [
        (200, 'not-the-shop'),
        (302, 'not-the-shop'),
        (401, 'not-the-shop'),
        (403, 'not-the-shop'),
        (413, 'too-large'),
        (502, 'server-down'),
        (503, 'server-down'),
      ]) {
        next(status, page, {'location': 'http://127.0.0.1:1/'});
        await expectLater(phone.app.toggleFavourite('p0'), throwsFault(code), reason: '$status');
      }
      expect(phone.app.session.value, isNotNull);
      expect(server.ran, isEmpty);
    });

    test('to hurry are followed once, when the wait is short', () async {
      final phone = await server.phoneOf('cust');
      const busy = '{"code":"slow-down","message":"Please wait a moment."}';
      next(429, busy, {'retry-after': '1'});
      final time = Stopwatch()..start();
      await phone.app.toggleFavourite('p0');
      expect(time.elapsedMilliseconds, greaterThan(950));

      for (var i = 0; i < 2; i++) {
        next(429, busy, {'retry-after': '0'});
      }
      await expectLater(phone.app.toggleFavourite('p0'), throwsFault('slow-down'));

      next(429, busy, {'retry-after': '60'});
      time.reset();
      await expectLater(phone.app.toggleFavourite('p0'), throwsFault('slow-down'));
      expect(time.elapsedMilliseconds, lessThan(4000));
      expect(phone.me.favourites, ['p0']);
    });
  });
}
