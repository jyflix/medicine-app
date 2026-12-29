import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../../../core/kit.dart';

/// The pictures on the tools of the admin. Each has the colours of the people it is about: riders
/// are orange, what customers see is green, and what happens behind the counter is blue.
enum ToolArt {
  reports(Role.admin, _reports),
  riders(Role.rider, null),
  wallets(Role.customer, _wallets),
  tickets(Role.support, null),
  reviews(Role.customer, _reviews),
  coupons(Role.customer, _coupons),
  banners(Role.customer, _banners),
  notification(Role.admin, _notification, isWide: true),
  counter(Role.shopkeeper, _counter),
  stock(Role.shopkeeper, _stock),
  categories(Role.shopkeeper, _categories),
  register(Role.shopkeeper, _register),
  log(Role.admin, _log, isWide: true);

  const ToolArt(this.role, this._scene, {this.isWide = false});

  final Role role;

  /// Runs from 0 to 1, and stands still at 1. Without one it is the emblem of the role.
  final Scene? _scene;

  /// Whether it is twice as wide as high.
  final bool isWide;
}

/// A [ToolArt] in its round window. It comes alive once when the page opens, a little later for
/// every [place]. It says nothing to a screen reader, so put the name of the tool beside it.
class ToolPicture extends StatefulWidget {
  const ToolPicture(this.art, {super.key, required this.size, this.place = 0});

  final ToolArt art;

  /// The height.
  final double size;
  final int place;

  @override
  State<ToolPicture> createState() => _ToolPictureState();
}

class _ToolPictureState extends State<ToolPicture> with SingleTickerProviderStateMixin {
  static const _after = 60;

  late final int _wait = 120 + _after * widget.place;
  late final _run = AnimationController(
    vsync: this,
    duration: Motion.scene + Duration(milliseconds: _wait),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _run.value = 1;
    } else if (_run.isDismissed) {
      _run.forward();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ToolArt(:role, :isWide, _scene: scene) = widget.art;
    final inks = Pal.of(role, context.pal.brightness).inks;
    final from = _wait / _run.duration!.inMilliseconds;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _run,
          builder: (context, _) {
            final t = part(_run.value, from, 1);
            return scene == null
                ? RoleEmblem(role, size: widget.size, t: t)
                : CustomPaint(
                    size: Size(widget.size * (isWide ? 2 : 1), widget.size),
                    painter: _ToolPainter(scene, inks, t, isWide: isWide),
                  );
          },
        ),
      ),
    );
  }
}

/// Like a [ScenePainter], for scenes that may be 200 wide.
class _ToolPainter extends CustomPainter {
  const _ToolPainter(this.scene, this.inks, this.at, {required this.isWide});

  final Scene scene;
  final Inks inks;
  final double at;
  final bool isWide;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.height / 100);
    final window = isWide ? _long : _round;
    canvas
      ..fill(window, inks.soft)
      ..fill(isWide ? _longEarth : _roundEarth, inks.mid);
    scene(canvas, inks, at);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ToolPainter old) =>
      scene != old.scene || inks != old.inks || at != old.at || isWide != old.isWide;
}

// ---------------------------------------------------------------------------------------
// The stage: the window of the role emblems, with the ground at 78, and a long one.

const _floor = 78.0;
final _round = Path()..addOval(const Rect.fromLTRB(5, 5, 95, 95));
final _long = Path()..addRRect(RRect.fromLTRBR(5, 5, 195, 95, const Radius.circular(45)));
final _roundEarth = _earthIn(_round), _longEarth = _earthIn(_long);

Path _earthIn(Path window) => Path.combine(
  PathOperation.intersect,
  window,
  Path()..addRect(const Rect.fromLTRB(0, _floor, 200, 100)),
);

// ---------------------------------------------------------------------------------------
// reports: capsules grow, and so does the shop.

const _bars = [(26.0, 24.0), (43.5, 37.0), (61.0, 50.0)];

