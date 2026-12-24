import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'medicine_art.dart';

/// The picture for a shelf of the shop. Simpler than [MedicineArt], so a row of them reads at
/// a glance: one object each, under the same light.
///
/// Pass the category's own colour as [tint] and it stands on a soft round well of that colour
/// and takes its paint from it. Without a tint it uses the colours of the current role and
/// has no well. It says nothing to a screen reader, so put the category's name beside it.
class CategoryArt extends StatelessWidget {
  const CategoryArt(this.art, {super.key, this.size = 64, this.tint, this.well = true});

  /// Every key a category can have, for an admin who is choosing a picture.
  static List<String> get keys => _drawings.keys.toList();

  /// Which picture. One of [keys]. Anything else shows a capsule.
  final String art;
  final double size;

  /// The category's colour, a pale one.
  final Color? tint;

  /// Set to false when the card behind it already has the colour from [wellOf].
  final bool well;

  /// The soft colour behind a category's picture: the [tint] itself in light, and a deep
  /// version of it in dark.
  static Color wellOf(Color tint, Brightness brightness) {
    if (brightness == Brightness.light) return tint;
    final hsl = HSLColor.fromColor(tint);
    return HSLColor.fromAHSL(1, hsl.hue, math.min(hsl.saturation, 0.28), 0.2).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final tint = this.tint;
    final onWell = well && tint != null;
    final painter = _CategoryPainter(
      draw: _drawings[art] ?? _capsule,
      a: tint == null ? pal.primary : _strong(tint, dark: pal.isDark),
      b: pal.accent,
      // With no colour behind it, white would vanish on a white card.
      white: tint == null ? Lit.onCard(Lit.paper, pal.brightness) : Lit.paper,
    );
    if (!onWell) return CustomPaint(size: Size.square(size), painter: painter);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: wellOf(tint, pal.brightness)),
      child: CustomPaint(size: Size.square(size * 0.68), painter: painter),
    );
  }

  /// A paint strong enough to stand on the pale [tint] it comes from. All hues end up about
  /// equally heavy, except that dark yellow, orange and lime look like mud, so those are
  /// kept brighter and moved to a cleaner neighbour.
  static Color _strong(Color tint, {required bool dark}) {
    final hue = switch (HSLColor.fromColor(tint).hue) {
      > 30 && < 65 => 27.0,
      >= 65 && < 100 && final lime => lime + 20,
      final hue => hue,
    };
    final heavy = (dark ? 0.3 : 0.21) + (hue > 20 && hue < 30 ? 0.12 : 0);
    var paint = HSLColor.fromAHSL(1, hue, 0.72, 0.7);
    while (paint.toColor().computeLuminance() > heavy) {
      paint = paint.withLightness(paint.lightness - 0.01);
    }
    return paint.toColor();
  }
}

/// The two paints of a drawing, a pale version of the first, and the white of anything that
/// reaches its outline.
typedef _Paints = ({Color a, Color b, Color pale, Color white});
typedef _Drawing = void Function(Lit l, _Paints c);

const _drawings = <String, _Drawing>{
  'tablet': _tablet,
  'capsule': _capsule,
  'syrup': _syrup,
  'cream': _cream,
  'drops': _drops,
  'inhaler': _inhaler,
  'sachet': _sachet,
  'spray': _spray,
  'device': _device,
  'care': _care,
  'baby': _baby,
  'heart': _heart,
  'stomach': _stomach,
  'shield': _shield,
  'leaf': _leaf,
  'firstaid': _firstAid,
};

class _CategoryPainter extends CustomPainter {
  const _CategoryPainter({
    required this.draw,
    required this.a,
    required this.b,
    required this.white,
  });

  final _Drawing draw;
  final Color a, b, white;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 100, size.height / 100);
    draw(Lit(canvas), (a: a, b: b, pale: Color.lerp(a, white, 0.62)!, white: white));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CategoryPainter old) =>
      old.draw != draw || old.a != a || old.b != b || old.white != white;
}

void _tablet(Lit l, _Paints c) => l
  ..tablet(const Offset(40, 42), 37, c.a, mark: -0.6)
  ..tablet(const Offset(74, 74), 22, c.b, mark: 0.5);

void _capsule(Lit l, _Paints c) => l.capsule(const Offset(50, 50), 37, c.a, c.b, split: 0.24);

Path _drop(Offset top, double r) {
  final c = top.translate(0, r * 1.9);
  return Path()
    ..moveTo(top.dx, top.dy)
    ..cubicTo(top.dx + r * 0.3, top.dy + r * 0.7, c.dx + r, c.dy - r * 0.8, c.dx + r, c.dy)
    ..arcToPoint(Offset(c.dx - r, c.dy), radius: Radius.circular(r))
    ..cubicTo(c.dx - r, c.dy - r * 0.8, top.dx - r * 0.3, top.dy + r * 0.7, top.dx, top.dy)
    ..close();
}

