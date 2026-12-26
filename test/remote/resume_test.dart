import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'fake_server.dart';
import 'support.dart';

void main() {
  late FakeServer server;
  setUp(() async => server = await openShop());

  /// What a phone said when it came last, and what it was told.
  Json hello() => server.links.last.hello;
  Json opening() => server.links.last.opening;
  bool gotEverything() => switch (opening()['delta']) {
    {'reset': true} => true,
    _ => false,
  };

  Future<void> rename(String product, String name) => server
      .as('shop1')
      .saveProduct(server.db.get(Col.products, product).copyWith(name: name))
      .then((_) {});

  group('a phone that comes back', () {
    test('from the background only gets what changed', () async {
      final phone = await server.phoneOf('cust', timing: sleepy);
      expect(hello().keys, ['token']);
      expect(opening().keys, ['seq', 'run', 'protocol', 'delta']);
      expect(gotEverything(), isTrue);
      final order = await phone.app.placeOrder(server.draft());
      final before = server.seq;

      final seen = <Set<Col<Entity>>>[];
      final link = watchLink(phone.app.link);
      phone.app.link.addListener(() => expect(phone.app.db.all(Col.addresses), hasLength(1)));
      await phone.away(() async {
        await server.as('shop1').acceptOrder(order.id);
        await server.as('shop1').setProductActive('p1', false);
        phone.app.changes.listen(seen.add);
      });
      expect(hello(), {'token': isA<String>(), 'run': server.run, 'seq': before});
      expect(gotEverything(), isFalse);
      expect(jsonEncode(opening()).length, lessThan(5000));
      expect(link, [Link.online, Link.connecting, Link.online]);
      expect(seen, [
        {Col.orders, Col.products, Col.notices},
      ]);
      expect(phone.app.db.get(Col.orders, order.id).status, OrderStatus.accepted);
      expect(phone.app.db.find(Col.products, 'p1'), isNull);
      server.expectLikeNew(phone);

      // And from here on it hears of everything as ever.
      await rename('p0', 'New name');
      await until(() => phone.app.db.get(Col.products, 'p0').name == 'New name');
    });

    test('is only told so when nothing changed', () async {
      final phone = await server.phoneOf('cust', timing: sleepy);
      await phone.saved();
      final written = phone.files.all['server/copy.json'];
      final seen = <Set<Col<Entity>>>[];
      phone.app.changes.listen(seen.add);
      await phone.away();
      expect(opening(), {'seq': server.seq, 'run': server.run, 'protocol': 1});
      await phone.away();
      expect(phone.files.all['server/copy.json'], same(written));

      // Something that is not for them still counts: they need not ask about it again.
      await phone.away(() => server.as('other').toggleFavourite('p0'));
      expect(opening(), {'seq': server.seq, 'run': server.run, 'protocol': 1});
      await phone.away();
      expect(hello()['seq'], server.seq);
      expect(phone.copy, contains('"seq":${server.seq},'));
      expect(seen, isEmpty);
    });

    test('after a restart goes on from the copy on its disk', () async {
      final phone = await server.phoneOf('cust');
      var last = 'Medicine 0';
      for (final name in ['One', 'Two', 'Three']) {
        await phone.app.dispose();
        final left = server.seq;
        await rename('p0', name);
        final app = await phone.start();
        expect(app.db.get(Col.products, 'p0').name, last);
        await phone.online();
        expect(app.db.get(Col.products, 'p0').name, last = name);
        expect(hello()['seq'], left);
        expect(gotEverything(), isFalse);
      }
      // What came in bit by bit is on the disk together with what was there at first.
      await phone.app.dispose();
      await server.stop();
      await phone.start();
      server.expectLikeNew(phone);
    });

    test('hears again of what it had not saved when the app was killed', () async {
      final phone = await server.phoneOf('cust');
      await phone.saved();
      final first = server.seq;
      final order = await phone.app.placeOrder(server.draft());
      for (var i = 0; i < 3; i++) {
        expect(phone.app.db.find(Col.orders, order.id), isNotNull);
        await phone.kill();
        final app = await phone.start();
        expect(app.db.all(Col.orders), isEmpty);
        await phone.online();
        expect(hello()['seq'], first);
        expect(gotEverything(), isFalse);
        server.expectLikeNew(phone);
      }
    });

    test('hears again of what changed while the copy was being written', () async {
      final files = SlowFiles();
      final phone = await server.phoneOf('cust', files: files);
      await phone.saved();
      await rename('p0', 'New name');
      await until(() => phone.app.db.get(Col.products, 'p0').name == 'New name');
      final written = server.seq;
      final gate = files.gate = Completer();
      phone.app.setActive(false);
      await until(() => files.waiting > 0);
      await rename('p1', 'Another name');
      await until(() => phone.app.db.get(Col.products, 'p1').name == 'Another name');
      gate.complete();
      await until(() => phone.copy.contains('New name'));
      // The copy must not claim to go further than it does.
      expect(phone.copy, contains('"seq":$written,'));
      expect(phone.copy, isNot(contains('Another name')));

      await phone.kill();
      await phone.start();
      await phone.online();
      expect(hello()['seq'], written);
      expect(gotEverything(), isFalse);
      server.expectLikeNew(phone);
    });

    test('asks for the same again when the line drops first', () async {
      final network = await FakeNetwork.to(server);
      addTearDown(network.close);
      final phone = Phone(network.address, timing: sleepy);
      await phone.signIn('cust');
      final left = server.seq;
      phone.app.setActive(false);
      await until(() => server.liveCount == 0);
      await rename('p0', 'New name');
      final gate = server.frameGate = Completer();
      phone.app.setActive(true);
      for (var i = 2; i < 5; i++) {
        await until(() => server.links.length == i);
        network.cut();
      }
      await until(() => server.links.length == 5);
      gate.complete();
      await phone.online();
      expect(server.links.skip(1).map((l) => l.hello['seq']), everyElement(left));
      expect(gotEverything(), isFalse);
      server.expectLikeNew(phone);
    });

    test('finds what a command changed when that returns', () async {
      final phone = await server.phoneOf('cust', timing: sleepy);
      phone.app.setActive(false);
      await until(() => server.liveCount == 0);
      await server.as('shop1').setShopOpen(false);
      final gate = server.frameGate = Completer();
      phone.app.setActive(true);
      await until(() => server.links.length == 2);
      var isDone = false;
      final done = phone.app.toggleFavourite('p1').then((_) => isDone = true);
      await until(() => server.ran.isNotEmpty);
      await pause(100);
      expect(isDone, isFalse);
      expect(phone.app.link.value, Link.connecting);
      gate.complete();
      await done;
      expect(phone.me.favourites, ['p1']);
      expect(phone.app.db.shop.open, isFalse);
    });

    test('goes on from a copy that was folded up, and nothing in it is lost', () async {
      final phone = await server.phoneOf('cust');
      void add(String delta) => server.say('{"seq":${server.seq},"delta":$delta}');
      // Only the next version of the app will know what these are, and it may be installed
      // before the server is started again.
      add('{"puts":{"gifts":[{"id":"a","for":"me"},{"id":"b","for":"you"}]}}');
      final chat = await phone.app.openTicket(subject: 'Hello', text: 'Is anyone there?');
      for (var i = 0; i < 30; i++) {
        await phone.app.sendMessage(chat.id, text: '$i ${'ha' * 400}');
      }
      add('{"removes":{"gifts":["b"],"addresses":["home"]}}');
      await until(() => phone.app.db.all(Col.addresses).isEmpty);
      final whole = jsonEncode(phone.app.db.toJson());
      await phone.app.dispose();
      expect(phone.copy.split('\n'), hasLength(2));
      expect(phone.copy, contains('"gifts":[{"id":"a","for":"me"}]'));

      final left = server.seq;
      await server.as('shop1').setShopOpen(false);
      final app = await phone.start();
      expect(jsonEncode(app.db.toJson()), whole);
      await phone.online();
      expect(hello(), {'token': isA<String>(), 'run': server.run, 'seq': left});
      expect(gotEverything(), isFalse);
      expect(app.db.shop.open, isFalse);
      expect(app.db.all(Col.threads).single.messages, hasLength(31));
    });
  });

  group('everything comes again', () {
    test('after the server was started anew', () async {
      final phone = await server.phoneOf('cust', timing: sleepy);
      final before = server.run;
      await phone.away(() async {
        await server.stop();
        await server.as('cust').deleteAddress('home');
        await server.start();
      });
      expect(hello()['run'], before);
      expect(gotEverything(), isTrue);
      expect(phone.app.db.all(Col.addresses), isEmpty);
      server.expectLikeNew(phone);
      // The next time it goes on from there.
      await phone.away();
      expect(hello()['run'], isNot(before));
      expect(gotEverything(), isFalse);
    });

    test('after a backup was put back', () async {
      final phone = await server.phoneOf('cust', timing: sleepy);
      final backup = server.backup;
      final order = await phone.app.placeOrder(server.draft());
      await phone.away(() async {
        await server.stop();
        server.putBack(backup);
        await server.start();
        await rename('p0', 'New name');
      });
      // Another change has the number of the order now. Only the run tells them apart.
      expect(hello()['seq'], server.seq);
      expect(gotEverything(), isTrue);
      expect(phone.app.db.find(Col.orders, order.id), isNull);
      server.expectLikeNew(phone);
    });

    test('when the phone claims to know more than the server', () async {
      final phone = await server.phoneOf('cust');
      await phone.app.dispose();
      final seq = server.seq;
      phone.copy = phone.copy.replaceFirst('"seq":$seq', '"seq":${seq + 5}');
      await phone.start();
      await phone.online();
      expect(hello()['seq'], seq + 5);
      expect(gotEverything(), isTrue);
      await phone.start();
      await phone.online();
      expect(hello()['seq'], seq);
    });

    test('when the server no longer knows what changed', () async {
      final phone = await server.phoneOf('cust', timing: sleepy);
      await phone.away(() async {
        await rename('p0', 'New name');
        server.forgetChanges();
        await server.as('shop1').setShopOpen(false);
      });
      expect(hello()['run'], server.run);
      expect(gotEverything(), isTrue);
      server.expectLikeNew(phone);
    });

    for (final how in ['from the background', 'after a restart']) {
      test('once in two weeks, so that finished work of long ago goes, $how', () async {
        final cust = server.as('cust'), boss = server.as('boss');
        final order = await cust.placeOrder(server.draft());
        await cust.cancelOrder(order.id, 'I found one at home.');
        await boss.creditWallet('cust', Money.of(70), 'A gift');
        final phone = Phone(server.address, timing: sleepy, clock: () => server.now);
        final start = server.now;
        void go(int day) => server.now = start.add(Duration(days: day));

        /// Whether the phone gets everything when it comes back on this [day].
        Future<bool> comesBack(int day) async {
          Future<void> meanwhile() async {
            go(day);
            await boss.creditWallet('cust', Money.of(1), 'A gift');
          }

          if (how == 'from the background') {
            await phone.away(meanwhile);
          } else {
            await phone.app.dispose();
            await meanwhile();
            await phone.start();
            await phone.online();
          }
          final sum = balanceOf(server.db, 'cust', LedgerKind.wallet);
          expect(balanceOf(phone.app.db, 'cust', LedgerKind.wallet), sum);
          server.expectLikeNew(phone, reason: 'day $day');
          return gotEverything();
        }

        go(90);
        await phone.signIn('boss');
        expect(phone.app.db.find(Col.orders, order.id), isNotNull);
        expect(await comesBack(95), isFalse);
        expect(await comesBack(102), isFalse);
        // Too old for a new phone by now, but this one had it already.
        expect(phone.app.db.find(Col.orders, order.id), isNotNull);
        expect(await comesBack(105), isTrue);
        expect(phone.app.db.find(Col.orders, order.id), isNull);
        expect(await comesBack(106), isFalse);
      });
    }

    test('when the clock of the phone was set back', () async {
      var now = DateTime(2026, 6, 15, 11);
      final phone = Phone(server.address, timing: sleepy, clock: () => now);
      await phone.signIn('cust');
      now = DateTime(2020);
      await phone.away();
      expect(hello().keys, ['token']);
      now = now.add(const Duration(days: 1));
      await phone.away();
      expect(hello().keys, ['token', 'run', 'seq']);
    });

    test('for the next person on the same phone', () async {
      final phone = await server.phoneOf('shop1');
      await phone.saved();
      final copy = phone.copy;
      await phone.app.signIn(people['cust']!, password);
      expect(phone.me.id, 'cust');
      expect(hello().keys, ['token']);
      server.expectLikeNew(phone);

      // Not even if the copy of the last one was still there.
      await phone.saved();
      await phone.kill();
      phone.copy = copy;
      await phone.start();
      expect(phone.me.id, 'cust');
      expect(hello().keys, ['token']);
      server.expectLikeNew(phone);
    });

    test('when the server never said which run it is', () async {
      final all = server.engine.snapshot((id: 'cust', role: Role.customer));
      server.openings.add({'seq': server.seq, 'delta': all.toJson()});
      final phone = await server.phoneOf('cust', timing: sleepy);
      server.expectLikeNew(phone);
      await phone.away();
      expect(hello().keys, ['token']);
      await phone.away();
      expect(hello().keys, ['token', 'run', 'seq']);
    });

    for (final isAway in [false, true]) {
      test('when an account is approved${isAway ? ' while the phone is away' : ''}', () async {
        final phone = server.phone(timing: sleepy);
        final app = await phone.start();
        await app.signUp(
          const SignUp(
            name: 'Ravi Shetty',
            phone: '5550000022',
            password: 'chutney7',
            role: Role.shopkeeper,
          ),
        );
        expect(app.db.all(Col.products), isEmpty);
        Future<void> approve() => server.as('boss').setUserStatus(phone.me.id, UserStatus.active);
        if (isAway) {
          await phone.away(approve);
          expect(hello().keys, ['token', 'run', 'seq']);
          expect(gotEverything(), isTrue);
        } else {
          await approve();
          await until(() => phone.me.status == UserStatus.active);
        }
        server.expectLikeNew(phone);

        final left = server.seq;
        await phone.away(() => rename('p0', 'New name'));
        expect(hello(), {'token': isA<String>(), 'run': server.run, 'seq': left});
        expect(gotEverything(), isFalse);
        server.expectLikeNew(phone);
      });
    }
  });

  group('a small first message is refused, and everything comes instead,', () {
    test('when the phone did not ask for it', () async {
      server.openings.add({
        'seq': server.seq,
        'run': server.run,
        'delta': {
          'puts': {
            'users': [server.db.get(Col.users, 'cust').toJson()],
          },
        },
      });
      final phone = await server.phoneOf('cust');
      expect(server.links.map((l) => l.hello.keys), everyElement(['token']));
      expect(server.links, hasLength(2));
      server.expectLikeNew(phone);
    });

    final odd = <String, Json Function(FakeServer)>{
      'from another run': (s) => {'seq': s.seq, 'run': 'another'},
      'without its run': (s) => {'seq': s.seq},
      'from before the phone left': (s) => {'seq': s.seq - 1, 'run': s.run},
    };
    odd.forEach((name, message) {
      test('when it is $name', () async {
        final phone = await server.phoneOf('cust', timing: sleepy);
        await phone.app.toggleFavourite('p1');
        void expectAll() => expect(phone.app.db.all(Col.products), hasLength(2));
        phone.app.changes.listen((_) => expectAll());
        phone.app.link.addListener(expectAll);
        server.openings.add({
          ...message(server),
          'delta': {
            'removes': {
              'products': ['p0'],
            },
          },
        });
        await phone.away();
        final [_, refused, last] = server.links;
        expect(refused.hello.keys, ['token', 'run', 'seq']);
        expect(last.hello.keys, ['token']);
        server.expectLikeNew(phone);
        // That is behind them now.
        await phone.away();
        expect(hello().keys, ['token', 'run', 'seq']);
        expect(gotEverything(), isFalse);
      });
    });
  });
}

/// Takes its time to write, until [gate] opens.
final class SlowFiles extends OpenFiles {
  Completer<void>? gate;
  int waiting = 0;

  @override
  Future<void> writeBytes(String name, Uint8List bytes) async {
    if (gate case final gate?) {
      waiting++;
      await gate.future;
    }
    await super.writeBytes(name, bytes);
  }
}
