import 'dart:io';
import 'dart:typed_data';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/src/books.dart';
import 'package:pharmacy_server/src/disk.dart';
import 'package:test/test.dart';

import 'support.dart';

final noon = DateTime(2026, 6, 15, 12);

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

    test('goes when its owner sends twenty more that nothing uses either', () async {
      final cust = await server.phone('cust'), other = await server.phone('other');
      final first = await cust.addPhoto(), theirs = await other.addPhoto();
      final used = await cust.addPhoto();
      await cust.addPrescription(patientName: 'Asha', photos: [used]);
      final later = [for (var i = 0; i < 19; i++) await cust.addPhoto()];
      expect((await fetch(cust, first)).status, 200);

      later.add(await cust.addPhoto());
      expect((await fetch(cust, first)).outcome, '404 not-found');
      expect(fileOf(first).existsSync(), isFalse);
      final late = await cust.tryCall('addPrescription', {
        'patientName': 'Asha',
        'photos': [first],
      });
      expect((late.outcome, late.json['message']), ('400 bad-input', 'Upload the photo again.'));
      for (final id in [used, ...later]) {
        expect((await fetch(cust, id)).status, 200);
      }
      expect((await fetch(other, theirs)).status, 200);
    });

    test('goes when everybody together has sent two hundred more', () async {
      // As many people as it takes, each with a few.
      final server = await TestServer.start(
        fill: (books) {
          for (var i = 0; i < 200; i++) {
            final id = 'pic_old$i';
            books.photos[id] = Photo(id: id, userId: 'cust${i % 40}', type: 'image/jpeg', at: noon);
          }
        },
      );
      for (final name in ['pic_old0', 'pic_old1']) {
        File('${server.folder.path}/photos/$name').writeAsBytesSync(jpeg);
      }
      final cust = await server.phone('cust');
      final mine = await cust.addPhoto();
      final kept = (await server.onDisk()).books.photos.keys;
      expect(kept, hasLength(200));
      expect([kept.first, kept.last], ['pic_old1', mine]);
      final files = Directory('${server.folder.path}/photos').listSync();
      expect(files.map((f) => f.uri.pathSegments.last), unorderedEquals(['pic_old1', mine]));
    });

    test('is not taken when the disk is almost full, so that the shop can go on', () async {
      final cust = await server.phone('cust');
      server.room = (512 << 20) - 1;
      for (var i = 0; i < 2; i++) {
        expect((await cust.send('POST', '/v1/photos', body: jpeg)).outcome, '507 no-room');
      }
      expect(Directory('${server.folder.path}/photos').listSync(), isEmpty);
      expect(server.said.single, contains('The disk is almost full'));
      await cust.order();

      server.room = 512 << 20;
      expect((await fetch(cust, await cust.addPhoto())).status, 200);
    });

    test('that fills the disk on its way is not kept', () async {
      final cust = await server.phone('cust');
      server.room = 1 << 30;
      final half = await RudePhone.say(
        server,
        'POST /v1/photos HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer ${cust.token}\r\n'
        'Content-Length: 5000\r\n\r\nhalf',
      );
      final folder = Directory('${server.folder.path}/photos');
      Future<void> until(bool Function(int files) test) async {
        for (var i = 0; i < 200 && !test(folder.listSync().length); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(test(folder.listSync().length), isTrue);
      }

      await until((files) => files == 1);
      server.room = 0;
      half.write('more');
      await until((files) => files == 0);
      expect(server.said, hasLength(1));
      half.leave();
    });

    test('is not found when its file is lost', () async {
      final cust = await server.phone('cust');
      final id = await cust.addPhoto();
      fileOf(id).deleteSync();
      expect((await fetch(cust, id)).outcome, '404 not-found');
      expect(server.said, isEmpty);
    });
  });

  test('the system says how much room there is', () async {
    final folder = Directory.systemTemp;
    final df = await Process.run('df', ['--output=avail', '-B1', folder.path]);
    final room = int.parse('${df.stdout}'.trim().split('\n').last);
    // Others write to the same disk meanwhile.
    expect(roomIn(folder), closeTo(room, 1 << 30));
    expect(roomIn(Directory('${folder.path}/not-there')), isNull);
  }, testOn: 'linux');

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
