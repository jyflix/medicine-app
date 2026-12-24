import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// Whether text is small enough for things to stand side by side.
bool isRoomy(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) < 25;

/// The narrowest width at which [words] take no more lines than they do in [width]. Lines
/// come out about equally long, instead of one word being left alone on the last.
double evenWidth(BuildContext context, String words, TextStyle style, double width) {
  final painter = TextPainter(
    text: TextSpan(text: words, style: style),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  );
  int linesIn(double width) {
    painter.layout(maxWidth: width);
    return painter.computeLineMetrics().length;
  }

  final lines = linesIn(width);
  var low = lines == 1 ? width : width / 2, high = width;
  while (high - low > 4) {
    final middle = (low + high) / 2;
    linesIn(middle) > lines ? low = middle : high = middle;
  }
  painter.dispose();
  return high;
}

/// A day from `dayLabel` for the middle of a sentence: names of days keep their capital.
String inSentence(String day) => switch (day) {
  'Today' || 'Tomorrow' || 'Yesterday' => day.toLowerCase(),
  _ => day,
};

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
