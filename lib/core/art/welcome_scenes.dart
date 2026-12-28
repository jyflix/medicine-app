// The large pictures with the shop and the front door: the welcome tour, and the scooter that
// arrives. Both are painted from the same shop, house, bag and packs, and play in the street of
// ride_scene.dart.

import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../widgets/capsule.dart';
import '../widgets/motion.dart';
import 'ride_scene.dart';
import 'scooter.dart';

/// 0 before [from], 1 after [to] and a gentle S between them. Everything that follows the
/// pager goes through this, so any point a finger stops at is a pose and not a glitch.
double _ease(double x, double from, double to) {
  final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _ramp(double x, double from, double to) => ((x - from) / (to - from)).clamp(0.0, 1.0);

/// A knock that rings out: 0 before [at], then a swing that dies away over about [length].
double _ring(double x, double at, double length) {
  final t = (x - at) / length;
  return t <= 0 || t > 4 ? 0 : math.exp(-t * 1.7) * math.sin(t * math.pi * 1.9);
}

/// Colours of what stands right by the road. Stronger than the town behind it.
final class _Paints {
  _Paints(Pal pal) {
    Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
    final p = pal.primary, b = pal.accent;
    a = p;
    this.b = b;
    if (pal.isDark) {
      wall = mix(pal.surface, p, 0.16);
      inside = mix(pal.surface, b, 0.17);
      board = mix(pal.surface, p, 0.46);
      front = mix(pal.bg, p, 0.52);
      top = mix(pal.surface, pal.ink, 0.62);
      pale = pal.ink;
      home = mix(mix(pal.surface, p, 0.08), b, 0.12);
      roof = mix(pal.bg, p, 0.42);
      frame = mix(pal.surface, pal.ink, 0.34);
      lit = mix(b, Colors.white, 0.18);
      dark = mix(pal.bg, p, 0.10);
      leaf = mix(pal.bg, p, 0.56);
    } else {
      wall = Colors.white;
      inside = mix(Colors.white, b, 0.26);
      board = mix(pal.soft, p, 0.5);
      front = p;
      top = Colors.white;
      pale = Colors.white;
      home = mix(Colors.white, b, 0.42);
      roof = mix(pal.soft, p, 0.72);
      frame = Colors.white;
      lit = mix(b, Colors.white, 0.42);
      dark = mix(pal.ink, p, 0.12);
      leaf = mix(pal.soft, p, 0.6);
    }
    paper = mix(mix(b, pal.onAccent, 0.22), Colors.white, 0.38);
    paperBack = mix(paper, pal.onAccent, 0.32);
    flap = mix(paper, Colors.white, 0.4);
  }

  late final Color a, b;
  late final Color wall, inside, board, front, top, pale;
  late final Color home, roof, frame, lit, dark, leaf;
  late final Color paper, paperBack, flap;
}

final _shade = Paint()..color = Colors.black.withValues(alpha: 0.10);

RRect _box(double l, double t, double r, double b, [double radius = 0]) =>
    RRect.fromLTRBR(l, t, r, b, Radius.circular(radius));

RRect _pill(double l, double t, double r, double b) => _box(l, t, r, b, math.min(r - l, b - t) / 2);

RRect _arch(double l, double t, double r, double b, double radius) => RRect.fromLTRBAndCorners(
  l,
  t,
  r,
  b,
  topLeft: Radius.circular(radius),
  topRight: Radius.circular(radius),
);

/// Everything the scenes are built from. What never moves is recorded once and replayed.
final class _Stage {
  _Stage(Pal pal)
    : ink = _Paints(pal),
      look = ScooterLook.of(pal),
      street = Street(TownColors.of(pal)),
      night = pal.isDark;

  final _Paints ink;
  final ScooterLook look;
  final Street street;
  final bool night;

  ui.Picture? _shopPicture, _housePicture;

  void paintShop(Canvas canvas) => canvas.drawPicture(_shopPicture ??= _record(_drawShop));

  void dispose() {
    street.dispose();
    _shopPicture?.dispose();
    _housePicture?.dispose();
  }

  static ui.Picture _record(void Function(Canvas) draw) {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    return recorder.endRecording();
  }

  // ---------------------------------------------------------------- the shop

  /// How far down the street the shop is. From here on there is nothing busy behind the rider
  /// at either stop.
  static const start = 4440.0;

  /// Where the near buildings stand on the pavement.
  static const base = -23.0;
  static const counter = -82.0;
  static const shelf = -160.0;

  /// The shop front, with the middle of the counter at x 0.
  void _drawShop(Canvas canvas) {
    final fill = Paint();
    canvas
      ..drawRRect(_box(-152, -330, 120, base, 8), fill..color = ink.wall)
      ..drawRRect(_box(-134, -262, 102, base, 6), fill..color = ink.inside)
      ..drawRect(const Rect.fromLTRB(-134, -262, 102, -204), _shade);
    // The shelf, and what stays on it.
    for (final x in [-108.0, 78.0]) {
      canvas.drawRRect(_box(x - 2, shelf + 2, x + 2, shelf + 14, 2), fill..color = ink.board);
    }
    canvas
      ..drawRect(const Rect.fromLTRB(-116, shelf + 6, 88, shelf + 9), _shade)
      ..drawRRect(_pill(-122, shelf, 94, shelf + 7), fill..color = ink.board)
      ..drawRRect(_box(-119, shelf - 12, -97, shelf, 3), fill..color = ink.b)
      ..drawRRect(_box(-116, shelf - 25, -99, shelf - 12, 3), fill..color = ink.pale)
      ..drawRRect(_pill(-113, shelf - 20.5, -104, shelf - 17), fill..color = ink.a);
    for (final (pack, x, tall) in const [(_Pack.bottle, -76.0, 21.0), (_Pack.tub, 76.0, 18.0)]) {
      canvas
        ..save()
        ..translate(x, shelf - tall);
      paintPack(canvas, pack);
      canvas.restore();
    }

    // Counter.
    canvas.drawRRect(_box(-140, counter + 4, 108, base, 5), fill..color = ink.front);
    for (var x = -124.0; x < 104; x += 24) {
      canvas.drawRRect(_pill(x, counter + 18, x + 2.6, base - 8), _shade);
    }
    canvas
      ..drawRect(const Rect.fromLTRB(-140, counter + 7, 108, counter + 12), _shade)
      ..drawRRect(_pill(-145, counter, 113, counter + 9), fill..color = ink.top)
      // Pestle and mortar on one side, a bell for service on the other.
      ..drawLine(
        const Offset(-58, counter - 18),
        const Offset(-47, counter - 38),
        Paint()
          ..color = ink.board
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      )
      ..drawRRect(_pill(-72, counter - 4, -52, counter + 1), fill..color = ink.board)
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          -78,
          counter - 25,
          -46,
          counter - 2,
          bottomLeft: const Radius.circular(15),
          bottomRight: const Radius.circular(15),
        ),
        fill..color = ink.pale,
      )
      ..drawRRect(_pill(-80, counter - 28, -44, counter - 22), fill..color = ink.board)
      ..drawRRect(_pill(47, counter - 3.5, 75, counter + 1), fill..color = ink.board)
      ..drawRRect(_arch(50, counter - 15, 72, counter - 3, 11), fill..color = ink.b)
      ..drawCircle(const Offset(61, counter - 16.5), 2.6, fill..color = ink.board);

    // Awning, then the sign over it.
    const n = 13, l = -148.0, r = 116.0, step = (r - l) / n;
    for (var i = 0; i < n; i++) {
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          l + i * step,
          -276,
          l + (i + 1) * step + 0.3,
          -214,
          bottomLeft: const Radius.circular(step / 2),
          bottomRight: const Radius.circular(step / 2),
        ),
        fill..color = i.isEven ? ink.front : ink.pale,
      );
    }
    canvas
      ..drawRRect(_box(-158, -322, 126, -274, 10), fill..color = ink.front)
      ..drawRect(const Rect.fromLTRB(-150, -280, 118, -274), _shade)
      ..save()
      ..translate(-54, -313);
    CapsulePainter(a: ink.pale, b: ink.b, angle: 0, aspect: 2.5).paint(canvas, const Size(76, 30));
    canvas.restore();
    for (final (x, w) in const [(-120.0, 34.0), (-78.0, 12.0), (34.0, 22.0), (62.0, 30.0)]) {
      canvas.drawRRect(_pill(x, -301, x + w, -295), fill..color = ink.pale.withValues(alpha: 0.55));
    }
    // The round sign every pharmacy hangs over the pavement.
    canvas
      ..drawRRect(_box(118, -262, 150, -258, 2), fill..color = ink.board)
      ..drawCircle(const Offset(146, -246), 17, fill..color = ink.a)
      ..drawRRect(_pill(142.6, -257, 149.4, -235), fill..color = ink.pale)
      ..drawRRect(_pill(135, -249.4, 157, -242.6), fill);
  }

  // ---------------------------------------------------------------- the packs

  /// One thing from the shelf, with its middle at the origin.
  void paintPack(Canvas canvas, _Pack pack) {
    final fill = Paint();
    final gloss = Paint()
      ..color = Colors.white.withValues(alpha: 0.5)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    switch (pack) {
      case _Pack.carton:
        canvas
          ..drawRRect(_box(-15, -18, 15, 18, 3), fill..color = ink.pale)
          ..drawRect(const Rect.fromLTRB(-15, 2, 15, 11), fill..color = ink.a)
          ..drawRRect(_pill(-10, -12, 5, -8.6), fill..color = ink.a)
          ..drawRRect(_pill(-10, -6, 0, -3.4), fill..color = ink.b)
          ..drawRect(const Rect.fromLTRB(10, -18, 15, 18), _shade);
      case _Pack.capsule:
        canvas
          ..save()
          ..translate(-21, -9.5);
        CapsulePainter(a: ink.a, b: ink.b, aspect: 2.2).paint(canvas, const Size(42, 19));
        canvas.restore();
      case _Pack.jar:
        canvas
          ..drawRRect(_box(-13, -10, 13, 17, 6), fill..color = ink.b)
          ..drawRect(const Rect.fromLTRB(-13, -3, 13, 10), fill..color = ink.pale)
          ..drawCircle(const Offset(-3, 3.5), 3.6, fill..color = ink.a)
          ..drawRRect(_pill(2, 2, 9, 5), fill)
          ..drawRRect(_box(7.5, -10, 13, 17, 5), _shade)
          ..drawRRect(_box(-14.5, -17, 14.5, -8.5, 3), fill..color = ink.a)
          ..drawLine(const Offset(-10, -14), const Offset(2, -14), gloss);
      case _Pack.bottle:
        canvas
          ..drawRRect(_box(-11, -10, 11, 21, 6), fill..color = ink.a)
          ..drawRRect(_box(-5, -16, 5, -6, 1), fill)
          ..drawRect(const Rect.fromLTRB(-11, 0, 11, 13), fill..color = ink.pale)
          ..drawRRect(_pill(-7, 4, 3, 7), fill..color = ink.b)
          ..drawRRect(_box(6, -8, 11, 21, 5), _shade)
          ..drawRRect(_box(-6.5, -21, 6.5, -13.5, 2.4), fill..color = ink.pale);
      case _Pack.tub:
        canvas
          ..drawRRect(_box(-16, -2, 16, 18, 5), fill..color = ink.pale)
          ..drawRRect(_box(9, -2, 16, 18, 5), _shade)
          ..drawRRect(_pill(-11, 5, 4, 9), fill..color = ink.b)
          ..drawRRect(_box(-17.5, -9, 17.5, 1, 4), fill..color = ink.b)
          ..drawLine(const Offset(-13, -5), const Offset(0, -5), gloss);
    }
  }

  // ---------------------------------------------------------------- the bag

  static const _open = 56.0, _shut = 43.0;

  /// The inside of the bag, drawn before what falls in.
  void bagBack(Canvas canvas, double fold) {
    if (fold >= 0.5) return;
    // Goes down until it is right behind the edge of the front.
    final top = 1 - _shut - (_open - _shut + 6) * math.cos(math.pi * fold);
    canvas.drawRRect(_box(-21.6, top, 21.6, 8 - _shut, 2), Paint()..color = ink.paperBack);
  }

  /// The front of the bag. [fold] turns the top over and [seal] sticks it down.
  void bagFront(Canvas canvas, double fold, double seal) {
    final fill = Paint();
    final lift = (_open - _shut) * math.cos(math.pi * fold);
    final up = math.max(0.0, lift);
    canvas
      ..drawPath(_sheet(up), fill..color = ink.paper)
      ..drawPath(_side(up), _shade)
      ..save()
      ..translate(-11.5, -28);
    CapsulePainter(
      a: ink.a,
      b: ink.pale,
      angle: -math.pi / 4,
      gloss: false,
    ).paint(canvas, const Size(23, 23));
    canvas.restore();
    if (lift < 0) {
      canvas
        ..drawPath(_flap(math.min(1.6, -lift) - lift), _shade)
        ..drawPath(_flap(-lift), fill..color = ink.flap);
    }
    if (seal > 0) {
      canvas
        ..drawCircle(Offset(0, -_shut - lift), 4.8 * seal, fill..color = ink.a)
        ..drawCircle(Offset(0, -_shut - lift), 1.7 * seal, fill..color = ink.b);
    }
  }

  /// The bag with its bottom at the origin. [content] is drawn inside it.
  void bag(
    Canvas canvas, {
    double fold = 1,
    double squash = 0,
    void Function(Canvas canvas)? content,
  }) {
    canvas.save();
    squish(canvas, squash);
    bagBack(canvas, fold);
    canvas.restore();
    content?.call(canvas);
    canvas.save();
    squish(canvas, squash);
    bagFront(canvas, fold, _ease(fold, 0.5, 1));
    canvas.restore();
  }

  /// Presses what comes next flat, or stretches it when [amount] is below 0.
  void squish(Canvas canvas, double amount) => canvas.scale(1 + 0.07 * amount, 1 - 0.09 * amount);

  /// The bag in the air on its way between two places. At its highest it is [height] above the
  /// line between them, and [turn] is how far it leans at either end.
  void hop(
    Canvas canvas, {
    required Offset from,
    required Offset to,
    required (double, double) turn,
    required double height,
    required double t,
    double fold = 1,
    double squash = 0,
    double scale = 1,
    void Function(Canvas canvas)? content,
  }) {
    final at = Offset.lerp(from, to, t)!.translate(0, -4 * height * t * (1 - t));
    // Thin while it is fast, round at the top.
    final speed = (1 - 2 * t).abs() * _ramp(t, 0, 0.08) * _ramp(1 - t, 0, 0.04);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(lerpDouble(turn.$1, turn.$2, t)! + math.sin(t * math.pi * 2) * 0.16)
      ..scale(scale);
    bag(canvas, fold: fold, squash: squash - speed * 0.8, content: content);
    canvas.restore();
  }

  static const _wide = 22.6;

  /// Goes along the zigzag edge from left to right. [tip] is how far the teeth point.
  static void _teeth(Path path, double y, double tip) {
    const teeth = 9, step = _wide * 2 / teeth;
    for (var i = 0; i < teeth; i++) {
      path
        ..lineTo(-_wide + step * (i + 0.5), y + tip)
        ..lineTo(-_wide + step * (i + 1), y);
    }
  }

  static Path _sheet(double up) {
    final path = Path()
      ..moveTo(-17, 0)
      ..quadraticBezierTo(-20.4, 0, -20.6, -4)
      ..lineTo(-_wide, -_shut)
      ..lineTo(-_wide, -_shut - up);
    if (up > 0) _teeth(path, -_shut - up, math.min(2.2, up));
    return path
      ..lineTo(_wide, -_shut)
      ..lineTo(20.6, -4)
      ..quadraticBezierTo(20.4, 0, 17, 0)
      ..close();
  }

  static Path _side(double up) => Path()
    ..moveTo(13.6, -_shut - up)
    ..lineTo(12, 0)
    ..lineTo(17, 0)
    ..quadraticBezierTo(20.4, 0, 20.6, -4)
    ..lineTo(_wide, -_shut)
    ..lineTo(_wide, -_shut - up)
    ..close();

  static Path _flap(double down) {
    final path = Path()
      ..moveTo(-_wide, -_shut)
      ..lineTo(-_wide, -_shut + down);
    _teeth(path, -_shut + down, math.min(2.2, down));
    return path
      ..lineTo(_wide, -_shut)
      ..close();
  }

  // ---------------------------------------------------------------- the house

  static const _doorTop = -184.0;
  static const _leaf = 34.0;

  /// The house, with the middle of its front door at x 0.
  void _drawHouse(Canvas canvas) {
    final fill = Paint();
    final roof = Path()
      ..moveTo(-96, -254)
      ..lineTo(-46, -330)
      ..lineTo(290, -330)
      ..lineTo(340, -254)
      ..close();
    canvas
      ..drawRect(const Rect.fromLTRB(-82, -256, 326, base), fill..color = ink.home)
      ..drawRect(const Rect.fromLTRB(-82, -256, 326, -238), _shade)
      ..drawPath(roof, fill..color = ink.roof)
      ..drawPath(
        roof,
        Paint()
          ..color = ink.roof
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8
          ..strokeJoin = StrokeJoin.round,
      );
    // The eaves end in a row of half capsules, like the awning of the shop.
    const n = 24, step = 444 / n;
    for (var i = 0; i < n; i++) {
      final tile = RRect.fromLTRBAndCorners(
        -100 + i * step,
        -262,
        -100 + (i + 1) * step + 0.3,
        -243,
        bottomLeft: const Radius.circular(step / 2),
        bottomRight: const Radius.circular(step / 2),
      );
      canvas.drawRRect(tile, fill..color = ink.roof);
      if (i.isOdd) canvas.drawRRect(tile, _shade);
    }
    // Door frame and step.
    canvas
      ..drawRRect(
        _arch(-_leaf - 8, _doorTop - 8, _leaf + 8, base, _leaf + 8),
        fill..color = ink.frame,
      )
      ..drawRRect(_box(-62, -30, 62, -18, 4), fill..color = ink.frame)
      ..drawRect(const Rect.fromLTRB(-62, -23, 62, -18), _shade);
    // Bell push and lantern.
    canvas
      ..drawRRect(_pill(-63, -114, -53, -94), fill..color = ink.frame)
      ..drawCircle(const Offset(-58, -104), 2.8, fill..color = ink.a)
      ..drawRRect(_box(-59.5, -184, -56.5, -168, 1.5), fill..color = ink.dark)
      ..drawRRect(_box(-66, -168, -50, -144, 5), fill..color = night ? ink.lit : ink.b)
      ..drawRRect(_arch(-68, -175, -48, -165, 8), fill..color = ink.dark)
      ..drawRRect(_pill(-66, -147, -50, -142), fill..color = ink.dark);
    for (final x in [118.0, 228.0]) {
      canvas
        ..drawRRect(_arch(x - 34, -184, x + 34, -100, 34), fill..color = ink.frame)
        ..drawRRect(_arch(x - 28, -178, x + 28, -104, 28), fill..color = ink.lit)
        ..drawRect(Rect.fromLTRB(x - 2, -178, x + 2, -104), fill..color = ink.frame)
        ..drawRRect(_box(x - 38, -104, x + 38, -96, 3), fill..color = ink.frame);
    }
    if (night) {
      canvas.drawPath(
        Path()
          ..moveTo(-66, -142)
          ..lineTo(-50, -142)
          ..lineTo(-36, base)
          ..lineTo(-80, base)
          ..close(),
        fill..color = ink.lit.withValues(alpha: 0.10),
      );
    }
  }

  /// The plant by the door, in front of the light that falls out of it.
  void _plant(Canvas canvas) {
    final fill = Paint();
    canvas
      ..drawRRect(_pill(48, -98, 62, -44), fill..color = ink.leaf)
      ..drawRRect(_pill(59, -82, 73, -44), fill)
      ..drawRRect(_pill(37, -78, 51, -44), fill)
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          39,
          -54,
          71,
          -20,
          bottomLeft: const Radius.circular(9),
          bottomRight: const Radius.circular(9),
        ),
        fill..color = ink.a,
      )
      ..drawRRect(_pill(36, -58, 74, -50), fill..color = ink.b);
  }

  /// The house with its door [open] from 0 to 1. [time] keeps the cat's tail going. While the
  /// door is shut the cat can look out of the window in it: [peek] 0 is down, 1 up.
  void paintHouse(Canvas canvas, double open, double time, {double peek = 0}) {
    canvas.drawPicture(_housePicture ??= _record(_drawHouse));
    final fill = Paint();
    final hole = _arch(-_leaf, _doorTop, _leaf, -30, _leaf);
    canvas
      ..save()
      ..clipRRect(hole);
    if (open > 0) {
      // Grows bright with the gap, or a thin line of it would flash up all round the door.
      final gap = math.min(1.0, open * 12);
      canvas
        ..drawRect(hole.outerRect, fill..color = ink.lit.withValues(alpha: gap))
        ..drawRect(
          const Rect.fromLTRB(-_leaf, -46, _leaf, -30),
          fill..color = Color.lerp(ink.lit, ink.b, 0.6)!.withValues(alpha: gap),
        )
        // A picture on the wall and a lamp in the hall.
        ..drawRRect(_box(-24, -128, -6, -104, 3), fill..color = ink.pale)
        ..drawCircle(const Offset(-15, -116), 5, fill..color = ink.a)
        ..drawRect(const Rect.fromLTRB(9, _doorTop, 10.6, -154), fill..color = ink.dark)
        ..drawRRect(_arch(0, -156, 20, -146, 10), fill..color = ink.a);
      _cat(canvas, time);
    }
    // The leaf swings inwards on its right side.
    canvas
      ..translate(_leaf, 0)
      ..translate(0, -90)
      ..transform(
        (Matrix4.identity()
              ..setEntry(3, 2, 0.0022)
              ..rotateY(open * 1.36))
            .storage,
      )
      ..translate(0, 90);
    const w = _leaf * 2;
    // A touch larger than the hole, so that no light shows around it while it is shut.
    final leaf = _arch(-w - 0.6, _doorTop - 0.6, 0.6, -29.4, _leaf + 0.6);
    canvas
      ..drawRRect(leaf, fill..color = ink.a)
      ..drawRRect(_pane, fill..color = ink.lit);
    if (peek > 0) {
      const at = -46.8;
      canvas
        ..save()
        ..clipRRect(_pane)
        ..translate(at, 21 * (1 - peek) - 94);
      _catsHead(canvas, time);
      canvas.restore();
      // Its paws come over the edge last.
      final paws = _ease(peek, 0.55, 1);
      for (final x in [at - 6, at + 6]) {
        canvas.drawRRect(
          _pill(x - 3.2, -122 - 3 * paws, x + 3.2, -122 + 3.4 * paws),
          fill..color = ink.dark,
        );
      }
    }
    canvas
      ..drawRect(
        const Rect.fromLTRB(-_leaf - 1.5, _doorTop, -_leaf + 1.5, -122),
        fill..color = ink.a,
      )
      ..drawRRect(_pill(-w + 20, -104, -20, -98), fill..color = ink.b)
      ..drawRRect(_box(-w + 9, -84, -9, -38, 6), _shade)
      ..drawCircle(const Offset(-w + 10, -98), 4, fill..color = ink.b);
    if (open > 0) {
      canvas.drawRRect(leaf, Paint()..color = Colors.black.withValues(alpha: 0.16 * open));
    }
    canvas.restore();
    // Light falls out over the step.
    if (open > 0) {
      canvas.drawPath(
        Path()
          ..moveTo(-_leaf, -30)
          ..lineTo(_leaf, -30)
          ..lineTo(_leaf + 26 * open, -16)
          ..lineTo(-_leaf - 40 * open, -16)
          ..close(),
        Paint()..color = ink.lit.withValues(alpha: (night ? 0.34 : 0.75) * open),
      );
    }
    _plant(canvas);
  }

  /// The window in the door, with the hinge at x 0.
  static final _pane = _arch(-_leaf * 2 + 9, _doorTop + 9, -9, -122, _leaf - 9);

  void _cat(Canvas canvas, double time) {
    final fill = Paint()..color = ink.dark;
    final flick = math.sin(time * 1.7) * 0.35 + math.sin(time * 4.6) * 0.1;
    canvas
      ..save()
      ..translate(6, -31)
      ..save()
      ..translate(8, -3)
      ..rotate(flick)
      ..drawPath(
        Path()
          ..moveTo(0, 0)
          ..cubicTo(12, 2, 15, -8, 11, -17),
        Paint()
          ..color = ink.dark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.4
          ..strokeCap = StrokeCap.round,
      )
      ..restore()
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          -11,
          -27,
          11,
          0,
          topLeft: const Radius.circular(10),
          topRight: const Radius.circular(10),
          bottomLeft: const Radius.circular(8),
          bottomRight: const Radius.circular(8),
        ),
        fill,
      );
    _catsHead(canvas, time);
    canvas.restore();
  }

  void _catsHead(Canvas canvas, double time) {
    final fill = Paint()..color = ink.dark;
    canvas
      ..drawPath(
        Path()
          ..moveTo(-9.6, -36)
          ..lineTo(-9, -46)
          ..lineTo(-2.4, -41)
          ..lineTo(2.4, -41)
          ..lineTo(9, -46)
          ..lineTo(9.6, -36)
          ..close(),
        fill,
      )
      ..drawRRect(_pill(-10.6, -42, 10.6, -24), fill)
      ..drawRRect(_pill(-8, -26.5, 8, -23.4), fill..color = ink.b);
    final blink = time % 4.3 < 0.12 ? 0.15 : 1.0;
    for (final x in [-4.6, 4.6]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, -33.5), width: 3, height: 3.6 * blink),
        fill..color = ink.lit,
      );
    }
  }
}

