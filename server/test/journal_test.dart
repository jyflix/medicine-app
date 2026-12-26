import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/pharmacy_server.dart';
import 'package:pharmacy_server/src/journal.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Leaves rows the way they were saved, as these tests have made them up.
Object asItIs(String table, String id, Object row) => row;

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('pharmacy_journal_'));
  tearDown(() => folder.deleteSync(recursive: true));

  File at(String name) => File('${folder.path}/$name');
  Set<String> files() =>
      {for (final f in folder.listSync()) f.uri.pathSegments.last}..remove('lock');

  final warnings = <String>[];
  setUp(warnings.clear);

  /// What is in the folder: the number of the last change, and the value of the row `x`, which
  /// every change sets to its own number.
  Future<(int, Object?)> read([Reader reader = asItIs]) async {
    final journal = Journal(folder, warn: warnings.add);
    try {
      final saved = await journal.open(reader);
      return (saved!.seq, saved.tables['notes']?['x']);
    } finally {
      await journal.close();
    }
  }

  Matcher refuses(String because) =>
      throwsA(isA<StartProblem>().having((p) => p.message, 'message', contains(because)));

  Patch change(int seq, {bool soft = false}) => Patch(
    seq,
    puts: {
      'notes': {'x': seq, 'long $seq': 'some words with ₹ and é'},
    },
    removes: {
      'notes': ['long ${seq - 1}'],
    },
    soft: soft,
  );

  /// Writes [count] changes to a new journal. Those in [soft] are positions and the like.
  Future<void> write(int count, {Set<int> soft = const {}}) async {
    final journal = Journal(folder, warn: warnings.add);
    await journal.open(asItIs);
    await journal.rotate({
      'notes': {'x': 0, 'long 0': 'at first'},
    }, 0);
    for (var seq = 1; seq <= count; seq++) {
      await journal.save(change(seq, soft: soft.contains(seq)));
    }
    await journal.close();
  }

  group('a journal', () {
    test('gives back what was saved', () async {
      await write(3);
      final journal = Journal(folder, warn: warnings.add);
      final saved = await journal.open(asItIs);
      await journal.close();
      expect(saved!.seq, 3);
      expect(saved.tables, {
        'notes': {'x': 3, 'long 3': 'some words with ₹ and é'},
      });
      expect(warnings, isEmpty);
    });

    test('is empty at first', () async {
      final journal = Journal(folder, warn: warnings.add);
      expect(await journal.open(asItIs), isNull);
      await journal.close();
    });

    test('writes changes that come at the same time together', () async {
      final journal = Journal(folder, warn: warnings.add);
      await journal.open(asItIs);
      await journal.rotate({}, 0);
      await Future.wait([for (var seq = 1; seq <= 50; seq++) journal.save(change(seq))]);
      await journal.close();
      expect(at('journal-1.jsonl').readAsLinesSync().length, lessThan(5));
      expect(await read(), (50, 50));
    });

    test('takes nothing more once a change could not be saved', () async {
      final journal = Journal(folder, warn: warnings.add);
      await journal.open(asItIs);
      await journal.rotate({}, 0);
      await journal.save(change(1));
      final notJson = {
        'notes': {'x': Object()},
      };
      await expectLater(journal.save(Patch(2, puts: notJson, removes: {})), throwsA(anything));
      await expectLater(journal.save(change(3)), throwsA(anything));
      await expectLater(journal.close(), throwsA(anything));
      expect(await read(), (1, 1));
    });

    test('goes on in a new file while a snapshot is written', () async {
      final journal = Journal(folder, warn: warnings.add);
      await journal.open(asItIs);
      await journal.rotate({}, 0);
      final saves = [for (var seq = 1; seq <= 5; seq++) journal.save(change(seq))];
      final rotation = journal.rotate({
        'notes': {'x': 5, 'long 5': '…'},
      }, 5);
      saves.addAll([for (var seq = 6; seq <= 9; seq++) journal.save(change(seq))]);
      await Future.wait([...saves, rotation]);
      await journal.close();
      expect(files(), {
        'snapshot-1.jsonl',
        'journal-1.jsonl',
        'snapshot-2.jsonl',
        'journal-2.jsonl',
      });
      expect(await read(), (9, 9));

      // The one before it does as well, should the new one go bad.
      at('snapshot-2.jsonl').deleteSync();
      expect(await read(), (9, 9));
    });
  });

  group('after a power cut', () {
    test('the last line may end anywhere', () async {
      await write(3);
      final file = at('journal-1.jsonl');
      final whole = file.readAsBytesSync();
      final start = whole.sublist(0, whole.length - 1).lastIndexOf(10) + 1;
      for (var end = start; end < whole.length; end++) {
        file.writeAsBytesSync(whole.sublist(0, end));
        // Without its line break the line is still complete.
        final isWhole = end == whole.length - 1;
        expect(await read(), isWhole ? (3, 3) : (2, 2), reason: '$end of ${whole.length}');
      }
      expect(warnings.toSet().single, startsWith('The end of journal-1.jsonl was cut off'));
    });

    test('the last line may have holes', () async {
      await write(3);
      final file = at('journal-1.jsonl');
      final bytes = file.readAsBytesSync();
      file.writeAsBytesSync(bytes..fillRange(bytes.length - 40, bytes.length, 0));
      expect(await read(), (2, 2));
    });

    test('positions may be missing, but nothing that came before them', () async {
      await write(6, soft: {3, 4, 5, 6});
      final file = at('journal-1.jsonl');
      final lines = file.readAsLinesSync();
      file.writeAsStringSync([...lines.take(3), 'garbage', ...lines.skip(4), ''].join('\n'));
      expect(await read(), (3, 3));
      expect(warnings, hasLength(1));
    });

    test('the next journal goes on where the cut one ended', () async {
      await write(3);
      final first = at('journal-1.jsonl');
      final bytes = first.readAsBytesSync();
      first.writeAsBytesSync(bytes.sublist(0, bytes.length - 2));
      final journal = Journal(folder, warn: warnings.add);
      final saved = await journal.open(asItIs);
      await journal.rotate(saved!.tables, saved.seq);
      await journal.save(change(3));
      await journal.close();
      expect(await read(), (3, 3));
      // Reading both journals comes to the same.
      at('snapshot-2.jsonl').deleteSync();
      expect(await read(), (3, 3));
    });

    test('a half-written snapshot does not matter', () async {
      await write(3);
      at('journal-2.jsonl').createSync();
      at('snapshot-2.new').writeAsStringSync('half of a sna');
      expect(await read(), (3, 3));
    });
  });

  group('is not opened when', () {
    test('any letter before the last line is wrong', () async {
      await write(3);
      final random = Random(7);
      for (final name in ['snapshot-1.jsonl', 'journal-1.jsonl']) {
        final file = at(name);
        final whole = file.readAsBytesSync();
        final end = name.startsWith('snapshot')
            ? whole.length
            : whole.sublist(0, whole.length - 1).lastIndexOf(10);
        for (var i = 0; i < 100; i++) {
          final spot = random.nextInt(end);
          final bytes = [...whole];
          bytes[spot] ^= 1 << random.nextInt(8);
          file.writeAsBytesSync(bytes);
          await expectLater(read(), refuses(name), reason: 'byte $spot of $name');
        }
        file.writeAsBytesSync(whole);
      }
      expect(await read(), (3, 3));
    });

    test('something is missing', () async {
      await write(3);
      final snapshot = at('snapshot-1.jsonl');
      final journal = at('journal-1.jsonl');
      final [lines, changes] = [snapshot.readAsLinesSync(), journal.readAsLinesSync()];

      snapshot.writeAsStringSync('${(lines.toList()..removeLast()).join('\n')}\n');
      await expectLater(read(), refuses('snapshot-1.jsonl is not complete'));
      snapshot.writeAsStringSync('${(lines.toList()..removeAt(1)).join('\n')}\n');
      await expectLater(read(), refuses('snapshot-1.jsonl is not complete'));
      snapshot.writeAsStringSync('${lines.join('\n')}\n');

      journal.writeAsStringSync('${(changes.toList()..removeAt(1)).join('\n')}\n');
      await expectLater(read(), refuses('journal-1.jsonl continues with change 3 after change 1'));
      journal.renameSync('${folder.path}/kept');
      await expectLater(read(), refuses('journal-1.jsonl is missing'));

      at('kept').renameSync(journal.path);
      snapshot.deleteSync();
      await expectLater(read(), refuses('The snapshot that belongs to journal-1.jsonl is missing'));
    });

    test('this version does not understand what is in it', () async {
      Future<void> save(Tables tables) async {
        final journal = Journal(folder, warn: warnings.add);
        await journal.open(asItIs);
        await journal.rotate(tables, 0);
        await journal.close();
      }

      await save({
        'spells': {'x': 1},
      });
      await expectLater(read(Books.read), refuses('"spells", which this version does not know'));
      await save({
        'orders': {
          'ord_1': {'id': 'ord_1'},
        },
      });
      await expectLater(read(Books.read), refuses('The saved orders cannot be read, see "ord_1"'));
      await save({
        'vault': {'cust': 1},
      });
      await expectLater(read(Books.read), refuses('The saved vault cannot be read'));
    });

    test('it is in use', () async {
      // Locks only keep out other programs, so this takes one.
      await write(1);
      final other = await Process.start('dart', ['test/hold_lock.dart', '${folder.path}/lock']);
      addTearDown(other.kill);
      await other.stdout.transform(utf8.decoder).first;
      await expectLater(read(), refuses('Another server is already using'));
    });
  });

  group('the shop', () {
    test('has everything that was confirmed, whenever the power goes', () async {
      // So short that there is a new journal all the time.
      final server = await TestServer.start(longestJournal: 5000);
      final cust = await server.phone('cust');
      final confirmed = <String>{};
      for (var i = 0; i < 10; i++) {
        confirmed.add((await cust.order()).id);
        final saved = await server.onDisk();
        expect(saved.seq, cust.seq);
        expect(saved.books.db.all(Col.orders).map((o) => o.id).toSet(), confirmed);
      }
      final names = [for (final f in server.folder.listSync()) f.uri.pathSegments.last];
      expect(names, isNot(contains('snapshot-1.jsonl')), reason: 'old ones are deleted');
    });

    test('is the same after a restart', () async {
      final server = await TestServer.start();
      final cust = await server.phone('cust');
      final boss = await server.phone('boss');
      final order = await cust.order();
      await cust.updateProfile(name: 'Zoë d’Souza');
      final home = (await server.onDisk()).books.db.get(Col.addresses, 'home');
      await cust.deleteAddress((await cust.saveAddress(home.copyWith(id: ''))).id);
      final before = await boss.live();
      await before.reach(cust.seq);
      await server.restart();
      final after = await boss.live();
      await after.reach(cust.seq);
      expect(after.seq, before.seq);
      expect(jsonEncode(after.db), jsonEncode(before.db));
      // Numbers go on instead of starting again.
      await boss.saveSettings(before.db.shop);
      expect(boss.seq, before.seq + 1);
      expect((await cust.order()).number, isNot(order.number));
    });

    test('never tells anybody what is not in the journal yet', () async {
      final server = await TestServer.start();
      final cust = await server.phone('cust');
      final socket = await server.socket();
      final journal = File('${server.folder.path}/journal-1.jsonl');
      var frames = 0;
      final checked = socket.listen((message) {
        final seq = asJson(jsonDecode(message as String)).integer('seq');
        if (seq > 1) expect(journal.readAsStringSync(), contains('"seq":$seq,'));
        frames++;
      });
      socket.add(jsonEncode({'token': cust.token}));
      for (var i = 0; i < 30; i++) {
        await cust.toggleFavourite('para');
        expect(journal.readAsStringSync(), contains('"seq":${cust.seq},'));
      }
      await (await cust.live()).reach(cust.seq);
      expect(frames, greaterThan(30));
      await checked.cancel();
    });

    test('stops when the disk is full, and has lost nothing that was confirmed', () async {
      // So short that the first order is followed by a new journal, on a disk that is full. The
      // shop has written down its clock already, so nothing comes before that order.
      final clock = DateTime(2026, 6, 15).timeZoneOffset.inMinutes;
      final server = await TestServer.start(
        longestJournal: 1,
        fill: (books) => books.db.put(Col.settings, books.db.shop.copyWith(utcOffset: () => clock)),
      );
      final full = Link('${server.folder.path}/journal-2.jsonl')..createSync('/dev/full');
      final cust = await server.phone('cust');
      final kept = await cust.order();
      final live = await cust.live();
      await live.reach(cust.seq);

      final answer = await cust.tryCall('placeOrder', cust.orderFor({'para': 1}).toJson());
      expect(answer.outcome, '500 server');
      expect(await server.server.broken, isA<FileSystemException>());
      expect(live.db.all(Col.orders).map((o) => o.id), [kept.id], reason: 'nobody is told');
      await expectLater(server.close(), throwsA(isA<FileSystemException>()));

      // With room on the disk it goes on from what was confirmed.
      full.deleteSync();
      File(full.path).createSync();
      await server.open();
      final again = await cust.live();
      await again.reach(cust.seq);
      expect(again.db.all(Col.orders).map((o) => o.id), [kept.id]);
    }, testOn: 'linux');
  });
}
