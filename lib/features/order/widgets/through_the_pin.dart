import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The map of an order, and from the moment the rider gets there the [door] of the customer.
///
/// The one does not fade into the other: the camera dives into the pin of the home, and the pin
/// opens up into the street in front of it. When less should move, it does fade.
class ThroughThePin extends StatelessWidget {
  const ThroughThePin({
    super.key,
    required this.enter,
    required this.pin,
    required this.map,
    required this.door,
  });

  /// The rider's way to the door, 0 to 1. The first part of it is enough to open the pin.
  final Animation<double> enter;

  /// The middle of the head of the pin. Null when it cannot be seen, then the door opens in the
  /// middle.
  final Offset? pin;
  final Widget map;

  /// Null while the order is on the road.
  final Widget? door;

  static const _opening = Interval(0, 0.31);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest, middle = size.center(Offset.zero);
      final from = pin ?? middle, still = Motion.reduced(context);
      final reach = [
        for (final corner in [
          Offset.zero,
          size.topRight(Offset.zero),
          size.bottomLeft(Offset.zero),
          size.bottomRight(Offset.zero),
        ])
          (corner - from).distance,
      ].reduce(math.max);
      return AnimatedBuilder(
        animation: enter,
        builder: (context, _) {
          final t = door == null
              ? 0.0
              : still
              ? enter.value
              : _opening.transform(enter.value);
          // Slowly at first, then right through it.
          final dive = still ? 1.0 : math.pow(t, 1.9).toDouble();
          return Stack(
            fit: StackFit.expand,
            children: [
              if (t < 1)
                KeyedSubtree(
                  key: const ValueKey('map'),
                  child: Transform.scale(
                    scale: still ? 1 : 1 + 1.6 * dive,
                    origin: from - middle,
                    child: RepaintBoundary(child: map),
                  ),
                ),
              if (door case final door?)
                CustomPaint(
                  key: const ValueKey('door'),
                  // The rim is what is left of the pin.
                  foregroundPainter: t < 1 && !still
                      ? _Rim(from, reach * dive, context.pal.accent)
                      : null,
                  child: ClipOval(
                    clipBehavior: t < 1 && !still ? Clip.antiAlias : Clip.none,
                    clipper: _Hole(from, reach * dive),
                    child: Opacity(opacity: still ? t : 1, child: door),
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}

class _Hole extends CustomClipper<Rect> {
  const _Hole(this.at, this.radius);

  final Offset at;
  final double radius;

  @override
  Rect getClip(Size size) => Rect.fromCircle(center: at, radius: radius);

  @override
  bool shouldReclip(_Hole old) => at != old.at || radius != old.radius;
}

class _Rim extends CustomPainter {
  const _Rim(this.at, this.radius, this.color);

  final Offset at;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final width = 6 + radius * 0.05;
    canvas
      ..clipRect(Offset.zero & size)
      ..drawCircle(
        at,
        math.max(radius, MapPinPainter.headRadius - width / 2),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
  }

  @override
  bool shouldRepaint(_Rim old) => at != old.at || radius != old.radius || color != old.color;
}
