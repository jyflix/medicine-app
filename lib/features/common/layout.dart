// Ways to measure words and to keep them in one piece, and three small parts that many pages share:
// `EvenText`, which leaves no word alone, `Part`, which opens and closes, and `Ticking`, which
// follows the clock.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';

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

/// [words] in which a time stays in one piece at the end of a line, never "8:30" above "am".
String wholeTimes(String words) => words.replaceAll(RegExp(r' (?=[ap]m\b)'), '\u00a0');

/// [words] in which a figure stays with what it counts, never "650" above "mg".
String wholeFigures(String words) => words.replaceAll(RegExp(r'(?<=\d) '), '\u00a0');

/// [words] whose last two stay together, so that none stands alone on the last line. A number goes
/// with the word before it, as in "type 2 diabetes" and "these 5."
String paired(String words) => words.replaceAll(
  RegExp(r' (?=\S+$)|(?<!\bof) (?=\d+ \S+$)| (?=\d+\.(?: |$))'),
  '\u00a0',
);

/// [words] that go on in the next line after a comma rather than in the middle of a part, so that
/// "about 2 days" is only taken apart where it is longer than a line, which is [width] wide.
String tied(BuildContext context, String words, TextStyle style, double width) {
  final scaler = MediaQuery.textScalerOf(context);
  String tie(String part) =>
      lineWidth('$part,', style, scaler) < width ? part.replaceAll(' ', '\u00a0') : part;
  return [
    for (final line in words.split('\n'))
      if (line.split(', ') case final parts when parts.length > 1)
        parts.map(tie).join(', ')
      else
        line,
  ].join('\n');
}

/// How wide the words of a row are on this page, between its picture and its arrow.
double rowWords(BuildContext context) {
  final page = MediaQuery.sizeOf(context).width;
  return page - 2 * pageInset(page) - 120;
}

/// How wide the longest of [words] is. With less room than this it is torn.
double widestWord(String words, TextStyle style, TextScaler scaler) =>
    words.split(' ').map((word) => lineWidth(word, style, scaler)).reduce(math.max);

/// [style], smaller where the longest of [words] would not fit into [width] in one piece.
TextStyle unbroken(BuildContext context, String words, TextStyle style, double width) {
  final scaler = MediaQuery.textScalerOf(context), size = style.fontSize!;
  final share = width / widestWord(words, style, scaler);
  // Never so small that it is hard to read. Then a word is better in two pieces.
  return share >= 1
      ? style
      : style.copyWith(
          fontSize: size * math.max(share * 0.99, math.min(1, 18 / scaler.scale(size))),
        );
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
  final least = lines == 1 ? width : math.max(width / 2, widestWord(words, style, scaler) + 1);
  var low = math.min(least, width), high = width;
  while (high - low > 4) {
    final middle = (low + high) / 2;
    linesIn(middle) > lines ? low = middle : high = middle;
  }
  painter.dispose();
  return high;
}

/// [words] in lines of about the same length, so that no word stands alone in the last one. None is
/// torn in two either.
class EvenText extends StatelessWidget {
  const EvenText(this.words, {super.key, required this.style, this.centred = false});

  final String words;
  final TextStyle style;

  /// For a page on which everything stands in the middle.
  final bool centred;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // Aligned, because a column may stretch it to its own width.
    builder: (context, box) {
      final style = unbroken(context, words, this.style, box.maxWidth);
      return Align(
        alignment: centred ? Alignment.center : AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: evenWidth(context, words, style, box.maxWidth)),
          child: Text(words, textAlign: centred ? TextAlign.center : null, style: style),
        ),
      );
    },
  );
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
