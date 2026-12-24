import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// Whether text is small enough for things to stand side by side.
bool isRoomy(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) < 25;

TextPainter _painter(String words, TextStyle style, TextScaler scaler) => TextPainter(
  text: TextSpan(text: words, style: style),
  textDirection: TextDirection.ltr,
  textScaler: scaler,
);

/// How wide [words] are on one line.
double lineWidth(String words, TextStyle style, TextScaler scaler) {
  final painter = _painter(words, style, scaler)..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

double _longestWord(String words, TextStyle style, TextScaler scaler) =>
    words.split(' ').map((word) => lineWidth(word, style, scaler)).reduce(math.max);

/// [style], smaller where the longest of [words] would not fit into [width] in one piece.
TextStyle unbroken(BuildContext context, String words, TextStyle style, double width) {
  final scaler = MediaQuery.textScalerOf(context), size = style.fontSize!;
  final share = width / _longestWord(words, style, scaler);
  // Never so small that it is hard to read. Then a word is better in two pieces.
  return share >= 1
      ? style
      : style.copyWith(fontSize: size * math.max(share * 0.99, 18 / scaler.scale(size)));
}

/// The narrowest width at which [words] take no more lines than they do in [width]. Lines
/// come out about equally long, instead of one word being left alone on the last.
double evenWidth(BuildContext context, String words, TextStyle style, double width) {
  final scaler = MediaQuery.textScalerOf(context);
  final painter = _painter(words, style, scaler);
  int linesIn(double width) {
    painter.layout(maxWidth: width);
    return painter.computeLineMetrics().length;
  }

  final lines = linesIn(width);
  // No narrower than its longest word, which would break.
  final least = lines == 1 ? width : math.max(width / 2, _longestWord(words, style, scaler) + 1);
  var low = math.min(least, width), high = width;
  while (high - low > 4) {
    final middle = (low + high) / 2;
    linesIn(middle) > lines ? low = middle : high = middle;
  }
  painter.dispose();
  return high;
}

/// For a table with amounts on the right, such as the bill. Its rows cannot wrap, so very
/// large words grow a little less in it and long amounts keep their place.
class AmountTable extends StatelessWidget {
  const AmountTable({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.4, child: child);
}

/// A block of a page that opens when there is something to show and closes when there is
/// not. Brings its own space below, so a closed one leaves no gap.
class Part extends StatelessWidget {
  const Part(this.child, {super.key, this.gap = Gap.l});

  final Widget? child;
  final double gap;

  @override
  Widget build(BuildContext context) => Unfold(
    child: child == null
        ? null
        : Padding(
            // Different things fade into each other, the same thing just updates.
            key: ValueKey((child.runtimeType, child!.key)),
            padding: EdgeInsets.only(bottom: gap),
            child: child,
          ),
  );
}

/// Builds with the present moment and again every few seconds, for words such as "4 min
/// away" that change while nothing else does.
class Ticking extends ConsumerStatefulWidget {
  const Ticking({super.key, required this.builder});

  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  ConsumerState<Ticking> createState() => _TickingState();
}

class _TickingState extends ConsumerState<Ticking> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, ref.watch(clockProvider)());
}
