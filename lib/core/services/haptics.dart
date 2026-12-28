import 'package:flutter/services.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show OrderStatus;

/// One vocabulary of touches, so the same thing always feels the same.
abstract final class Haptics {
  /// Follows the app's own setting for vibration, see `AppSettings.haptics`.
  static bool enabled = true;

  /// A button or card was pressed.
  static void tap() => _run(HapticFeedback.lightImpact);

  /// One step of many: a digit, a stepper, a slider notch.
  static void tick() => _run(HapticFeedback.selectionClick);

  /// Two things joined: a swipe reached the end, a sheet snapped open.
  static void snap() => _run(HapticFeedback.mediumImpact);

  static void success() => _run(HapticFeedback.successNotification);
  static void error() => _run(HapticFeedback.errorNotification);

  /// News of an order: it went wrong, there is something to do at the door, or it is a step
  /// further.
  static void order(OrderStatus status) => status.isFailed
      ? error()
      : status.index >= OrderStatus.arrived.index
      ? success()
      : snap();

  static void _run(Future<void> Function() feedback) {
    if (enabled) feedback().ignore();
  }
}
