import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../theme/app_theme.dart';
import '../widgets/motion.dart';
import '../widgets/pressable.dart';
import '../widgets/whole_words.dart';
import 'spot_art.dart';

/// A small scene that stands for a role, always in that role's own colours whatever the
/// theme around it. Use it wherever someone picks or is shown a role.
///
/// Run [t] from 0 to 1 over [Motion.scene] when the role is chosen: the scene comes alive
/// for a moment and settles. Both ends are good to stand still on.
class RoleEmblem extends StatelessWidget {
  const RoleEmblem(this.role, {super.key, this.size = 96, this.t = 0});

  final Role role;
  final double size;
  final double t;

  /// Draws the scene of a role into a square, for pictures that it is a part of.
  static ScenePainter painter(Role role, Brightness brightness, double t) => ScenePainter(
    switch (role) {
      Role.customer => _home,
      Role.shopkeeper => _mortar,
      Role.rider => _scooter,
      Role.admin => _clipboard,
      Role.support => _headset,
    },
    Pal.of(role, brightness).inks,
    t,
  );

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: painter(role, context.pal.brightness, t)),
  );
}

/// One choice on the role picker: a wide capsule in the role's two colours, as tall as its parent
/// wants it to be. Its halves part under the finger, and the scene plays when it is chosen.
class RoleCapsule extends StatefulWidget {
  const RoleCapsule({
    super.key,
    required this.role,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.art = 84,
  });

  final Role role;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// How wide the emblem is. The capsule is at least [_edge] taller on both sides.
  final double art;

  static const _edge = 6.0, _before = Gap.l, _behind = Gap.xl;

  /// The least height for an emblem that is [art] wide.
  static double heightFor(double art) => art + 2 * _edge;

  /// How long a line of words can be beside an emblem of this size, in a capsule of this width.
  static double lineIn(double width, {required double art}) =>
      width - heightFor(art) - _before - _behind;

  /// The words on the right half. On its own for the way to the next page, on which they fade.
  Widget face(BuildContext context) {
    final ink = Pal.of(role, context.pal.brightness).onPrimary;
    return Padding(
      padding: EdgeInsets.fromLTRB(heightFor(art) + _before, Gap.s, _behind, Gap.s),
      child: Align(
        alignment: Alignment.centerLeft,
        child: WholeWords(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(title, style: context.text.headlineMedium!.copyWith(color: ink)),
              Text(subtitle, style: context.text.bodyMedium!.copyWith(color: ink)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  State<RoleCapsule> createState() => _RoleCapsuleState();
}

class _RoleCapsuleState extends State<RoleCapsule> with SingleTickerProviderStateMixin {
  late final _scene = AnimationController(vsync: this, duration: Motion.scene);

  /// Where the finger landed, while it is down.
  Offset? _held;

  @override
  void dispose() {
    _scene.dispose();
    super.dispose();
  }

  void _hold(Offset? at) {
    if (_held != at) setState(() => _held = at);
  }

  void _tap() {
    if (!Motion.reduced(context)) _scene.forward(from: 0);
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) => _hold(e.position),
    onPointerMove: (e) {
      // Past this the finger is scrolling the list, not pressing the capsule.
      if (_held case final from? when (e.position - from).distance > kTouchSlop) _hold(null);
    },
    onPointerUp: (_) => _hold(null),
    onPointerCancel: (_) => _hold(null),
    child: Pressable(
      onTap: _tap,
      depth: 0.98,
      shape: const StadiumBorder(),
      label: '${widget.title}. ${widget.subtitle}',
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: RoleCapsule.heightFor(widget.art)),
        child: Springy(
          target: _held == null ? 0 : 1,
          spring: Motion.bouncy,
          builder: (context, open, child) => AnimatedBuilder(
            animation: _scene,
            builder: (context, child) => CustomPaint(
              painter: RolePainter(
                widget.role,
                context.pal.brightness,
                art: widget.art,
                scene: _scene.value,
                open: open,
              ),
              child: child,
            ),
            child: child,
          ),
          child: widget.face(context),
        ),
      ),
    ),
  );
}

/// Draws the capsule of a role: its two colours, and the emblem in the round window on them.
///
/// There are two shapes, and [big] leads from one to the other. At 0 the emblem is [art] wide and
/// lies in the round end on the left, as in a [RoleCapsule]. At 1 it is in the middle, where the
/// two colours then meet, and as large as the capsule allows.
class RolePainter extends CustomPainter {
  const RolePainter(
    this.role,
    this.brightness, {
    this.art = 0,
    this.big = 0,
    this.scene = 0,
    this.open = 0,
  });

  final Role role;
  final Brightness brightness;
  final double art, big;

  /// How far the scene has played.
  final double scene;

  /// How far the two halves have parted.
  final double open;

  /// How wide the emblem is in the middle of a capsule that is [height] tall.
  static double windowOf(double height) => height * 0.88;

  @override
  void paint(Canvas canvas, Size size) {
    final pal = Pal.of(role, brightness), end = RoleCapsule.heightFor(art);
    final seam = lerpDouble(end, size.width / 2, big)!;
    final window = lerpDouble(art, windowOf(size.height), big)!;
    final cap = Radius.circular(math.min(size.height / 2, math.max(seam, 50)));
    final gap = math.max<double>(0, open) * 3.5;
    final lip = Radius.circular(gap * 1.6);
    // Closed halves overlap by a hair, so no light shows through the seam.
    final joined = gap < 0.05 ? 0.3 : 0.0;
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          0,
          0,
          seam - gap + joined,
          size.height,
          topLeft: cap,
          bottomLeft: cap,
          topRight: lip,
          bottomRight: lip,
        ),
        Paint()..color = pal.accent,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          seam + gap,
          0,
          size.width,
          size.height,
          topRight: cap,
          bottomRight: cap,
          topLeft: lip,
          bottomLeft: lip,
        ),
        Paint()..color = pal.primary,
      )
      ..save()
      ..translate(
        lerpDouble(end / 2, size.width / 2, big)! - window / 2,
        (size.height - window) / 2,
      );
    RoleEmblem.painter(role, brightness, scene).paint(canvas, Size.square(window));
    canvas.restore();
  }

  @override
  bool shouldRepaint(RolePainter old) =>
      role != old.role ||
      brightness != old.brightness ||
      art != old.art ||
      big != old.big ||
      scene != old.scene ||
      open != old.open;
}

