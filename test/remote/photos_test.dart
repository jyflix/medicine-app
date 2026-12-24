import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion_core/pillion_core.dart';

import 'fake_server.dart';
import 'support.dart';

/// Something that starts like a JPEG and is [size] bytes long.
Uint8List photo([int size = 2000]) => Uint8List(size)
  ..setAll(0, [0xFF, 0xD8, 0xFF, 0xE0])
  ..fillRange(4, size, size % 251);

void main() {
  late FakeServer server;
  setUp(() async => server = await openShop());

  Future<void> show(Phone shop, String id) => shop.app
      .saveProduct(server.db.get(Col.products, 'p0').copyWith(photo: () => id))
      .then((_) {});

  test('a photo reaches the others, and each phone fetches it only once', () async {
    final shop = await server.phoneOf('shop1');
    final bytes = photo();
    final id = await shop.app.putPhoto(bytes);
    expect(server.photos[id]!.bytes, bytes);
    expect(server.photos[id]!.type, 'image/jpeg');
    expect(await shop.app.photo(id), bytes);
    expect(server.asked('GET /v1/photos/$id'), 0);
    await show(shop, id);

    final phone = await server.phoneOf('cust');
    final seen = await Future.wait([phone.app.photo(id), phone.app.photo(id)]);
    expect(seen, [bytes, bytes]);
    expect(await phone.app.photo(id), bytes);
    expect(server.asked('GET /v1/photos/$id'), 1);

    // It is there the next time too, even without a connection.
    await until(() => (phone.files as OpenFiles).all.containsKey('server/photos/$id'));
    await server.stop();
    await phone.start();
    expect(await phone.app.photo(id), bytes);
  });

  test('PNG and WebP work too', () async {
    final shop = await server.phoneOf('shop1');
    final png = Uint8List.fromList([0x89, ...'PNG\r\n'.codeUnits, 0x1A, 0x0A, 1, 2, 3]);
    final webp = Uint8List.fromList([...'RIFF'.codeUnits, 1, 2, 3, 4, ...'WEBPVP8'.codeUnits]);
    expect(server.photos[await shop.app.putPhoto(png)]!.type, 'image/png');
    expect(server.photos[await shop.app.putPhoto(webp)]!.type, 'image/webp');
  });

  test('something else, or something too large, is not even sent', () async {
    final shop = await server.phoneOf('shop1');
    final pdf = Uint8List.fromList('%PDF-1.7'.codeUnits);
    await expectLater(shop.app.putPhoto(pdf), throwsFault('bad-input'));
    await expectLater(shop.app.putPhoto(Uint8List(0)), throwsFault('bad-input'));
    await expectLater(shop.app.putPhoto(photo((6 << 20) + 1)), throwsFault('too-large'));
    expect(server.asked('POST /v1/photos'), 0);
    await shop.app.putPhoto(photo(6 << 20));
  });

  test('a prescription is only for its owner and the pharmacist', () async {
    final phone = await server.phoneOf('cust');
    final id = await phone.app.putPhoto(photo());
    await phone.app.addPrescription(patientName: 'Meera', photos: [id]);
    final shop = await server.phoneOf('shop1');
    final stranger = await server.phoneOf('other');
    expect(await shop.app.photo(id), photo());
    expect(await stranger.app.photo(id), isNull);
    expect((stranger.files as OpenFiles).all.keys, isNot(contains('server/photos/$id')));
  });

  test('a photo that cannot be reached is missing only for now', () async {
    final shop = await server.phoneOf('shop1');
    final id = await shop.app.putPhoto(photo());
    await show(shop, id);
    final phone = await server.phoneOf('cust');
    await server.stop();
    expect(await phone.app.photo(id), isNull);
    await server.start();
    await until(() => phone.app.link.value == Link.online);
    expect(await phone.app.photo(id), photo());
  });

  test('strange names never leave the phone', () async {
    final phone = await server.phoneOf('cust');
    for (final id in [
      '',
      'sample:1',
      'pic_',
      'pic_../../hello',
      'pic_1/../../signout',
      'pic_a b',
    ]) {
      expect(await phone.app.photo(id), isNull, reason: id);
    }
    expect(server.requests.where((r) => r.contains('/photos')), isEmpty);
  });

  test('a damaged photo on the phone is fetched again', () async {
    final shop = await server.phoneOf('shop1');
    final id = await shop.app.putPhoto(photo());
    await until(() => (shop.files as OpenFiles).all.containsKey('server/photos/$id'));
    (shop.files as OpenFiles).all['server/photos/$id'] = Uint8List(5);
    await shop.start();
    expect(await shop.app.photo(id), photo());
  });

  test('a full page of photos leaves room for commands', () async {
    final shop = await server.phoneOf('shop1');
    final ids = [for (var i = 0; i < 12; i++) await shop.app.putPhoto(photo(100 + i))];
    // Another start, so that none of them is on the phone.
    final tablet = await server.phoneOf('shop1');
    server.replyDelay = const Duration(milliseconds: 500);
    int asked() => server.requests.where((r) => r.startsWith('GET /v1/photos/')).length;
    var isDone = false;
    final page = Future.wait(ids.map(tablet.app.photo)).whenComplete(() => isDone = true);
    await until(() => asked() == 4);
    await pause(50);
    expect(asked(), 4);
    await tablet.app.setShopOpen(false);
    expect(isDone, isFalse);
    expect((await page).map((bytes) => bytes?.length), [for (var i = 0; i < 12; i++) 100 + i]);
  });

  test('only the last ones stay on the phone', () async {
    final shop = await server.phoneOf('shop1');
    final ids = [for (var i = 0; i < 12; i++) await shop.app.putPhoto(photo((6 << 20) - i))];
    final files = (shop.files as OpenFiles).all;
    await until(() => files.containsKey('server/photos/${ids.last}'));
    final kept = [
      for (final id in ids)
        if (files.containsKey('server/photos/$id')) id,
    ];
    expect(kept, ids.skip(2));
    expect((await shop.app.photo(ids.first))?.length, 6 << 20);
  });

  test('signing out takes every photo off the phone', () async {
    final phone = await server.phoneOf('cust');
    final id = await phone.app.putPhoto(photo());
    final files = (phone.files as OpenFiles).all;
    await until(() => files.containsKey('server/photos/$id'));

    // One is still on its way when they leave.
    final late = await (await server.phoneOf('cust')).app.putPhoto(photo(300));
    server.replyDelay = const Duration(milliseconds: 500);
    final coming = phone.app.photo(late);
    await until(() => server.asked('GET /v1/photos/$late') == 1);
    await phone.app.signOut();
    expect(await coming, isNull);
    expect(files, isEmpty);
    expect(await phone.app.photo(id), isNull);

    // The same goes for what an earlier run of the app has left.
    server.replyDelay = Duration.zero;
    await phone.app.signIn(people['cust']!, password);
    expect(await phone.app.photo(id), photo());
    await until(() => files.containsKey('server/photos/$id'));
    await phone.start();
    await phone.app.signOut();
    expect(files, isEmpty);
  });
}
