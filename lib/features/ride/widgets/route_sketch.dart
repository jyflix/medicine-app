import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// A trip in one line: from the pharmacy, along a winding road, to the part of town where the
/// order goes. A scooter rides it once when the sketch appears.
class RouteSketch extends StatelessWidget {
  const RouteSketch({super.key, required this.km, required this.area});

  final double km;

  /// Where it goes, no closer than the neighbourhood.
  final String area;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final still = Motion.reduced(context);
    final name = context.text.titleSmall!;
    final far = Text(distanceLabel(km), style: numberStyle(18, color: pal.ink));
    return Semantics(
      label: '${distanceLabel(km)}, from the pharmacy to $area',
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(
            height: 44,
            child: Row(
              children: [
                const IconWell(Icons.storefront_rounded, size: 44),
                Expanded(
                  child: TweenAnimationBuilder(
                    tween: Tween(begin: still ? 1.0 : 0.0, end: 1.0),
                    duration: still ? Duration.zero : const Duration(milliseconds: 1700),
                    // Sets off once the card has landed.
                    curve: const Interval(0.25, 1, curve: Curves.easeInOutCubic),
                    builder: (context, t, mark) => LayoutBuilder(
                      builder: (context, box) => Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _Road(t: t, pal: pal),
                            ),
                          ),
                          Positioned(
                            left: 6 + (box.maxWidth - _mark - 12) * t,
                            bottom: _Road.under(box.maxHeight, _onRoad(box.maxWidth, t)) + 2,
                            child: mark!,
                          ),
                        ],
                      ),
                    ),
                    child: const ScooterMark(size: _mark),
                  ),
                ),
                IconWell(Icons.home_rounded, size: 44, color: pal.accent, ink: pal.onAccent),
              ],
            ),
          ),
          const SizedBox(height: Gap.xs),
          if (context.roomy)
            // Any larger and the names under the two ends would break apart.
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: WholeWords(
                      child: Text('Pharmacy', style: name.copyWith(color: pal.muted)),
                    ),
                  ),
                  far,
                  const SizedBox(width: Gap.m),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topRight,
                      heightFactor: 1,
                      child: WholeWords(
                        child: Text(
                          area,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: name,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            // The picture of a shop is enough. The name of the area may need a line of its own.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Gap.m,
                children: [
                  far,
                  Text(area, style: name),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static const _mark = 26.0;

  /// How far along the road the middle of the scooter is, from 0 to 1.
  static double _onRoad(double width, double t) =>
      (6 + _mark / 2 + (width - _mark - 12) * t) / width;
}

class _Road extends CustomPainter {
  const _Road({required this.t, required this.pal});

  final double t;
  final Pal pal;

  /// How high the road lies above the bottom, [x] of the way along.
  static double under(double height, double x) => height * 0.2 + math.sin(x * math.pi * 2) * 4;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Path();
    for (var i = 0; i <= 40; i++) {
      final x = i / 40, y = size.height - under(size.height, x);
      // Tucked under the two ends.
      final at = -5 + x * (size.width + 10);
      i == 0 ? line.moveTo(at, y) : line.lineTo(at, y);
    }
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(line, brush..color = pal.line);
    final whole = line.computeMetrics().first;
    canvas.drawPath(whole.extractPath(0, whole.length * t), brush..color = pal.primary);
  }

  @override
  bool shouldRepaint(_Road old) => t != old.t || pal != old.pal;
}
