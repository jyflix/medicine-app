import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// The program as it runs at a shop, in its own process.
final class _Program extends AnyServer {
  _Program._(this._process) {
    addTearDown(() => _process.kill(ProcessSignal.sigkill));
    _told = Future.wait([
      for (final stream in [_process.stdout, _process.stderr])
        stream.transform(utf8.decoder).forEach((text) {
          said += text;
          final port = RegExp(r'open at http://[\d.]+:(\d+)\.\n').firstMatch(said)?[1];
          if (port != null && !_port.isCompleted) _port.complete(int.parse(port));
        }),
    ]);
  }

  static late final String path;

  /// Starts it. When it is supposed to work, [ready] has to be waited for next.
  static Future<_Program> start(
    Directory data, {
    Map<String, String> settings = const {},
    List<String> arguments = const [],
  }) async => _Program._(
    await Process.start(
      path,
      arguments,
      environment: {'DATA_DIR': data.path, 'HOST': '127.0.0.1', 'PORT': '0', ...settings},
      includeParentEnvironment: false,
    ),
  );

  final Process _process;
  final _port = Completer<int>();
  late final Future<void> _told;

  /// All that it wrote.
  String said = '';

  @override
  late final int port;
  @override
  DateTime get time => DateTime.now();

  Future<void> ready() async => port = await _port.future.timeout(
    const Duration(seconds: 20),
    onTimeout: () => fail('It did not open: $said'),
  );

  /// The exit code, once it has ended. Its last words may arrive after that, so they are waited
  /// for as well.
  Future<int> get ended =>
      _told.then((_) => _process.exitCode).timeout(const Duration(seconds: 20));

  Future<int> stop([ProcessSignal signal = ProcessSignal.sigterm]) {
    _process.kill(signal);
    return ended;
  }
}

