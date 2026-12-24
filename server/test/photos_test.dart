import 'dart:io';
import 'dart:typed_data';

import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestServer server;
  setUp(() async => server = await TestServer.start());

  File fileOf(String id) => File('${server.folder.path}/photos/$id');

  Future<Answer> fetch(Phone phone, String id) => phone.send('GET', '/v1/photos/$id');

  group('who may see', () {
    late Map<String, Phone> phones;
    setUp(() async {
      phones = {for (final who in phoneOf.keys) who: await server.phone(who)};
      phones['newcomer'] = await server.applicant();
    });

    Future<Set<String>> viewersOf(String id) async => {
      for (final MapEntry(key: who, value: phone) in phones.entries)
        if ((await fetch(phone, id)).status == 200) who,
    };

    test('a photo that is not used yet: whoever sent it', () async {
      for (final MapEntry(key: who, value: phone) in phones.entries) {
        expect(await viewersOf(await phone.addPhoto()), {who});
      }
      expect(
        (await server.send('GET', '/v1/photos/${await phones['cust']!.addPhoto()}')).outcome,
        '401 signed-out',
      );
    });

    test('a prescription: its owner and the people who check it', () async {
      final cust = phones['cust']!;
      final id = await cust.addPhoto();
      final rx = await cust.addPrescription(patientName: 'Asha', photos: ['sample:1', id]);
      expect(await viewersOf(id), {'cust', 'shop1'});
      await cust.deletePrescription(rx.id);
      expect(await viewersOf(id), {'cust'});
    });

    test('a photo in the chat of an order: everybody who takes part', () async {
      final cust = phones['cust']!, shop1 = phones['shop1']!, ride1 = phones['ride1']!;
      final order = await cust.order();
      await shop1.acceptOrder(order.id);
      await shop1.setLinePacked(order.id, 'para', true);
      await shop1.packOrder(order.id);
      await ride1.takeJob(order.id);
      final chat = await cust.orderChat(order.id);
      final id = await cust.addPhoto();
      await cust.sendMessage(chat.id, photo: id);
      expect(await viewersOf(id), {'cust', 'shop1', 'ride1', 'boss', 'help'});
      // The rider only takes part until the delivery is over.
      await shop1.cancelOrder(order.id, 'Out of stock');
      expect(await viewersOf(id), {'cust', 'shop1', 'boss', 'help'});
    });

    test('a photo in a question to support: who asked and who answers', () async {
      final ride1 = phones['ride1']!;
      final id = await ride1.addPhoto();
      await ride1.openTicket(subject: 'My bag', text: 'It is torn', photo: id);
      expect(await viewersOf(id), {'ride1', 'boss', 'help'});
    });

    test('a photo of a product: everybody who is signed in', () async {
      final boss = phones['boss']!;
      final id = await boss.addPhoto();
      final live = await boss.live();
      await live.reach(0);
      final para = live.db.get(Col.products, 'para');
      await boss.saveProduct(para.copyWith(photo: () => id));
      expect(await viewersOf(id), phones.keys.toSet());
      // Old orders still show it.
      await boss.setProductActive('para', false);
      expect(await viewersOf(id), phones.keys.toSet());
    });
  });

  test('only people who may see a photo can pass it on', () async {
    final cust = await server.phone('cust');
    final other = await server.phone('other');
    final shop1 = await server.phone('shop1');
    final id = await cust.addPhoto();
    await cust.addPrescription(patientName: 'Asha', photos: [id]);

    // Otherwise a guess, or an id seen somewhere, would open someone else's prescription.
    final question = {'subject': 'Hello', 'topic': '', 'text': 'Look', 'photo': id};
    expect((await other.tryCall('openTicket', question)).outcome, '400 bad-input');
    final asTheirs = {
      'patientName': 'Me',
      'photos': [id],
    };
    expect((await other.tryCall('addPrescription', asTheirs)).outcome, '400 bad-input');
    expect((await fetch(other, id)).outcome, '404 not-found');
    // The same answer as for one that does not exist.
    question['photo'] = 'pic_doesnotexist0000';
    expect((await other.tryCall('openTicket', question)).outcome, '400 bad-input');

    final order = await cust.order();
    final chat = await cust.orderChat(order.id);
    await shop1.sendMessage(chat.id, text: 'This one?', photo: id);
    expect((await fetch(await server.phone('help'), id)).status, 200);
  });

  group('a photo', () {
    test('comes back as it was sent', () async {
      final cust = await server.phone('cust');
      final kinds = {'image/jpeg': jpeg, 'image/png': png, 'image/webp': webp};
      for (final MapEntry(key: type, value: picture) in kinds.entries) {
        final id = await cust.addPhoto(picture);
        expect(id, matches(r'^pic_[a-z0-9]{16}$'));
        await server.restart();
        final answer = await fetch(cust, id);
        expect(answer.bytes, picture);
        expect(answer.headers.contentType?.mimeType, type);
        expect(answer.headers.value('x-content-type-options'), 'nosniff');
      }
    });

    test('has to be one, whatever the phone calls it', () async {
      final cust = await server.phone('cust');
      final page = '<html><script>alert(1)</script></html>'.codeUnits;
      for (final bytes in [page, <int>[], jpeg.sublist(0, 2), webp.sublist(0, 11)]) {
        final answer = await cust.send(
          'POST',
          '/v1/photos',
          body: bytes,
          headers: {'content-type': 'image/jpeg'},
        );
        expect(answer.outcome, '400 bad-input');
      }
      expect(Directory('${server.folder.path}/photos').listSync(), isEmpty);
    });

    test('may have six megabytes and no more', () async {
      final cust = await server.phone('cust');
      final large = Uint8List(6 << 20)..setAll(0, jpeg);
      final id = await cust.addPhoto(large);
      expect((await fetch(cust, id)).bytes, hasLength(large.length));

      final tooLarge = await cust.send('POST', '/v1/photos', body: [...large, 0]);
      expect(tooLarge.outcome, '413 too-large');
      expect(Directory('${server.folder.path}/photos').listSync(), hasLength(1));
    });

    test('is deleted after a day when nothing uses it', () async {
      final cust = await server.phone('cust');
      final unused = await cust.addPhoto();
      final used = await cust.addPhoto();
      await cust.addPrescription(patientName: 'Asha', photos: [used]);
      final half = fileOf('pic_half.part')..createSync();
      final files = [fileOf(unused), fileOf(used), half];
      for (final file in files) {
        file.setLastModifiedSync(server.time);
      }

      server.pass(const Duration(hours: 23));
      await server.server.keepHouse();
      expect(files.every((f) => f.existsSync()), isTrue);

      server.pass(const Duration(hours: 2));
      await server.server.keepHouse();
      expect([for (final f in files) f.existsSync()], [false, true, false]);
      expect((await fetch(cust, unused)).outcome, '404 not-found');
      expect((await fetch(cust, used)).status, 200);
    });

    test('is not found when its file is lost', () async {
      final cust = await server.phone('cust');
      final id = await cust.addPhoto();
      fileOf(id).deleteSync();
      expect((await fetch(cust, id)).outcome, '404 not-found');
      expect(server.said, isEmpty);
    });
  });

  group('nobody can hold on to a connection', () {
    late Phone cust;
    setUp(() async {
      server = await TestServer.start(patience: const Duration(milliseconds: 500));
      cust = await server.phone('cust');
    });

    String ask(String line, String rest) =>
        '$line HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer ${cust.token}\r\n$rest\r\n';

    test('by sending half a photo', () async {
      final half = await RudePhone.say(
        server,
        '${ask('POST /v1/photos', 'Content-Length: 5000\r\n')}half',
      );
      await half.gone;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(Directory('${server.folder.path}/photos').listSync(), isEmpty);
      expect(server.said, isEmpty);
    });

    test('by not reading the answer', () async {
      final id = await cust.addPhoto(Uint8List(6 << 20)..setAll(0, jpeg));
      final sleepy = await RudePhone.say(server, ask('GET /v1/photos/$id', ''));
      sleepy.stopReading();
      await Future<void>.delayed(const Duration(seconds: 1));
      sleepy.readOn();
      await sleepy.gone;
      expect(sleepy.received, lessThan(6 << 20));
      expect(server.said, isEmpty);
    });
  });
}