void _reports(Canvas canvas, Inks ink, double t) {
  for (final (i, (x, tall)) in _bars.indexed) {
    final up = part(t, 0.06 + i * 0.13, 0.56 + i * 0.13, Curves.easeOutBack);
    final h = lerpDouble(13, tall, up)!;
    final bar = RRect.fromLTRBR(x, _floor - h, x + 13, _floor, const Radius.circular(6.5));
    canvas
      ..drawRRect(bar, Paint()..color = ink.a)
      ..save()
      ..clipRect(Rect.fromLTRB(x, _floor - h - 1, x + 13, _floor - h * 0.5))
      ..drawRRect(bar, Paint()..color = ink.b)
      ..restore()
      ..gloss(x + 4, _floor - h + 6.5, x + 4, _floor - h * 0.5 - 2, 2.2);
  }
  final way = _rise.computeMetrics().first;
  final u = part(t, 0.3, 0.8, Curves.easeInOut);
  if (u == 0) return;
  canvas.stroke(way.extractPath(0, way.length * u), ink.a, 4);
  final tip = way.getTangentForOffset(way.length * u)!;
  canvas
    ..place(tip.position.dx, tip.position.dy, angle: -tip.angle)
    ..stroke(track(const [Offset(-7, -6), Offset.zero, Offset(-7, 6)]), ink.a, 4)
    ..restore();
}

final _rise = track(const [Offset(25, 42), Offset(41, 27), Offset(51, 32), Offset(70, 14)]);

// ---------------------------------------------------------------------------------------
// wallets: a coin drops in.

final _walletBack = Solid.round(25, 36, 75, 60, 7, depth: 2);
final _walletBody = Solid.round(21, 44, 79, _floor + 2, 10, depth: 4.4);
final _walletClasp = Solid(
  Path()..addRRect(
    RRect.fromRectAndCorners(
      const Rect.fromLTRB(61, 54, 84, 68),
      topLeft: const Radius.circular(7),
      bottomLeft: const Radius.circular(7),
      topRight: const Radius.circular(4),
      bottomRight: const Radius.circular(4),
    ),
  ),
  depth: 2.6,
);

