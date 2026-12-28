// The small pictures for empty, waiting and finished screens, and the drawing kit that the other
// pictures in this folder share: colours, lit shapes, lines and timing.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../widgets/capsule.dart';
import '../widgets/motion.dart';

/// What a [Spot] shows.
enum SpotKind {
  basket,
  orders,
  search,
  offline,
  allDone,
  waiting,
  reminders,
  messages,
  prescription,
  wallet,
  favourites,
  stock,
  map,
  team,
}

/// A small living picture for empty, waiting and finished screens. Each one has a single
/// idea and a single movement. Put it above a short title: it says nothing to a screen
/// reader, so the words beside it must carry the meaning.
class Spot extends StatelessWidget {
  const Spot(this.kind, {super.key, this.size = 160});

  final SpotKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final inks = context.pal.inks;
    final (scene, rest) = _scenes[kind]!;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: Ambient(
          rest: rest,
          builder: (context, seconds, _) =>
              CustomPaint(size: Size.square(size), painter: ScenePainter(scene, inks, seconds)),
        ),
      ),
    );
  }
}

/// Every scene with the moment it shows when standing still.
const _scenes = <SpotKind, (Scene, double)>{
  SpotKind.basket: (_basket, 0.62),
  SpotKind.orders: (_orders, 0),
  SpotKind.search: (_search, 0),
  SpotKind.offline: (_offline, 0),
  SpotKind.allDone: (_allDone, 0.9),
  SpotKind.waiting: (_waiting, 2.04),
  SpotKind.reminders: (_reminders, 1.7),
  SpotKind.messages: (_messages, 0.2),
  SpotKind.prescription: (_prescription, 2.6),
  SpotKind.wallet: (_wallet, 0.55),
  SpotKind.favourites: (_favourites, 0),
  SpotKind.stock: (_stock, 0),
  SpotKind.map: (_map, 0),
  SpotKind.team: (_team, 0),
};

// ---------------------------------------------------------------------------------------
// The drawing kit every picture in this folder shares.

/// The few colours a picture is made of.
typedef Inks = ({
  /// The two halves of the capsule.
  Color a,
  Color b,

  /// White things: paper, labels, screens. Stays light at night.
  Color paper,

  /// Dark details on top of [a], [b] and [paper].
  Color deep,

  /// Details standing directly on the stage.
  Color onStage,

  /// The stage behind the picture, in two quiet tones.
  Color soft,
  Color warm,

  /// Quiet things: shadows on the ground, shapes further away.
  Color mid,
});

/// Mixes the colours of a picture from the palette of a role, see [Inks].
extension PalInks on Pal {
  Inks get inks => (
    a: primary,
    b: accent,
    paper: isDark ? Color.lerp(ink, soft, 0.1)! : surface,
    deep: isDark ? onPrimary : onSoft,
    onStage: onSoft,
    soft: soft,
    warm: Color.lerp(surface, accent, isDark ? 0.14 : 0.38)!,
    mid: Color.lerp(soft, primary, isDark ? 0.34 : 0.28)!,
  );
}

/// Laid over the underside of a shape, which lies in its own shadow.
const kShade = Color(0x1A000000);

/// The bright line near the top edge of a shape, where the light falls.
const kShine = Color(0x6BFFFFFF);

/// Draws one moment of a picture on a grid of 100 by 100. What `at` counts is up to the picture:
/// the seconds for one that never stops, or from 0 to 1 for one that plays once.
typedef Scene = void Function(Canvas canvas, Inks ink, double at);

/// Shows a [Scene] at the moment [at], scaled to fit.
class ScenePainter extends CustomPainter {
  const ScenePainter(this.scene, this.inks, this.at);

  final Scene scene;
  final Inks inks;
  final double at;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 100, size.height / 100);
    scene(canvas, inks, at);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ScenePainter old) => scene != old.scene || inks != old.inks || at != old.at;
}

/// A flat shape lit like the capsule: from the top left, with one soft underside.
///
/// Working out the underside is slow, so make these once and draw them every frame with
/// [ArtCanvas.solid].
final class Solid {
  Solid(this.shape, {double depth = 4})
    : under = Path.combine(
        PathOperation.difference,
        shape,
        shape.shift(Offset(-depth * 0.3, -depth)),
      );

  Solid.round(double l, double t, double r, double b, double radius, {double depth = 4})
    : this(Path()..addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(radius))), depth: depth);

  final Path shape;
  final Path under;
}

/// A polygon with round corners. [radii] gives single corners their own size, by their place in
/// [points]. No corner takes up more than half of a side, so a radius can never be too large.
Path softPolygon(List<Offset> points, double radius, {Map<int, double> radii = const {}}) {
  final path = Path();
  final n = points.length;
  for (final (i, p) in points.indexed) {
    final before = points[(i + n - 1) % n] - p, after = points[(i + 1) % n] - p;
    final u = before / before.distance, v = after / after.distance;
    final half = math.acos((u.dx * v.dx + u.dy * v.dy).clamp(-1.0, 1.0)) / 2;
    final back = math.min(
      (radii[i] ?? radius) / math.tan(half),
      math.min(before.distance, after.distance) / 2,
    );
    final from = p + u * back, to = p + v * back;
    i == 0 ? path.moveTo(from.dx, from.dy) : path.lineTo(from.dx, from.dy);
    path.conicTo(p.dx, p.dy, to.dx, to.dy, math.sin(half));
  }
  return path..close();
}

/// A path through [points] with straight lines.
Path track(List<Offset> points) => Path()..addPolygon(points, false);

