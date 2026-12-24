import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Figures side by side, as many in a row as can be read. Those in one row are equally high.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.tiles, this.least = 130});

  final List<StatTile> tiles;

  /// The least width that the words of a tile need.
  final double least;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final large = math.max(1, MediaQuery.textScalerOf(context).scale(1) * 0.75);
      final columns = ((box.maxWidth + Gap.m) / (least * large + Gap.m)).floor().clamp(1, 3);
      return Column(
        spacing: Gap.m,
        children: [
          for (var i = 0; i < tiles.length; i += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gap.m,
                children: [
                  for (var k = i; k < i + columns; k++)
                    // The last one fills what would be a hole.
                    if (k < tiles.length) Expanded(child: tiles[k]),
                ],
              ),
            ),
        ],
      );
    },
  );
}