void _syrup(Lit l, _Paints c) {
  final bottle = Lit.soft([
    (22, 97, 11),
    (22, 46, 17),
    (38, 32, 7),
    (38, 20, 0),
    (62, 20, 0),
    (62, 32, 7),
    (78, 46, 17),
    (78, 97, 11),
  ]);
  l
    ..banded(bottle, c.a, [(const Rect.fromLTRB(0, 53, 100, 85), c.white)])
    ..under(bottle, 8)
    ..solid(_drop(const Offset(49, 56), 8.6), c.a, depth: 2.6)
    ..cap(const Rect.fromLTRB(33, 3, 67, 25), c.b, r: 5)
    ..gloss(const Offset(30.5, 50), const Offset(30.5, 85), 4);
}

void _cream(Lit l, _Paints c) {
  final curl = Path()
    ..moveTo(38, 71)
    ..cubicTo(31, 82, 9, 72, 9, 85)
    ..cubicTo(9, 95.4, 31, 96, 31, 87);
  l
    ..stroke(curl, 13, Color.alphaBlend(const Color(0x1F000000), c.white))
    ..stroke(curl.shift(l.toLight(1.5)), 10.4, c.white)
    ..turned(const Offset(55, 48), 0.6, scale: 0.85, () {
      final tube = Lit.soft([
        (-25, -42, 0),
        (25, -42, 0),
        (22, 17, 11),
        (8, 27, 3),
        (-8, 27, 3),
        (-22, 17, 11),
      ]);
      l
        ..solid(Lit.block(const Rect.fromLTRB(-6.6, 22, 6.6, 37), 2), c.white, depth: 4)
        ..banded(tube, c.a, [(const Rect.fromLTRB(-40, 1, 40, 40), c.b)])
        ..under(tube, 8)
        ..solid(
          Lit.block(const Rect.fromLTRB(-27, -50, 27, -38), 3),
          Color.lerp(c.a, Lit.night, 0.14)!,
          depth: 2.4,
        )
        ..solid(Lit.disc(const Offset(0, -16), 11), Lit.paper, depth: 2.4)
        ..fill(Lit.heart(const Offset(0, -15.4), 6), c.a)
        ..gloss(const Offset(-18.4, -28), const Offset(-16.6, 11), 3.6);
    });
}

void _drops(Lit l, _Paints c) => l
  ..solid(_drop(const Offset(42, 3), 30), c.a, depth: 9)
  ..glint(const Offset(42, 60), 20, 5)
  ..solid(_drop(const Offset(82, 47), 14), c.b, depth: 4.4)
  ..glint(const Offset(82, 73.6), 8.4, 2.8, 0.6);

void _inhaler(Lit l, _Paints c) => l.turned(const Offset(62, 50), 0.14, scale: 0.94, () {
  final can = Lit.block(const Rect.fromLTRB(-9, -50, 23, -4), 9);
  final boot = Lit.soft([
    (-16, -22, 6),
    (30, -22, 6),
    (30, 46, 22),
    (-40, 46, 6),
    (-40, 9, 6),
    (-16, 9, 12),
  ]);
  l
    ..solid(can, Lit.foil, depth: 7)
    ..gloss(const Offset(-2, -42), const Offset(-2, -28), 3.6, 0.85)
    ..banded(boot, c.a, [(const Rect.fromLTRB(-60, 0, -25, 60), c.b)])
    ..under(boot, 7)
    ..fill(Lit.pill(const Rect.fromLTRB(-38, 15, -33, 41)), Lit.night.withValues(alpha: 0.4))
    ..gloss(const Offset(-8, -13), const Offset(-8, 6), 3.6);
  for (final (x, y, r) in const [
    (-48.0, 27.0, 3.8), (-57.0, 18.0, 3.2), (-57.0, 33.0, 3.2), (-65.0, 24.0, 2.6), //
  ]) {
    l.fill(Lit.disc(Offset(x, y), r), c.a.withValues(alpha: 0.75));
  }
});

