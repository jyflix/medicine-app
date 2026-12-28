import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Short secrets, such as the proof that someone is signed in.
abstract interface class Secrets {
  /// Null when there is none.
  Future<String?> read(String key);

  /// A null [value] removes it.
  Future<void> write(String key, String? value);
}

/// Keeps secrets in the phone's own keychain, out of reach of other apps and backups.
///
/// A keychain can fail: a restored phone may hold keys it can no longer open. Then the
/// secret counts as gone, and the person signs in again.
final class DeviceSecrets implements Secrets {
  const DeviceSecrets();

  static const _keychain = FlutterSecureStorage(
    // Readable after the first unlock, so the app can start behind the lock screen.
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read(String key) async {
    try {
      return await _keychain.read(key: key);
    } on PlatformException catch (e) {
      debugPrint('Could not read from the keychain: ${e.code}');
      return null;
    }
  }

  @override
  Future<void> write(String key, String? value) async {
    try {
      await _keychain.write(key: key, value: value);
    } on PlatformException catch (e) {
      debugPrint('Could not write to the keychain: ${e.code}');
    }
  }
}

/// For tests, where nothing needs to outlive the run.
final class MemorySecrets implements Secrets {
  final Map<String, String> _all = {};

  @override
  Future<String?> read(String key) async => _all[key];

  @override
  Future<void> write(String key, String? value) async =>
      value == null ? _all.remove(key) : _all[key] = value;
}
