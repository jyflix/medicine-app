import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'fake_server.dart';
import 'support.dart';

/// The shop has a new version, and somebody has not updated the app yet.
void main() {
  for (final (size, products) in [('small', 2), ('large', 2000)]) {
    group('a $size shop with a server that is too new', () {
      late FakeServer server;
      setUp(() async => server = await openShop(products: products));

      Future<void> update({int protocol = 2}) async {
        await server.stop();
        server.protocol = protocol;
        await server.start();
      }

      test('leaves the phone as it was, and nobody signs out', () async {
        final phone = await server.phoneOf('cust');
        final order = await phone.app.placeOrder(server.draft());
        final before = jsonEncode(phone.app.db.toJson());
        await phone.saved();
        await update();
        await server.as('shop1').acceptOrder(order.id);
        await until(() => phone.app.link.value == Link.outdated);

        // It does not knock again and again, and says why nothing goes.
        final knocks = server.links.length;
        await pause(500);
        expect(server.links, hasLength(knocks));
        await expectLater(phone.app.toggleFavourite('p1'), throwsFault('newer-server'));
        expect(server.ran, isNot(contains('toggleFavourite')));
        expect(jsonEncode(phone.app.db.toJson()), before);

        // Neither coming back to the app nor a new start changes that.
        phone.app.setActive(false);
        phone.app.setActive(true);
        expect(phone.app.link.value, Link.outdated);
        await until(() => server.links.length == knocks + 1);
        await phone.start();
        await until(() => phone.app.link.value == Link.outdated);
        expect(server.links, hasLength(knocks + 2));
        expect(phone.app.session.value?.userId, 'cust');
        expect(jsonEncode(phone.app.db.toJson()), before);

        // As if the app had been updated.
        await update(protocol: 1);
        phone.app.setActive(false);
        phone.app.setActive(true);
        await phone.online();
        expect(phone.app.db.get(Col.orders, order.id).status, OrderStatus.accepted);
        await phone.app.toggleFavourite('p1');
        server.expectLikeNew(phone);
      });

      test('tells whoever signs in, and keeps nothing of theirs', () async {
        await update();
        final phone = server.phone();
        await phone.start();
        await expectLater(phone.app.signIn(people['cust']!, password), throwsFault('newer-server'));
        expect(phone.app.session.value, isNull);
        expect(phone.app.link.value, Link.online);
        await until(() => server.sessionCount == 0);
        expect(phone.secrets.all, isEmpty);
        expect(phone.copy, isEmpty);
      });
    });
  }

  test('what a newer server says need not make sense to this app', () async {
    final server = await openShop();
    final phone = await server.phoneOf('cust');
    server.openings.add({
      'protocol': 2,
      'delta': {
        'puts': {
          'orders': ['in another way'],
        },
      },
    });
    server.hangUp('cust', 1001);
    await until(() => phone.app.link.value == Link.outdated);
    expect(phone.app.db.all(Col.addresses), isNotEmpty);
  });
}