void _sachet(Lit l, _Paints c) => l.turned(const Offset(50, 50), 0.12, () {
  const teeth = 7, left = -32.0, wide = 64.0;
  final pouch = Path()..moveTo(left, -42);
  for (var i = 0; i < teeth; i++) {
    pouch
      ..lineTo(left + wide * (i + 0.5) / teeth, -48)
      ..lineTo(left + wide * (i + 1) / teeth, -42);
  }
  for (var i = teeth; i > 0; i--) {
    pouch
      ..lineTo(left + wide * i / teeth, 42)
      ..lineTo(left + wide * (i - 0.5) / teeth, 48);
  }
  pouch
    ..lineTo(left, 42)
    ..close();
  l
    ..banded(pouch, c.a, [(const Rect.fromLTRB(-50, 17, 50, 60), c.b)])
    ..under(pouch, 7)
    ..line(const Offset(-26, -32), const Offset(22, -32), 2.4, Colors.black.withValues(alpha: 0.13))
    ..solid(Lit.disc(const Offset(-1, 3), 19), Lit.paper, depth: 4)
    ..capsule(const Offset(-1, 3), 11, c.a, c.b)
    ..gloss(const Offset(-25.4, -23), const Offset(-25.4, 31), 3.2);
});

void _spray(Lit l, _Paints c) {
  l.turned(const Offset(38, 62), 0.42, scale: 0.92, () {
    final body = Lit.soft(const [
      (-24, 40, 11),
      (-24, -4, 14),
      (-12, -14, 3),
      (12, -14, 3),
      (24, -4, 14),
      (24, 40, 11),
    ]);
    l
      ..solid(
        Lit.soft(const [(-10, -14, 2), (-5, -42, 5), (5, -42, 5), (10, -14, 2)]),
        c.white,
        depth: 5,
      )
      ..banded(body, c.a, [(const Rect.fromLTRB(-40, 6, 40, 27), c.white)])
      ..under(body, 7)
      ..solid(Lit.pill(const Rect.fromLTRB(-20, -21, 20, -10)), c.b, depth: 3.4)
      ..gloss(const Offset(-16.6, 2), const Offset(-16.6, 30), 3.4);
    for (final (x, y, r) in const [
      (0.0, -51.0, 3.6), (-6.4, -61.0, 3.0), (6.4, -61.0, 3.0), //
      (-12.4, -71.0, 2.3), (0.0, -72.0, 2.3), (12.4, -71.0, 2.3),
    ]) {
      l.fill(Lit.disc(Offset(x, y), r), c.a);
    }
  });
}

void _device(Lit l, _Paints c) {
  final pulse = Path()
    ..moveTo(22, 40)
    ..lineTo(35, 40)
    ..lineTo(42, 28)
    ..lineTo(52, 53)
    ..lineTo(59, 40)
    ..lineTo(77, 40);
  l
    ..solid(Lit.block(const Rect.fromLTRB(6, 9, 94, 91), 20), c.a, depth: 8)
    ..solid(Lit.block(const Rect.fromLTRB(16, 20, 84, 61), 10), Lit.paper, depth: -2.4, shade: 0.12)
    ..stroke(pulse, 5, c.a)
    ..solid(Lit.pill(const Rect.fromLTRB(20, 69, 52, 82)), c.b, depth: 3)
    ..solid(Lit.disc(const Offset(74, 75.4), 6.6), Lit.paper, depth: 2.4);
}

void _care(Lit l, _Paints c) => l
  ..solid(Lit.block(const Rect.fromLTRB(41, 14, 51, 36)), Lit.foil, depth: 4)
  ..solid(
    Lit.soft([(8, 24, 3), (8, 10, 8), (62, 3, 6), (62, 19, 6), (22, 19, 4), (20, 24, 3)]),
    c.white,
    depth: 4,
  )
  ..cap(const Rect.fromLTRB(30, 29, 62, 48), c.b, r: 5)
  ..solid(Lit.soft([(14, 97, 13), (14, 41, 18), (78, 41, 18), (78, 97, 13)]), c.a, depth: 9)
  ..solid(Lit.disc(const Offset(45, 70), 16.5), Lit.paper, depth: 3)
  ..fill(Lit.heart(const Offset(45, 71), 9), c.a)
  ..gloss(const Offset(22, 57), const Offset(22, 84), 3.6)
  ..solid(Lit.disc(const Offset(88, 28), 8), c.pale, depth: 2.4)
  ..glint(const Offset(88, 28), 4.6, 1.8, 0.8)
  ..solid(Lit.disc(const Offset(78, 11), 4.6), c.pale, depth: 1.6);

