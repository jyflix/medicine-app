import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Tiles in three equal columns, where a tile may take two of them or all three. Those in one row
/// are equally high, and every size of the letters in the settings has the same rows.
///
/// On a phone that is itself set to very large letters each tile has a line of its own. What is in
/// it can lie down there, see [ThemeReads.roomy].
class ThreeColumns extends StatelessWidget {
  const ThreeColumns(this.rows, {super.key, this.gap = Gap.m});

  /// The tiles of every row, each with the columns it takes. In one row that makes three.
  final List<List<(int, Widget)>> rows;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (!context.roomy) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gap.s,
        children: [
          for (final row in rows)
            for (final (_, tile) in row) tile,
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final one = (box.maxWidth - 2 * gap) / 3;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            for (final row in rows)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: [
                    for (final (columns, tile) in row)
                      SizedBox(width: one * columns + gap * (columns - 1), child: tile),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
