import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/local_backend.dart';
import 'package:pillion/core/state/cart.dart';
import 'package:pillion/core/state/mine.dart';
import 'package:pillion/core/state/reads.dart';
import 'package:pillion/core/state/store.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';
import '../support/pharmacy.dart';

void main() {
  final now = DateTime(2026, 12, 24, 11);
  late MemoryStore store;

  setUp(() => store = MemoryStore()..write('settings', '{}'));

  Future<(Backend, ProviderContainer)> open({required bool demo}) async {
    final world = buildDemoWorld(now);
    final local = LocalBackend.inMemory(world.db, world.vault, clock: () => now);
    final backend = demo ? local : Pharmacy(local);
    await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    final box = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        firstBackendProvider.overrideWithValue(backend),
        clockProvider.overrideWithValue(() => now),
      ],
    )..listen(myStoreProvider, (_, _) {});
    addTearDown(box.dispose);
    addTearDown(backend.dispose);
    return (backend, box);
  }

  test('nothing of a person stays on the phone when they leave a pharmacy', () async {
    final (backend, box) = await open(demo: false);
    final mine = box.read(myStoreProvider);
    mine.write('cart', '{"items":{"ors-orange":2}}');
    expect(mine.keys, ['cart']);
    expect(box.read(cartProvider).items, {'ors-orange': 2});
    final kept = [...store.keys];
    expect(kept, hasLength(2));

    await backend.signOut();
    expect(store.keys, ['settings'], reason: 'at once');
    expect(box.read(cartProvider).isEmpty, isTrue);
    // A page that is on its way off the screen writes down what was typed on it.
    mine.write('draft', 'Is it safe with');
    box.read(myStoreProvider).write('draft', 'Is it safe with');
    expect(store.keys, ['settings']);
  });

  test('two people who share a phone never see each other', () async {
    final (backend, box) = await open(demo: true);
    box.read(myStoreProvider).write('cart', '{"items":{"ors-orange":2}}');
    await backend.signIn(demoLogins[Role.shopkeeper]!, demoPassword);
    expect(box.read(myStoreProvider).keys, isEmpty);
    box.read(myStoreProvider).write('bill', 'x');
    // Their basket is there again when they come back, but only in the demo.
    await backend.signOut();
    await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    expect(box.read(cartProvider).items, {'ors-orange': 2});
    expect(box.read(myStoreProvider).keys, ['cart']);

    forgetPeople(store);
    expect(store.keys, ['settings']);
  });

  testWidgets('the app clears up by itself, also after what nobody looked at today', (
    tester,
  ) async {
    final app = await startApp(tester, role: Role.support);
    final all = app.container.read(storeProvider);
    final pharmacy = Pharmacy.like(app.backend, clock: app.container.read(clockProvider));
    await pharmacy.signIn(demoLogins[Role.customer]!, demoPassword);
    app.container.read(backendProvider.notifier).use(pharmacy).ignore();
    await app.settle();
    app.container.read(myStoreProvider).write('from another day', 'x');
    final before = [...all.keys];
    pharmacy.signOut().ignore();
    await app.settle();
    expect(before.length - all.keys.length, 1);
  });
}
