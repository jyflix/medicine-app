import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/backend/backend.dart';
import '../core/backend/files.dart';
import '../core/backend/local_backend.dart';
import '../core/backend/remote_backend.dart';
import '../core/backend/secrets.dart';
import '../core/edition.dart';
import '../core/state/mine.dart';
import '../core/state/reads.dart';
import '../core/state/settings.dart';
import '../core/state/store.dart';

/// Where the app keeps its data on this phone. Set in `main` and in tests.
final filesProvider = Provider<Files>((ref) => throw UnimplementedError('filesProvider'));

/// Where the proof of being signed in to a pharmacy's server is kept.
final secretsProvider = Provider<Secrets>((ref) => const DeviceSecrets());

/// Connects to a pharmacy's server and leads back to the demo, see [Backends].
final backendsProvider = Provider<Backends>(Backends.new);

/// A pharmacy's server that answered.
typedef Pharmacy = ({Uri address, String name});

/// The backend for [server], or the demo when that is empty.
Backend backendFor(String server, Files files, Secrets secrets) =>
    server.isEmpty ? LocalBackend(files) : RemoteBackend(Uri.parse(server), files, secrets);

/// Opens what the app starts with: the pharmacy that [settings] name, or the demo.
///
/// An app from a store does not go back to a pharmacy without https, see [AppSettings.read]. Nobody
/// could sign out there any more, so what this phone still keeps of it is removed first.
Future<Backend> openFirst(AppSettings settings, Store store, Files files, Secrets secrets) async {
  // Any other build would go back to whatever was saved.
  final before = AppSettings.read(store, Edition()).server;
  if (before.isNotEmpty && before != settings.server) {
    final left = RemoteBackend(Uri.parse(before), files, secrets);
    await left.wipe();
    await left.dispose();
    forgetPeople(store);
    settings.save(store);
  }
  final backend = backendFor(settings.server, files, secrets);
  await backend.open();
  return backend;
}

/// Moves the app between the demo on this phone and a pharmacy's own server.
///
/// `settingsProvider` says where the app is now: `server` is empty in the demo, otherwise
/// `serverName` is the pharmacy it is connected to.
final class Backends {
  const Backends(this._ref);

  final Ref _ref;

  /// Browsers cannot reach a server on the shop's own network, so there is only the demo.
  static const canConnect = !kIsWeb;

  /// The pharmacy that the app belongs to, see [Edition.server]. Null when it belongs to none.
  Pharmacy? get own {
    final Edition(:server, :serverName) = _ref.read(editionProvider);
    return server.isEmpty ? null : (address: Uri.parse(server), name: serverName);
  }

  /// Looks for a pharmacy at the address someone typed. When there is none, throws an
  /// `AppFault` that says what is wrong.
  Future<Pharmacy> find(String typed) =>
      RemoteBackend.checkServer(typed, onlySecure: _ref.read(editionProvider).forStore);

  /// Connects to a pharmacy that [find] returned, or to the app's [own], signed out. The demo and
  /// everything in it stay on this phone for later.
  Future<void> connect(Pharmacy shop) => _use('${shop.address}', shop.name);

  /// Goes back to the demo. The session at the pharmacy ends, and the copy of its data and its
  /// photos are removed from this phone.
  Future<void> useDemo() => _use('', '');

  Future<void> _use(String server, String name) async {
    final now = _ref.read(backendProvider);
    // Two servers would share the same files, so the first has to be left properly.
    if (!now.isDemo) await now.signOut();
    final next = backendFor(server, _ref.read(filesProvider), _ref.read(secretsProvider));
    await _ref.read(backendProvider.notifier).use(next);
    _ref
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(server: server, serverName: name));
  }
}
