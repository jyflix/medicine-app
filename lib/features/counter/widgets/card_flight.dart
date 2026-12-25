import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Sends a card to where its order lives now. It lifts off, shrinks into the shop's capsule
/// on the way and slips into its new tab, so that nothing ever just vanishes.
abstract final class CardFlight {
  /// [card] sets off from [from] and lands in the middle of [to], where [onLanding] counts it.
  /// Both are places on the screen.
  static void send(
    BuildContext context, {
    required Widget card,
    required Rect from,
    required Rect to,
    required VoidCallback onLanding,
  }) {
    final overlay = Overlay.of(context, rootOverlay: true);
    // It starts further down while something stands above all pages.
    final top = (overlay.context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero);
    Flight.launch(
      overlay,
      time: const Duration(milliseconds: 640),
      at: 1,
      onReach: onLanding,
      builder: (way) =>
          _Card(way: way, card: card, from: from.shift(-top), to: to.shift(-top), pal: context.pal),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.way,
    required this.card,
    required this.from,
    required this.to,
    required this.pal,
  });

  final Animation<double> way;
  final Widget card;
  final Rect from, to;
  final Pal pal;

  /// What it has become by the time it lands.
  static const _pill = Size(46, 22);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: way,
    builder: (context, card) {
      final t = way.value;
      final Rect(center: start, :width, :height) = from;
      // It gathers itself first, then goes up faster than sideways.
      final small = Motion.travel.transform(part(t, 0, 0.72));
      final up = Motion.travel.transform(part(t, 0.1, 1));
      final across = Curves.easeInOutSine.transform(part(t, 0.05, 1));
      final w = lerpDouble(width, _pill.width, small)!;
      final h = lerpDouble(height, _pill.height, small)!;
      final at = Offset(
        lerpDouble(start.dx, to.center.dx, across)! + math.sin(math.pi * part(t, 0.1, 1)) * 26,
        lerpDouble(start.dy, to.center.dy, up)!,
      );
      final radius = BorderRadius.circular(math.min(h / 2, lerpDouble(Corner.l, h / 2, small)!));
      final gone = part(t, 0.9, 1);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: Rect.fromCenter(center: at, width: w, height: h),
            child: Opacity(
              opacity: 1 - gone,
              child: Transform.scale(
                scale: 1 - 0.4 * gone,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [for (final s in pal.lift) s.scale(math.sin(math.pi * t))],
                    gradient: LinearGradient(
                      stops: const [0.5, 0.5],
                      colors: [pal.primary, pal.accent],
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Opacity(
                      opacity: 1 - part(t, 0.16, 0.5),
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: SizedBox(width: width, height: height, child: card),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    child: card,
  );
}
