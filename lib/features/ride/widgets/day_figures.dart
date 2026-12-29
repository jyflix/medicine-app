import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A number and what it counts.
typedef Figure = ({String value, String name});

/// A few numbers in columns of the same width, each with its name below, so that they stay side by
/// side whatever the size of the letters.
class FigureCells extends StatelessWidget {
  const FigureCells(this.figures, {super.key});

  final List<Figure> figures;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: Gap.m,
    children: [
      for (final (:value, :name) in figures)
        Expanded(
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(value, style: numberStyle(20, color: context.pal.ink)),
                ),
                Text(name, style: context.text.bodySmall),
              ],
            ),
          ),
        ),
    ],
  );
}

/// What was earned today, and below it what came with it.
class DayFigures extends StatelessWidget {
  const DayFigures({super.key, required this.total, required this.figures, this.opens = false});

  /// The sum of the day, with whatever moves on it.
  final Widget total;
  final List<Figure> figures;

  /// Whether a tap leads to more of it.
  final bool opens;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                "Today's earnings",
                style: context.text.titleSmall!.copyWith(color: pal.muted),
              ),
            ),
            if (opens) Icon(Icons.chevron_right_rounded, size: 22, color: pal.muted),
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: total),
        const SizedBox(height: Gap.l),
        FigureCells(figures),
      ],
    );
  }
}
