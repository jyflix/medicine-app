import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import 'three_columns.dart';
import 'tool_art.dart';

/// One of the tools of the admin: its picture, what it is called and where it is.
@immutable
final class Tool {
  const Tool(this.art, this.name, this.path, {this.waiting = 0, this.waits = 'waiting'});

  final ToolArt art;

  /// One or two words that fit under the picture.
  final String name;
  final String path;

  /// How much there is to do behind it. Zero shows nothing.
  final int waiting;

  /// What a screen reader says after that number: "3 to answer".
  final String waits;

  /// What a screen reader says.
  String get spoken => waiting == 0 ? name : '$name, $waiting $waits';
}

/// The tools of an admin, three beside each other. One with a wide picture counts as two of them,
/// so every row is full.
class ToolGrid extends StatelessWidget {
  const ToolGrid(this.rows, {super.key, this.place = 0});

  final List<List<Tool>> rows;

  /// How many rows of tools are above these. The pictures come alive one row after the other.
  final int place;

  @override
  Widget build(BuildContext context) => ThreeColumns([
    for (final (i, tools) in rows.indexed)
      [
        for (final (k, tool) in tools.indexed)
          (tool.art.isWide ? 2 : 1, Arrive(index: place + i, child: _Tile(tool, place + i + k))),
      ],
  ]);
}

/// The picture above the name, or beside it where letters are very large.
class _Tile extends StatelessWidget {
  const _Tile(this.tool, this.place);

  final Tool tool;
  final int place;

  @override
  Widget build(BuildContext context) => Panel(
    padding: context.roomy
        ? const EdgeInsets.fromLTRB(6, 12, 6, 13)
        : const EdgeInsets.fromLTRB(14, 12, 16, 12),
    radius: 24,
    onTap: () => context.push<void>(tool.path).ignore(),
    label: tool.spoken,
    child: context.roomy ? _standing(context) : _lying(context),
  );

  Widget _standing(BuildContext context) => Column(
    children: [
      Stack(
        clipBehavior: Clip.none,
        children: [
          ToolPicture(tool.art, size: 68, place: place),
          Positioned(top: -2, right: -8, child: _Waiting(tool.waiting)),
        ],
      ),
      const SizedBox(height: 7),
      TileName(tool.name),
    ],
  );

  Widget _lying(BuildContext context) => Row(
    spacing: 14,
    children: [
      if (!tool.art.isWide) ToolPicture(tool.art, size: 48, place: place),
      Expanded(
        child: WholeWords(child: Text(tool.name, style: context.text.titleMedium)),
      ),
      _Waiting(tool.waiting),
    ],
  );
}

/// The name under the picture of a tile. It stays in one line, and is a little smaller for that
/// on a small phone.
class TileName extends StatelessWidget {
  const TileName(this.name, {super.key, this.color});

  final String name;

  /// Null uses the colour of text.
  final Color? color;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      name,
      maxLines: 1,
      softWrap: false,
      style: context.text.titleSmall!.copyWith(color: color),
    ),
  );
}

/// How much there is to do, in a small capsule.
class _Waiting extends StatelessWidget {
  const _Waiting(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => Swap(
    child: count == 0
        ? const SizedBox.shrink()
        : DecoratedBox(
            key: ValueKey(count),
            // A rim in the colour of the card sets it apart from the picture under it.
            decoration: ShapeDecoration(
              color: context.pal.accent,
              shape: StadiumBorder(side: BorderSide(color: context.pal.surface, width: 2.5)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    textScaler: TextScaler.noScaling,
                    style: numberStyle(13, color: context.pal.onAccent),
                  ),
                ),
              ),
            ),
          ),
  );
}
