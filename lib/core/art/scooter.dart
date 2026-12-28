import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../widgets/capsule.dart';
import '../widgets/motion.dart';

/// The colours of one scooter and its rider, worked out from a role's palette.
@immutable
final class ScooterLook {
  const ScooterLook({
    required this.a,
    required this.b,
    required this.dark,
    required this.cloth,
    required this.pale,
    required this.signal,
    required this.beam,
  });

  factory ScooterLook.of(Pal pal, {Color? a, Color? b}) {
    final body = a ?? pal.primary, trim = b ?? pal.accent;
    // Tyres and seat have to stand out from a dark page too, so they are never quite black.
    final ink = pal.isDark ? Color.lerp(pal.bg, pal.ink, 0.17)! : pal.ink;
    final dark = Color.lerp(ink, body, 0.12)!;
    final pale = pal.isDark ? pal.ink : pal.surface;
    return ScooterLook(
      a: body,
      b: trim,
      dark: dark,
      cloth: Color.lerp(dark, pale, pal.isDark ? 0.24 : 0.26)!,
      pale: pale,
      signal: pal.isDark ? Color.lerp(pal.badSoft, pal.bad, 0.72)! : pal.bad,
      beam: Color.lerp(trim, Colors.white, 0.45)!,
    );
  }

  /// Body and helmet.
  final Color a;

  /// Jacket, fender and hubs.
  final Color b;

  /// Tyres, seat and visor.
  final Color dark;

  /// Trousers.
  final Color cloth;

  /// Rims, gloves, shoes and the lamp.
  final Color pale;

  /// The light at the back.
  final Color signal;

  /// The lamp while it is on, and its light on the road.
  final Color beam;

  @override
  bool operator ==(Object other) =>
      other is ScooterLook &&
      other.a == a &&
      other.b == b &&
      other.dark == dark &&
      other.cloth == cloth &&
      other.pale == pale &&
      other.signal == signal &&
      other.beam == beam;

  @override
  int get hashCode => Object.hash(a, b, dark, cloth, pale, signal, beam);
}

/// How the scooter and its rider are held at one moment. Everything rests at zero.
@immutable
final class ScooterPose {
  const ScooterPose({
    this.wheels = 0,
    this.lean = 0,
    this.squash = 0,
    this.stand = 0,
    this.foot = 0,
    this.wave = 0,
    this.wind = 0,
    this.time = 0,
    this.open = 0,
    this.hop = 0,
  });

  /// Radians the wheels have turned.
  final double wheels;

  /// -1 nose up, as when pulling away, to 1 nose down, as when braking.
  final double lean;

  /// How far the suspension is pressed, 0 to 1. Below zero it stretches.
  final double squash;

  /// 1 when propped on its stand with the front wheel a little off the ground.
  final double stand;

  /// 1 when the rider has a foot on the ground.
  final double foot;

  /// 1 when the rider has a hand in the air.
  final double wave;

  /// 0 the scarf hangs down, 1 it streams out behind.
  final double wind;

  /// Seconds, for the small movements that never stop.
  final double time;

  /// How far the delivery capsule is open.
  final double open;

  /// How far the rider is above the seat. At 1 they are gone.
  final double hop;

  @override
  bool operator ==(Object other) =>
      other is ScooterPose &&
      other.wheels == wheels &&
      other.lean == lean &&
      other.squash == squash &&
      other.stand == stand &&
      other.foot == foot &&
      other.wave == wave &&
      other.wind == wind &&
      other.time == time &&
      other.open == open &&
      other.hop == hop;

  @override
  int get hashCode => Object.hash(wheels, lean, squash, stand, foot, wave, wind, time, open, hop);
}

/// Paints the scooter. Scenes that put it in a larger picture call [draw], which works in
/// scooter units: [width] across, the origin on the ground midway between the wheels.
class ScooterPainter extends CustomPainter {
  const ScooterPainter({
    required this.look,
    this.pose = const ScooterPose(),
    this.rider = true,
    this.parcel = true,
    this.light = false,
    this.cargo,
  });

