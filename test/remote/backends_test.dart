import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/app/backends.dart';
import 'package:pharmacy/core/backend/files.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy/core/backend/secrets.dart';
import 'package:pharmacy/core/edition.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

void main() {
  late MemoryStore store;
  late ProviderContainer app;

  /// The way the app was built. A test that wants another one says so before it uses [app].
  late Edition edition;

  setUp(() async {
    edition = Edition();
    final files = MemoryFiles();
    final demo = LocalBackend(files);
    await demo.open();
    store = MemoryStore();
    app = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        filesProvider.overrideWithValue(files),
        secretsProvider.overrideWithValue(MemorySecrets()),
        firstBackendProvider.overrideWithValue(demo),
        editionProvider.overrideWith((ref) => edition),
      ],
    );
  });

  tearDown(() async {
    await app.read(backendProvider).dispose();
    app.dispose();
  });

  test('moves to a pharmacy and back, and remembers which', () async {
    final backends = app.read(backendsProvider);
    await app.read(backendProvider).signIn(demoLogins[Role.customer]!, demoPassword);
    await app.read(apiProvider).updateProfile(name: 'Someone Else');

    await backends.connect((address: Uri.parse('https://shop.example.com'), name: 'Asha Medicals'));
    expect(app.read(backendProvider), isA<RemoteBackend>());
    expect(app.read(backendProvider).isDemo, isFalse);
    expect(app.read(sessionProvider), isNull);
    // What the next start reads.
    final saved = AppSettings.read(store, Edition());
    expect(saved.serverName, 'Asha Medicals');
    expect(backendFor(saved.server, MemoryFiles(), MemorySecrets()), isA<RemoteBackend>());

    await backends.useDemo();
    expect(app.read(backendProvider).isDemo, isTrue);
    expect(AppSettings.read(store, Edition()).server, isEmpty);
    // The demo is where it was left.
    await app.read(backendProvider).signIn(demoLogins[Role.customer]!, demoPassword);
    expect(app.read(meProvider)!.name, 'Someone Else');
  });

  test('leads to the pharmacy that the app belongs to, and from the demo back there', () async {
    edition = Edition(server: 'https://shop.example.com', serverName: 'Asha Medicals');
    final backends = app.read(backendsProvider);
    // Nobody has to be asked whether it is there: the app was built for it.
    await backends.useDemo();
    expect(app.read(settingsProvider).server, isEmpty);
    await backends.connect(backends.own!);
    expect(app.read(backendProvider), isA<RemoteBackend>());
    final settings = app.read(settingsProvider);
    expect((settings.server, settings.serverName), ('https://shop.example.com', 'Asha Medicals'));
    await backends.useDemo();
    // Whoever chose the demo finds it again at the next start.
    expect(AppSettings.read(store, edition).server, isEmpty);
  });

  test('belongs to no pharmacy unless the app was built for one', () {
    expect(app.read(backendsProvider).own, isNull);
  });
}
