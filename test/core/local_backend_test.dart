import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/files.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

void main() {
  late DateTime now;
  late Directory folder;

  setUp(() {
    now = DateTime(2026, 12, 24, 11);
    folder = Directory.systemTemp.createTempSync('pharmacy_test');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<LocalBackend> start() async {
    final backend = LocalBackend(DiskFiles(folder.path), clock: () => now);
    await backend.open();
    return backend;
  }

  test('each person only gets what they may see', () async {
    final backend = await start();
    for (final role in Role.values) {
      final session = await backend.signIn(demoLogins[role]!, demoPassword);
      expect(session.role, role);
      final fresh = Db()..apply(backend.engine.snapshot((id: session.userId, role: role)));
      expect(jsonEncode(backend.db.toJson()), jsonEncode(fresh.toJson()), reason: role.name);
    }
    await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    final me = backend.session.value!.userId;
    expect(backend.db.all(Col.orders).every((o) => o.customer.id == me), isTrue);
    expect(backend.db.all(Col.audit), isEmpty);
    await backend.signOut();
    expect(backend.db.all(Col.orders), isEmpty);
    await backend.dispose();
  });

  test('a demo role opens whatever was changed about its account, unless it is closed', () async {
    final backend = await start();
    await backend.enter(Role.customer);
    await backend.changePassword(current: demoPassword, next: 'three blue boats');
    await backend.updateProfile(phone: '55500 01234');
    await backend.enter(Role.support);
    await backend.deleteAccount(demoPassword);
    expect((await backend.enter(Role.customer)).userId, demoIds[Role.customer]);

    Matcher refuses(String code) => throwsA(isA<AppFault>().having((f) => f.code, 'code', code));
    expect(() => backend.enter(Role.support), refuses('closed'));
    await backend.enter(Role.admin);
    await backend.setUserStatus(demoIds[Role.rider]!, UserStatus.blocked);
    expect(() => backend.enter(Role.rider), refuses('blocked'));
    expect(backend.session.value!.role, Role.admin, reason: 'a refusal leaves everything be');
    await backend.dispose();
  });

  test('any number opens a demo role, and is kept until the demo begins again', () async {
    const number = '98765 43210';
    var backend = await start();
    AppUser person(Role role) => backend.engine.db.get(Col.users, demoIds[role]!);

    expect((await backend.enter(Role.rider, phone: number)).userId, person(Role.rider).id);
    expect(person(Role.rider).phone, number);
    expect(backend.isSomebody('+91 9876543210'), isTrue);
    // It belongs to the rider now, so the customer comes in with the number they have.
    expect((await backend.enter(Role.customer, phone: number)).userId, person(Role.customer).id);
    expect(person(Role.customer).phone, demoLogins[Role.customer]);
    expect(person(Role.rider).phone, number);
    await backend.dispose();

    backend = await start();
    expect((await backend.enter(Role.rider)).userId, person(Role.rider).id);
    expect(person(Role.rider).phone, number);
    await backend.reset();
    expect(person(Role.rider).phone, demoLogins[Role.rider]);
    expect(backend.isSomebody(number), isFalse);
    expect((await backend.enter(Role.rider, phone: number)).userId, person(Role.rider).id);
    await backend.dispose();
  });

  test('a number opens the account that has it in this role', () async {
    final backend = await start();
    final neighbour = backend.engine.db.get(Col.users, 'usr_rohan');
    final number = neighbour.phone.replaceAll(' ', '');
    expect((await backend.enter(Role.customer, phone: number)).userId, neighbour.id);
    // Whoever only switches the role comes back to the person that the demo is about.
    expect((await backend.enter(Role.customer)).userId, demoIds[Role.customer]);
    await backend.dispose();
  });

  test('keeps the session, the data and photos after a restart', () async {
    var backend = await start();
    await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    await backend.updateProfile(name: 'Asha Restarted');
    final photo = await backend.putPhoto(Uint8List.fromList([1, 2, 3]));
    final before = jsonEncode(backend.engine.db.toJson());
    await backend.dispose();

    backend = await start();
    expect(backend.session.value?.role, Role.customer);
    expect(backend.db.find(Col.users, backend.session.value!.userId)!.name, 'Asha Restarted');
    expect(jsonEncode(backend.engine.db.toJson()), before);
    expect(await backend.photo(photo), [1, 2, 3]);
    await backend.dispose();
  });

  test('catches up on the days nobody opened it', () async {
    var backend = await start();
    await backend.signIn(demoLogins[Role.shopkeeper]!, demoPassword);
    await backend.updateProfile(name: 'Asha Away');
    final before = backend.engine.db.all(Col.orders).length;
    await backend.dispose();

    now = now.add(const Duration(days: 5));
    backend = await start();
    expect(backend.db.find(Col.users, backend.session.value!.userId)!.name, 'Asha Away');
    final orders = backend.db.all(Col.orders);
    expect(orders.length, greaterThan(before));
    for (var day = 1; day < 5; day++) {
      final date = DateTime(2026, 12, 29 - day);
      expect(orders.where((o) => dayOf(o.createdAt) == date), isNotEmpty, reason: '$date');
    }
    final all = jsonEncode(backend.engine.db.toJson());
    await backend.dispose();

    // What it added is kept, and nothing is added twice.
    backend = await start();
    expect(jsonEncode(backend.engine.db.toJson()), all);
    await backend.dispose();
  });

  test('changes arrive before the command returns', () async {
    final backend = await start();
    await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    final seen = <Set<Col<Entity>>>[];
    final feed = backend.changes.listen(seen.add);
    final product = backend.db.all(Col.products).first;
    await backend.toggleFavourite(product.id);
    expect(seen, [
      {Col.users},
    ]);
    expect(
      backend.db.get(Col.users, backend.session.value!.userId).favourites.contains(product.id),
      isNotNull,
    );
    await feed.cancel();
    await backend.dispose();
  });

  test('a damaged file starts the demo again instead of crashing', () async {
    File('${folder.path}/demo.json').writeAsStringSync('{"orders": [');
    final backend = await start();
    await backend.signIn(demoLogins[Role.admin]!, demoPassword);
    expect(backend.db.all(Col.products), isNotEmpty);
    await backend.dispose();
  });

  test('starting again brings back the first day', () async {
    final backend = await start();
    await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    await backend.updateProfile(name: 'Someone Else');
    final photo = await backend.putPhoto(Uint8List.fromList([1, 2, 3]));
    await backend.addPrescription(patientName: 'Asha', photos: [photo]);
    await backend.reset();
    expect(await backend.photo(photo), isNull);
    expect(Directory('${folder.path}/photos').listSync(), isEmpty);
    expect(backend.session.value, isNull);
    final session = await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    expect(backend.db.get(Col.users, session.userId).name, isNot('Someone Else'));
    await backend.dispose();
  });

  testWidgets('out of sight the others only go on for whoever waits, and not for long', (
    tester,
  ) async {
    final world = buildDemoWorld(now);
    final backend = LocalBackend.inMemory(world.db, world.vault, clock: () => now);
    var changes = 0;
    final feed = backend.engine.changes.listen((_) => changes++);

    /// How much happens in this time.
    Future<int> during(int seconds) async {
      changes = 0;
      for (var s = 0; s < seconds; s++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      return changes;
    }

    await backend.enter(Role.rider);
    backend.lively = true;
    await backend.setOnline(false);
    backend.setActive(false);
    expect(await during(60), 0, reason: 'an offline rider waits for nothing');
    backend.setActive(true);
    expect(await during(60), greaterThan(0));

    await backend.enter(Role.customer);
    final order = backend.db.all(Col.orders).firstWhere((o) => o.status == OrderStatus.pickedUp);
    backend.setActive(false);
    expect(await during(299), greaterThan(0));
    expect(backend.db.get(Col.orders, order.id).status, OrderStatus.delivered);
    final news = backend.db.all(Col.notices).where((n) => n.route == Paths.customerOrder(order.id));
    expect(news, isNotEmpty);

    // To the shop, orders would go on coming. Whoever put a demo away wants no more of them.
    await during(1);
    await backend.enter(Role.shopkeeper);
    expect(await during(120), 0);
    // Nothing that ends may be awaited in pretend time.
    feed.cancel().ignore();
    backend.dispose().ignore();
  });

  test('photos that nothing shows any more go when it opens', () async {
    var backend = await start();
    Future<String> add() => backend.putPhoto(Uint8List.fromList([1, 2, 3]));
    await backend.enter(Role.customer);
    final deleted = await add(), kept = await add(), sent = await add(), unused = await add();
    final gone = await backend.addPrescription(patientName: 'Asha', photos: [deleted]);
    await backend.addPrescription(patientName: 'Asha', photos: [kept]);
    await backend.openTicket(subject: 'A question', text: 'Is this right?', photo: sent);
    await backend.deletePrescription(gone.id);
    await backend.enter(Role.admin);
    final onShelf = await add();
    final product = backend.db.all(Col.products).first;
    await backend.saveProduct(product.copyWith(photo: () => onShelf));
    final old = DateTime.now().subtract(const Duration(days: 2));
    for (final file in Directory('${folder.path}/photos').listSync()) {
      (file as File).setLastModifiedSync(old);
    }
    // It may be in a message that somebody has not sent yet.
    final fresh = await add();
    await backend.dispose();

    backend = await start();
    for (final id in [deleted, unused]) {
      expect(await backend.photo(id), isNull);
    }
    for (final id in [kept, sent, onShelf, fresh]) {
      expect(await backend.photo(id), [1, 2, 3]);
    }
    await backend.dispose();
  });

  test('photo names cannot reach other files', () async {
    final backend = await start();
    expect(await backend.photo('../demo.json'), isNull);
    expect(await backend.photo('sample:1'), isNull);
    await backend.dispose();
  });
}
