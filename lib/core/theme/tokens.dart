import 'package:material_ui/material_ui.dart';

/// Spacing steps. Use these instead of loose numbers so screens share one rhythm.
abstract final class Gap {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double huge = 48;

  /// Left and right margin of every page.
  static const double page = 20;
}

/// Corner radii. Buttons, chips and bars are always full capsules: [StadiumBorder].
abstract final class Corner {
  static const double s = 14;
  static const double m = 20;
  static const double l = 28;
  static const double sheet = 36;

  static const BorderRadius small = BorderRadius.all(Radius.circular(s));
  static const BorderRadius medium = BorderRadius.all(Radius.circular(m));
  static const BorderRadius large = BorderRadius.all(Radius.circular(l));
}

/// How things move.
///
/// Things you touch follow a spring. Things that appear use [out]. [scene] is for longer pieces
/// that nobody has to wait for, such as a map that opens or a celebration.
abstract final class Motion {
  static const Duration tap = Duration(milliseconds: 110);
  static const Duration quick = Duration(milliseconds: 200);
  static const Duration base = Duration(milliseconds: 320);
  static const Duration slow = Duration(milliseconds: 520);
  static const Duration scene = Duration(milliseconds: 1100);

  /// Delay between neighbours when a list arrives.
  static const Duration stagger = Duration(milliseconds: 45);

  /// Fast start, long settle. The default for anything arriving.
  static const Curve out = Cubic(0.16, 1, 0.3, 1);

  /// For things leaving.
  static const Curve exit = Cubic(0.7, 0, 0.84, 0);

  /// For things travelling from one place to another.
  static const Curve travel = Cubic(0.65, 0, 0.35, 1);

  /// Small overshoot, for badges, checks and pops.
  static const Curve pop = Cubic(0.34, 1.56, 0.64, 1);

  /// Direct manipulation: presses, drags, toggles.
  static final SpringDescription snappy = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 350),
    bounce: 0.15,
  );

  /// Playful: the capsule landing, a stepper opening.
  static final SpringDescription bouncy = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 520),
    bounce: 0.36,
  );

  /// True when the phone or the in-app setting asks for less movement. Show the end
  /// state or a short fade, stop loops, and never hide information behind motion.
  static bool reduced(BuildContext context) => MediaQuery.disableAnimationsOf(context);
}
