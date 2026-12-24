import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/files.dart';
import 'package:pillion/core/backend/remote_backend.dart';
import 'package:pillion/core/backend/secrets.dart';
import 'package:pillion_core/pillion_core.dart';

import 'fake_server.dart';

/// Real waits, only shorter where a test would otherwise have to sit them out.
const quick = RemoteTiming(
  breather: Duration(milliseconds: 20),
  firstRetry: Duration(milliseconds: 20),
  lastRetry: Duration(milliseconds: 200),
);

/// A shop that is open until the test ends.
Future<FakeServer> openShop({int products = 2}) async {
  final server = FakeServer(products: products);
  await server.start();
  addTearDown(server.stop);
  return server;
}

/// One phone. What is on its disk and in its keychain outlives the app on it.
final class Phone {
  Phone(this.address, {this.timing = quick, this.connect, this.clock, this.client, Files? files})
    : files = files ?? OpenFiles();

  final Uri address;
  RemoteTiming timing;
  final LiveConnector? connect;
  final DateTime Function()? clock;
  final http.Client? client;
  final Files files;
  final OpenSecrets secrets = OpenSecrets();
  RemoteBackend? _app;

  RemoteBackend get app => _app!;
  AppUser get me => app.db.get(Col.users, app.session.value!.userId);

  /// Starts the app, or closes it and starts it again.
  Future<RemoteBackend> start() async {
    await _app?.dispose();
    final app = _app = RemoteBackend(
      address,
      files,
      secrets,
      timing: timing,
      connect: connect,
      clock: clock,
      client: client,
    );
    addTearDown(app.dispose);
    await app.open();
    return app;
  }

  Future<RemoteBackend> signIn(String who) async {
    final app = await start();
    await app.signIn(people[who]!, password);
    return app;
  }
}

extension Phones on FakeServer {
  Phone phone({RemoteTiming timing = quick, Files? files}) =>
      Phone(address, timing: timing, files: files);

  /// A phone that is already signed in.
  Future<Phone> phoneOf(String who, {RemoteTiming timing = quick, Files? files}) async {
    final phone = this.phone(timing: timing, files: files);
    await phone.signIn(who);
    return phone;
  }

  /// Everything this person may see, straight from the source.
  Json rowsFor(String who) {
    final user = db.get(Col.users, who);
    return (Db()..apply(engine.snapshot((id: who, role: user.role)))).toJson();
  }
}

/// Lets everyone look inside.
base class OpenFiles implements Files {
  final Map<String, Object> all = {};

  @override
  Future<String?> readText(String name) async => all[name] as String?;
  @override
  Future<Uint8List?> readBytes(String name) async => all[name] as Uint8List?;
  @override
  Future<void> writeText(String name, String text) async => all[name] = text;
  @override
  Future<void> writeBytes(String name, Uint8List bytes) async => all[name] = bytes;
  @override
  Future<void> delete(String name) async => all.remove(name);
}

final class OpenSecrets implements Secrets {
  final Map<String, String> all = {};

  @override
  Future<String?> read(String key) async => all[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? all.remove(key) : all[key] = value;
}

/// Waits until something has become true.
Future<void> until(bool Function() isSo) async {
  final waited = Stopwatch()..start();
  while (!isSo()) {
    if (waited.elapsed > const Duration(seconds: 10)) fail('It did not happen within 10 seconds.');
    await pause(5);
  }
}

Future<void> pause(int milliseconds) => Future<void>.delayed(Duration(milliseconds: milliseconds));

Matcher throwsFault(String code) => throwsA(isFault(code));
TypeMatcher<AppFault> isFault(String code) => isA<AppFault>().having((f) => f.code, 'code', code);

/// What the link went through, without repeats.
List<Link> watchLink(ValueListenable<Link> link) {
  final seen = [link.value];
  link.addListener(() => seen.add(link.value));
  return seen;
}
