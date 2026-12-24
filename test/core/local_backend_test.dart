import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/backend/files.dart';
import 'package:pillion/core/backend/local_backend.dart';
import 'package:pillion_core/pillion_core.dart';

void main() {
  final now = DateTime(2026, 12, 24, 11);
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('pillion_test'));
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
