import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../staff/large_text.dart';

/// Equally tall tiles two by two, for a grid that changes while somebody looks at it: a new one
/// rises in its place, one that is done shrinks away, and the others close the gap. A tile without
/// a neighbour has the whole line.
class FoldingGrid extends StatefulWidget {
  const FoldingGrid({super.key, required this.height, required this.tiles});

  /// Of one tile.
  final double height;

  /// Each one needs a key of its own.
  final List<Widget> tiles;

  @override
  State<FoldingGrid> createState() => _FoldingGridState();
}

class _FoldingGridState extends State<FoldingGrid> {
  static const _gap = Gap.m;

  /// Those that came with the page. The others rise in by themselves.
  late final _first = {for (final tile in widget.tiles) tile.key!};

  /// Those that are done, and where they stood.
  final _leaving = <Key, ({Widget tile, int at, int of})>{};

  /// What it was last laid out for.
  double? _width;

  @override
  void didUpdateWidget(FoldingGrid old) {
    super.didUpdateWidget(old);
    final here = {for (final tile in widget.tiles) tile.key!};
    _leaving.removeWhere((key, _) => here.contains(key));
    for (final (i, tile) in old.tiles.indexed) {
      if (here.contains(tile.key)) continue;
      _first.remove(tile.key);
      if (Motion.reduced(context)) continue;
      _leaving[tile.key!] = (tile: tile, at: i, of: old.tiles.length);
    }
  }

  /// The place of tile [i] when there are so many.
  Rect _place(int i, int of, double width) {
    final across = isLargeText(context) ? 1 : 2;
    final isAlone = i % across == 0 && i + across > of;
    final wide = isAlone ? width : (width - _gap * (across - 1)) / across;
    return Rect.fromLTWH(
      i % across * (wide + _gap),
      i ~/ across * (widget.height + _gap),
      wide,
      widget.height,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth, many = widget.tiles.length;
      // Nothing travels when the phone is turned.
      final isStill = Motion.reduced(context) || (_width ?? width) != width;
      final time = isStill ? Duration.zero : Motion.base;
      _width = width;
      return AnimatedContainer(
        duration: time,
        curve: Motion.travel,
        height: many == 0 ? 0 : _place(many - 1, many, width).bottom,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final MapEntry(:key, value: gone) in _leaving.entries)
              Positioned.fromRect(
                key: ValueKey(('gone', key)),
                rect: _place(gone.at, gone.of, width),
                child: _Leaving(
                  onGone: () => setState(() => _leaving.remove(key)),
                  child: gone.tile,
                ),
              ),
            for (final (i, tile) in widget.tiles.indexed)
              AnimatedPositioned.fromRect(
                key: ValueKey(tile.key),
                duration: time,
                curve: Motion.travel,
                rect: _place(i, many, width),
                child: _first.contains(tile.key) ? tile : Arrive(child: tile),
              ),
          ],
        ),
      );
    },
  );
}

/// Something that is done. It shrinks away, and nobody can touch it any more.
class _Leaving extends StatelessWidget {
  const _Leaving({required this.onGone, required this.child});

  final VoidCallback onGone;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: TweenAnimationBuilder(
        tween: Tween<double>(begin: 1, end: 0),
        duration: Motion.base,
        curve: Motion.exit,
        onEnd: onGone,
        builder: (context, left, child) => Opacity(
          opacity: left,
          child: Transform.scale(scale: 0.8 + 0.2 * left, child: child),
        ),
        child: child,
      ),
    ),
  );
}
