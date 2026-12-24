import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestServer server;
  setUp(() async => server = await TestServer.start());

  Future<int> statusOf(Phone phone) async => (await phone.tryCall('clearNotices')).status;

  test('a session lasts sixty days from when it was used last', () async {
    final cust = await server.phone('cust');
    for (var i = 0; i < 3; i++) {
      server.pass(const Duration(days: 59));
      expect(await statusOf(cust), 200);
    }
    server.pass(const Duration(days: 60, hours: 25));
    expect((await cust.tryCall('clearNotices')).outcome, '401 signed-out');
  });

  test('a phone that only listens stays signed in too', () async {
    final cust = await server.phone('cust');
    await (await cust.live()).reach(0);
    for (var day = 0; day < 100; day++) {
      server.pass(const Duration(days: 1));
      await server.server.keepHouse();
    }
    expect(await statusOf(cust), 200);
  });

  test('sessions that are over are forgotten', () async {
    await server.phone('cust');
    final boss = await server.phone('boss');
    server.pass(const Duration(days: 40));
    await statusOf(boss);
    server.pass(const Duration(days: 40));
    await server.server.keepHouse();
    final kept = (await server.onDisk()).books.sessions.values;
    expect(kept.map((s) => s.userId), ['boss']);
  });

  test('sessions go on after a restart', () async {
    final cust = await server.phone('cust');
    final gone = await server.phone('cust');
    await gone.send('POST', '/v1/signout');
    await server.restart();
    expect(await statusOf(cust), 200);
    expect(await statusOf(gone), 401);
  });

  test('one person can use ten devices, and the one left alone longest gives way', () async {
    final phones = <Phone>[];
    for (var i = 0; i < 10; i++) {
      phones.add(await server.phone('cust'));
      server.pass(const Duration(days: 2));
    }
    expect(await statusOf(phones[0]), 200);
    phones.add(await server.phone('cust'));
    expect([for (final phone in phones) await statusOf(phone)], [200, 401, ...List.filled(9, 200)]);
    expect(await statusOf(await server.phone('other')), 200);
  });

  test('tokens are long, never the same, and never written down', () async {
    final phones = [for (var i = 0; i < 5; i++) await server.phone('cust')];
    await phones.first.order();
    expect(phones.map((p) => p.token).toSet(), hasLength(5));
    expect(phones.map((p) => base64Url.decode('${p.token}=').length), everyElement(32));
    await server.restart();
    final files = server.folder.listSync(recursive: true).whereType<File>().toList();
    expect(files.length, greaterThan(3));
    for (final file in files) {
      final text = latin1.decode(file.readAsBytesSync());
      for (final phone in phones) {
        expect(text, isNot(contains(phone.token)), reason: file.path);
      }
      expect(text, isNot(contains(secret)), reason: file.path);
    }
  });

  test('a token is all or nothing', () async {
    final cust = await server.phone('cust');
    Future<int> show(String authorization) async => (await server.send(
      'POST',
      '/v1/call/clearNotices',
      headers: {'authorization': authorization},
    )).status;
    expect(await show('Bearer ${cust.token}'), 200);
    expect(await show('bearer ${cust.token}'), 200);
    for (final wrong in [
      cust.token,
      'Basic ${cust.token}',
      'Bearer',
      'Bearer ',
      'Bearer ${cust.token}x',
      'Bearer ${cust.token.substring(1)}',
      'Bearer ${cust.token.toUpperCase()}',
      // What a stolen backup holds instead of the token.
      'Bearer ${(await server.onDisk()).books.sessions.keys.first}',
    ]) {
      expect(await show(wrong), 401, reason: wrong);
    }
  });
}
