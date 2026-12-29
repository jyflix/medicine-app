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

import 'fake_server.dart';
import 'support.dart';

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

  group('with a server for the reviewers', () {
    late FakeServer own, forReview;
    late Backends backends;

    setUp(() async {
      own = await openShop();
      forReview = await openShop();
      edition = Edition(
        server: '${own.address}',
        serverName: 'Asha Medicals',
        reviewServer: '${forReview.address}',
      );
      backends = app.read(backendsProvider);
      await backends.connect(backends.own!);
    });

    /// Who is signed in at the pharmacy, and who at the server for the reviewers.
    (int, int) signedIn() => (own.sessionCount, forReview.sessionCount);

    test('the numbers of the demo lead there, and every other one to the pharmacy', () async {
      const asha = SignUp(
        name: 'Asha Rao',
        phone: '98765 43210',
        password: password,
        acceptsTerms: true,
      );
      await backends.signUp(asha);
      expect(app.read(meProvider)!.name, 'Asha Rao');
      expect(signedIn(), (1, 0));
      await app.read(backendProvider).signOut();

      await backends.signIn(people['cust']!, password);
      expect(app.read(sessionProvider)!.userId, 'cust');
      expect(signedIn(), (0, 1));
      // The sign-in page never says another name than that of the pharmacy.
      expect(app.read(settingsProvider).serverName, 'Asha Medicals');
      await app.read(backendProvider).signOut();

      await backends.signIn(asha.phone, password);
      expect(app.read(meProvider)!.name, 'Asha Rao');
      expect(signedIn(), (1, 0));
      expect(app.read(settingsProvider).server, '${own.address}');
    });

    test('a new account with such a number is made there as well', () async {
      await backends.signUp(
        const SignUp(
          name: 'Reviewer',
          phone: '55500 12345',
          password: password,
          acceptsTerms: true,
        ),
      );
      expect(signedIn(), (0, 1));
      await app.read(backendProvider).signOut();
      await backends.signIn('5550012345', password);
      expect(app.read(meProvider)!.name, 'Reviewer');
      expect(signedIn(), (0, 1));
    });

    test('a wrong password there keeps nobody from the pharmacy', () async {
      await expectLater(backends.signIn(people['cust']!, 'not it'), throwsA(isA<AppFault>()));
      expect(app.read(sessionProvider), isNull);
      await backends.signUp(
        const SignUp(name: 'Asha Rao', phone: '9876543210', password: password, acceptsTerms: true),
      );
      expect(signedIn(), (1, 0));
    });

    test('and without one the pharmacy sees every number', () async {
      edition = Edition(server: '${own.address}', serverName: 'Asha Medicals');
      app.invalidate(editionProvider);
      await backends.signIn(people['cust']!, password);
      expect(signedIn(), (1, 0));
    });
  });
}
