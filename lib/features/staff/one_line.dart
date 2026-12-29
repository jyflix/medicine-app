import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../common/layout.dart';

/// Words that stay on one line. Where they are a little too long they get smaller, and only what
/// is still too long after that is cut. For names, beside something that needs its room.
class OneLine extends StatelessWidget {
  const OneLine(this.words, {super.key, required this.style});

  final String words;
  final TextStyle style;

  /// Words never get smaller than this share of their size.
  static const _least = 0.72;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context), size = style.fontSize!;
      final share = box.maxWidth / (lineWidth(words, style, scaler) + 1);
      return Text(
        words,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
        textScaler: share >= 1
            ? scaler
            : TextScaler.linear(scaler.scale(size) / size * math.max(share, _least)),
      );
    },
  );
}
