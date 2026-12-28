import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

// Rows and headlines that a rider can read with very large letters on a small phone.

/// How much fits side by side, which depends on the size of the letters and of the screen.
extension Room on BuildContext {
  /// Whether an icon, words and a figure fit side by side. Names of places do not break.
  bool get roomForThree =>
      MediaQuery.textScalerOf(this).scale(10) < 14 && MediaQuery.sizeOf(this).width >= 360;
}

/// Large words that may be long, such as the name of a place. With the largest letters they
/// would break apart, so they grow no further than a small phone can hold.
class Headline extends StatelessWidget {
  const Headline(this.words, {super.key, required this.style, this.maxLines});

  final String words;
  final TextStyle style;
  final int? maxLines;

  static const _largest = 36.0;

  @override
  Widget build(BuildContext context) => Text(
    words,
    style: style,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    textScaler: MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: math.max(1, _largest / style.fontSize!)),
  );
}

/// A row with a figure on the right, such as an amount or a time. With large letters it goes
/// below the title.
class FigureRow extends StatelessWidget {
  const FigureRow({
    super.key,
    this.icon,
    this.color,
    this.ink,
    required this.title,
    this.subtitle,
    required this.value,
    this.onTap,
  });

  final IconData? icon;
  final Color? color, ink;
  final String title, value;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final room = context.roomy, icon = this.icon;
    return PanelRow(
      leading: context.roomForThree && icon != null ? IconWell(icon, color: color, ink: ink) : null,
      title: title,
      subtitle: room ? subtitle : [value, ?subtitle].join(', '),
      value: room ? value : null,
      onTap: onTap,
    );
  }
}