  final ScooterLook look;
  final ScooterPose pose;
  final bool rider, parcel, light;

  /// Draws something of your own on the back seat, with the origin in the middle of the seat.
  /// Together with a [parcel] it is inside the box and shows once that opens.
  final void Function(Canvas canvas)? cargo;

  static const width = 180.0;
  static const height = 166.0;

  /// Without a rider there is less to make room for.
  static const heightAlone = 126.0;

  static const wheelRadius = 23.0;
  static const _rear = Offset(-54, -wheelRadius);
  static const _front = Offset(54, -wheelRadius);

  /// Where the load rests.
  static const backSeat = Offset(-70, -78);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / width;
    canvas
      ..save()
      ..translate(size.width / 2 + 11 * s, size.height - 3 * s)
      ..scale(s);
    draw(canvas);
    canvas.restore();
  }

  static final _pod = Path()
    ..moveTo(-4, -17)
    ..lineTo(-4, -28)
    ..cubicTo(-6, -46, -10, -60, -20, -66)
    ..lineTo(-74, -71)
    ..cubicTo(-88, -70, -93, -58, -88, -48)
    ..cubicTo(-85, -40, -80, -34, -73, -30)
    ..arcToPoint(const Offset(-35, -27), radius: const Radius.circular(20))
    ..cubicTo(-31, -21, -26, -17, -18, -17)
    ..close();

  static final _shield = Path()
    ..moveTo(-16, -17)
    ..lineTo(16, -17)
    ..cubicTo(32, -17, 42, -25, 44, -40)
    ..cubicTo(46, -58, 43, -76, 35, -92)
    ..lineTo(25, -90)
    ..cubicTo(32, -74, 34, -58, 31, -42)
    ..cubicTo(29.5, -32, 24, -27, 14, -27)
    ..lineTo(-16, -27)
    ..close();

  static final _seat = Path()
    ..moveTo(-8, -67)
    ..cubicTo(-8, -73, -14, -74, -20, -73.5)
    ..cubicTo(-30, -72.5, -38, -73, -46, -76)
    ..cubicTo(-54, -79, -70, -79, -80, -78)
    ..cubicTo(-87, -77, -88, -70, -82, -68)
    ..lineTo(-12, -63)
    ..cubicTo(-9, -63, -8, -65, -8, -67)
    ..close();

  static final _torso = Path()
    ..moveTo(-35, -71)
    ..cubicTo(-39, -71, -41, -74, -41.5, -78)
    ..cubicTo(-44, -94, -42, -111, -31, -119)
    ..cubicTo(-22, -125, -9, -122, -6, -112)
    ..cubicTo(-4, -102, -5, -92, -7, -82)
    ..cubicTo(-8, -75, -12, -72, -17, -71.6)
    ..close();

  static final _helmet = Path()
    ..moveTo(-33, -140)
    ..cubicTo(-33, -153, -24, -160, -13, -160)
    ..cubicTo(-1, -160, 7, -152, 7.4, -141)
    ..cubicTo(7.8, -134, 9, -130, 8, -126.5)
    ..cubicTo(7, -122, 3, -121, -2, -121)
    ..lineTo(-19, -121)
    ..cubicTo(-28, -121, -33, -128, -33, -140)
    ..close();

  static final _visor = Path()
    ..moveTo(-3, -148.5)
    ..lineTo(4, -148.5)
    ..cubicTo(7.6, -146.5, 9, -142, 9, -138)
    ..cubicTo(9, -134.5, 8.6, -132.4, 5, -132)
    ..lineTo(-1, -131.4)
    ..cubicTo(-7, -131, -11.5, -135, -11.5, -140)
    ..cubicTo(-11.5, -145, -8, -148.5, -3, -148.5)
    ..close();

  /// The part of a shape that light from the top left does not reach.
  static Path _under(Path shape, double dx, double dy) =>
      Path.combine(PathOperation.difference, shape, shape.shift(Offset(dx, dy)));

  static final _body = Path.combine(PathOperation.union, _pod, _shield);
  static final _bodyUnder = _under(_body, -3.2, -5);
  static final _torsoUnder = _under(_torso, -4, -5);
  static final _helmetUnder = _under(_helmet, -4, -6);

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final _shade = Paint()..color = Colors.black.withValues(alpha: 0.10);
  static final _gloss = _line(Colors.white.withValues(alpha: 0.42), 3.2);

  void draw(Canvas canvas) {
    final fill = Paint();
    canvas.save();
    if (pose.stand != 0) {
      canvas
        ..translate(_rear.dx, 0)
        ..rotate(_prop)
        ..translate(-_rear.dx, 0);
    }
    _wheel(canvas, _rear);
    canvas.drawLine(_front, const Offset(40, -58), _line(look.dark, 7));
    _wheel(canvas, _front);
    _fender(canvas);

    // Everything above rides on the suspension.
    canvas
      ..save()
      ..translate(0, 5 * pose.squash - 30)
      ..rotate(_tilt)
      ..translate(0, 30);
    if (light) _beam(canvas);
    if (pose.stand > 0) _stand(canvas);
    canvas
      ..drawPath(_body, fill..color = look.a)
      ..drawPath(_bodyUnder, _shade)
      ..drawLine(const Offset(33, -80), const Offset(36.5, -62), _gloss)
      ..drawLine(const Offset(-74, -62), const Offset(-46, -60), _gloss)
      ..drawRRect(
        RRect.fromLTRBR(-3, -30, 25, -26, const Radius.circular(2)),
        fill..color = look.dark,
      )
      ..drawRRect(
        RRect.fromLTRBR(-93, -62, -86, -50, const Radius.circular(3.5)),
        fill..color = look.signal,
      );
    _badge(canvas);
    if (parcel) {
      if (pose.open > 0) _load(canvas);
      _capsule(canvas);
    }
    canvas.drawPath(_seat, fill..color = look.dark);
    if (!parcel) _load(canvas);
    _cockpit(canvas);
    if (rider && pose.hop < 1) {
      if (pose.hop > 0) {
        final fade = Color.fromRGBO(0, 0, 0, 1 - pose.hop * pose.hop);
        canvas
          ..saveLayer(const Rect.fromLTRB(-80, -220, 50, 12), Paint()..color = fade)
          ..translate(0, -48 * pose.hop);
        _rider(canvas);
        canvas.restore();
      } else {
        _rider(canvas);
      }
    }
    canvas
      ..restore()
      ..restore();
  }

  /// Where a point on the body is in this [pose]. For a scene that takes the load over from
  /// the scooter and has to start exactly where it was.
  Offset place(Offset at) {
    Offset turn(Offset at, double by) {
      final c = math.cos(by), s = math.sin(by);
      return Offset(at.dx * c - at.dy * s, at.dx * s + at.dy * c);
    }

    final sprung = turn(at.translate(0, 30), _tilt).translate(0, 5 * pose.squash - 30);
    return turn(sprung.translate(-_rear.dx, 0), _prop).translate(_rear.dx, 0);
  }

  /// How far the body and what is on it are turned in this [pose].
  double get turned => _tilt + _prop;

  double get _tilt => 0.055 * pose.lean;
  double get _prop => -0.075 * pose.stand;

  void _load(Canvas canvas) {
    if (cargo == null) return;
    canvas
      ..save()
      ..translate(backSeat.dx, backSeat.dy);
    cargo!(canvas);
    canvas.restore();
  }

  /// Two flat wedges of light that end on the road. Where they overlap it is brighter.
  void _beam(Canvas canvas) {
    final glow = Paint()..color = look.beam.withValues(alpha: 0.15);
    canvas
      ..drawPath(_nearBeam, glow)
      ..drawPath(_farBeam, glow);
  }

  static final _nearBeam = Path()
    ..moveTo(44, -98)
    ..lineTo(186, -58)
    ..quadraticBezierTo(198, -26, 186, 3)
    ..lineTo(150, 3)
    ..lineTo(44, -91)
    ..close();

  static final _farBeam = Path()
    ..moveTo(44, -99)
    ..lineTo(232, -84)
    ..quadraticBezierTo(250, -38, 230, 3)
    ..lineTo(138, 3)
    ..lineTo(44, -90)
    ..close();

  void _wheel(Canvas canvas, Offset at) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(pose.wheels);
    final fill = Paint()..color = look.dark;
    final rim = _line(look.pale, 3.4);
    canvas
      ..drawCircle(Offset.zero, wheelRadius, fill)
      ..drawCircle(Offset.zero, 13, rim);
    for (var i = 0; i < 5; i++) {
      canvas.drawLine(Offset.zero, Offset.fromDirection(i * math.pi * 2 / 5, 12), rim);
    }
    canvas
      ..drawCircle(Offset.zero, 5, fill..color = look.b)
      ..restore();
  }

  void _fender(Canvas canvas) {
    final arc = Rect.fromCircle(center: _front, radius: 24.5);
    canvas
      ..drawArc(
        arc,
        math.pi * 1.08,
        math.pi * 0.76,
        false,
        _line(Color.lerp(look.b, Colors.black, 0.1)!, 11),
      )
      ..drawArc(arc.inflate(1.4), math.pi * 1.08, math.pi * 0.755, false, _line(look.b, 8.2))
      ..drawArc(arc.inflate(2), math.pi * 1.46, math.pi * 0.14, false, _gloss);
  }

  void _stand(Canvas canvas) {
    final t = pose.stand.clamp(0.0, 1.0);
    // It slides in a little as it swings up, so that it ends hidden behind the body.
    final foot = 5 + 16.5 * t;
    final leg = _line(look.dark, 4.6);
    canvas
      ..save()
      ..translate(-20, -25 + 4 * t)
      ..rotate((1 - t) * 1.5 + 0.18)
      ..drawLine(Offset.zero, Offset(0, foot), leg)
      ..drawLine(Offset(-3 * t, foot + 0.5 * t), Offset(4 * t, foot - 0.5 * t), leg)
      ..restore();
  }

  void _badge(Canvas canvas) {
    canvas
      ..save()
      ..translate(-22, -43)
      ..rotate(-math.pi / 4)
      ..translate(-9, -4);
    CapsulePainter(a: look.pale, b: look.b, gloss: false).paint(canvas, const Size(18, 8));
    canvas.restore();
  }

  void _capsule(Canvas canvas) {
    canvas
      ..save()
      // Opens away from the rider: only the back half moves.
      ..translate(-103 - 25.2 * pose.open, -120);
    CapsulePainter(
      a: look.b,
      b: look.a,
      aspect: 1.5,
      split: pose.open,
    ).paint(canvas, Size(60 + 25.2 * pose.open, 40));
    canvas
      ..restore()
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          -85,
          -82.5,
          -58,
          -74,
          topLeft: const Radius.circular(5),
          topRight: const Radius.circular(4),
        ),
        Paint()..color = look.dark,
      );
  }

  void _cockpit(Canvas canvas) {
    final fill = Paint();
    canvas
      ..drawLine(const Offset(28, -98), const Offset(22.4, -112), _line(look.dark, 2.2))
      ..drawLine(const Offset(20.6, -116.5), const Offset(22.4, -112.5), _line(look.dark, 6.4))
      ..drawLine(const Offset(29, -96), const Offset(11, -98.5), _line(look.dark, 5.5))
      ..drawRRect(
        RRect.fromLTRBR(21, -103, 45, -86, const Radius.circular(8.5)),
        fill..color = look.a,
      )
      ..drawLine(const Offset(28, -98.5), const Offset(33, -98.5), _gloss)
      ..drawCircle(const Offset(42, -94.5), 7.6, fill..color = look.dark)
      ..drawCircle(const Offset(42.6, -94.5), 5.6, fill..color = light ? look.beam : look.pale);
  }

  void _rider(Canvas canvas) {
    const hip = Offset(-27, -78), shoulder = Offset(-20, -110), grip = Offset(15, -98);
    const board = Offset(11, -36);
    // The front is off the ground while on the stand, so the road is a little further down.
    final ankle = Offset.lerp(board, Offset(2, -7 + 4.2 * pose.stand), pose.foot)!;
    // The hand goes up beside the helmet, clear of the mirror, and swings about the elbow.
    final swing = Offset.fromDirection(0.95, math.sin(pose.time * 9) * 5 * pose.wave);
    final hand = Offset.lerp(grip, const Offset(24, -139), pose.wave)! + swing;
    final fill = Paint();
    final sleeve = _limb(shoulder, hand, 24 + 3 * pose.wave, 23 + 4 * pose.wave, -1);
    final scarf = Color.lerp(look.a, Colors.black, 0.18)!;
    final far = Color.lerp(look.cloth, look.dark, 0.5)!;
    canvas
      ..drawPath(_limb(hip, board + const Offset(4, 0), 42, 43, 1), _line(far, 13))
      ..drawPath(_shoe(board + const Offset(4, 0)), fill..color = Color.lerp(look.pale, far, 0.3)!)
      ..drawPath(
        _limb(shoulder, grip + const Offset(1, 0), 23, 22, -1),
        _line(Color.lerp(look.b, Colors.black, 0.18)!, 10),
      )
      ..drawCircle(grip + const Offset(1, 0), 5, fill..color = Color.lerp(look.pale, far, 0.3)!)
      ..drawPath(_limb(hip, ankle, 42, 43, 1), _line(look.cloth, 14))
      ..drawPath(_shoe(ankle), fill..color = look.pale)
      ..drawPath(_torso, fill..color = look.b)
      ..drawPath(_torsoUnder, _shade)
      ..drawPath(_scarf(), fill..color = scarf)
      ..drawLine(const Offset(-27, -120), const Offset(-9, -119), _line(scarf, 9))
      ..drawPath(sleeve, _line(Color.lerp(look.b, Colors.black, 0.1)!, 11.5))
      ..drawPath(sleeve.shift(const Offset(0.9, -0.9)), _line(look.b, 9))
      ..drawCircle(hand, 5.6, fill..color = look.pale)
      ..drawPath(_helmet, fill..color = look.a)
      ..drawPath(_helmetUnder, _shade)
      ..drawLine(const Offset(-30.4, -138), const Offset(-12, -138), _line(look.b, 4))
      ..drawPath(_visor, fill..color = look.dark)
      ..drawLine(
        const Offset(-3.6, -144),
        const Offset(1.6, -144),
        _line(Colors.white.withValues(alpha: 0.42), 2.4),
      )
      ..drawArc(
        Rect.fromCircle(center: const Offset(-13, -140), radius: 14.5),
        math.pi * 1.12,
        math.pi * 0.3,
        false,
        _gloss,
      );
  }

  static Path _shoe(Offset ankle) => Path()
    ..addRRect(
      RRect.fromLTRBAndCorners(
        ankle.dx - 7.5,
        ankle.dy - 3,
        ankle.dx + 16,
        ankle.dy + 7,
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(7.5),
        bottomLeft: const Radius.circular(3.4),
        bottomRight: const Radius.circular(3.4),
      ),
    );

  /// A ribbon from the back of the neck. Each step along it turns a little more than the
  /// last, which is what makes it look like cloth.
  Path _scarf() {
    const steps = 6;
    final wind = pose.wind.clamp(0.0, 1.0);
    final reach = 3.4 + 2.9 * wind;
    var at = const Offset(-28, -119);
    final upper = <Offset>[], lower = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final s = i / steps;
      final flap = math.sin(pose.time * 11 - s * 4.4) * (0.10 + 0.55 * wind) * s;
      final angle = math.pi * (0.62 - 0.1 * s + (0.44 + 0.1 * s) * wind) + flap;
      final side = Offset.fromDirection(angle + math.pi / 2, 4.2 - 0.8 * s);
      upper.add(at + side);
      lower.add(at - side);
      at += Offset.fromDirection(angle, reach);
    }
    final path = Path()..moveTo(upper.first.dx, upper.first.dy);
    _curve(path, upper);
    path.lineTo(at.dx, at.dy);
    _curve(path, [...lower.reversed]);
    return path..close();
  }

  /// Carries on through [points] in one smooth line that starts and ends on the outer two.
  static void _curve(Path path, List<Offset> points) {
    path.lineTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final p = points[i];
      final next = i == points.length - 2 ? points[i + 1] : Offset.lerp(p, points[i + 1], 0.5)!;
      path.quadraticBezierTo(p.dx, p.dy, next.dx, next.dy);
    }
  }

  /// An arm or a leg from [from] to [to], bending at the elbow or knee with a soft corner.
  static Path _limb(Offset from, Offset to, double upper, double lower, double side) {
    final d = to - from;
    final gap = d.distance.clamp((upper - lower).abs() + 0.01, upper + lower - 0.01);
    final along = (upper * upper - lower * lower + gap * gap) / (2 * gap);
    final off = math.sqrt(math.max(0, upper * upper - along * along));
    final u = d / d.distance;
    final joint = from + u * along + Offset(u.dy, -u.dx) * (off * side);
    final before = Offset.lerp(joint, from, 7 / upper)!, after = Offset.lerp(joint, to, 7 / lower)!;
    return Path()
      ..moveTo(from.dx, from.dy)
      ..lineTo(before.dx, before.dy)
      ..quadraticBezierTo(joint.dx, joint.dy, after.dx, after.dy)
      ..lineTo(to.dx, to.dy);
  }

  @override
  bool shouldRepaint(ScooterPainter old) =>
      look != old.look ||
      pose != old.pose ||
      rider != old.rider ||
      parcel != old.parcel ||
      light != old.light ||
      cargo != old.cargo;
}