// ---------------------------------------------------------------------------------------
// The stage: a round window, with the ground at 78.

const _floor = 78.0;
final _view = Path()..addOval(const Rect.fromLTRB(5, 5, 95, 95));
final _earth = Path.combine(
  PathOperation.intersect,
  _view,
  Path()..addRect(const Rect.fromLTRB(0, _floor, 100, 100)),
);

void _window(Canvas canvas, Inks ink) => canvas
  ..fill(_view, ink.soft)
  ..fill(_earth, ink.mid);

// ---------------------------------------------------------------------------------------
// customer: the bell rings, the door opens, the bag has come home.

final _wall = softPolygon(const [
  Offset(27, _floor),
  Offset(27, 46),
  Offset(50, 27),
  Offset(73, 46),
  Offset(73, _floor),
], 2);
final _roof = track(const [Offset(21.5, 48.5), Offset(50, 25), Offset(78.5, 48.5)]);
final _doorway = Path()
  ..addRRect(
    RRect.fromRectAndCorners(
      const Rect.fromLTRB(43, 53, 58, _floor),
      topLeft: const Radius.circular(7.5),
      topRight: const Radius.circular(7.5),
    ),
  );
final _parcel = Solid(
  softPolygon(const [Offset(-7, -13), Offset(7, -13), Offset(8.4, 0), Offset(-8.4, 0)], 2.4),
  depth: 2.2,
);
final _parcelHandle = Path()..addArc(const Rect.fromLTRB(-3.6, -17, 3.6, -9), math.pi, math.pi);

