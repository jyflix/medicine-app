import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tiny settings that must be readable straight away, such as the theme.
abstract interface class Store {
  String? read(String key);
  void write(String key, String? value);
}

final class PrefsStore implements Store {
  const PrefsStore(this._prefs);

  static Future<PrefsStore> open() async => PrefsStore(await SharedPreferences.getInstance());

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
