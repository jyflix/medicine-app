import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/local_backend.dart';
import 'package:pillion_core/pillion_core.dart';

/// What a pharmacy's own server looks like to the screens: the same people and records, only
/// not a demo. Tests that need it to be slow, or to fail, extend it.
base class Pharmacy implements Backend {
  Pharmacy(this.inner);

  /// A server with everything in the world of [backend], and nobody signed in.
  Pharmacy.like(LocalBackend backend, {required DateTime Function() clock})
    : inner = LocalBackend.inMemory(backend.engine.db, backend.engine.vault, clock: clock);

  final LocalBackend inner;

  @override
  bool get isDemo => false;
  @override
  Db get db => inner.db;
  @override
  Stream<Set<Col<Entity>>> get changes => inner.changes;
  @override
  ValueListenable<Session?> get session => inner.session;
  @override
  ValueListenable<Link> get link => inner.link;
  @override
  Future<void> open() => inner.open();
  @override
  Future<Session> signIn(String login, String password) => inner.signIn(login, password);
  @override
  Future<Session> signUp(SignUp form) => inner.signUp(form);
  @override
  Future<void> signOut() => inner.signOut();
  @override
  Future<String> putPhoto(Uint8List bytes) => inner.putPhoto(bytes);
  @override
  Future<Uint8List?> photo(String id) => inner.photo(id);
  @override
  void setActive(bool active) => inner.setActive(active);
  @override
  Future<void> dispose() => inner.dispose();
  @override
  Future<Object?> call(String method, [Json args = const {}]) => inner.call(method, args);
}