void _home(Canvas canvas, Inks ink, double t) {
  const up = 0.34, down = 0.66;
  final door = part(t, 0.18, 0.5, Curves.easeOutBack);
  final press = toss(t, 0, 0.16) * 1.2;
  final crouch = toss(t, 0.26, 0.38), hit = wobble((t - down) * 1.1, speed: 26, fade: 9);
  _window(canvas, ink);
  canvas
    ..drawRect(
      const Rect.fromLTRB(64, 24, 71, 42),
      Paint()..color = Color.lerp(ink.deep, ink.a, 0.4)!,
    )
    ..fill(_wall, ink.paper)
    ..stroke(_roof, ink.a, 8.4)
    ..gloss(28, 41.4, 43, 29, 2)
    ..dot(50.5, 43, 4.2, Color.lerp(ink.mid, ink.b, door.clamp(0, 1))!)
    ..fill(_doorway, ink.b)
    ..pivot(43, 60, sx: 1 - 0.72 * door)
    ..fill(_doorway, ink.a)
    ..dot(54, 67, 1.5, ink.b)
    ..restore()
    ..pill(63, 60, 67, 69, ink.a)
    ..pill(63.9, 60.9 + press, 66.1, 64.4 + press, ink.b);
  for (final late in const [0.02, 0.14]) {
    final u = part(t, late, late + 0.3);
    if (u == 0 || u == 1) continue;
    canvas.stroke(
      Path()..addArc(Rect.fromCircle(center: const Offset(66, 64), radius: 5 + u * 9), -0.75, 1.5),
      ink.a.withValues(alpha: 1 - u),
      2,
    );
  }
  canvas
    ..pivot(
      34,
      _floor,
      dy: toss(t, up, down) * -15,
      angle: math.sin(part(t, up, down) * math.pi * 2) * -0.16,
      sx: 1 + hit * 0.1 + crouch * 0.08,
      sy: 1 - hit * 0.16 - crouch * 0.14,
    )
    ..place(34, _floor + 1)
    ..stroke(_parcelHandle, ink.b, 2.2)
    ..solid(_parcel, ink.b)
    ..capsule(0, -6, 9.5, -0.6, ink.a, ink.paper)
    ..restore()
    ..restore();
}

// ---------------------------------------------------------------------------------------
// shopkeeper: two good knocks with the pestle.

final _bowl = Solid(
  Path()
    ..moveTo(25, 48)
    ..cubicTo(25, 62, 33, 69, 41, 71)
    ..lineTo(59, 71)
    ..cubicTo(67, 69, 75, 62, 75, 48)
    ..close(),
);
final _bowlFoot = Solid.round(35, 70, 65, _floor + 1, 4, depth: 2);
final _bowlRim = Solid.round(20.5, 43, 79.5, 52, 4.5, depth: 2.2);
final _leaf = Path()
  ..quadraticBezierTo(11, -9, 0, -20)
  ..quadraticBezierTo(-11, -9, 0, 0);
final _leafShade = Path()
  ..quadraticBezierTo(11, -9, 0, -20)
  ..close();

/// Grains that jump out: when, how far sideways and how high.
const _grains = [(0.24, -17.0, 16.0), (0.56, -11.0, 24.0), (0.57, 15.0, 19.0)];

void _mortar(Canvas canvas, Inks ink, double t) {
  const first = 0.24, second = 0.56;
  final lift = toss(t, 0, first) * 9 + toss(t, first, second) * 13;
  final lean = 0.62 - math.sin(part(t, 0.02, 0.98) * math.pi * 2) * 0.42;
  final hit =
      wobble((t - first) * 1.1, speed: 26, fade: 10) +
      wobble((t - second) * 1.1, speed: 26, fade: 10);
  _window(canvas, ink);
  // A sprig of something fresh.
  canvas.pivot(36, 50, angle: -0.34 + hit * 0.14);
  for (final (y, turn, size) in const [(41.0, -1.0, 0.8), (38.0, 0.9, 0.7), (33.0, -0.05, 1.0)]) {
    canvas
      ..place(36, y, angle: turn, size: size)
      ..fill(_leaf, ink.a)
      ..fill(_leafShade, const Color(0x29000000))
      ..restore();
  }
  canvas
    ..line(36, 50, 36, 32, ink.a, 2)
    ..restore()
    ..pivot(50, 60, angle: lean, dy: -lift)
    ..pill(45, 12, 55, 64, ink.b)
    ..pill(51.6, 16, 55, 60, kShade)
    ..gloss(48, 18, 48, 36, 2.2)
    ..restore();
  for (final (i, (at, dx, height)) in _grains.indexed) {
    final u = part(t, at, at + 0.4);
    if (u == 0 || u == 1) continue;
    final x = 50 + dx * u, y = 47 - toss(t, at, at + 0.4) * height;
    i == 1
        ? canvas.capsule(x, y, 12, u * 7, ink.b, ink.a)
        : canvas.dot(x, y, 2.8, i == 0 ? ink.b : ink.a);
  }
  canvas
    ..pivot(50, _floor, sx: 1 + hit * 0.04, sy: 1 - hit * 0.07)
    ..solid(_bowlFoot, ink.a)
    ..solid(_bowl, ink.a)
    ..solid(_bowlRim, ink.a)
    ..drawRect(const Rect.fromLTRB(25.4, 52, 74.6, 54.4), Paint()..color = kShade)
    ..gloss(27, 46, 58, 46, 2)
    ..pill(47.7, 55.4, 52.3, 68, ink.paper)
    ..pill(43.7, 59.4, 56.3, 64, ink.paper)
    ..restore();
}

