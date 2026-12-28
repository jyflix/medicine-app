import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The bell for new work. Tests override this with [SilentBell].
final bellProvider = Provider<Bell>((ref) => Bell.exists ? const PhoneBell() : SilentBell());

/// The phone as the bell on the counter. It rings while the app is on screen, and it can stay
/// awake, so that nobody has to wake it to see what came in. While the app is out of sight the
/// phone's own notifications ring instead, see `Alerts.show`.
///
/// Nothing here throws. A phone that cannot ring never gets in the way of the app.
abstract interface class Bell {
  /// Whether this device has one at all. A browser has not.
  static bool get exists =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Rings once, as loud as the phone's notifications are. False when nobody can hear it. Only
  /// Android can tell: an iPhone does not show apps its silent switch, so the answer there is true.
  Future<bool> ring();

  /// Keeps the screen on for as long as the app is on it.
  Future<void> stayAwake(bool on);
}

/// The real thing. Its other half is a few lines in `MainActivity.kt` and `AppDelegate.swift`.
final class PhoneBell implements Bell {
  const PhoneBell();

  /// Takes two calls. `ring` answers whether it could be heard, and `stayAwake` comes with a bool.
  static const channel = MethodChannel('pharmacy/bell');

  @override
  Future<bool> ring() async => await _ask<bool>('ring') ?? false;

  @override
  Future<void> stayAwake(bool on) => _ask<void>('stayAwake', on);

  static Future<T?> _ask<T>(String what, [Object? how]) async {
    try {
      return await channel.invokeMethod<T>(what, how);
    } on Object catch (error) {
      debugPrint('Bell: $error');
      return null;
    }
  }
}

/// Makes no sound. Stands in on the web, and in tests, which can count how often a phone would
/// have rung.
final class SilentBell implements Bell {
  int rings = 0;

  /// What [stayAwake] was told last.
  bool awake = false;

  /// What [ring] says.
  bool heard = true;

  @override
  Future<bool> ring() async {
    rings++;
    return heard;
  }

  @override
  Future<void> stayAwake(bool on) async => awake = on;
}