/// A picture as a screen reader meets it: one image with a [label], or nothing at all when
/// it is only there to look nice. Art that moves all the time also gets its own layer here.
class Pictured extends StatelessWidget {
  const Pictured({super.key, this.label, required this.child});

  final String? label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final art = RepaintBoundary(child: child);
    if (label == null) return art;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      image: true,
      label: label,
      child: art,
    );
  }
}

/// The app's hero: a small scooter seen from the side, with a capsule for a delivery box on
/// the back seat. Good for empty states, headers and cards. For one that rides through town
/// there is `RideScene`.
///
/// It holds one pose, which starts at rest. To move it, build it again with other values.
///
/// ```dart
/// const Scooter(size: 200)
/// Springy(target: braking ? 1 : 0, builder: (_, lean, _) => Scooter(lean: lean))
/// ```
class Scooter extends StatelessWidget {
  const Scooter({
    super.key,
    this.size = 160,
    this.wheels = 0,
    this.lean = 0,
    this.squash = 0,
    this.stand = 0,
    this.wind = 0,
    this.wave = 0,
    this.time = 0,
    this.rider = true,
    this.parcel = true,
    this.light = false,
    this.a,
    this.b,
    this.label,
  });

  /// Width. It is a little less tall than wide, and lower still without a rider.
  final double size;