// ---------------------------------------------------------------------------------------
// rider: a happy little wheelie.

final _cowl = Solid(
  Path()
    ..moveTo(15.5, 66)
    ..cubicTo(14.5, 52, 19, 43, 31, 43)
    ..lineTo(47, 43)
    ..cubicTo(52, 47, 54, 56, 57, 60)
    ..lineTo(66, 60)
    ..lineTo(66, 68)
    ..lineTo(42, 68)
    ..cubicTo(40, 56, 18, 56, 15.5, 66)
    ..close(),
  depth: 3,
);
final _shield = Path()
  ..moveTo(62, 64)
  ..quadraticBezierTo(67.5, 64, 69, 57)
  ..lineTo(73, 38);
final _fender = Path()..addArc(const Rect.fromLTRB(65.5, 57.5, 90.5, 82.5), 3.05, 2.5);
final _handlebar = Path()
  ..moveTo(73.4, 37)
  ..quadraticBezierTo(71, 31.5, 64.5, 32.4);
final _crate = Solid.round(9.5, 16.5, 32.5, 39.5, 4.5, depth: 3);
final _headgear = Solid(
  Path()
    ..moveTo(35.5, 39)
    ..cubicTo(30.5, 14.5, 58, 14.5, 58, 33.5)
    ..lineTo(58, 36)
    ..quadraticBezierTo(58, 39, 55, 39)
    ..close(),
  depth: 2.2,
);
final _headgearShine = Path()..addArc(const Rect.fromLTRB(38, 23.4, 55, 42), 3.5, 1);
final _visor = Path()
  ..addRRect(
    RRect.fromRectAndCorners(
      const Rect.fromLTRB(46.5, 26, 58.6, 34.6),
      topLeft: const Radius.circular(4.3),
      bottomLeft: const Radius.circular(4.3),
      topRight: const Radius.circular(3),
      bottomRight: const Radius.circular(1.6),
    ),
  );

void _scooter(Canvas canvas, Inks ink, double t) {
  final rear = part(t, 0.1, 0.34, Curves.easeOut) - part(t, 0.42, 0.62, Curves.easeIn);
  final land = wobble((t - 0.62) * 1.1, speed: 24, fade: 8);
  final roll = part(t, 0.05, 0.85, Curves.easeInOut) * 9;
  final jump = toss(t, 0.3, 0.72);
  _window(canvas, ink);
  // The wind of it.
  for (final (i, (y, long)) in const [(34.0, 15.0), (47.0, 21.0), (60.0, 12.0)].indexed) {
    final u = part(t, 0.12 + i * 0.07, 0.62 + i * 0.07);
    if (u == 0 || u == 1) continue;
    final x = lerpDouble(26, -14, u)!;
    canvas.pill(x, y, x + long, y + 2.8, ink.a.withValues(alpha: math.sin(u * math.pi) * 0.5));
  }
  canvas.pivot(
    27,
    69,
    angle: -rear * 0.24 + land * 0.05,
    dx: toss(t, 0.05, 0.85) * 4,
    dy: land * 1.2,
  );
  for (final x in const [27.0, 78.0]) {
    canvas
      ..dot(x, 70, 9.4, ink.deep)
      ..dot(x, 70, 4.8, ink.paper);
    for (var k = 0; k < 3; k++) {
      final at = Offset.fromDirection(roll + k * math.pi * 2 / 3, 2.5);
      canvas.dot(x + at.dx, 70 + at.dy, 1.25, ink.deep);
    }
  }
  canvas
    ..line(73, 40, 78, 66, ink.deep, 3.4)
    ..stroke(_shield, ink.a, 7.4)
    ..stroke(_fender, ink.a, 5)
    ..stroke(_handlebar, ink.deep, 3.4)
    ..solid(_cowl, ink.a)
    ..gloss(27, 48.4, 40, 48.4, 2.4)
    ..pill(72, 36, 80.5, 43.4, ink.b)
    ..pill(18, 38.8, 53, 45, ink.deep)
    ..solid(_crate, ink.b)
    ..drawRect(const Rect.fromLTRB(9.5, 23, 32.5, 24.6), Paint()..color = kShade)
    ..pill(19.6, 27, 22.4, 35.8, ink.a)
    ..pill(16.6, 30, 25.4, 32.8, ink.a)
    // The helmet was only resting on the seat.
    ..pivot(46, 38, dy: -jump * 11, angle: jump * -0.2)
    ..solid(_headgear, ink.a)
    ..fill(_visor, ink.deep)
    ..stroke(_headgearShine, const Color(0x8CFFFFFF), 2)
    ..restore()
    ..restore();
}