/// What most pictures are made with: lit solids, flat pills and dots, lines with round ends, and
/// ways to turn and place them.
extension ArtCanvas on Canvas {
  void solid(Solid shape, Color color) {
    drawPath(shape.shape, Paint()..color = color);
    drawPath(shape.under, Paint()..color = kShade);
  }

  void fill(Path path, Color color) => drawPath(path, Paint()..color = color);

  /// A flat stadium: legs, lines of text, buttons.
  void pill(double l, double t, double r, double b, Color color) => drawRRect(
    RRect.fromLTRBR(l, t, r, b, Radius.circular(math.min(r - l, b - t) / 2)),
    Paint()..color = color,
  );

  void dot(double x, double y, double radius, Color color) =>
      drawCircle(Offset(x, y), radius, Paint()..color = color);

  /// A round-ended line along [path].
  void stroke(Path path, Color color, double width) => drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );

  /// A straight round-ended line.
  void line(double x0, double y0, double x1, double y1, Color color, double width) => drawLine(
    Offset(x0, y0),
    Offset(x1, y1),
    Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round,
  );

  /// The bright line near the top edge of a solid.
  void gloss(double x0, double y0, double x1, double y1, [double width = 3]) =>
      line(x0, y0, x1, y1, kShine, width);

  /// The brand capsule, centred on [x], [y] and turned by [angle].
  void capsule(double x, double y, double length, double angle, Color a, Color b) {
    final box = Size(length, length / 2.3);
    save();
    translate(x, y);
    rotate(angle);
    translate(-box.width / 2, -box.height / 2);
    CapsulePainter(a: a, b: b).paint(this, box);
    restore();
  }

  /// Turns, stretches and moves everything that follows around the point [x], [y], until
  /// [restore].
  void pivot(
    double x,
    double y, {
    double angle = 0,
    double sx = 1,
    double sy = 1,
    double dx = 0,
    double dy = 0,
  }) {
    save();
    translate(x + dx, y + dy);
    if (angle != 0) rotate(angle);
    if (sx != 1 || sy != 1) scale(sx, sy);
    translate(-x, -y);
  }

  /// Moves the origin to [x], [y] until [restore], for drawing small things in place.
  void place(double x, double y, {double angle = 0, double size = 1}) {
    save();
    translate(x, y);
    if (angle != 0) rotate(angle);
    if (size != 1) scale(size);
  }
}

/// How far [t] is through the part from [from] to [to], 0 before and 1 after.
double part(double t, double from, double to, [Curve curve = Curves.linear]) =>
    curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

/// Up to 1 and down again, like something thrown, within the part from [from] to [to].
double toss(double t, double from, double to) {
  final u = part(t, from, to);
  return 4 * u * (1 - u);
}

/// Swings around zero and dies out, for things that were bumped [t] seconds ago.
double wobble(double t, {double speed = 22, double fade = 6}) =>
    t <= 0 ? 0 : math.sin(t * speed) * math.exp(-t * fade);

// ---------------------------------------------------------------------------------------
// The stage: a pale capsule lying behind every picture.

final _stage = [
  for (final right in [true, false])
    (Path()..addRRect(
          RRect.fromRectAndCorners(
            right ? const Rect.fromLTRB(-0.2, -31, 49, 31) : const Rect.fromLTRB(-49, -31, 0.2, 31),
            topLeft: Radius.circular(right ? 0 : 31),
            bottomLeft: Radius.circular(right ? 0 : 31),
            topRight: Radius.circular(right ? 31 : 0),
            bottomRight: Radius.circular(right ? 31 : 0),
          ),
        ))
        .transform((Matrix4.translationValues(50, 50, 0)..rotateZ(-0.62)).storage),
];

void _backdrop(Canvas canvas, Inks ink) => canvas
  ..fill(_stage[0], ink.warm)
  ..fill(_stage[1], ink.soft);

/// The shadow something stands on.
void _ground(Canvas canvas, Inks ink, double from, double to, [double y = 84]) =>
    canvas.pill(from, y - 1.6, to, y + 1.6, ink.mid);

// ---------------------------------------------------------------------------------------
// basket: a capsule leaps out, turns over and drops back in.

final _basketBody = Solid(
  softPolygon(const [Offset(20, 48), Offset(80, 48), Offset(72.5, 84), Offset(27.5, 84)], 8),
  depth: 5,
);
final _basketRim = Solid.round(14, 44, 86, 54, 5, depth: 2.6);
final _basketHandle = Path()
  ..moveTo(24, 47)
  ..cubicTo(24, 1, 76, 1, 76, 47);