  /// Radians the wheels have turned.
  final double wheels;

  /// -1 nose up, as when pulling away, to 1 nose down, as when braking.
  final double lean;

  /// How far the suspension is pressed, 0 to 1.
  final double squash;

  /// 1 when it is propped on its stand and the rider has a foot on the ground.
  final double stand;

  /// 1 when the scarf streams out behind.
  final double wind;

  /// 1 when the rider has a hand in the air.
  final double wave;

  /// Seconds, which keep the scarf and the waving hand going.
  final double time;

  /// Whether somebody is on it.
  final bool rider;

  /// Whether the delivery box is on the back.
  final bool parcel;

  /// Whether the headlight is on. Its beam reaches past the right edge.
  final bool light;

  /// Body and helmet. Defaults to the role's primary colour.
  final Color? a;

  /// Jacket and fender. Defaults to the role's accent colour.
  final Color? b;

  /// What a screen reader says. Leave it out when the picture is only decoration.
  final String? label;

  @override
  Widget build(BuildContext context) => Pictured(
    label: label,
    child: CustomPaint(
      size: Size(
        size,
        size * (rider ? ScooterPainter.height : ScooterPainter.heightAlone) / ScooterPainter.width,
      ),
      painter: ScooterPainter(
        look: ScooterLook.of(context.pal, a: a, b: b),
        pose: ScooterPose(
          wheels: wheels,
          lean: lean,
          squash: squash,
          stand: stand,
          foot: stand,
          wind: wind,
          wave: wave,
          time: time,
        ),
        rider: rider,
        parcel: parcel,
        light: light,
      ),
    ),
  );
}

