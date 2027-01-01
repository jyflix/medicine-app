import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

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

/// Leads to the pharmacy that the app belongs to and back to the demo, see [Backends].
final backendsProvider = Provider<Backends>(Backends.new);

/// The server of a pharmacy, and what the pharmacy is called.
typedef Pharmacy = ({Uri address, String name});

/// The backend for [server], or the demo when that is empty.
Backend backendFor(String server, Files files, Secrets secrets) =>
    server.isEmpty ? LocalBackend(files) : RemoteBackend(Uri.parse(server), files, secrets);

/// Opens what the app starts with: the pharmacy that [settings] name, or the demo.
///
/// An app from a store only goes back to the pharmacy that it was built for, see
/// [AppSettings.read]. Nobody could sign out of another one any more, so what this phone still keeps
/// of it is removed first.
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

  /// The pharmacy that the app belongs to, see [Edition.server]. Null when it belongs to none.
  Pharmacy? get own {
    final Edition(:server, :serverName) = _ref.read(editionProvider);
    return server.isEmpty ? null : (address: Uri.parse(server), name: serverName);
  }

  /// Connects to [shop], which is the app's [own], signed out. The demo and everything in it stay on
  /// this phone for later.
  Future<void> connect(Pharmacy shop) => _use('${shop.address}', shop.name);

  /// Signs in at the pharmacy. The phone numbers of the demo, which nobody can have, lead to
  /// [Edition.reviewServer] instead, when the app was built with one.
  Future<void> signIn(String login, String password) async {
    await _goWith(login);
    await _ref.read(backendProvider).signIn(login, password);
  }

  /// Creates an account at the pharmacy, or where [signIn] would look for its number.
  Future<void> signUp(SignUp form) async {
    await _goWith(form.phone);
    await _ref.read(backendProvider).signUp(form);
  }

  /// Goes to the server that knows this number, and stays where the app is when that is right.
  Future<void> _goWith(String phone) async {
    final Edition(:server, :serverName, :reviewServer) = _ref.read(editionProvider);
    if (reviewServer.isEmpty) return;
    final isThere = _ref.read(settingsProvider).server == reviewServer;
    if (isDemoPhone(phone) != isThere) await _use(isThere ? server : reviewServer, serverName);
  }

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
