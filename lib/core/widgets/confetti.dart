import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Throws a handful of capsules and tablets into the air, for the moments worth it: an
/// order placed, a parcel delivered, a reward.
///
/// ```dart
/// PillBurst.play(context);
/// ```
///
/// They fly up from the middle of the widget at [context], or from the screen position
/// [from], tumble, land on the bottom edge and are gone in under two seconds. Touches pass
/// straight through. With less movement asked for they only fade in and out where they are.
abstract final class PillBurst {
  static void play(BuildContext context, {Offset? from}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final box = context.findRenderObject();
    if (overlay == null) return;
    final start =
        from ??
        switch (box) {
          final RenderBox b when b.hasSize => b.localToGlobal(b.size.center(Offset.zero)),
          _ => null,
        };
    final pal = context.pal;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Burst(
        from: start,
        pal: pal,
        onGone: () => entry
          ..remove()
          ..dispose(),
      ),
    );
    overlay.insert(entry);
  }
}

class _Burst extends StatefulWidget {
  const _Burst({required this.from, required this.pal, required this.onGone});

  final Offset? from;
  final Pal pal;
  final VoidCallback onGone;

  @override
  State<_Burst> createState() => _BurstState();
}

class _BurstState extends State<_Burst> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this);
  _World? _world;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_world != null) return;
    final size = MediaQuery.sizeOf(context);
    final still = Motion.reduced(context);
    _world = _World(size, widget.from ?? size.center(Offset.zero), widget.pal, still: still);
    _run
      ..duration = still ? const Duration(milliseconds: 1000) : _World.life
      ..forward().whenComplete(widget.onGone);
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _BurstPainter(_world!, _run)),
      ),
    ),
  );
}

enum _Kind { capsule, tablet, half }

/// One pill in the air. Positions are pixels, speeds pixels a second, angles radians.
class _Pill {
  _Pill({
    required this.kind,
    required this.a,
    required this.b,
    required this.size,
    required this.at,
    required this.speed,
    required this.angle,
    required this.spin,
    required this.tilt,
    required this.roll,
  });

  final _Kind kind;
  final Color a, b;

  /// Thickness of a capsule, half the width of a tablet.
  final double size;
  Offset at, speed;

  /// Turning in the plane of the screen.
  double angle, spin;

  /// Turning towards and away from you.
  double tilt, roll;
  bool landed = false;
}

/// The physics: gravity, air that slows light things down, and a floor.
class _World {
  _World(this.size, Offset from, Pal pal, {required this.still}) {
    final random = math.Random();
    double between(double low, double high) => low + random.nextDouble() * (high - low);
    final cream = Color.lerp(pal.accent, Colors.white, 0.72)!;
    final pairs = [
      (pal.primary, pal.accent),
      (pal.accent, cream),
      (pal.primary, cream),
      (pal.accent, pal.primary),
    ];
    final plain = [pal.accent, cream, Color.lerp(pal.primary, Colors.white, 0.55)!];
    // Taller screens need a stronger throw to look the same.
    final power = (size.height / 844).clamp(0.7, 1.5);
    for (var i = 0; i < _count; i++) {
      final kind = switch (i % 7) {
        0 || 1 || 3 || 5 => _Kind.capsule,
        2 || 6 => _Kind.tablet,
        _ => _Kind.half,
      };
      final (a, b) = kind == _Kind.capsule
          ? pairs[random.nextInt(pairs.length)]
          : (plain[random.nextInt(plain.length)], pal.ink);
      // Mostly up, some to the sides, like something popping open.
      final direction = -math.pi / 2 + (random.nextDouble() + random.nextDouble() - 1) * 1.75;
      final speed = between(420, 1550) * power;
      pills.add(
        _Pill(
          kind: kind,
          a: a,
          b: b,
          size: kind == _Kind.capsule ? between(8.5, 13) : between(7, 10.5),
          at: from + Offset.fromDirection(direction, 6),
          speed: Offset.fromDirection(direction, speed),
          angle: between(0, 2 * math.pi),
          spin: between(-9, 9),
          tilt: between(0, 2 * math.pi),
          roll: between(3, 11) * (random.nextBool() ? 1 : -1),
        ),
      );
    }
    // Small ones first, so the big ones pass in front.
    pills.sort((x, y) => x.size.compareTo(y.size));
    if (still) run(0.3);
  }

  static const life = Duration(milliseconds: 1700);
  static const _count = 54, _gravity = 2300.0, _air = 2.0, _step = 1 / 240;

  final Size size;
  final bool still;
  final pills = <_Pill>[];

  double _clock = 0;

  /// Time not simulated yet. The painter carries each pill this much further.
  double spare = 0;

  /// Moves on to [seconds] in equal steps, so the burst is the same on every screen.
  void run(double seconds) {
    while (_clock + _step <= seconds) {
      _clock += _step;
      for (final p in pills) {
        p
          ..speed = Offset(
            p.speed.dx * (1 - _air * _step),
            p.speed.dy * (1 - _air * _step) + _gravity * _step,
          )
          ..at += p.speed * _step
          ..angle += p.spin * _step
          ..tilt += p.roll * _step;
        final floor = size.height - p.size * 0.6;
        if (p.at.dy > floor && p.speed.dy > 0) {
          p
            ..at = Offset(p.at.dx, floor)
            ..speed = Offset(p.speed.dx * 0.62, -p.speed.dy * 0.34)
            ..spin = p.spin * 0.6 + p.speed.dx * 0.02
            ..roll = p.roll * 0.5
            ..landed = true;
        }
      }
    }
    spare = seconds - _clock;
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.world, this.run) : super(repaint: run);