/// The scooter as a small sign, for list rows, chips and buttons. Fewer and thicker shapes
/// than [Scooter], so it stays readable down to 20 px.
class ScooterMark extends StatelessWidget {
  const ScooterMark({super.key, this.size = 28, this.a, this.b, this.ink});

  final double size;

  /// Body. Defaults to the role's primary colour.
  final Color? a;

  /// Back half of the box. Defaults to the role's accent colour.
  final Color? b;

  /// Wheels. Defaults to the text colour.
  final Color? ink;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(
      a: a ?? context.pal.primary,
      b: b ?? context.pal.accent,
      ink: ink ?? context.pal.ink,
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter({required this.a, required this.b, required this.ink});

  final Color a, b, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 28;
    canvas
      ..save()
      ..scale(s);
    final fill = Paint();
    final wheel = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    canvas
      ..drawCircle(const Offset(7.2, 20.6), 3.3, wheel)
      ..drawCircle(const Offset(21.8, 20.6), 3.3, wheel)
      ..drawPath(
        Path()
          ..moveTo(11.2, 19.4)
          ..lineTo(15.4, 19.4)
          ..cubicTo(18, 19.4, 19.6, 17.8, 19.2, 15.2)
          ..lineTo(18, 8.4)
          ..lineTo(15.4, 7.4),
        Paint()
          ..color = a
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          2.4,
          12.6,
          13.4,
          18.6,
          topLeft: const Radius.circular(3.2),
          topRight: const Radius.circular(3.2),
          bottomLeft: const Radius.circular(2.4),
          bottomRight: const Radius.circular(1),
        ),
        fill..color = a,
      )
      // The front half reaches under the back one, so that no page shows between them.
      ..drawPath(
        Path()
          ..moveTo(7.4, 5.4)
          ..lineTo(10, 5.4)
          ..arcToPoint(const Offset(10, 11.4), radius: const Radius.circular(3))
          ..lineTo(7.4, 11.4)
          ..lineTo(6.6, 10.6)
          ..lineTo(6.6, 6.2)
          ..close(),
        fill,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          1.8,
          5.4,
          7.4,
          11.4,
          topLeft: const Radius.circular(3),
          bottomLeft: const Radius.circular(3),
        ),
        fill..color = b,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => a != old.a || b != old.b || ink != old.ink;
}