enum _Pack { carton, capsule, jar, bottle, tub }

/// Keeps the art for the current palette and lets go of it afterwards.
mixin _Staged<T extends StatefulWidget> on State<T> {
  _Stage? _stage;
  Pal? _pal;

  _Stage get stage => _stage!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.pal == _pal) return;
    _pal = context.pal;
    _stage?.dispose();
    _stage = _Stage(context.pal);
  }

  @override
  void dispose() {
    _stage?.dispose();
    super.dispose();
  }
}

/// The welcome tour as one long picture. From [page] 0 to 2 the camera follows a paper bag from
/// the pharmacy counter, across town on the back seat, to a front door, where the capsule in it
/// becomes a day of doses with a bell beside it.
///
/// Hand it the pager's own position every time that moves, so the picture is dragged along:
///
/// ```dart
/// AnimatedBuilder(
///   animation: pager,
///   builder: (context, _) => WelcomeScenes(
///     page: pager.hasClients ? pager.page ?? 0 : 0,
///     height: 400,
///   ),
/// )
/// ```
class WelcomeScenes extends StatefulWidget {
  const WelcomeScenes({super.key, required this.page, required this.height, this.label});

  /// 0 at the counter, 1 in town and 2 at the door, or anywhere in between.
  final double page;

  /// The picture fits any height from about 200 and fills the width. It is at its best when
  /// it is about square.
  final double height;

