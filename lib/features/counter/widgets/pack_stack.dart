import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show OrderLine;

import '../../../core/kit.dart';

/// What is in an order as pictures that overlap a little, and how many more there are.
class PackStack extends StatelessWidget {
  const PackStack(this.lines, {super.key, this.size = 50, this.ticks = false});

  final List<OrderLine> lines;
  final double size;

  /// Whether the packs that are in the bag already carry a tick.
  final bool ticks;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) {
        final step = size * 0.8;
        final room = math.max(1, ((box.maxWidth - size) / step).floor() + 1);
        // The last place says how many more there are.
        final shown = lines.length <= room ? lines.length : room - 1;
        final places = math.min(lines.length, room);
        return SizedBox(
          width: size + step * math.max(0, places - 1),
          height: size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (i, line) in lines.take(shown).indexed)
                Positioned(
                  left: step * i,
                  child: _Disc(size, child: _art(line)),
                ),
              if (shown < lines.length)
                Positioned(
                  left: step * shown,
                  child: _Disc(size, child: _more(context, lines.length - shown)),
                ),
              // On top of all the pictures, or the next one would cover them.
              for (final (i, line) in lines.take(shown).indexed)
                if (ticks && line.packed)
                  Positioned(
                    key: ValueKey('tick $i'),
                    left: step * i - 2,
                    bottom: -2,
                    child: const _Tick(),
                  ),
            ],
          ),
        );
      },
    ),
  );

  Widget _art(OrderLine line) => MedicineArt.line(line, size: size * 0.7, onWell: true);

  Widget _more(BuildContext context, int many) => MediaQuery.withNoTextScaling(
    child: Text('+$many', style: numberStyle(size * 0.3, color: context.pal.muted)),
  );
}

/// The two packs on top of an order that is over, in one circle.
class PackPair extends StatelessWidget {
  const PackPair(this.lines, {super.key, this.size = 48});

  final List<OrderLine> lines;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(color: context.pal.sunken, shape: BoxShape.circle),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (lines.length > 1)
              Transform.translate(
                offset: Offset(size * 0.16, size * -0.09),
                child: MedicineArt.line(lines[1], size: size * 0.57, onWell: true),
              ),
            if (lines.isNotEmpty)
              Transform.translate(
                offset: lines.length > 1 ? Offset(size * -0.11, size * 0.07) : Offset.zero,
                child: MedicineArt.line(
                  lines.first,
                  size: size * (lines.length > 1 ? 0.68 : 0.78),
                  onWell: true,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// A circle with an edge in the colour of the card, so that it stands out from the one below it.
class _Disc extends StatelessWidget {
  const _Disc(this.size, {required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.pal.sunken,
      shape: BoxShape.circle,
      border: Border.all(
        color: context.pal.surface,
        width: 2.5,
        strokeAlign: BorderSide.strokeAlignOutside,
      ),
    ),
    child: SizedBox.square(
      dimension: size,
      child: Center(child: child),
    ),
  );
}

/// It pops in when a pack goes into the bag.
class _Tick extends StatelessWidget {
  const _Tick();

  @override
  Widget build(BuildContext context) => Springy(
    from: 0,
    target: 1,
    spring: Motion.bouncy,
    builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.pal.good,
        shape: BoxShape.circle,
        border: Border.all(
          color: context.pal.surface,
          width: 2,
          strokeAlign: BorderSide.strokeAlignOutside,
        ),
      ),
      child: SizedBox.square(
        dimension: 17,
        child: Icon(Icons.check_rounded, size: 13, color: context.pal.surface),
      ),
    ),
  );
}