void _wallets(Canvas canvas, Inks ink, double t) {
  const down = 0.42;
  final fall = part(t, 0.1, down, Curves.easeIn);
  final hit = wobble((t - down) * 1.1, speed: 24, fade: 8);
  final y = lerpDouble(-16, 34, fall)! - hit * 5;
  canvas
    ..solid(_walletBack, Color.lerp(ink.a, ink.deep, 0.35)!)
    ..dot(46, y, 14, ink.b)
    ..stroke(Path()..addOval(Rect.fromCircle(center: Offset(46, y), radius: 9.4)), kShade, 2)
    ..capsule(46, y, 11, -math.pi / 4, ink.a, ink.paper)
    ..pivot(50, _floor, sx: 1 + hit * 0.02, sy: 1 - hit * 0.05)
    ..solid(_walletBody, ink.a)
    ..gloss(31, 49.4, 58, 49.4, 2.6)
    ..solid(_walletClasp, ink.b)
    ..dot(69.5, 61, 2.7, ink.deep)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// reviews: a star, and somebody who says it.

/// A star around the origin, with points [far] from it.
Path _star(double far) => softPolygon([
  for (var i = 0; i < 10; i++)
    Offset.fromDirection(-math.pi / 2 + i * math.pi / 5, i.isEven ? far : far * 0.54),
], far * 0.14);

final _starSolid = Solid(_star(19), depth: 3);
final _said = Solid(
  Path.combine(
    PathOperation.union,
    Path()..addRRect(RRect.fromLTRBR(17, 20, 83, 68, const Radius.circular(17))),
    softPolygon(const [Offset(28, 58), Offset(50, 64), Offset(30, 81)], 2.4),
  ),
  depth: 4.4,
);

void _reviews(Canvas canvas, Inks ink, double t) {
  final pop = part(t, 0, 0.36, Curves.easeOutBack);
  final spin = part(t, 0.2, 0.78, Curves.easeOutBack);
  canvas
    ..pivot(30, 80, sx: lerpDouble(0.8, 1, pop)!, sy: lerpDouble(0.8, 1, pop)!)
    ..solid(_said, ink.a)
    ..gloss(31, 25.6, 49, 25.6, 2.6)
    ..place(50, 45, angle: (1 - spin) * -1.6, size: lerpDouble(0.3, 1, spin)!)
    ..solid(_starSolid, ink.b)
    ..restore()
    ..restore();
}

// ---------------------------------------------------------------------------------------
// coupons: two tickets out of one hand.

/// A ticket around the origin, with a bite out of both edges where the stub is torn off.
final _ticket = Solid(
  Path.combine(
    PathOperation.difference,
    Path()..addRRect(RRect.fromLTRBR(-31, -18.5, 31, 18.5, const Radius.circular(7))),
    Path()
      ..addOval(Rect.fromCircle(center: const Offset(13, -18.5), radius: 4.6))
      ..addOval(Rect.fromCircle(center: const Offset(13, 18.5), radius: 4.6)),
  ),
  depth: 3,
);
final _stub = Path.combine(
  PathOperation.intersect,
  _ticket.shape,
  Path()..addRect(const Rect.fromLTRB(13, -20, 32, 20)),
);

void _coupons(Canvas canvas, Inks ink, double t) {
  final open = part(t, 0.12, 0.66, Curves.easeOutBack);
  canvas
    ..place(52, 49, angle: open * 0.34)
    ..solid(_ticket, Color.lerp(ink.mid, ink.a, 0.35)!)
    ..restore()
    ..place(49, 53, angle: open * -0.2)
    ..solid(_ticket, ink.b)
    ..fill(_stub, ink.a)
    ..line(-15.5, 7.5, -3.5, -7.5, ink.deep, 3.4)
    ..dot(-15, -5.6, 3.7, ink.deep)
    ..dot(-4, 5.6, 3.7, ink.deep)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// banners: the next one slides in.

final _card = Solid.round(-31, -21, 31, 21, 8, depth: 3.6);

void _banners(Canvas canvas, Inks ink, double t) {
  final on = part(t, 0.1, 0.6, Motion.travel);
  canvas
    ..save()
    ..clipPath(_round);
  for (final (i, color) in [Color.lerp(ink.mid, ink.a, 0.25)!, ink.a, ink.b].indexed) {
    canvas
      ..place(50 + (i - on) * 70, 45)
      ..solid(_card, color)
      ..pill(-24, -11, -3, -6.4, ink.paper)
      ..pill(-24, -3, -9, 0.8, ink.paper.withValues(alpha: 0.7))
      ..pill(-24, 6.4, -6, 13.6, i == 1 ? ink.b : ink.a)
      ..capsule(13, 0, 28, -0.75, i == 1 ? ink.b : ink.a, ink.paper)
      ..restore();
  }
  canvas.restore();
  for (final (i, x) in const [38.0, 50.0, 62.0].indexed) {
    final near = (1 - (i - on).abs()).clamp(0.0, 1.0), half = 2.6 + 3.4 * near;
    canvas.pill(x - half, 71.4, x + half, 76.6, Color.lerp(ink.mid, ink.a, near)!);
  }
}

// ---------------------------------------------------------------------------------------
// notification: called out once, and it lands on every phone.

final _horn = Solid(
  softPolygon(const [Offset(34, 38), Offset(68, 19), Offset(68, 71), Offset(34, 55)], 4),
  depth: 4,
);
final _hornBack = Solid.round(19, 36, 40, 57, 8, depth: 3);
final _hornGrip = softPolygon(const [
  Offset(34, 54),
  Offset(47, 58),
  Offset(52, 76),
  Offset(41, 77),
], 3);
final _notice = Solid.round(-34, -11.5, 34, 11.5, 7, depth: 2);

/// Where the notices land: their middle, and how large they are.
const _landed = [(138.0, 25.0, 0.84), (147.0, 47.0, 1.0), (138.0, 69.0, 0.84)];

void _notification(Canvas canvas, Inks ink, double t) {
  final call = wobble(t - 0.04, speed: 34, fade: 5) * 0.09;
  canvas
    ..pivot(43, 77, angle: -0.1 + call)
    ..fill(_hornGrip, Color.lerp(ink.a, ink.deep, 0.35)!)
    ..solid(_hornBack, ink.b)
    ..solid(_horn, ink.a)
    ..gloss(42, 38.6, 59, 29, 2.8)
    ..pill(64, 16, 73, 74, ink.b)
    ..pill(69.4, 19, 73, 71, kShade)
    ..restore();
  for (final (i, far) in const [8.0, 17.0].indexed) {
    canvas.stroke(
      Path()..addArc(Rect.fromCircle(center: const Offset(74, 44), radius: far + 6), -0.62, 1.1),
      ink.a.withValues(alpha: (0.7 - i * 0.25) * part(t, 0.1 + i * 0.1, 0.3 + i * 0.1)),
      3,
    );
  }
  for (final (i, (x, y, size)) in _landed.indexed) {
    final u = part(t, 0.12 + i * 0.13, 0.52 + i * 0.13, Curves.easeOutBack);
    if (u == 0) continue;
    canvas
      ..place(lerpDouble(78, x, u)!, lerpDouble(46, y, u)!, size: size * lerpDouble(0.2, 1, u)!)
      ..solid(_notice, ink.paper)
      ..drawRRect(
        RRect.fromLTRBR(-28.5, -6.5, -15.5, 6.5, const Radius.circular(4)),
        Paint()..color = i.isEven ? ink.b : ink.a,
      )
      ..pill(-9.5, -6, i == 1 ? 24 : 14, -1.8, Color.lerp(ink.mid, ink.a, 0.35)!)
      ..pill(-9.5, 1.6, i == 1 ? 12 : 22, 5.8, ink.mid)
      ..restore();
  }
}

// ---------------------------------------------------------------------------------------
// counter: the till prints a bill.

final _tillBody = Solid(
  softPolygon(const [Offset(31, 40), Offset(69, 40), Offset(78, 66), Offset(22, 66)], 5),
  depth: 3.4,
);
final _tillFoot = Solid.round(17, 62, 83, _floor + 1, 5, depth: 3);
final _tillScreen = Solid.round(53, 19, 80, 35, 4.5, depth: 2);
final _bill = Solid.round(31, 0, 49, 34, 2, depth: 1.6);

void _counter(Canvas canvas, Inks ink, double t) {
  final out = part(t, 0.16, 0.66, Curves.easeOut);
  canvas
    ..save()
    ..clipRect(const Rect.fromLTRB(0, 0, 100, 42))
    ..pivot(0, 0, dy: lerpDouble(40, 13, out)!)
    ..solid(_bill, ink.paper)
    ..pill(35, 6, 45, 8.6, ink.mid)
    ..pill(35, 11.4, 45, 14, ink.mid)
    ..pill(35, 16.8, 42, 19.4, ink.mid)
    ..restore()
    ..restore()
    ..line(66, 34, 66, 42, ink.deep, 4)
    ..solid(_tillScreen, ink.deep)
    ..pill(58, 25, 75, 29, ink.b)
    ..solid(_tillBody, ink.a)
    ..gloss(36, 44, 52, 44, 2.2);
  for (final (row, y) in const [50.0, 57.2].indexed) {
    for (var i = 0; i < 3; i++) {
      canvas.dot(35.5 - row * 2 + i * (8.4 + row * 0.6), y, 2.7, ink.paper);
    }
  }
  canvas
    ..pill(60, 47, 70, 60, ink.b)
    ..solid(_tillFoot, ink.a)
    ..pill(23, 62.4, 77, 64, kShade)
    ..pill(43, 69, 57, 72.8, ink.b);
}

// ---------------------------------------------------------------------------------------
// stock: a shelf is filled.

final _rack = Solid.round(16, 20, 84, _floor + 2, 9);
final _boards = [
  RRect.fromLTRBR(21.5, 25.5, 78.5, 48, const Radius.circular(5)),
  RRect.fromLTRBR(21.5, 52.5, 78.5, 74.5, const Radius.circular(5)),
];

void _stock(Canvas canvas, Inks ink, double t) {
  canvas.solid(_rack, ink.a);
  for (final (row, hole) in _boards.indexed) {
    canvas
      ..save()
      ..clipRRect(hole)
      ..drawPaint(Paint()..color = ink.warm);
    for (var i = 0; i < 3; i++) {
      final from = 0.08 + (row * 3 + i) * 0.08;
      final fall = part(t, from, from + 0.3, Curves.bounceOut);
      canvas
        ..place(32 + i * 18, hole.bottom - (1 - fall) * 30, size: 0.94)
        ..save();
      paintGood(canvas, ink, i + row * 2);
      canvas
        ..restore()
        ..restore();
    }
    canvas.restore();
  }
}

// ---------------------------------------------------------------------------------------
// categories: everything has its place.

final _field = Solid.round(-12.5, -12.5, 12.5, 12.5, 7.5, depth: 2.6);

void _categories(Canvas canvas, Inks ink, double t) {
  for (final (i, at) in const [
    Offset(36, 36),
    Offset(64, 36),
    Offset(64, 64),
    Offset(36, 64),
  ].indexed) {
    final pop = part(t, 0.06 + i * 0.12, 0.46 + i * 0.12, Curves.easeOutBack);
    if (pop <= 0) continue;
    final (back, front) = i.isEven ? (ink.a, ink.paper) : (ink.b, ink.deep);
    canvas
      ..place(at.dx, at.dy, size: pop)
      ..solid(_field, back);
    switch (i) {
      case 0:
        canvas.capsule(0, 0, 17, -0.75, ink.b, ink.paper);
      case 1:
        canvas
          ..pill(-2.4, -7, 2.4, 7, front)
          ..pill(-7, -2.4, 7, 2.4, front);
      case 2:
        canvas.place(0, -0.6, size: 0.23);
        canvas.translate(-50, -50);
        paintHeart(canvas, ink.b, ink.paper);
        canvas.restore();
      default:
        canvas.fill(_drop, front);
    }
    canvas.restore();
  }
}

final _drop = Path()
  ..moveTo(0, -8)
  ..cubicTo(3, -3, 6.2, -0.6, 6.2, 2.6)
  ..cubicTo(6.2, 6, 3.4, 8, 0, 8)
  ..cubicTo(-3.4, 8, -6.2, 6, -6.2, 2.6)
  ..cubicTo(-6.2, -0.6, -3, -3, 0, -8)
  ..close();

// ---------------------------------------------------------------------------------------
// register: a thick book, and the sign on it.

final _cover = Solid.round(25, 17, 75, 81, 7, depth: 4);
final _pages = Path()..addRRect(RRect.fromLTRBR(30, 69, 75, 77.5, const Radius.circular(3)));
final _label = Path()..addRRect(RRect.fromLTRBR(37, 25, 69, 57, const Radius.circular(6)));
final _ribbon = softPolygon(const [
  Offset(58, 71),
  Offset(67, 71),
  Offset(67, 91),
  Offset(62.5, 86.5),
  Offset(58, 91),
], 1);

void _register(Canvas canvas, Inks ink, double t) {
  final drop = part(t, 0, 0.3, Curves.easeOut), write = part(t, 0.3, 0.86, Curves.easeInOut);
  canvas
    ..pivot(50, 81, dy: (drop - 1) * 8)
    ..solid(_cover, ink.a)
    ..fill(_pages, ink.paper)
    ..line(36, 73.2, 73, 73.2, ink.mid, 1.4)
    ..drawRect(const Rect.fromLTRB(31, 17, 33, 69), Paint()..color = kShade)
    ..fill(_ribbon, ink.b)
    ..fill(_label, ink.paper)
    ..place(12.2, 8.2);
  for (final line in kRxSign.computeMetrics()) {
    canvas.stroke(line.extractPath(0, line.length * write), ink.a, 4);
  }
  canvas
    ..restore()
    ..restore();
}

// ---------------------------------------------------------------------------------------
// log: the hands go round, and one line follows the other.

const _entries = [(26.0, 58.0, 34.0), (48.0, 46.0, 44.0), (70.0, 54.0, 26.0)];

void _log(Canvas canvas, Inks ink, double t) {
  const mid = Offset(50, 48);
  final turn = (1 - part(t, 0, 0.7, Curves.easeOutCubic)) * -math.pi * 2;
  canvas
    ..dot(mid.dx, mid.dy, 29, ink.a)
    ..stroke(Path()..addArc(Rect.fromCircle(center: mid, radius: 25.4), 3.5, 0.9), kShine, 2.4)
    ..dot(mid.dx, mid.dy, 21.5, ink.paper);
  for (var i = 0; i < 4; i++) {
    final at = mid + Offset.fromDirection(i * math.pi / 2, 16.6);
    canvas.dot(at.dx, at.dy, 1.7, ink.mid);
  }
  final hour = mid + Offset.fromDirection(-2.5 + turn / 12, 9.5);
  final minute = mid + Offset.fromDirection(-0.6 + turn, 14);
  canvas
    ..line(mid.dx, mid.dy, hour.dx, hour.dy, ink.deep, 4)
    ..line(mid.dx, mid.dy, minute.dx, minute.dy, ink.deep, 4)
    ..dot(mid.dx, mid.dy, 3.6, ink.b)
    ..line(103, 26, 103, 70, ink.mid, 2.6);
  for (final (i, (y, first, second)) in _entries.indexed) {
    final u = part(t, 0.16 + i * 0.16, 0.5 + i * 0.16, Curves.easeOutBack);
    if (u <= 0) continue;
    canvas
      ..dot(103, y, 5.4 * u, i == 0 ? ink.a : ink.b)
      ..pill(
        114,
        y - 7,
        114 + first * u,
        y - 1.6,
        i == 0 ? ink.a : Color.lerp(ink.mid, ink.a, 0.35)!,
      )
      ..pill(114, y + 2, 114 + second * u, y + 6.6, ink.paper);
  }
}