// ---------------------------------------------------------------------------------------
// admin: the numbers go up and the switch goes on.

final _board = Solid.round(22, 20, 68, 84, 8);
final _sheet = Path()..addRRect(RRect.fromLTRBR(27, 27, 63, 79, const Radius.circular(4)));
final _clip = Solid.round(34, 14, 56, 25, 5.5, depth: 2.2);

void _clipboard(Canvas canvas, Inks ink, double t) {
  final on = part(t, 0.55, 0.78, Curves.easeOutBack), lit = on.clamp(0.0, 1.0);
  _window(canvas, ink);
  canvas
    ..solid(_board, ink.a)
    ..fill(_sheet, ink.paper)
    ..solid(_clip, ink.b)
    ..dot(45, 19.4, 2, ink.deep)
    ..pill(32, 32, 47, 35, ink.mid)
    ..pill(32, 38, 41, 41, ink.mid);
  for (final (i, tall) in const [15.0, 24.0, 19.0, 33.0].indexed) {
    final from = 0.14 + i * 0.09;
    final sunk = part(t, 0, 0.12, Curves.easeOut) - part(t, from, from + 0.34, Curves.easeOutBack);
    final h = tall * (1 - sunk * 0.7), x = 31 + i * 6.9;
    final bar = RRect.fromLTRBR(x, 74 - h, x + 5, 74, const Radius.circular(2.5));
    canvas
      ..drawRRect(bar, Paint()..color = ink.a)
      ..save()
      ..clipRect(Rect.fromLTRB(x, 74 - h, x + 5, 74 - h * 0.5))
      ..drawRRect(bar, Paint()..color = ink.b)
      ..restore();
  }
  canvas
    ..pill(58, 65, 91, 82, Color.lerp(ink.deep, ink.b, lit)!)
    ..dot(66.5 + 16 * on, 73.5, 5.9, Color.lerp(ink.paper, ink.a, lit)!);
}

// ---------------------------------------------------------------------------------------
// support: a speech bubble wearing a headset.

final _speech = Solid(
  Path.combine(
    PathOperation.union,
    Path()..addRRect(RRect.fromLTRBR(25, 32, 75, 68, const Radius.circular(17))),
    softPolygon(const [Offset(33, 60), Offset(52, 64), Offset(35, 80)], 2.4),
  ),
);
final _band = Path()..addArc(const Rect.fromLTRB(22, 18, 78, 78), 3.3, 2.82);
final _mic = Path()
  ..moveTo(78.4, 60)
  ..quadraticBezierTo(78, 74, 64, 74.6);
final _cups = [
  for (final x in const [16.0, 72.5]) Solid.round(x, 39, x + 11.5, 62, 5.7, depth: 2.6),
];
final _reply = Solid(
  Path.combine(
    PathOperation.union,
    Path()..addRRect(RRect.fromLTRBR(65, 8, 94, 28, const Radius.circular(9))),
    softPolygon(const [Offset(69, 22), Offset(80, 24), Offset(68, 35)], 1.6),
  ),
  depth: 2.4,
);

void _headset(Canvas canvas, Inks ink, double t) {
  final size = 1 - part(t, 0, 0.14, Curves.easeIn) + part(t, 0.5, 0.8, Curves.easeOutBack);
  _window(canvas, ink);
  canvas
    ..pivot(50, 76, angle: wobble(t * 1.1, speed: 11, fade: 3.4) * 0.07)
    ..stroke(_band, ink.a, 6)
    ..solid(_speech, ink.b);
  for (var i = 0; i < 3; i++) {
    canvas.dot(38 + i * 12, 50 - toss(t, 0.14 + i * 0.1, 0.4 + i * 0.1) * 7, 3.8, ink.deep);
  }
  canvas
    ..stroke(_mic, ink.a, 3.4)
    ..pill(54, 71, 66, 78.4, ink.deep)
    ..solid(_cups[0], ink.a)
    ..solid(_cups[1], ink.a)
    ..gloss(20, 43.6, 20, 51, 2)
    ..gloss(76.5, 43.6, 76.5, 51, 2)
    ..restore();
  if (size < 0.02) return;
  canvas
    ..pivot(68, 34, sx: size, sy: size)
    ..solid(_reply, ink.paper)
    ..stroke(track(const [Offset(74.6, 18.2), Offset(78.4, 21.8), Offset(85, 14.2)]), ink.a, 3)
    ..restore();
}
