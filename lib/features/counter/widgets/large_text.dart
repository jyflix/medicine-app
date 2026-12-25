import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Whether the text is set so large that what stands beside it has to move above or below.
bool isLargeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 21;

/// A title whose words stay in one piece, however large the text is set.
class WholeTitle extends StatelessWidget {
  const WholeTitle(this.words, {super.key, required this.style});

  final String words;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => isLargeText(context)
      ? LayoutBuilder(
          builder: (context, box) => Text(
            words,
            style: style,
            textScaler: wholeWords(
              context,
              words,
              style: style,
              room: box.maxWidth - 1,
              most: double.infinity,
            ),
          ),
        )
      : Text(words, style: style);
}

/// Tiles beside each other and equally tall, or one below the other when the text is large.
class TileRow extends StatelessWidget {
  const TileRow({super.key, required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => isLargeText(context)
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: Gap.m, children: tiles)
      : IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Gap.m,
            children: [for (final tile in tiles) Expanded(child: tile)],
          ),
        );
}
