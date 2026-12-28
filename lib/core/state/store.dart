import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backend/files.dart';

/// Tiny settings that must be readable straight away, such as the theme. For what belongs to a
/// person, use `myStoreProvider` instead.
abstract interface class Store {
  Iterable<String> get keys;

  /// Null when nothing is kept under [key].
  String? read(String key);

  /// Null removes what is there.
  void write(String key, String? value);
}

/// Keeps them on the phone, in one small file among the app's others.
///
/// An iPhone has a place of its own for settings, but copies it into every backup, and what lies in
/// somebody's basket belongs there as little as their prescriptions do.
final class FileStore implements Store {
  FileStore._(this._files, this._all);

  /// Starts with nothing when nothing was kept yet, or when the file cannot be read.
  static Future<FileStore> open(Files files) async {
    var all = <String, String>{};
    try {
      final text = await files.readText(_name);
      if (text != null) all = {...(jsonDecode(text) as Map).cast<String, String>()};
    } on Object catch (e) {
      debugPrint('The settings could not be read: $e');
    }
    return FileStore._(files, all);
  }

  static const _name = 'settings.json';

  final Files _files;
  final Map<String, String> _all;

  /// Whether the file is being written, and whether it is out of date.
  bool _writing = false, _behind = false;

  @override
  Iterable<String> get keys => _all.keys;
  @override
  String? read(String key) => _all[key];
  @override
  void write(String key, String? value) {
    if (_all[key] == value) return;
    value == null ? _all.remove(key) : _all[key] = value;
    _behind = true;
    if (!_writing) unawaited(_save());
  }

  /// One write at a time. What changes in the meantime goes into the next.
  Future<void> _save() async {
    _writing = true;
    try {
      while (_behind) {
        _behind = false;
        await _files.writeText(_name, jsonEncode(_all));
      }
    } on Object catch (e) {
      // The phone is full, for example. Choices then last until the app closes.
      debugPrint('The settings could not be saved: $e');
    } finally {
      _writing = false;
    }
  }
}

/// Forgets everything when the app closes. For tests, and wherever nothing should be saved.
final class MemoryStore implements Store {
  final Map<String, String> _all = {};

  @override
  Iterable<String> get keys => _all.keys;
  @override
  String? read(String key) => _all[key];
  @override
  void write(String key, String? value) => value == null ? _all.remove(key) : _all[key] = value;
}

/// Set in `main` and in tests.
final storeProvider = Provider<Store>((ref) => throw UnimplementedError('storeProvider'));
