import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/backend/files.dart';
import 'package:pillion/core/backend/local_backend.dart';
import 'package:pillion_core/pillion_core.dart';

void main() {
  late DateTime now;
  late Directory folder;

  setUp(() {
    now = DateTime(2026, 12, 24, 11);
    folder = Directory.systemTemp.createTempSync('pillion_test');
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
    await backend.reset();
    expect(backend.session.value, isNull);
    final session = await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    expect(backend.db.get(Col.users, session.userId).name, isNot('Someone Else'));
    await backend.dispose();
  });

  test('photo names cannot reach other files', () async {
    final backend = await start();
    expect(await backend.photo('../demo.json'), isNull);
    expect(await backend.photo('sample:1'), isNull);
    await backend.dispose();
  });
}