/// The scooter from above on a round marker. It points up at [heading] 0 and turns the short way
/// round when that changes. Place its centre on the spot it marks. The live map has a scooter of
/// its own, which is painted straight onto the map: `MapScooterPainter`.
class ScooterPin extends StatefulWidget {
  const ScooterPin({super.key, this.size = 56, this.heading = 0, this.a, this.b});

  final double size;

  /// Degrees clockwise from north, as `GeoPoint.bearingTo` gives them.
  final double heading;

  /// Scooter and helmet. Defaults to the role's primary colour.
  final Color? a;

  /// Jacket and fender. Defaults to the role's accent colour.
  final Color? b;

  @override
  State<ScooterPin> createState() => _ScooterPinState();
}

class _ScooterPinState extends State<ScooterPin> {
  /// Counts past 360, so going from 350 to 10 turns 20 degrees and not 340 back.
  late double _turned = widget.heading;

  @override
  void didUpdateWidget(ScooterPin old) {
    super.didUpdateWidget(old);
    _turned += (widget.heading - _turned + 180) % 360 - 180;
  }

  @override
  Widget build(BuildContext context) => Springy(
    target: _turned,
    builder: (context, degrees, _) => CustomPaint(
      size: Size.square(widget.size),
      painter: _PinPainter(
        look: ScooterLook.of(context.pal, a: widget.a, b: widget.b),
        disc: context.pal.surface,
        shadow: context.pal.shadow,
        angle: degrees * math.pi / 180,
      ),
    ),
  );
}

