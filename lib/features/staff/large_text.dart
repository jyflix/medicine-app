import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// Whether the text is set so large that what stands beside it has to move above or below. No size
/// in the settings of the app is, only that of a phone that is itself set to very large letters.
bool isLargeText(BuildContext context) => context.letters > 1.42;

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
