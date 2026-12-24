import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tiny settings that must be readable straight away, such as the theme.
abstract interface class Store {
  String? read(String key);
  void write(String key, String? value);
}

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
  String? read(String key) => _prefs.getString(key);
  @override
  void write(String key, String? value) =>
      value == null ? _prefs.remove(key) : _prefs.setString(key, value);
}

final class MemoryStore implements Store {
  final Map<String, String> _all = {};

  @override
  String? read(String key) => _all[key];
  @override
  void write(String key, String? value) => value == null ? _all.remove(key) : _all[key] = value;
}

/// Set in `main` and in tests.
final storeProvider = Provider<Store>((ref) => throw UnimplementedError('storeProvider'));