class _PinPainter extends CustomPainter {
  const _PinPainter({
    required this.look,
    required this.disc,
    required this.shadow,
    required this.angle,
  });

  final ScooterLook look;
  final Color disc, shadow;
  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint();
    Paint line(Color color, double width) => ScooterPainter._line(color, width);
    // Light always falls from the top left of the screen, whichever way the scooter points.
    final sun = Offset.fromDirection(-math.pi * 0.75 - angle);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / 100)
      ..drawCircle(
        const Offset(0, 5),
        38,
        Paint()
          ..color = shadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      )
      ..drawCircle(Offset.zero, 40, fill..color = disc)
      ..rotate(angle)
      ..drawLine(const Offset(0, -43), const Offset(0, -30), line(look.dark, 7))
      ..drawLine(const Offset(0, -36), const Offset(0, -20), line(look.b, 11))
      ..drawPath(
        Path()
          ..moveTo(-21, -14)
          ..quadraticBezierTo(0, -24, 21, -14),
        line(look.dark, 4.4),
      )
      ..drawLine(const Offset(-7, -21), const Offset(7, -21), line(look.a, 13))
      ..drawLine(const Offset(0, 0), const Offset(0, 14), line(look.dark, 17))
      ..drawLine(const Offset(-12, 1), const Offset(-17, -12), line(look.b, 8.4))
      ..drawLine(const Offset(12, 1), const Offset(17, -12), line(look.b, 8.4))
      ..drawLine(const Offset(-10, 2), const Offset(10, 2), line(look.b, 13))
      ..drawCircle(const Offset(-17.5, -15), 4, fill..color = look.pale)
      ..drawCircle(const Offset(17.5, -15), 4, fill..color = look.pale)
      ..save()
      ..translate(0, 28)
      ..rotate(-math.pi / 2)
      ..translate(-18, -12);
    CapsulePainter(
      a: look.b,
      b: look.a,
      aspect: 1.5,
      gloss: false,
    ).paint(canvas, const Size(36, 24));
    canvas
      ..restore()
      ..drawCircle(const Offset(0, -7), 10, fill..color = look.dark)
      ..drawCircle(const Offset(0, -2), 12, fill..color = Color.lerp(look.a, Colors.black, 0.12)!)
      ..drawCircle(const Offset(0, -2) + sun * 1.6, 10.4, fill..color = look.a)
      ..drawLine(const Offset(0, -5), const Offset(0, 6), line(look.b, 4))
      ..drawCircle(const Offset(0, -2) + sun * 6, 1.6, ScooterPainter._gloss)
      ..restore();
  }

  @override
  bool shouldRepaint(_PinPainter old) =>
      angle != old.angle || look != old.look || disc != old.disc || shadow != old.shadow;
}