  /// What a screen reader says. The words on the page usually say enough, so leave it out.
  final String? label;

  @override
  State<WelcomeScenes> createState() => _WelcomeScenesState();
}

class _WelcomeScenesState extends State<WelcomeScenes> with _Staged {
  double _now = 0, _idle = 0, _rode = 0;

  void _tick(double seconds) {
    final dt = (seconds - _now).clamp(0.0, 0.06);
    _now = seconds;
    // Things only fall by themselves until a finger takes over.
    if (widget.page < 0.004) _idle += dt;
    _rode += dt * _WelcomePainter.cruise(widget.page) * 150;
  }

  @override
  Widget build(BuildContext context) => Pictured(
    label: widget.label,
    child: SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ClipRect(
        child: Ambient(
          rest: _pictured,
          builder: (context, seconds, _) {
            _tick(seconds);
            return CustomPaint(
              painter: _WelcomePainter(
                stage: stage,
                page: widget.page.clamp(0, 2),
                idle: _idle,
                rode: _rode,
                time: seconds,
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// Something on its way from the shelf into the bag. When `fall` is 1 it is inside.
typedef _Drop = ({_Pack pack, double x, double fall, double size});

/// Works out the whole tour from [page] alone: where the camera is, how the scooter stands, and
/// where the bag flies. Only what goes on by itself, such as waving, also depends on the time.
class _WelcomePainter extends CustomPainter {
  const _WelcomePainter({
    required this.stage,
    required this.page,
    required this.idle,
    required this.rode,
    required this.time,
  });

  final _Stage stage;
  final double page;

  /// Seconds spent at the counter without anybody dragging.
  final double idle;

  /// How far the street has gone by on its own.
  final double rode;
  final double time;

  // The timetable, in pages.
  static const _hopOn = (0.375, 0.58);
  static const _ride = (0.61, 1.74);
  static const _hopOff = (1.76, 1.87);
  static const _door = (1.74, 1.88);
  static const _reward = (1.885, 2.0);

  /// Where the scooter waits outside the shop.
  static const _parked = 212.0;

  /// How far the bag presses itself down before it hops off the counter.
  static const _crouch = 0.9;

  /// How fast the town goes by on its own. Only around page 1, when neither the shop nor the
  /// house is in sight, because they would slide against the road.
  static double cruise(double page) => _ease(page, 0.94, 1) * (1 - _ease(page, 1, 1.08));

  @override
  void paint(Canvas canvas, Size size) {
    final p = page;
    // The camera starts close to the counter, pulls back to the street and rides along.
    final pull = _ease(p, 0.02, 0.6), near = _ease(p, 0.66, 1), wide = _ease(p, 1.3, 1.8);
    final across = lerpDouble(lerpDouble(lerpDouble(178, 330, pull), 296, near), 340, wide)!;
    final upright = lerpDouble(lerpDouble(lerpDouble(182, 320, pull), 222, near), 324, wide)!;
    final zoom = math.min(size.width / across, size.height / upright);
    final half = size.width / 2 / zoom;
    final bottom = lerpDouble(-46, Street.depth, pull)!;

    // A wide screen sees further, so there the house has to be further away.
    final trip = math.max(1250.0, 6.4 * half + 70);
    final scooter = _parked + trip * _ease(p, _ride.$1, _ride.$2);
    final door = _parked + trip + 148;
    final ahead = lerpDouble(lerpDouble(-30, 12, near), 60, wide)!;
    final camera = lerpDouble(0, scooter + ahead, _ease(p, 0.1, 0.64))!;
    final left = camera - half, right = camera + half;

    canvas
      ..save()
      ..translate(size.width / 2, size.height - bottom * zoom)
      ..scale(zoom);
    if (left < -132 || right > 100) {
      stage.street.paint(
        canvas,
        Rect.fromLTRB(-half, bottom - size.height / zoom, half, bottom),
        travel: _Stage.start + camera + rode,
        time: time,
        clear: [(-190 - camera, 290 - camera), (door - 330 - camera, door + 380 - camera)],
        birds: 1 - _ease(p, 1.66, 1.84),
      );
    }
    canvas.translate(-camera, 0);

    if (left < 165) _counter(canvas, p);
    if (right > door - 105) {
      canvas
        ..save()
        ..translate(door, 0);
      stage.paintHouse(canvas, _ease(p, _door.$1, _door.$2), time);
      canvas.restore();
    }

    final landed = _ring(p, _hopOn.$2, 0.04);
    final stand = 1 - _ease(p, 0.61, 0.67) + _ease(p, 1.75, 1.81);
    final rolling = _ease(p, 0.68, 0.9) * (1 - _ease(p, 1.56, 1.74));
    final painter = ScooterPainter(
      look: stage.look,
      parcel: false,
      light: stage.night && p > _hopOn.$2 && p < _ride.$2,
      cargo: p >= _hopOn.$2 && p < _hopOff.$1
          ? (canvas) => stage.bag(canvas, squash: landed)
          : null,
      pose: ScooterPose(
        wheels: (scooter + rode) / ScooterPainter.wheelRadius,
        lean:
            0.9 *
            (_ease(p, 1.44, 1.58) * (1 - _ease(p, 1.64, 1.76)) -
                _ease(p, 0.64, 0.72) * (1 - _ease(p, 0.76, 0.92))),
        squash:
            landed * 1.1 -
            _ring(p, _hopOff.$1, 0.04) * 0.5 +
            math.sin((scooter + rode) * 0.05) * 0.12 * rolling,
        stand: stand,
        foot: stand,
        wind: rolling,
        wave: _ease(p, 1.86, 1.95) * _hello(time),
        time: time,
      ),
    );
    canvas
      ..save()
      ..translate(scooter, 0);
    painter.draw(canvas);
    canvas.restore();

    final seat = painter.place(ScooterPainter.backSeat).translate(scooter, 0);
    if (p >= _hopOn.$1 && p < _hopOn.$2) {
      stage.hop(
        canvas,
        from: const Offset(0, _Stage.counter),
        to: seat,
        turn: (0, painter.turned),
        height: 54,
        t: _ramp(p, _hopOn.$1, _hopOn.$2),
        squash: _crouch * (1 - _ease(p, _hopOn.$1, _hopOn.$1 + 0.03)),
      );
    } else if (p >= _hopOff.$1) {
      final step = Offset(door - 42, -26);
      final t = _ramp(p, _reward.$1, _reward.$2);
      final from = step.translate(0, -22), to = Offset(door - 176, -234);
      // It rises straight out of the bag first and only then drifts over.
      final rise = _ease(t, 0, 1);
      final at = Offset(
        lerpDouble(from.dx, to.dx, _ease(rise, 0.14, 1))!,
        lerpDouble(from.dy, to.dy, rise)! - 36 * math.sin(math.pi * rise),
      );
      // Until its lower end is over the rim it has to stay behind the front of the bag.
      final inBag = at.dy > step.dy - 74;
      stage.hop(
        canvas,
        from: seat,
        to: step,
        turn: (painter.turned, 0),
        // High enough to clear the helmet.
        height: 156,
        t: _ramp(p, _hopOff.$1, _hopOff.$2),
        fold: 1 - _ease(p, 1.868, 1.893),
        squash: _ring(p, _hopOff.$2, 0.02),
        content: inBag && t > 0 ? (canvas) => _doses(canvas, at - step, t) : null,
      );
      if (!inBag) _doses(canvas, at, t);
    }
    canvas.restore();
  }

  /// The shop, and the bag until it leaves the counter.
  void _counter(Canvas canvas, double p) {
    stage.paintShop(canvas);
    if (p >= _hopOn.$1) return;
    final fold = _ease(p, 0.245, 0.325);
    final seal = Motion.pop.transform(_ramp(p, 0.315, 0.36));
    var knock = 0.0;
    var puff = 0.0;
    final drops = <_Drop>[];
    for (final (i, (pack, x)) in const [
      (_Pack.carton, -39.0),
      (_Pack.jar, 39.0),
      (_Pack.capsule, 1.0),
    ].indexed) {
      // Left alone, one thing after another drops in, and then they are all put back. A drag
      // takes each of them the rest of the way from wherever it is.
      const fall = 0.62;
      final u = idle % 7.4 - 1.1 - i * 1.35;
      final back = idle % 7.4 - 5.9 - i * 0.13;
      final inside = u >= fall && back < 0;
      final done = 0.1 + i * 0.065;
      final pushed = _ramp(p, done - 0.085, done);
      knock += _ring(u, fall, 0.15) + _ring(p, done, 0.018);
      puff = math.max(puff, math.max(_puff(u, fall, 0.32), _puff(p, done, 0.04)));
      if (inside || pushed >= 1) continue;
      final alone = back < 0 ? _ramp(u, 0, fall) : 0.0;
      final popped = back < 0 ? 1.0 : Motion.pop.transform(_ramp(back, 0, 0.36));
      drops.add((pack: pack, x: x, fall: alone + (1 - alone) * pushed, size: popped));
    }

    canvas
      ..save()
      ..translate(0, _Stage.counter);
    stage.squish(canvas, knock);
    stage.bagBack(canvas, fold);
    canvas.restore();
    // What moves passes in front of what still stands on the shelf.
    drops.sort((a, b) => a.fall.compareTo(b.fall));
    for (final drop in drops) {
      _drop(canvas, drop);
    }
    canvas
      ..save()
      ..translate(0, _Stage.counter);
    // It crouches before it hops.
    stage.squish(canvas, knock + _crouch * _ease(p, 0.335, _hopOn.$1));
    stage.bagFront(canvas, fold, seal);
    canvas.restore();
    if (puff > 0) _sparks(canvas, const Offset(0, _Stage.counter - 58), puff);
  }

  /// Goes from 1 down to 0 over the [length] after [at]. Zero at any other time.
  static double _puff(double x, double at, double length) =>
      x < at || x > at + length ? 0 : 1 - (x - at) / length;

  /// Three short strokes that fly up out of the bag while [left] goes from 1 to 0. They start
  /// and end as nothing, because a finger can stop at either.
  void _sparks(Canvas canvas, Offset at, double left) {
    final far = 1 - left * left, size = math.sin(math.pi * left);
    for (final (i, angle) in const [-2.35, -1.57, -0.79].indexed) {
      final way = Offset.fromDirection(angle);
      final from = at + Offset(way.dx * 13, 0) + way * (4 + 12 * far);
      canvas.drawLine(
        from,
        from + way * 5 * size,
        Paint()
          ..color = i == 1 ? stage.ink.b : stage.ink.a
          ..strokeWidth = 3 * math.min(1, size * 1.6)
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drop(Canvas canvas, _Drop drop) {
    final f = drop.fall;
    final foot = switch (drop.pack) {
      _Pack.carton => 18.0,
      _Pack.jar => 17.0,
      _ => 9.5,
    };
    final from = Offset(drop.x, _Stage.shelf - foot);
    const to = Offset(0, _Stage.counter - 26);
    // A small jump off the shelf, and from there on it falls.
    final x = lerpDouble(from.dx, to.dx, _ease(f, 0, 0.72))!;
    final y = lerpDouble(from.dy, to.dy, f * f)! - math.sin(math.pi * _ramp(f, 0, 0.56)) * 13;
    final turn = drop.pack == _Pack.capsule ? math.pi / 2 : (drop.x < 0 ? 0.42 : -0.42);
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(turn * _ease(f, 0.05, 0.72))
      ..translate(0, foot)
      ..scale(drop.size)
      ..translate(0, -foot)
      // Once it is below the rim it has to fit in behind the front.
      ..scale(1 - 0.2 * _ease(f, 0.84, 1));
    stage.paintPack(canvas, drop.pack);
    canvas.restore();
  }

  /// Care and reminders: the capsule rises out of the bag, a day of doses closes around it and
  /// a small bell joins them.
  void _doses(Canvas canvas, Offset at, double t) {
    final ink = stage.ink;
    final disc = stage.night ? ink.wall : Colors.white;
    final beat = time % 5;
    final fill = Paint();
    canvas
      ..save()
      ..translate(at.dx, at.dy + math.sin(time * 1.3) * 3 * t)
      ..scale(lerpDouble(0.7, 1, _ease(t, 0.2, 0.8))!)
      ..drawCircle(Offset.zero, 46 * _ease(t, 0.26, 0.54), fill..color = disc);
    const gap = 0.36, sweep = math.pi / 2 - gap;
    final ring = Rect.fromCircle(center: Offset.zero, radius: 35);
    // Thin at first, or its round ends would show up as a dot out of nowhere.
    void line(double start, double part, Color color) => canvas.drawArc(
      ring,
      start,
      sweep * part,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9 * math.min(1, part * 7)
        ..strokeCap = StrokeCap.round,
    );
    final groove = Color.lerp(ink.a, disc, 0.82)!;
    // The last dose of the day is taken again every few seconds, right after the bell rang.
    final last = _ease(beat, 0.9, 1.5) * (1 - _ease(beat, 4.5, 4.9));
    for (var i = 0; i < 4; i++) {
      final shown = _ramp(t, 0.48 + i * 0.05, 0.62 + i * 0.05);
      if (shown == 0) continue;
      final start = -math.pi / 2 + gap / 2 + i * math.pi / 2;
      final taken = i == 3 ? last * _ramp(t, 0.9, 1) : _ramp(t, 0.62 + i * 0.11, 0.76 + i * 0.11);
      line(start, shown, groove);
      if (taken > 0) line(start, taken, i == 3 ? ink.b : ink.a);
    }
    canvas
      ..save()
      ..rotate(-math.pi / 4 - (1 - _ease(t, 0.25, 0.95)) * math.pi / 4)
      ..translate(-17, -9);
    CapsulePainter(a: ink.a, b: ink.b, aspect: 2).paint(canvas, const Size(34, 18));
    canvas
      ..restore()
      ..restore();

    final pop = Motion.pop.transform(_ramp(t, 0.66, 0.96));
    if (pop <= 0) return;
    final swing = math.sin(beat * 16) * math.exp(-beat * 2.2) * 0.5;
    final metal = Paint()..color = ink.a;
    canvas
      ..save()
      ..translate(at.dx + 46, at.dy - 32 + math.sin(time * 1.3 + 1) * 1.5)
      ..scale(pop)
      ..drawCircle(Offset.zero, 18, fill..color = ink.b)
      ..rotate(swing)
      ..drawPath(_bell, metal)
      ..drawCircle(const Offset(0, 9), 2.6, metal)
      ..restore();
  }

  static final _bell = Path()
    ..moveTo(-9, 6)
    ..quadraticBezierTo(-6.4, 3.4, -6.4, -2)
    ..cubicTo(-6.4, -7, -3.6, -9.4, 0, -9.4)
    ..cubicTo(3.6, -9.4, 6.4, -7, 6.4, -2)
    ..quadraticBezierTo(6.4, 3.4, 9, 6)
    ..close();

  @override
  bool shouldRepaint(_WelcomePainter old) =>
      stage != old.stage ||
      page != old.page ||
      idle != old.idle ||
      rode != old.rode ||
      time != old.time;
}

/// A hand that waves for two seconds and then rests for four, over and over.
double _hello(double time) => 1 - _ease(time % 6, 1.9, 2.4) + _ease(time % 6, 5.6, 6);

/// The moment to show when nothing may move: a waving hand and the last dose taken.
const _pictured = 1.6;

/// The scooter at the front door, for "at your door" and for the moment an order is handed
/// over. At [t] 0 the door is closed. By 1 the box has opened, the bag has hopped onto the
/// step, the door is open and the rider waves.
///
/// Every value in between is a pose of its own, so any controller or slider can drive it:
///
/// ```dart
/// TweenAnimationBuilder(
///   tween: Tween(end: delivered ? 1.0 : 0.0),
///   duration: Motion.scene * 2,
///   builder: (context, t, _) => ArrivalScene(t: t),
/// )
/// ```
///
/// For somebody who is looking when the rider gets there, run [enter] from 0 to 1 first.
class ArrivalScene extends StatefulWidget {
  const ArrivalScene({
    super.key,
    this.enter = 1,
    required this.t,
    this.height = 240,
    this.behind = 0,
    this.label,
  });

  /// The way to the door. At 0 the rider comes down the street at full speed, then the house
  /// comes into sight, the brake takes the nose down, and by 1 the scooter stands there.
  /// Run it evenly over [way], because the scene has a brake of its own.
  final double enter;
  final double t;

  /// Anything from about 120. The picture fits the height and fills the width.
  final double height;

  /// More of the street behind the scooter, in units of which about 356 fit on a phone. For a
  /// page with a button in that corner, or the bag would fly behind it.
  final double behind;

  /// What a screen reader says. Leave it out when the words beside the picture say it already.
  final String? label;

  /// How long the way to the door takes.
  static const way = Duration(milliseconds: 1150);

  /// When the rider's foot is on the ground, on [enter].
  static const footDown = 0.88;

  /// When the box is open with the bag looking out, and when the bag lands on the step, on [t].
  static const boxOpen = 0.15, bagDown = 0.62;

  /// Where in a scene of this [size] the bag lands.
  static Offset landing(Size size, {double behind = 0}) {
    final (:zoom, :middle) = _ArrivalPainter.frame(size, behind);
    final Offset(:dx, :dy) = _ArrivalPainter.step;
    return Offset(size.width / 2 + (dx - middle) * zoom, size.height + (dy - Street.depth) * zoom);
  }

  @override
  State<ArrivalScene> createState() => _ArrivalSceneState();
}

class _ArrivalSceneState extends State<ArrivalScene> with _Staged {
  /// When the scooter came to a stop, if anybody saw that, and when the handover was done, so
  /// that what follows starts there and not halfway.
  double? _stopped;
  double _done = 0;

  @override
  Widget build(BuildContext context) => Pictured(
    label: widget.label,
    child: SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ClipRect(
        child: Ambient(
          rest: _pictured,
          builder: (context, seconds, _) {
            if (widget.enter < 1) _stopped = seconds;
            if (widget.t < 1) _done = seconds;
            return CustomPaint(
              painter: _ArrivalPainter(
                stage: stage,
                enter: widget.enter.clamp(0, 1),
                t: widget.t.clamp(0, 1),
                behind: widget.behind,
                time: seconds,
                waited: seconds - (_stopped ?? -2),
                after: seconds - _done,
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// Paints the last metres of the ride, the handover, and what follows by itself: two toots, a cat
/// at the window and a wave.
class _ArrivalPainter extends CustomPainter {
  const _ArrivalPainter({
    required this.stage,
    required this.enter,
    required this.t,
    required this.behind,
    required this.time,
    required this.waited,
    required this.after,
  });

  final _Stage stage;
  final double enter, t, behind, time;

  /// Seconds since the scooter came to a stop. Somebody who finds it there missed the first two.
  final double waited;

  /// Seconds since the handover was done.
  final double after;

  /// Where the door is, with the scooter at 0, and where the bag ends up on the step.
  static const _door = 152.0;
  static const step = Offset(_door - 42, -26);

  static ({double zoom, double middle}) frame(Size size, double behind) =>
      (zoom: math.min(size.width / (356 + behind), size.height / 238), middle: 48 - behind / 2);

  // ── The way there ─────────────────────────────────────────────────────────

  /// When the rider brakes, and when the wheels stand still.
  static const _brake = 0.34, _stop = 0.8;

  /// How far away the scene begins.
  static const _way = 430.0;

  /// How far the scooter still has to go at [enter]: at one pace first, then evenly slower.
  static double _left(double enter) {
    const braking = _stop - _brake, all = _brake + braking / 2;
    if (enter >= _stop) return 0;
    return enter < _brake
        ? _way * (1 - enter / all)
        : _way * (_stop - enter) * (_stop - enter) / (2 * braking * all);
  }

  /// 1 on the road, 0 once it stands.
  double get _speed => 1 - _ramp(enter, _brake, _stop);

  /// Dust from under the back wheel, which stays behind on the road.
  void _dust(Canvas canvas) {
    final fill = Paint(), left = _left(enter);
    for (var i = 0; i < 5; i++) {
      final born = _brake + 0.1 + i * 0.075, age = (enter - born) / 0.24;
      if (age <= 0 || age >= 1) continue;
      canvas.drawCircle(
        Offset(-62 - (_left(born) - left), -4 - 9 * age),
        3 + 8 * math.sqrt(age),
        fill..color = stage.ink.pale.withValues(alpha: (stage.night ? 0.22 : 0.75) * (1 - age)),
      );
    }
  }

  /// Two short toots once it stands. The lamp lights up with each of them.
  static const _toots = [0.28, 0.6];
  bool get _tooting => enter == 1 && _toots.any((at) => waited > at && waited < at + 0.2);

  void _toot(Canvas canvas, Offset lamp) {
    if (enter < 1) return;
    for (final at in _toots) {
      final age = (waited - at) / 0.42;
      if (age <= 0 || age >= 1) continue;
      for (final (i, wide) in const [(0, 13.0), (1, 21.0)]) {
        canvas.drawArc(
          Rect.fromCircle(center: lamp, radius: wide + 10 * Motion.out.transform(age)),
          -0.62,
          1.24,
          false,
          Paint()
            ..color = stage.ink.a.withValues(alpha: (1 - age) * (1 - i * 0.35))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  /// How far the cat is up at the window. It comes to see who tooted, and again now and then,
  /// until the door opens.
  double get _peek {
    final beat = waited % 8;
    return enter < 1
        ? 0
        : _ease(beat, 0.9, 1.2) * (1 - _ease(beat, 5.6, 5.9)) * (1 - _ease(t, 0.18, 0.26));
  }

  // ── Painting ──────────────────────────────────────────────────────────────

  @override
  void paint(Canvas canvas, Size size) {
    final (:zoom, :middle) = frame(size, behind);
    final half = size.width / 2 / zoom, left = _left(enter);
    canvas
      ..save()
      ..translate(size.width / 2, size.height - Street.depth * zoom)
      ..scale(zoom);
    stage.street.paint(
      canvas,
      Rect.fromLTRB(-half, Street.depth - size.height / zoom, half, Street.depth),
      // The spot where the tour ends on a phone.
      travel: _Stage.start + 1522 - left,
      time: time,
      clear: [(left - 160, left + 500)],
    );
    canvas
      ..translate(_door - middle, 0)
      ..save()
      ..translate(left, 0);
    stage.paintHouse(canvas, _ease(t, 0.3, 0.72), time, peek: _peek);
    canvas
      ..restore()
      ..translate(-_door, 0);
    if (enter < 1) _dust(canvas);

    // The bag comes up out of the open box and grows to its real size on the way.
    const out = 0.24, down = ArrivalScene.bagDown;
    final up = _ease(t, 0.08, out);
    final size0 = lerpDouble(0.42, 0.62, up)!;
    final box = 0.8 * _ease(t, 0.02, 0.18) * (1 - _ease(t, 0.42, 0.58));
    final painter = ScooterPainter(
      look: stage.look,
      light: _tooting,
      pose: ScooterPose(
        wheels: -left / ScooterPainter.wheelRadius,
        wind: _ease(_speed, 0, 0.7),
        // Nose down in the brake, and up again as it lets go.
        lean:
            0.9 * _ease(enter, _brake, _brake + 0.14) * (1 - _ease(enter, _stop - 0.06, _stop)) -
            0.7 * _ring(enter, _stop - 0.01, 0.05),
        stand: _ease(enter, 0.84, 0.97),
        foot: _ease(enter, _stop - 0.08, ArrivalScene.footDown),
        open: box,
        squash:
            math.sin(time * 1.9) * 0.05 +
            math.sin(time * 21) * 0.12 * _speed +
            _ring(enter, ArrivalScene.footDown, 0.03) * 0.5 +
            _ring(t, 0.02, 0.1) * 0.5 -
            _ring(t, out, 0.1) * 0.6 +
            _ring(t, 0.58, 0.08) * 0.4,
        wave: _ease(t, 0.66, 0.84) * _hello(after),
        time: time,
      ),
      cargo: t < out
          ? (canvas) {
              canvas
                ..translate(-13, -8 - 46 * up)
                ..scale(size0);
              stage.bag(canvas);
            }
          : null,
    );
    painter.draw(canvas);
    _toot(canvas, painter.place(const Offset(46, -94.5)));
    if (t >= out) {
      stage.hop(
        canvas,
        from: painter.place(ScooterPainter.backSeat.translate(-13, -54)),
        to: step,
        turn: (painter.turned, 0),
        height: 86,
        t: _ramp(t, out, down),
        scale: lerpDouble(0.62, 1, _ease(t, out, down))!,
        squash: _ring(t, down, 0.07),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ArrivalPainter old) =>
      stage != old.stage ||
      enter != old.enter ||
      t != old.t ||
      behind != old.behind ||
      time != old.time;
}
