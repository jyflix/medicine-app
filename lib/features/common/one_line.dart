// Two ways to set words, so that they read well at every text size: `OneLine` for a name, and
// `InParts` for what comes in parts.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';
import 'layout.dart';

/// A name on one line: of a medicine, a plan or a person.
///
/// Where the line is too short, because the phone is small or letters are large, the letters of
/// this one name get smaller, so that the page keeps its shape. A name that is too long even then
/// goes on in the next line. It is never cut, because how strong a medicine is stands at the end.
class OneLine extends StatelessWidget {
  const OneLine(this.words, {super.key, required this.style, this.least = 0.9, this.align});

  final String words;
  final TextStyle style;

  /// How small the letters may get, as a share of the size they have at Normal.
  final double least;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = style.fontSize!, full = MediaQuery.textScalerOf(context).scale(size);
      final shown = _fitting(box.maxWidth, math.min(full, size * least), full);
      return WholeWords(
        child: Text(
          words,
          style: style,
          textAlign: align,
          textScaler: TextScaler.linear(shown / size),
        ),
      );
    },
  );

  /// The largest size up to [full] at which the words take no more lines than at [small].
  double _fitting(double width, double small, double full) {
    final painter = TextPainter(
      text: TextSpan(text: words, style: style),
      textDirection: TextDirection.ltr,
    );
    int linesAt(double size) {
      painter
        ..textScaler = TextScaler.linear(size / style.fontSize!)
        ..layout(maxWidth: width);
      return painter.computeLineMetrics().length;
    }

    final few = linesAt(small);
    var low = small, high = full;
    if (linesAt(full) <= few) low = full;
    while (high - low > 0.2) {
      final middle = (low + high) / 2;
      linesAt(middle) > few ? high = middle : low = middle;
    }
    painter.dispose();
    return low;
  }
}

/// Words in parts, "1 in the morning, after food, for 30 days", which go on in the next line after
/// a comma. No single word of them is left alone there.
class InParts extends StatelessWidget {
  const InParts(this.words, {super.key, required this.style, this.align});

  final String words;
  final TextStyle style;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        Text(tied(context, words, style, box.maxWidth), style: style, textAlign: align),
  );
}
