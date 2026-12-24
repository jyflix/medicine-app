import 'dart:convert';
import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/remote_backend.dart';
import 'package:pillion_core/pillion_core.dart';

import 'fake_server.dart';
import 'photos_test.dart' show photo;
import 'support.dart';

const copy = 'server/copy.json';

void main() {
  late FakeServer server;
  setUp(() async => server = await openShop());

  test('the app opens at once without a connection, and catches up later', () async {
    final phone = await server.phoneOf('cust');
    final order = await phone.app.placeOrder(server.draft());
    final before = jsonEncode(phone.app.db.toJson());
    await phone.app.dispose();
    await server.stop();

    final time = Stopwatch()..start();
    final app = await phone.start();
    expect(time.elapsedMilliseconds, lessThan(3000));
    expect(app.session.value?.userId, 'cust');
    expect(app.session.value?.role, Role.customer);
    expect(jsonEncode(app.db.toJson()), before);
    expect(app.link.value, Link.connecting);
    await until(() => app.link.value == Link.offline);

    await server.start();
    await server.as('shop1').acceptOrder(order.id);
    await until(() => app.link.value == Link.online);
    expect(app.db.get(Col.orders, order.id).status, OrderStatus.accepted);
  });

  test('what happened last is saved when the app goes out of sight', () async {
    final phone = await server.phoneOf('cust');
    await until(() => phone.secrets.all.isNotEmpty);
    await phone.app.toggleFavourite('p1');
    final files = phone.files as OpenFiles;
    expect(files.all[copy], isNot(contains('"favourites":["p1"]')));
    phone.app.setActive(false);
    await until(() => '${files.all[copy]}'.contains('"favourites":["p1"]'));
  });

  test('and now and then while it is in use', () async {
    final phone = await server.phoneOf(
      'cust',
      timing: const RemoteTiming(saveAfter: Duration(milliseconds: 100)),
    );
    await phone.app.toggleFavourite('p1');
    final files = phone.files as OpenFiles;
    await until(() => '${files.all[copy]}'.contains('"favourites":["p1"]'));
  });

  test('a long day of changes is folded up', () async {
    final phone = await server.phoneOf('cust');
    final chat = await phone.app.openTicket(subject: 'Hello', text: 'Is anyone there?');
    // The whole chat comes along with every message, so this adds up quickly.
    for (var i = 0; i < 30; i++) {
      await phone.app.sendMessage(chat.id, text: '$i ${'ha' * 400}');
    }
    final whole = jsonEncode(phone.app.db.toJson());
    await phone.app.dispose();
    final saved = '${(phone.files as OpenFiles).all[copy]}';
    expect(saved.length, lessThan(whole.length * 1.2));

    await server.stop();
    final app = await phone.start();
    expect(jsonEncode(app.db.toJson()), whole);
  });

  group('a damaged copy', () {
    final damage = <String, String Function(String)>{
      'cut short': (text) => text.substring(0, text.length ~/ 2),
      'empty': (_) => '',
      'of nothing': (_) => '{}',
      'from someone else': (text) => text.replaceFirst('"userId":"cust"', '"userId":"other"'),
      'without its owner': (text) => text.replaceFirst('{"id":"cust"', '{"id":"nobody"'),
    };
    damage.forEach((name, spoil) {
      test('$name is thrown away, and the data comes from the server', () async {
        final phone = await server.phoneOf('cust');
        await phone.app.dispose();
        final files = phone.files as OpenFiles;
        final good = files.all[copy]! as String;
        final bad = files.all[copy] = spoil(good);
        expect(bad, isNot(good));

        final app = await phone.start();
        expect(app.session.value?.userId, 'cust');
        expect(jsonEncode(app.db.toJson()), jsonEncode(server.rowsFor('cust')));
        expect(app.link.value, Link.online);
      });
    });

    test('holds up a start without a connection only for a moment', () async {
      final phone = await server.phoneOf('cust');
      await phone.app.dispose();
      (phone.files as OpenFiles).all[copy] = 'nonsense';
      await server.stop();
      phone.timing = const RemoteTiming(
        start: Duration(milliseconds: 200),
        firstRetry: Duration(milliseconds: 20),
        lastRetry: Duration(milliseconds: 100),
      );
      final app = await phone.start();
      expect(app.session.value, isNull);
      expect(app.db.hasShop, isFalse);
      await server.start();
      await until(() => app.session.value != null);
      expect(phone.me.id, 'cust');
    });
  });

  test('a token is never shown to another server', () async {
    final phone = await server.phoneOf('cust');
    await phone.app.dispose();
    final elsewhere = await openShop();
    final moved = Phone(elsewhere.address, files: phone.files);
    moved.secrets.all.addAll(phone.secrets.all);
    final app = await moved.start();
    await pause(100);
    expect(app.session.value, isNull);
    expect(elsewhere.requests, isEmpty);
    expect((phone.files as OpenFiles).all, isEmpty);
    expect(moved.secrets.all, isEmpty);
  });

  test('a token from before the app was installed again does not count', () async {
    final phone = await server.phoneOf('cust');
    await phone.app.dispose();
    (phone.files as OpenFiles).all.clear();
    final app = await phone.start();
    await pause(100);
    expect(app.session.value, isNull);
    expect(phone.secrets.all, isEmpty);
  });

  test('a full phone does not stop the app, and can still be emptied', () async {
    final files = FullFiles();
    final phone = await server.phoneOf('cust', files: files);
    for (var i = 0; i < 3; i++) {
      await phone.app.putPhoto(photo(100 + i));
    }
    await until(() => files.all.length == 5);
    files.isFull = true;
    await phone.app.toggleFavourite('p1');
    expect(phone.me.favourites, ['p1']);
    await phone.app.putPhoto(photo(200));
    phone.app.setActive(false);
    phone.app.setActive(true);
    await phone.app.signOut();
    expect(phone.app.session.value, isNull);
    expect(files.all.keys, isEmpty);
  });
}

final class FullFiles extends OpenFiles {
  bool isFull = false;

  @override
  Future<void> writeText(String name, String text) => _write(() => super.writeText(name, text));
  @override
  Future<void> writeBytes(String name, Uint8List bytes) =>
      _write(() => super.writeBytes(name, bytes));

  Future<void> _write(Future<void> Function() write) async =>
      isFull ? throw const FileSystemException('No space left on device') : await write();
}