void _baby(Lit l, _Paints c) => l.turned(const Offset(50, 52), 0.42, () {
  final bottle = Lit.soft([
    (-23, 48, 13),
    (-23, -10, 10),
    (-16, -19, 3),
    (16, -19, 3),
    (23, -10, 10),
    (23, 48, 13),
  ]);
  final teat = Path()
    ..moveTo(-13, -29)
    ..cubicTo(-13, -38, -6, -37, -5.4, -45)
    ..cubicTo(-5.6, -53, 5.6, -53, 5.4, -45)
    ..cubicTo(6, -37, 13, -38, 13, -29)
    ..close();
  l
    ..solid(teat, c.b, depth: 4)
    ..fill(bottle, c.pale)
    ..liquid(bottle, 4, c.white, sway: 9)
    ..under(bottle, 7)
    ..solid(Lit.block(const Rect.fromLTRB(-21, -31, 21, -16), 5), c.a, depth: 4)
    ..gloss(const Offset(-15, -26.4), const Offset(4, -26.4), 2.6);
  for (final (y, w) in const [(14.0, 12.0), (23.0, 8.0), (32.0, 12.0)]) {
    l.line(Offset(14, y), Offset(14 - w, y), 3.2, c.a);
  }
  l.gloss(const Offset(-15.6, -5), const Offset(-15.6, 34), 3.6, 0.8);
});

/// Two capsules leaning together make a heart.
void _heart(Lit l, _Paints c) {
  void half(double x, double angle, Color color) => l.turned(Offset(x, 48), angle, () {
    final shape = Lit.pill(const Rect.fromLTRB(-39, -23.5, 39, 23.5));
    l.solid(shape, color, depth: 8);
  });
  half(61.6, -math.pi / 4, Color.lerp(c.a, Lit.paper, 0.42)!);
  half(38.4, math.pi / 4, c.a);
  l.glint(const Offset(27, 36.6), 14.5, 4.6);
}

void _stomach(Lit l, _Paints c) {
  final stomach = Path()
    ..moveTo(33, 4)
    ..lineTo(33, 20)
    ..cubicTo(33, 42, 34, 51, 21, 52)
    ..cubicTo(11, 53, 6, 59, 6, 68)
    ..lineTo(6, 87)
    ..cubicTo(6, 94, 21, 94, 21, 87)
    ..lineTo(21, 75)
    ..cubicTo(21, 71, 25, 71, 28, 74)
    ..cubicTo(37, 86, 54, 92, 70, 85)
    ..cubicTo(90, 76, 98, 54, 94, 34)
    ..cubicTo(90, 14, 68, 8, 56, 19)
    ..cubicTo(52, 23, 48, 23, 48, 17)
    ..lineTo(48, 4)
    ..cubicTo(48, -2, 33, -2, 33, 4)
    ..close();
  l
    ..fill(stomach, c.a)
    ..liquid(stomach, 58, c.b, sway: -3)
    ..under(stomach, 9)
    ..glint(const Offset(74, 37), 15, 4.6)
    ..fill(Lit.disc(const Offset(52, 45), 4.4), c.pale)
    ..fill(Lit.disc(const Offset(66, 49), 2.8), c.pale)
    ..fill(Lit.disc(const Offset(54, 32), 2.6), c.pale);
}

void _shield(Lit l, _Paints c) {
  final shield = Path()
    ..moveTo(50, 3)
    ..cubicTo(60, 12, 74, 15, 86, 15)
    ..cubicTo(90, 15, 91, 17, 91, 20)
    ..cubicTo(93, 56, 80, 84, 50, 98)
    ..cubicTo(20, 84, 7, 56, 9, 20)
    ..cubicTo(9, 17, 10, 15, 14, 15)
    ..cubicTo(26, 15, 40, 12, 50, 3)
    ..close();
  l
    ..banded(shield, c.a, [(const Rect.fromLTRB(50, 0, 100, 100), c.b)])
    ..under(shield, 8)
    ..solid(Lit.plus(const Offset(50, 49), 24, 16), Lit.paper, depth: 3)
    ..gloss(const Offset(18, 25), const Offset(18.6, 40), 4);
}

void _leaf(Lit l, _Paints c) {
  void leaf(Offset at, double angle, double scale, Color dark, Color light) =>
      l.turned(at, angle, scale: scale, () {
        final half = Path()
          ..moveTo(0, 0)
          ..cubicTo(12, -34, 48, -38, 82, -4)
          ..cubicTo(82, -1.4, 82, -1.4, 80, 0)
          ..close();
        final other = Path()
          ..moveTo(0, 0)
          ..cubicTo(14, 33, 50, 36, 80, 0)
          ..close();
        l
          ..fill(half, light)
          ..solid(other, dark, depth: 5)
          ..line(const Offset(-14, 2), const Offset(60, 0), 3.4, dark);
        for (final x in const [22.0, 40.0]) {
          l.line(Offset(x, 0), Offset(x + 11, -13), 2.6, dark);
        }
      });
  leaf(const Offset(27, 82), -0.98, 0.98, c.a, Color.lerp(c.a, Lit.paper, 0.34)!);
  leaf(const Offset(32, 88), -0.12, 0.62, Color.lerp(c.b, c.a, 0.32)!, c.b);
}

void _firstAid(Lit l, _Paints c) => l.aidBox(c.a, c.b);
