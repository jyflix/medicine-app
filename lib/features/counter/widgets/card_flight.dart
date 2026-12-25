import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Sends a card to where its order lives now. It lifts off, shrinks into the shop's capsule
/// on the way and slips into its new tab, so that nothing ever just vanishes.
abstract final class Flight {
  /// [card] sets off from [from] and lands in the middle of [to], where [onLanding] counts it.
  static void send(
    BuildContext context, {
    required Widget card,
    required Rect from,
    required Rect to,
    required VoidCallback onLanding,
  }) {
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Flight(
        card: card,
        from: from,
        to: to,
        pal: context.pal,
        onDone: () {
          entry.remove();
          onLanding();
        },
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
  }
}

class _Flight extends StatefulWidget {
  const _Flight({
    required this.card,
    required this.from,
    required this.to,
    required this.pal,
    required this.onDone,
  });

  final Widget card;
  final Rect from, to;
  final Pal pal;
  final VoidCallback onDone;

  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 640))
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone();
    });

  @override
  void initState() {
    super.initState();
    _run.forward();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  /// What it has become by the time it lands.
  static const _pill = Size(46, 22);

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _run,
        builder: (context, card) {
          final t = _run.value;
          final Rect(center: start, :width, :height) = widget.from;
          // It gathers itself first, then goes up faster than sideways.
          final small = Motion.travel.transform(part(t, 0, 0.72));
          final up = Motion.travel.transform(part(t, 0.1, 1));
          final across = Curves.easeInOutSine.transform(part(t, 0.05, 1));
          final w = lerpDouble(width, _pill.width, small)!;
          final h = lerpDouble(height, _pill.height, small)!;
          final at = Offset(
            lerpDouble(start.dx, widget.to.center.dx, across)! +
                math.sin(math.pi * part(t, 0.1, 1)) * 26,
            lerpDouble(start.dy, widget.to.center.dy, up)!,
          );
          final radius = BorderRadius.circular(
            math.min(h / 2, lerpDouble(Corner.l, h / 2, small)!),
          );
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
                        boxShadow: [
                          for (final s in widget.pal.lift) s.scale(math.sin(math.pi * t)),
                        ],
                        gradient: LinearGradient(
                          stops: const [0.5, 0.5],
                          colors: [widget.pal.primary, widget.pal.accent],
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
        child: widget.card,
      ),
    ),
  );
}
