import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/app/backends.dart';
import 'package:pharmacy/core/backend/files.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy/core/backend/secrets.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

void main() {
  late HttpServer server;
  late MemoryStore store;
  late ProviderContainer app;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'app': 'medicine-app', 'protocol': 1, 'name': 'Asha Medicals'}))
        ..close();
    });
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
      ],
    );
  });

  tearDown(() async {
    await app.read(backendProvider).dispose();
    app.dispose();
    await server.close(force: true);
  });

  test('moves to a pharmacy and back, and remembers which', () async {
    final backends = app.read(backendsProvider);
    await app.read(backendProvider).signIn(demoLogins[Role.customer]!, demoPassword);
    await app.read(apiProvider).updateProfile(name: 'Someone Else');

    final shop = await backends.find('127.0.0.1:${server.port}');
    expect(shop.name, 'Asha Medicals');
    await backends.connect(shop);
    expect(app.read(backendProvider), isA<RemoteBackend>());
    expect(app.read(backendProvider).isDemo, isFalse);
    expect(app.read(sessionProvider), isNull);
    // What the next start reads.
    final saved = AppSettings.read(store);
    expect(saved.serverName, 'Asha Medicals');
    expect(backendFor(saved.server, MemoryFiles(), MemorySecrets()), isA<RemoteBackend>());

    await backends.useDemo();
    expect(app.read(backendProvider).isDemo, isTrue);
    expect(AppSettings.read(store).server, isEmpty);
    // The demo is where it was left.
    await app.read(backendProvider).signIn(demoLogins[Role.customer]!, demoPassword);
    expect(app.read(meProvider)!.name, 'Someone Else');
  });

  test('says what is wrong when nobody answers', () async {
    final port = server.port;
    await server.close(force: true);
    await expectLater(
      app.read(backendsProvider).find('127.0.0.1:$port'),
      throwsA(isA<AppFault>().having((f) => f.message, 'message', isNotEmpty)),
    );
    expect(app.read(backendProvider).isDemo, isTrue);
  });
}