  final _World world;
  final Animation<double> run;

  static final _paint = Paint();

  /// A tablet snapped along its line, one unit in radius, centred on its weight.
  static final _halfMoon = Path()
    ..addArc(Rect.fromCircle(center: const Offset(0, -0.42), radius: 1), 0, math.pi)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final t = run.value;
    if (t >= 1) return;
    final double show;
    if (world.still) {
      show = math.min(t / 0.2, (1 - t) / 0.35).clamp(0, 1);
    } else {
      world.run(t * _World.life.inMicroseconds / Duration.microsecondsPerSecond);
      show = 1;
    }
    for (final p in world.pills) {
      // Pops into being and shrinks away at the end instead of fading, so it stays solid.
      final scale = world.still
          ? 1.0
          : Motion.out.transform((t / 0.07).clamp(0, 1)) *
                (1 - Motion.exit.transform(((t - 0.8) / 0.2).clamp(0, 1)));
      final at = p.at + p.speed * world.spare;
      if (at.dy < -40 || at.dx < -40 || at.dx > size.width + 40) continue;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(p.angle)
        ..scale(scale);
      switch (p.kind) {
        case _Kind.capsule:
          _capsule(canvas, p, show);
        case _Kind.tablet:
          _tablet(canvas, p, show);
        case _Kind.half:
          _half(canvas, p, show);
      }
      canvas.restore();
    }
  }

  Paint _fill(Color color, double show) => _paint
    ..color = color.withValues(alpha: show)
    ..style = PaintingStyle.fill;

  Color _shade(Color color, [double by = 0.14]) => Color.lerp(color, Colors.black, by)!;

  /// Which way up-left is from the point of view of something turned by [angle].
  static Offset _light(double angle) => Offset.fromDirection(-2.2 - angle);

  /// A real capsule seen from any side: end on it is a circle, and the seam between its
  /// colours is a ring that bulges away from whichever end points at you.
  void _capsule(Canvas canvas, _Pill p, double show) {
    final r = p.size / 2;
    final flat = math.cos(p.tilt), near = math.sin(p.tilt);
    final half = r + r * 1.35 * flat.abs();
    // Past the vertical the ends have changed places.
    final (left, right) = flat >= 0 ? (p.a, p.b) : (p.b, p.a);
    final towards = flat >= 0 ? near : -near;
    final round = Radius.circular(r);
    final body = Rect.fromLTRB(-half, -r, half, r);
    final light = _light(p.angle);
    final lit = body.shift(Offset(0, light.dy.sign * r * 0.16)).deflate(r * 0.1);

    void halves(Rect box, Color left, Color right, double r) {
      final (behind, front, side) = towards >= 0 ? (left, right, 1.0) : (right, left, -1.0);
      canvas
        ..drawRRect(RRect.fromRectAndRadius(box, round), _fill(behind, show))
        ..drawRRect(
          side > 0
              ? RRect.fromRectAndCorners(
                  Rect.fromLTRB(0, box.top, box.right, box.bottom),
                  topRight: round,
                  bottomRight: round,
                )
              : RRect.fromRectAndCorners(
                  Rect.fromLTRB(box.left, box.top, 0, box.bottom),
                  topLeft: round,
                  bottomLeft: round,
                ),
          _fill(front, show),
        )
        ..drawOval(
          Rect.fromCenter(
            center: Offset(0, box.center.dy),
            width: 2 * r * near.abs(),
            height: box.height,
          ),
          _fill(front, show),
        );
    }

    halves(body, _shade(left), _shade(right), r);
    halves(lit, left, right, r * 0.9);
    if (half > r * 1.35) {
      final y = light.dy.sign * r * 0.42;
      canvas.drawLine(
        Offset(-half + r * 0.9, y),
        Offset(half - r * 0.9, y),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.42 * show)
          ..strokeWidth = r * 0.24
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  /// A coin with some thickness, scored across the middle.
  void _tablet(Canvas canvas, _Pill p, double show) {
    final r = p.size;
    final face = math.cos(p.tilt).abs(), edge = math.sin(p.tilt) * r * 0.44;
    final flat = r * math.max(face, 0.06);
    final front = Rect.fromCenter(center: Offset(0, edge / 2), width: r * 2, height: flat * 2);
    final back = front.shift(Offset(0, -edge));
    canvas
      ..drawOval(back, _fill(_shade(p.a, 0.18), show))
      ..drawRect(
        Rect.fromLTRB(-r, math.min(-edge, edge) / 2, r, math.max(-edge, edge) / 2),
        _fill(_shade(p.a, 0.18), show),
      )
      ..drawOval(front, _fill(p.a, show));
    if (face > 0.25) {
      canvas.drawLine(
        Offset(-r * 0.62, front.center.dy),
        Offset(r * 0.62, front.center.dy),
        Paint()
          ..color = _shade(p.a, 0.2).withValues(alpha: show)
          ..strokeWidth = r * 0.16 * face
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _half(Canvas canvas, _Pill p, double show) {
    final r = p.size * 1.12;
    final face = math.max(math.cos(p.tilt).abs(), 0.1), edge = math.sin(p.tilt) * r * 0.4;
    canvas
      ..save()
      ..translate(0, -edge / 2)
      ..scale(r, r * face)
      ..drawPath(_halfMoon, _fill(_shade(p.a, 0.18), show))
      ..translate(0, edge / (r * face))
      ..drawPath(_halfMoon, _fill(p.a, show))
      ..restore();
  }

  @override
  bool shouldRepaint(_BurstPainter old) => world != old.world;
}
