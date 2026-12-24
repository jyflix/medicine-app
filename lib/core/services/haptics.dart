import 'package:flutter/services.dart';

/// One vocabulary of touches, so the same thing always feels the same.
abstract final class Haptics {
  /// Follows the setting on the phone's settings screen.
  static bool enabled = true;

  /// A button or card was pressed.
  static void tap() => _run(HapticFeedback.lightImpact);

  /// One step of many: a digit, a stepper, a slider notch.
  static void tick() => _run(HapticFeedback.selectionClick);

  /// Two things joined: a swipe reached the end, a sheet snapped open.
  static void snap() => _run(HapticFeedback.mediumImpact);

  static void success() => _run(HapticFeedback.successNotification);
  static void error() => _run(HapticFeedback.errorNotification);

  static void _run(Future<void> Function() feedback) {
    if (enabled) feedback().ignore();
  }
}
