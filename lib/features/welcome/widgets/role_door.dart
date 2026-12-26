import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../app/reveal.dart';
import '../../../core/kit.dart';

/// A role to step into. Once chosen its picture plays, then picture and words melt into the
/// two halves of the capsule and the seam slides to the middle. That is the very shape the
/// doors of the app grow from, so to the eye it is one capsule all the way.
class RoleDoor extends StatelessWidget {
  const RoleDoor({
    super.key,
    required this.role,
    required this.title,
    required this.subtitle,
    required this.melting,
    required this.onTap,
  });

  final Role role;
  final String title;
  final String subtitle;
  final bool melting;

  /// With the place on the screen that the doors grow from.
  final void Function(BuildContext capsule) onTap;

  /// How long the picture plays first. Enough to see the door open or the scooter rear up.
  static const waking = Duration(milliseconds: 340);
  static const melts = Duration(milliseconds: 180);

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(role, context.pal.brightness);
    return Builder(
      builder: (context) => Stack(
        children: [
          RoleCapsule(role: role, title: title, subtitle: subtitle, onTap: () => onTap(context)),
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder(
                tween: Tween<double>(end: melting ? 1 : 0),
                duration: melting ? melts : Motion.quick,
                builder: (context, t, _) => t == 0
                    ? const SizedBox.shrink()
                    : Opacity(
                        opacity: math.min(1, t * 2),
                        child: CustomPaint(
                          painter: _MeltPainter(
                            t: t,
                            seam: RoleCapsule.seamOf(context),
                            a: pal.accent,
                            b: pal.primary,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MeltPainter extends CustomPainter {
  const _MeltPainter({required this.t, required this.seam, required this.a, required this.b});

  final double t, seam;
  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final at = lerpDouble(seam, size.width / 2, Motion.travel.transform(t))!;
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2)));
    paintDoors(
      canvas,
      Rect.fromCenter(
        center: Offset(at, size.height / 2),
        width: size.width * 2,
        height: size.height,
      ),
      a,
      b,
    );
  }

  @override
  bool shouldRepaint(_MeltPainter old) =>
      t != old.t || seam != old.seam || a != old.a || b != old.b;
}