void main() {
  late Directory folder;
  setUpAll(() async {
    final build = Directory.systemTemp.createTempSync('pharmacy_build_');
    addTearDown(() => build.deleteSync(recursive: true));
    _Program.path = '${build.path}/pharmacy-server';
    final result = await Process.run('dart', [
      ...['compile', 'exe', 'bin/server.dart', '-o', _Program.path],
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });
  setUp(() => folder = Directory.systemTemp.createTempSync('pharmacy_program_'));
  tearDown(() => folder.deleteSync(recursive: true));

  const phone = '9876543210', password = 'blue kite';
  const settings = {'PHARMACY_ADMIN_PHONE': phone, 'PHARMACY_ADMIN_PASSWORD': password};

  Future<_Program> open([Map<String, String> settings = settings]) async {
    final program = await _Program.start(folder, settings: settings);
    await program.ready();
    return program;
  }

  Map<String, List<int>> files() => {
    for (final file in folder.listSync(recursive: true).whereType<File>())
      if (!file.path.endsWith('lock')) file.path: file.readAsBytesSync(),
  };

  test('opens, closes when it is told to, and opens again', () async {
    final first = await open({'PHARMACY_ADMIN_PHONE': phone});
    final made = RegExp(r'\s{4}(\S{14})\n').firstMatch(first.said)![1]!;
    await first.signIn(phone, made);
    expect(await first.stop(), 0);
    expect(first.said, endsWith('The shop is closed.\n'));

    final second = await open({});
    expect(second.said, startsWith('The shop is open at '));
    await second.signIn(phone, made);
    expect(await second.stop(ProcessSignal.sigint), 0);
  });

  test('goes by the time zone it is given, and says so', () async {
    final now = DateTime.now().toUtc();
    for (final (zone, name, hours) in [('AAA-9', 'AAA', 9), ('BBB+3', 'BBB', -3)]) {
      final program = await open({...settings, 'TZ': zone});
      final hour = now.add(Duration(hours: hours)).hour;
      final time = RegExp(r'It is (\d\d):\d\d here \((\w+)\)\.').firstMatch(program.said)!;
      expect((int.parse(time[1]!) - hour) % 24, lessThan(2));
      expect(time[2], name);
      await program.stop();
    }
  }, testOn: '!windows');

  test('takes an order for every time that it offers to a phone in another time zone', () async {
    final program = await _Program.start(
      folder,
      arguments: ['--demo'],
      settings: {'TZ': 'AAA-9:30'},
    );
    await program.ready();
    final customer = await program.signIn(demoLogins[Role.customer]!, demoPassword);
    final live = await customer.live();
    await live.opening;
    final shop = live.db.shop, now = DateTime.now();
    expect(shop.utcOffset, 9 * 60 + 30);
    final products = live.db.all(Col.products).where((p) => !p.needsRx && p.stockOn(now) > 20);
    final item = CartItem(productId: products.first.id, qty: 1);
    final slots = slotsFrom(shop, now);
    for (final slot in [slots[1], slots.last]) {
      final order = await customer.placeOrder(
        OrderDraft(items: [item], addressId: 'adr_home', slot: slot, payMethod: PayMethod.cash),
      );
      expect(order.slot!.start, slot.start);
    }
  }, testOn: '!windows');

  test('lets nobody else on the machine read its files', () async {
    final program = await open();
    final boss = await program.signIn(phone, password);
    await boss.addPhoto();
    expect(folder.listSync(), hasLength(4));
    for (final entry in folder.listSync(recursive: true)) {
      final isFolder = entry is Directory;
      expect(entry.statSync().modeString(), isFolder ? 'rwx------' : 'rw-------', reason: '$entry');
    }
  }, testOn: '!windows');

  test('has everything that was confirmed after it is killed in the middle of it', () async {
    final random = Random();
    final confirmed = <String>{};
    for (var round = 0; round < 4; round++) {
      final program = await open();
      final phones = await Future.wait([
        for (var i = 0; i < 4; i++) program.signIn(phone, password),
      ]);
      final live = await phones.first.live();
      await live.reach(0);
      final names = {for (final c in live.db.all(Col.categories)) c.name};
      expect(names, containsAll(confirmed), reason: 'round $round');

      var isKilled = false;
      Future<void> work(Phone phone) async {
        for (var i = 0; !isKilled && i < 100; i++) {
          final name = 'Shelf ${phone.token.substring(0, 5)} $i';
          try {
            await phone.saveCategory(Category(id: '', name: name));
            confirmed.add(name);
          } on IOException {
            return; // The connection broke, so nothing was confirmed.
          }
        }
      }

      final before = confirmed.length;
      final working = Future.wait(phones.map(work));
      // On a busy computer it takes a while until there is something to lose.
      while (confirmed.length < before + 6) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      await Future<void>.delayed(Duration(milliseconds: random.nextInt(60)));
      await program.stop(ProcessSignal.sigkill);
      isKilled = true;
      await working;
    }
    expect(confirmed.length, greaterThan(20));
  });

  test('says why when it cannot start, and changes nothing', () async {
    Future<String> refusal({Map<String, String> settings = settings, bool isOpen = false}) async {
      final before = files();
      final program = await _Program.start(folder, settings: settings);
      expect(await program.ended, 1);
      final after = files();
      // The server that has the shop open notes the time in its journal meanwhile.
      if (isOpen) after.updateAll((name, bytes) => bytes.take(before[name]!.length).toList());
      expect(after, before);
      return program.said;
    }

    expect(await refusal(settings: {}), startsWith('There is no shop yet.'));

    final running = await open();
    expect(await refusal(isOpen: true), 'Another server is already using ${folder.path}.\n');
    final taken = await refusal(settings: {...settings, 'PORT': '${running.port}'}, isOpen: true);
    expect(taken, startsWith('Cannot listen for phones: '));
    expect(await running.stop(), 0);

    final snapshot = folder.listSync().whereType<File>().firstWhere((f) => f.path.contains('snap'));
    final bytes = snapshot.readAsBytesSync();
    snapshot.writeAsBytesSync([...bytes]..[bytes.length ~/ 2] ^= 1);
    expect(
      await refusal(),
      matches(
        RegExp(
          r'^snapshot-1\.jsonl is damaged in line \d+\. Nothing was changed\. '
          r'See "When the server refuses to start" in README\.md for what to do\.\n$',
        ),
      ),
    );
    snapshot.writeAsBytesSync(bytes);
    await (await open()).signIn(phone, password);
  });

  test('warns that the demo is not for real use', () async {
    final program = await _Program.start(folder, arguments: ['--demo']);
    await program.ready();
    expect(program.said, contains('THIS IS THE DEMO PHARMACY'));
    expect(program.said, contains('EVERYBODY KNOWS ITS PASSWORDS'));
    await program.signIn(demoLogins[Role.customer]!, demoPassword);
  });

  test('lets reviewers into the demo with a password of their own', () async {
    const own = 'only for reviewers';
    final program = await _Program.start(
      folder,
      arguments: ['--demo'],
      settings: {'PHARMACY_DEMO_PASSWORD': own},
    );
    await program.ready();
    expect(program.said, contains('THIS IS THE DEMO PHARMACY'));
    expect(program.said, isNot(contains('PASSWORDS')));
    expect(program.said, isNot(contains(own)));
    await program.signIn(demoLogins[Role.rider]!, own);
  });
}