void _basket(Canvas canvas, Inks ink, double s) {
  const every = 2.6, up = 0.18, down = 1.1;
  final n = (s / every).floor(), t = s % every;
  final fly = part(t, up, down);
  final dip = part(t, 0, up, Curves.easeInOut) * (1 - part(t, up, up + 0.12));
  final hit = wobble(t - down, speed: 20, fade: 7);
  _backdrop(canvas, ink);
  _ground(canvas, ink, 22, 78);
  canvas
    ..stroke(_basketHandle, ink.b, 5)
    ..capsule(
      50 + (n.isEven ? 6 : -6) * (fly * 2 - 1),
      65 - toss(t, up, down) * 36,
      24,
      -0.7 + math.pi * (n + Curves.easeInOut.transform(fly)),
      ink.b,
      ink.paper,
    )
    ..pivot(50, 84, sx: 1 + dip * 0.02 + hit * 0.03, sy: 1 - dip * 0.05 - hit * 0.07)
    ..solid(_basketBody, ink.a);
  for (final x in const [31.5, 42.2, 53.3, 64.0]) {
    canvas.pill(x, 61, x + 4.5, 76, const Color(0x24000000));
  }
  canvas
    ..solid(_basketRim, ink.a)
    ..pill(22, 54, 78, 56.6, kShade)
    ..gloss(20, 47.2, 66, 47.2, 2)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// orders: a sealed bag that cannot wait to leave.

final _bagBody = Solid(
  softPolygon(const [Offset(29, 34), Offset(71, 34), Offset(75, 84), Offset(25, 84)], 7),
  depth: 5,
);
final _bagFold = Solid(
  softPolygon(const [Offset(28.5, 30), Offset(71.5, 30), Offset(72.4, 45), Offset(27.6, 45)], 4),
  depth: 2.6,
);
final _bagBill = Solid.round(39, 13, 61, 44, 2.5, depth: 2);

void _orders(Canvas canvas, Inks ink, double s) {
  final t = (s + 0.6) % 2.8;
  final crouch = part(t, 1, 1.18, Curves.easeOut) * (1 - part(t, 1.18, 1.28));
  final height = toss(t, 1.2, 1.66) * 11;
  final hit = wobble(t - 1.66, speed: 21, fade: 6.5);
  _backdrop(canvas, ink);
  _ground(canvas, ink, 25 + height * 0.6, 75 - height * 0.6);
  canvas
    ..pivot(
      50,
      84,
      dy: -height,
      angle: math.sin(part(t, 1.2, 1.66) * math.pi * 2) * 0.05,
      sx: 1 + crouch * 0.04 + hit * 0.035,
      sy: 1 - crouch * 0.07 - hit * 0.06,
    )
    // The bill is loose, so it is always a moment behind the bag.
    ..pivot(50, 40, dy: toss(t, 1.28, 1.8) * 6 - hit * 3)
    ..solid(_bagBill, ink.paper)
    ..pill(43, 18.5, 52, 20.7, ink.mid)
    ..pill(43, 23, 57, 25.2, ink.mid)
    ..restore()
    ..solid(_bagBody, ink.a)
    ..solid(_bagFold, ink.a)
    ..pill(28, 45, 72, 47.4, kShade)
    ..gloss(33.5, 34, 55, 34, 2.2)
    ..capsule(50, 61.5, 26, -0.55, ink.b, ink.paper)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// search: a lens goes along a shelf and stops at each thing. Only what is inside it is
// bright and big.

final _jar = Solid.round(-8, -15, 8, 0, 4, depth: 2.4);
final _carton = Solid.round(-8.5, -18, 8.5, 0, 2.4, depth: 2.4);
final _flask = Solid.round(-6, -17, 6, 0, 4, depth: 2.4);

/// Something from the shelves, standing on the origin: a carton, a flask or a jar. [kind] can be
/// any number, because it goes around these three.
void paintGood(Canvas canvas, Inks ink, int kind) => switch (kind % 3) {
  0 =>
    canvas
      ..solid(_carton, ink.b)
      ..pill(-4.6, -13.4, 4.6, -10.8, ink.paper)
      ..pill(-4.6, -8.6, 1, -6, ink.paper),
  1 =>
    canvas
      ..solid(_flask, ink.a)
      ..pill(-3.6, -20.5, 3.6, -15, ink.deep)
      ..drawRect(const Rect.fromLTRB(-6, -11, 6, -5), Paint()..color = ink.paper),
  _ =>
    canvas
      ..solid(_jar, ink.mid)
      ..pill(-7, -18.6, 7, -13.8, ink.a)
      ..capsule(0, -7, 9, -0.6, ink.b, ink.paper),
};

const _shelved = [25.0, 47.0, 69.0];

void _shelf(Canvas canvas, Inks ink) {
  canvas.pill(9, 71, 85, 74.4, ink.mid);
  for (final (i, x) in _shelved.indexed) {
    canvas.place(x, 71);
    paintGood(canvas, ink, i + 1);
    canvas.restore();
  }
}

void _search(Canvas canvas, Inks ink, double s) {
  const lens = 21.0, every = 1.5, stops = [1, 2, 1, 0];
  final n = (s / every).floor(), move = part(s / every % 1, 0.58, 1, Motion.travel);
  final x = lerpDouble(_shelved[stops[n % 4]], _shelved[stops[(n + 1) % 4]], move)!;
  final y = 61.5 - math.sin(move * math.pi) * 5 + math.sin(s * 2.4) * 0.6;
  final faint = Color.lerp(ink.soft, ink.mid, 0.8)!;
  final glass = RRect.fromLTRBR(
    x - lens,
    y - lens,
    x + lens,
    y + lens,
    const Radius.circular(lens),
  );
  _backdrop(canvas, ink);
  _shelf(canvas, (
    a: faint,
    b: faint,
    paper: ink.soft,
    deep: ink.mid,
    onStage: ink.mid,
    soft: ink.soft,
    warm: ink.warm,
    mid: faint,
  ));
  canvas
    ..save()
    ..clipRRect(glass)
    ..drawPaint(Paint()..color = ink.warm)
    ..translate(x, y)
    ..scale(1.4)
    ..translate(-x, -y);
  _shelf(canvas, ink);
  canvas
    ..restore()
    ..line(x + 18, y + 18, x + 26, y + 26, ink.b, 8.5)
    ..drawRRect(
      glass,
      Paint()
        ..color = ink.a
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5,
    )
    ..stroke(Path()..addArc(glass.outerRect.deflate(5.2), 3.4, 0.62), const Color(0xB3FFFFFF), 2.4);
}

// ---------------------------------------------------------------------------------------
// offline: a plug and its socket, one capsule, never quite meeting.

Solid _plugHalf(Rect box, {required bool left}) => Solid(
  Path()..addRRect(
    RRect.fromRectAndCorners(
      box,
      topLeft: Radius.circular(left ? 15 : 3),
      bottomLeft: Radius.circular(left ? 15 : 3),
      topRight: Radius.circular(left ? 3 : 15),
      bottomRight: Radius.circular(left ? 3 : 15),
    ),
  ),
  depth: 5,
);
final _plug = _plugHalf(const Rect.fromLTRB(15, 35, 41, 65), left: true);
final _socket = _plugHalf(const Rect.fromLTRB(59, 35, 85, 65), left: false);

void _offline(Canvas canvas, Inks ink, double s) {
  final t = s % 3.2;
  final reach = part(t, 0.7, 1.35, Motion.travel) * (1 - part(t, 1.5, 1.75, Curves.easeOut));
  final near = reach * 5.2 - wobble(t - 1.75, speed: 16, fade: 5) * 1.6;
  final spark = part(t, 1.3, 1.42) * (1 - part(t, 1.5, 1.72));
  _backdrop(canvas, ink);
  canvas
    ..pivot(50, 50, angle: -0.16)
    ..stroke(
      Path()
        ..moveTo(18 + near, 50)
        ..cubicTo(6 + near, 50, 8, 60, 0, 62),
      ink.a,
      4.6,
    )
    ..stroke(
      Path()
        ..moveTo(82 - near, 50)
        ..cubicTo(94 - near, 50, 92, 40, 100, 38),
      ink.b,
      4.6,
    )
    ..pivot(0, 0, dx: near)
    ..pill(38, 41, 48.5, 45, ink.onStage)
    ..pill(38, 55, 48.5, 59, ink.onStage)
    ..solid(_plug, ink.a)
    ..gloss(27, 41.4, 36, 41.4)
    ..restore()
    ..pivot(0, 0, dx: -near)
    ..solid(_socket, ink.b)
    ..gloss(64, 41.4, 74, 41.4)
    ..pill(57, 40.4, 64, 45.6, ink.deep)
    ..pill(57, 54.4, 64, 59.6, ink.deep)
    ..restore();
  if (spark > 0) {
    for (final (dx, dy) in const [(0.0, -1.0), (-0.62, -0.78), (0.62, -0.78)]) {
      final far = 21 + 8 * spark;
      canvas.line(
        50 + dx * 21,
        50 + dy * 21,
        50 + dx * far,
        50 + dy * far,
        ink.b.withValues(alpha: spark),
        3.2,
      );
    }
  }
  canvas.restore();
}

// ---------------------------------------------------------------------------------------
// allDone: work is finished, there is tea.

final _mug = Solid(
  Path()..addRRect(
    RRect.fromRectAndCorners(
      const Rect.fromLTRB(26, 42, 66, 80),
      topLeft: const Radius.circular(4),
      topRight: const Radius.circular(4),
      bottomLeft: const Radius.circular(15),
      bottomRight: const Radius.circular(15),
    ),
  ),
  depth: 5,
);
final _mugEar = Path()..addArc(const Rect.fromLTRB(56, 49, 78, 69), -1.35, 2.75);
final _saucer = Solid.round(16, 79.5, 80, 87, 3.8, depth: 2.2);

void _allDone(Canvas canvas, Inks ink, double s) {
  _backdrop(canvas, ink);
  for (final (i, x) in const [35.5, 46.0, 56.5].indexed) {
    // The curl travels upwards and grows wider as it leaves the cup.
    final tall = 15 + 3.5 * math.sin(s * 1.3 + i * 2.2);
    canvas.stroke(
      track([
        for (var h = 0.0; h <= tall; h += tall / 12)
          Offset(x + math.sin(h * 0.42 - s * 2.4 + i * 1.3) * (0.5 + h * 0.13), 35.5 - h),
      ]),
      ink.a.withValues(alpha: 0.32),
      4,
    );
  }
  canvas
    ..stroke(_mugEar, ink.a, 6)
    ..solid(_mug, ink.a)
    ..gloss(32.5, 46.8, 54, 46.8, 2.8)
    ..solid(_saucer, ink.b)
    ..stroke(track(const [Offset(36.5, 61.5), Offset(43.5, 68), Offset(56, 54.5)]), ink.paper, 5.4);
}

// ---------------------------------------------------------------------------------------
// waiting: a capsule that is an hourglass. Grains run through, then it turns over.

/// Where the grains sit above the neck, nearest first. They fill it like a funnel, so
/// turned upside down the same places make a heap.
const _funnel = [
  Offset(50, 45.3),
  Offset(47.5, 41.1),
  Offset(52.5, 41.1),
  Offset(50, 36.9),
  Offset(45, 36.9),
  Offset(55, 36.9),
  Offset(47.5, 32.7),
  Offset(52.5, 32.7),
  Offset(42.5, 32.7),
  Offset(57.5, 32.7),
  Offset(50, 28.5),
  Offset(45, 28.5),
  Offset(55, 28.5),
  Offset(40.2, 28.5),
  Offset(59.8, 28.5),
];

final _hourglass = [
  for (final top in [true, false])
    Path()..addRRect(
      RRect.fromRectAndCorners(
        top ? const Rect.fromLTRB(30, 11, 70, 50.2) : const Rect.fromLTRB(30, 49.8, 70, 89),
        topLeft: Radius.circular(top ? 20 : 0),
        topRight: Radius.circular(top ? 20 : 0),
        bottomLeft: Radius.circular(top ? 0 : 20),
        bottomRight: Radius.circular(top ? 0 : 20),
      ),
    ),
];

/// The capsule's underside, and the same for when it hangs upside down.
final _hourglassUnder = () {
  final body = Path()..addRRect(RRect.fromLTRBR(30, 11, 70, 89, const Radius.circular(20)));
  return [
    for (final up in const [1.0, -1.0])
      Path.combine(PathOperation.difference, body, body.shift(Offset(-3.4 * up, -4 * up))),
  ];
}();

final _glass = Path()
  ..moveTo(42, 24.5)
  ..lineTo(58, 24.5)
  ..quadraticBezierTo(63, 24.5, 63, 29.5)
  ..cubicTo(63, 42, 53, 42, 53, 50)
  ..cubicTo(53, 58, 63, 58, 63, 70.5)
  ..quadraticBezierTo(63, 75.5, 58, 75.5)
  ..lineTo(42, 75.5)
  ..quadraticBezierTo(37, 75.5, 37, 70.5)
  ..cubicTo(37, 58, 47, 58, 47, 50)
  ..cubicTo(47, 42, 37, 42, 37, 29.5)
  ..quadraticBezierTo(37, 24.5, 42, 24.5)
  ..close();

void _waiting(Canvas canvas, Inks ink, double s) {
  const every = 4.6, flip = 0.8, run = 3.1;
  final last = _funnel.length - 1;
  final n = (s / every).floor(), t = s % every;
  final angle = math.pi * (part(t, 0, flip, Motion.travel) - 1);
  final (top, bottom) = n.isEven ? (ink.a, ink.b) : (ink.b, ink.a);
  _backdrop(canvas, ink);
  canvas
    ..pivot(50, 50, angle: angle)
    ..fill(_hourglass[0], top)
    ..fill(_hourglass[1], bottom);
  // The light stays where it is while the capsule turns.
  for (final (i, under) in _hourglassUnder.indexed) {
    final lit = (1 + math.cos(angle + math.pi * i)) / 2;
    final (x, y) = i == 0 ? (33.6, 28.0) : (66.4, 57.0);
    canvas
      ..fill(under, kShade.withValues(alpha: kShade.a * lit))
      ..pill(x - 1.3, y, x + 1.3, y + 15, kShine.withValues(alpha: kShine.a * lit));
  }
  canvas.fill(_glass, ink.paper);
  final gone = math.max<double>(0, (t - flip) / run * (last + 1));
  for (var k = 0; k <= last; k++) {
    final wait = k - gone;
    final Offset at;
    if (wait >= 0) {
      // Everyone in the funnel moves up one place whenever a grain leaves.
      final i = wait.floor();
      at = Offset.lerp(_funnel[i], _funnel[math.min(i + 1, last)], wait - i)!;
    } else {
      final fall = math.min(1.0, -wait / 2.2);
      final to = const Offset(100, 100) - _funnel[last - k];
      at = Offset(
        lerpDouble(_funnel[0].dx, to.dx, fall)!,
        lerpDouble(_funnel[0].dy, to.dy, fall * fall)!,
      );
    }
    canvas.dot(at.dx, at.dy, 2.4, k.isEven ? ink.a : ink.b);
  }
  canvas.restore();
}

// ---------------------------------------------------------------------------------------
// reminders: the bell is asleep.

final _bell = Solid(
  Path()
    ..moveTo(27, 70)
    ..cubicTo(33, 64, 32, 56, 32, 48)
    ..cubicTo(32, 34, 40, 26, 50, 26)
    ..cubicTo(60, 26, 68, 34, 68, 48)
    ..cubicTo(68, 56, 67, 64, 73, 70)
    ..close(),
  depth: 5,
);
final _bellRim = Solid.round(22, 66, 78, 75, 4.5, depth: 2.4);
final _bellShine = Path()..addArc(const Rect.fromLTRB(36, 30.5, 60, 60), 3.35, 0.95);
final _shutEyes = Path()
  ..addArc(const Rect.fromLTWH(38.5, 45, 8, 6), 0.25, math.pi - 0.5)
  ..addArc(const Rect.fromLTWH(53.5, 45, 8, 6), 0.25, math.pi - 0.5);

void _reminders(Canvas canvas, Inks ink, double s) {
  const breath = 3.4;
  final chest = math.sin(s * math.pi * 2 / breath);
  _backdrop(canvas, ink);
  _ground(canvas, ink, 26, 74, 85);
  canvas
    ..pivot(50, 85, angle: -0.1, sx: 1 - chest * 0.012, sy: 1 + chest * 0.026)
    ..dot(50, 77, 6.5, ink.b)
    ..stroke(Path()..addOval(const Rect.fromLTRB(45.5, 17.5, 54.5, 26.5)), ink.a, 3.6)
    ..solid(_bell, ink.a)
    ..solid(_bellRim, ink.a)
    ..pill(29, 63.8, 71, 66, kShade)
    ..stroke(_bellShine, kShine, 3.2)
    ..stroke(_shutEyes, ink.paper, 2.4)
    ..restore();
  for (var i = 0; i < 3; i++) {
    final u = (s / breath + i / 3) % 1, half = 1.7 + 2.2 * u;
    canvas
      ..place(70 + 15 * u + math.sin(u * 6) * 1.6, 34 - 24 * u)
      ..stroke(
        track([Offset(-half, -half), Offset(half, -half), Offset(-half, half), Offset(half, half)]),
        ink.a.withValues(alpha: math.sin(u * math.pi)),
        2.4,
      )
      ..restore();
  }
}

// ---------------------------------------------------------------------------------------
// messages: someone is typing.

final _bubbleA = Solid(
  Path.combine(
    PathOperation.union,
    Path()..addRRect(RRect.fromLTRBR(13, 20, 69, 58, const Radius.circular(19))),
    softPolygon(const [Offset(20, 44), Offset(40, 52), Offset(17, 68)], 2.4),
  ),
  depth: 5,
);
final _bubbleB = Solid(
  Path.combine(
    PathOperation.union,
    Path()..addRRect(RRect.fromLTRBR(43, 52, 88, 80, const Radius.circular(14))),
    softPolygon(const [Offset(82, 68), Offset(66, 76), Offset(85, 89)], 2.4),
  ),
);

void _messages(Canvas canvas, Inks ink, double s) {
  final sway = math.sin(s * math.pi * 2 / 3.2) * 0.9;
  final words = ink.deep.withValues(alpha: 0.62);
  _backdrop(canvas, ink);
  canvas
    ..pivot(0, 0, dy: sway)
    ..solid(_bubbleA, ink.a)
    ..gloss(27, 26, 46, 26);
  for (var i = 0; i < 3; i++) {
    final hop = toss((s / 1.3 - i * 0.13) % 1, 0, 0.4);
    canvas.dot(29 + i * 12, 40 - hop * 5, 3.9 + hop * 0.5, ink.paper);
  }
  canvas
    ..restore()
    ..pivot(0, 0, dy: -sway)
    ..solid(_bubbleB, ink.b)
    ..pill(52, 61, 78, 64.4, words)
    ..pill(52, 68.4, 70, 71.8, words)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// prescription: the doctor is still writing.

final _pad = Solid(
  softPolygon(
    const [Offset(24, 13), Offset(62, 13), Offset(74, 25), Offset(74, 87), Offset(24, 87)],
    7,
    radii: const {1: 2, 2: 2},
  ),
  depth: 2.6,
);
final _padFold = softPolygon(
  const [Offset(62, 13), Offset(74, 25), Offset(62, 25)],
  1,
  radii: const {2: 4},
);

/// The old sign for a prescription, an R with a crossed leg. A line to [ArtCanvas.stroke].
final kRxSign = Path()
  ..moveTo(33, 38)
  ..lineTo(33, 23)
  ..lineTo(39, 23)
  ..arcToPoint(const Offset(39, 31.6), radius: const Radius.circular(4.3))
  ..lineTo(33, 31.6)
  ..moveTo(38.4, 31.6)
  ..lineTo(48.4, 42.4)
  ..moveTo(48.6, 33.4)
  ..lineTo(39.6, 42.6);
final _nib = softPolygon(const [Offset.zero, Offset(7.6, -4.4), Offset(4.4, -7.6)], 0.8);

/// Three lines and a signature: from, to and height.
const _written = [(33.0, 65.0, 51.0), (33.0, 59.0, 59.0), (33.0, 63.0, 67.0), (45.0, 65.0, 77.0)];

void _prescription(Canvas canvas, Inks ink, double s) {
  const line = 0.62, hop = 0.14;
  final t = s % 4.8;
  final fade = 1 - part(t, 4.2, 4.7);
  var pen = const Offset(65, 77);
  _backdrop(canvas, ink);
  canvas
    ..solid(_pad, ink.paper)
    ..fill(_padFold, ink.mid)
    ..stroke(kRxSign, ink.a, 3.6);
  for (final (i, (x0, x1, y)) in _written.indexed) {
    final from = 0.35 + i * (line + hop);
    if (t < from - hop) break;
    final u = part(t, from, from + line, Curves.easeInOut);
    if (u == 0) {
      // The pen lifts and moves to the start of the next line.
      final over = part(t, from - hop, from, Curves.easeInOut);
      pen = Offset.lerp(pen, Offset(x0, y), over)!.translate(0, -math.sin(over * math.pi) * 2);
      break;
    }
    final signing = i == _written.length - 1;
    double scribble(double v) => signing ? math.sin(v * 32) * 3.2 * (1 - v * 0.6) : 0;
    canvas.stroke(
      signing
          ? track([
              for (var v = 0.0; v <= u; v += 1 / 48)
                Offset(lerpDouble(x0, x1, v)!, y + scribble(v)),
            ])
          : track([Offset(x0, y), Offset(lerpDouble(x0, x1, u)!, y)]),
      (signing ? ink.a : ink.mid).withValues(alpha: fade),
      signing ? 2.4 : 3.4,
    );
    pen = Offset(lerpDouble(x0, x1, u)!, y + scribble(u));
  }
  canvas
    ..place(pen.dx, pen.dy)
    ..fill(_nib, ink.deep)
    ..capsule(17.5, -17.5, 36, -math.pi / 4, ink.b, ink.a)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// wallet: a coin flips up and lands back inside.

final _walletBack = Solid.round(19, 34, 77, 60, 8, depth: 2);
final _walletBody = Solid.round(15, 40, 81, 84, 11, depth: 5);
final _walletClasp = Solid(
  Path()..addRRect(
    RRect.fromRectAndCorners(
      const Rect.fromLTRB(61, 54, 86, 70),
      topLeft: const Radius.circular(8),
      bottomLeft: const Radius.circular(8),
      topRight: const Radius.circular(5),
      bottomRight: const Radius.circular(5),
    ),
  ),
  depth: 3,
);

void _wallet(Canvas canvas, Inks ink, double s) {
  const up = 0.05, down = 1.05;
  final t = s % 2.8;
  final hit = wobble(t - down, speed: 20, fade: 7);
  final y = 56 - toss(t, up, down) * 40;
  final face = math.cos(part(t, up, down) * math.pi * 4).abs();
  _backdrop(canvas, ink);
  _ground(canvas, ink, 18, 78, 85);
  canvas
    ..pivot(48, 85, sx: 1 + hit * 0.02, sy: 1 - hit * 0.045)
    ..solid(_walletBack, Color.lerp(ink.a, ink.deep, 0.35)!)
    ..restore()
    ..pivot(44, y, sx: math.max(0.12, face))
    ..dot(44, y, 12, ink.b)
    ..stroke(Path()..addOval(Rect.fromCircle(center: Offset(44, y), radius: 8)), kShade, 2)
    ..capsule(44, y, 9, -math.pi / 4, ink.a, ink.paper)
    ..restore()
    ..pivot(48, 85, sx: 1 + hit * 0.02, sy: 1 - hit * 0.045)
    ..solid(_walletBody, ink.a)
    ..gloss(27, 45.6, 58, 45.6)
    ..solid(_walletClasp, ink.b)
    ..dot(70, 62, 3, ink.deep)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// favourites: two capsules make a heart, and it beats.

Path _lobe(double angle) =>
    (Path()..addRRect(RRect.fromLTRBR(-15.6, -41.8, 15.6, 15.6, const Radius.circular(15.6))))
        .transform((Matrix4.translationValues(50, 67, 0)..rotateZ(angle)).storage);

final _heart = [
  for (final (angle, half) in [
    (-math.pi / 4, const Rect.fromLTRB(0, 0, 50.15, 100)),
    (math.pi / 4, const Rect.fromLTRB(49.85, 0, 100, 100)),
  ])
    Solid(Path.combine(PathOperation.intersect, _lobe(angle), Path()..addRect(half)), depth: 5),
];
final _heartShine = [
  for (final x in const [31.5, 68.5])
    Path()..addArc(Rect.fromCircle(center: Offset(x, 48.5), radius: 10.4), 3.4, 1.15),
];

/// The capsule heart, centred on the grid. [open] parts its halves.
void paintHeart(Canvas canvas, Color a, Color b, {double open = 0}) {
  for (final (i, color) in [a, b].indexed) {
    canvas
      ..pivot(0, 0, dx: i == 0 ? -open : open)
      ..solid(_heart[i], color)
      ..stroke(_heartShine[i], kShine, 3.2)
      ..restore();
  }
}

void _favourites(Canvas canvas, Inks ink, double s) {
  final t = s % 1.9;
  final beat = wobble(t - 0.3, speed: 15, fade: 9) + wobble(t - 0.62, speed: 15, fade: 8) * 0.8;
  _backdrop(canvas, ink);
  canvas.pivot(50, 56, sx: 1 + beat * 0.12, sy: 1 + beat * 0.12);
  paintHeart(canvas, ink.a, ink.b, open: math.max(0, beat) * 3.4);
  canvas.restore();
}

// ---------------------------------------------------------------------------------------
// stock: shelves that keep filling themselves.

final _rack = Solid.round(13, 17, 87, 86, 11);
final _rackRows = [
  RRect.fromLTRBR(19, 23, 81, 49, const Radius.circular(6)),
  RRect.fromLTRBR(19, 54, 81, 80, const Radius.circular(6)),
];

void _stock(Canvas canvas, Inks ink, double s) {
  const step = 21.0, every = 1.9;
  final n = (s / every).floor(), slide = part(s % every, 0.9, 1.6, Motion.travel);
  _backdrop(canvas, ink);
  canvas.solid(_rack, ink.a);
  for (final (row, hole) in _rackRows.indexed) {
    canvas
      ..save()
      ..clipRRect(hole)
      ..drawPaint(Paint()..color = ink.warm);
    final way = row == 0 ? 1 : -1;
    for (var i = -1; i <= 3; i++) {
      canvas.place(50 + way * step * (i - 1 + slide), hole.bottom);
      paintGood(canvas, ink, i - n + row);
      canvas.restore();
    }
    canvas.restore();
  }
  canvas.gloss(25, 20, 62, 20, 2);
}

// ---------------------------------------------------------------------------------------
// map: the route flows towards a pin that cannot sit still.

final _mapPanels = [
  Solid(softPolygon(const [Offset(13, 30), Offset(38, 21), Offset(38, 75), Offset(13, 84)], 4)),
  Solid(softPolygon(const [Offset(38, 21), Offset(62, 30), Offset(62, 84), Offset(38, 75)], 1.5)),
  Solid(softPolygon(const [Offset(62, 30), Offset(87, 21), Offset(87, 75), Offset(62, 84)], 4)),
];
final _mapRiver = track(const [Offset(13, 46), Offset(38, 37), Offset(62, 46), Offset(87, 37)]);
final _route =
    (Path()
          ..moveTo(22, 70)
          ..cubicTo(30, 52, 40, 70, 48, 62)
          ..cubicTo(56, 54, 58, 60, 66, 54))
        .computeMetrics()
        .first;
final _pin = Solid(
  Path()
    ..moveTo(66, 54)
    ..cubicTo(59, 45, 53, 40, 53, 31.5)
    ..cubicTo(53, 23.5, 59, 18, 66, 18)
    ..cubicTo(73, 18, 79, 23.5, 79, 31.5)
    ..cubicTo(79, 40, 73, 45, 66, 54)
    ..close(),
);
final _pinShine = Path()..addArc(const Rect.fromLTRB(57, 22, 75, 40), 3.5, 0.8);

void _map(Canvas canvas, Inks ink, double s) {
  const dash = 9.0;
  final t = s % 2.2;
  final hop = toss(t, 1.2, 1.62), hit = wobble(t - 1.62, fade: 7);
  _backdrop(canvas, ink);
  for (final (i, panel) in _mapPanels.indexed) {
    canvas.solid(panel, i == 1 ? Color.lerp(ink.paper, ink.mid, 0.4)! : ink.paper);
  }
  canvas
    ..stroke(_mapRiver, ink.mid, 3)
    ..dot(22, 70, 3.6, ink.a);
  for (var at = (s * dash) % dash - dash; at < _route.length; at += dash) {
    canvas.stroke(_route.extractPath(at, at + 4.4), ink.a, 3);
  }
  canvas
    ..drawOval(
      Rect.fromCenter(center: const Offset(66, 54.5), width: 13 - hop * 5, height: 4.4 - hop * 1.6),
      Paint()..color = const Color(0x29000000),
    )
    ..pivot(66, 54, dy: -hop * 10, sx: 1 + hit * 0.07, sy: 1 - hit * 0.12)
    ..solid(_pin, ink.b)
    ..dot(66, 31.5, 5.6, ink.deep)
    ..stroke(_pinShine, const Color(0x8CFFFFFF), 2.6)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// team: support, a pharmacist and a rider, popping up in turn.

final _torso = Path()
  ..addRRect(
    RRect.fromRectAndCorners(
      const Rect.fromLTRB(-17, 0, 17, 46),
      topLeft: const Radius.circular(16),
      topRight: const Radius.circular(16),
    ),
  );
final _collar = softPolygon(const [Offset(-8.5, -3), Offset(8.5, -3), Offset(0, 15)], 2);
final _smile = Path()..addArc(const Rect.fromLTRB(-2.8, -7.4, 2.8, -2.8), 0.4, math.pi - 0.8);
final _hair = Path()
  ..moveTo(-11.8, -10)
  ..cubicTo(-13.5, -25, 13.5, -25, 11.8, -10)
  ..cubicTo(8, -11, 5, -13, 3, -16)
  ..cubicTo(0, -12, -6, -10, -11.8, -10)
  ..close();
final _fringe = Path()
  ..moveTo(-11.5, -9)
  ..cubicTo(-12, -23, 12, -23, 11.5, -9)
  ..cubicTo(6, -10, 0, -13, -2, -17)
  ..cubicTo(-4, -13, -7, -10, -11.5, -9)
  ..close();
final _headband = Path()..addArc(const Rect.fromLTRB(-13, -23, 13, 3), 3.3, 2.7);
final _boom = Path()
  ..moveTo(-12.8, -6)
  ..quadraticBezierTo(-12, 1.6, -5, 1.4);

/// Seen from the front: the shell with an opening for the face.
final _helmet = Solid(
  Path.combine(
    PathOperation.difference,
    Path()..addRRect(RRect.fromLTRBR(-14.4, -26, 14.4, 1.4, const Radius.circular(13.4))),
    Path()..addRRect(RRect.fromLTRBR(-9.6, -14.6, 9.6, 6, const Radius.circular(7))),
  ),
  depth: 1.4,
);
final _helmetShine = Path()..addArc(const Rect.fromLTRB(-9.8, -22.6, 6, -8), 3.75, 0.95);

void _face(Canvas canvas, Inks ink) => canvas
  ..dot(0, -9, 11, ink.paper)
  ..dot(-3.7, -7.6, 1.25, ink.deep)
  ..dot(3.7, -7.6, 1.25, ink.deep)
  ..stroke(_smile, ink.deep, 1.3);

Color _hairColor(Inks ink) => Color.lerp(ink.deep, ink.a, 0.3)!;

/// The pharmacist in a white coat, seen from the chest up. The shoulders start at the
/// origin; [tilt] leans the head.
void paintPharmacist(Canvas canvas, Inks ink, {double tilt = 0}) {
  canvas
    ..fill(_torso, ink.paper)
    ..fill(_collar, ink.a)
    ..drawRect(const Rect.fromLTRB(-0.6, 13, 0.6, 46), Paint()..color = ink.mid)
    ..pill(5.6, 17, 12.6, 19.4, ink.a)
    ..pill(7.9, 14.7, 10.3, 21.7, ink.a)
    ..pivot(0, 2, angle: tilt);
  _face(canvas, ink);
  canvas
    ..fill(_hair, _hairColor(ink))
    ..restore();
}

void _team(Canvas canvas, Inks ink, double s) {
  final hair = _hairColor(ink);
  double up(int i) => math.sin(part((s + 3.2 - i * 0.4) % 3.6, 0, 0.55) * math.pi);
  _backdrop(canvas, ink);
  canvas
    ..save()
    ..clipRect(const Rect.fromLTRB(0, 0, 100, 84.4))
    // Support, on a call.
    ..place(23, 57 - up(0) * 5, size: 0.92)
    ..pill(-13.4, -24, 13.4, 3, hair)
    ..fill(_torso, ink.b)
    ..pivot(0, 2, angle: up(0) * -0.14);
  _face(canvas, ink);
  canvas
    ..fill(_fringe, hair)
    ..stroke(_headband, ink.a, 2.6)
    ..stroke(_boom, ink.a, 1.8)
    ..dot(-4.6, 1.4, 1.9, ink.a)
    ..pill(-15.6, -13.6, -10.4, -5, ink.a)
    ..pill(10.4, -13.6, 15.6, -5, ink.a)
    ..restore()
    ..restore()
    // The rider, with a bag strap.
    ..place(77, 57 - up(2) * 5, size: 0.92)
    ..fill(_torso, ink.a)
    ..line(-8, 0.5, 5, 40, ink.b, 3.6)
    ..pivot(0, 2, angle: up(2) * 0.14);
  _face(canvas, ink);
  canvas
    ..solid(_helmet, ink.b)
    ..pill(-10.5, -17.2, 10.5, -13.6, ink.deep)
    ..stroke(_helmetShine, const Color(0x8CFFFFFF), 2.2)
    ..restore()
    ..restore()
    ..place(50, 51 - up(1) * 5, size: 1.1);
  paintPharmacist(canvas, ink);
  canvas
    ..restore()
    ..restore();
  _ground(canvas, ink, 6, 94, 85.5);
}
