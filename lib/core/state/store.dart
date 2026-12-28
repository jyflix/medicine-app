import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tiny settings that must be readable straight away, such as the theme. For what belongs to a
/// person, use `myStoreProvider` instead.
abstract interface class Store {
  Iterable<String> get keys;

  /// Null when nothing is kept under [key].
  String? read(String key);

  /// Null removes what is there.
  void write(String key, String? value);
}

/// Keeps them on the phone.
final class PrefsStore implements Store {
  const PrefsStore(this._prefs);

  /// Falls back to memory where nothing may be saved, such as a browser that blocks storage.
  /// Choices then last until the app closes.
  static Future<Store> open() async {
    try {
      return PrefsStore(await SharedPreferences.getInstance());
    } on Object catch (e) {
      debugPrint('Settings cannot be saved here: $e');
      return MemoryStore();
    }
  }

  final SharedPreferences _prefs;

  @override
  Iterable<String> get keys => _prefs.getKeys();
  @override
  String? read(String key) => _prefs.getString(key);
  @override
  void write(String key, String? value) =>
      value == null ? _prefs.remove(key) : _prefs.setString(key, value);
}

/// Forgets everything when the app closes. For tests, and wherever nothing can or should be saved.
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
