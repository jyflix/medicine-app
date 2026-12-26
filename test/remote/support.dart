import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/backend/files.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy/core/backend/secrets.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'fake_server.dart';

/// Real waits, only shorter where a test would otherwise have to sit them out.
const quick = RemoteTiming(
  breather: Duration(milliseconds: 20),
  firstRetry: Duration(milliseconds: 20),
  lastRetry: Duration(milliseconds: 200),
);

/// Rests as soon as nobody looks.
const sleepy = RemoteTiming(
  firstRetry: Duration(milliseconds: 20),
  lastRetry: Duration(milliseconds: 100),
  sleepAfter: Duration(milliseconds: 20),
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
  Phone(
    this.address, {
    this.timing = quick,
    this.connect,
    this.clock,
    this.client,
    OpenFiles? files,
  }) : files = files ?? OpenFiles();

  final Uri address;
  RemoteTiming timing;
  final LiveConnector? connect;
  final DateTime Function()? clock;
  final http.Client? client;
  final OpenFiles files;
  final OpenSecrets secrets = OpenSecrets();
  RemoteBackend? _app;

  RemoteBackend get app => _app!;
  AppUser get me => app.db.get(Col.users, app.session.value!.userId);

  static const _copy = 'server/copy.json';

  /// The copy of the data on its disk, or nothing when there is none.
  String get copy => switch (files.all[_copy]) {
    final Uint8List bytes => utf8.decode(bytes),
    _ => '',
  };
  set copy(String text) => files.all[_copy] = utf8.encode(text);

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

  Future<void> online() => until(() => app.link.value == Link.online);

  /// Until there is enough on the disk to start from.
  Future<void> saved() => until(() => copy.isNotEmpty && secrets.all.isNotEmpty);

  /// Leaves the app until its live link rests, and returns after [meanwhile]. That is quick
  /// with [sleepy] timing.
  Future<void> away([Future<void> Function()? meanwhile]) async {
    app.setActive(false);
    // Rather a little too long than coming back before it has gone to sleep.
    await pause(timing.sleepAfter.inMilliseconds + 30);
    await meanwhile?.call();
    app.setActive(true);
    await online();
  }

  /// Kills the app. Whatever it has not saved by now is lost.
  Future<void> kill() async {
    final disk = {...files.all}, keys = {...secrets.all};
    await app.dispose();
    files.all
      ..clear()
      ..addAll(disk);
    secrets.all
      ..clear()
      ..addAll(keys);
  }

  Future<RemoteBackend> signIn(String who) async {
    final app = await start();
    await app.signIn(people[who]!, password);
    return app;
  }
}

extension Phones on FakeServer {
  Phone phone({RemoteTiming timing = quick, OpenFiles? files}) =>
      Phone(address, timing: timing, files: files);

  /// A phone that is already signed in.
  Future<Phone> phoneOf(String who, {RemoteTiming timing = quick, OpenFiles? files}) async {
    final phone = this.phone(timing: timing, files: files);
    await phone.signIn(who);
    return phone;
  }

  /// Everything this person may see, straight from the source.
  Json rowsFor(String who) {
    final user = db.get(Col.users, who);
    return (Db()..apply(engine.snapshot((id: who, role: user.role)))).toJson();
  }

  /// Checks that [phone] has what a new phone of the same person would get now. It may still
  /// have work that was finished too long ago for a new one.
  void expectLikeNew(Phone phone, {String? reason}) =>
      expect(whatDiffers(phone), isEmpty, reason: reason);

  /// The records that [phone] has and a new one would not, and the other way round.
  Set<String> whatDiffers(Phone phone) {
    final AppUser(:id, :role) = phone.me;
    Set<String> rows(Db db) {
      final first = FirstLoad(role, engine.phonesFrom);
      return {
        for (final col in Col.values)
          for (final row in [
            ...db.all<Entity>(col).where(first.takes),
            // Read after the rest, so that old money is in it, however the phone has it.
            if (col == Col.ledger) ...first.carriedForward,
          ])
            '${col.name} ${jsonEncode(row.toJson())}',
      };
    }

    final has = rows(phone.app.db);
    final should = rows(Db()..apply(engine.snapshot((id: id, role: role))));
    return {
      for (final row in has.difference(should)) 'Only on this phone: $row',
      for (final row in should.difference(has)) 'Missing: $row',
    };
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
  @override
  Future<Map<String, DateTime>> list(String folder) => throw UnimplementedError();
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
