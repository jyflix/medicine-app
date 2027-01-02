import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../widgets/motion.dart';
import 'scooter.dart';

/// The colours of the town, day in the light theme and night in the dark one. Everything stays
/// paler than the scooter, so the eye goes to it.
@immutable
final class TownColors {
  const TownColors({
    required this.night,
    required this.skyTop,
    required this.skyLow,
    required this.sun,
    required this.cloud,
    required this.far,
    required this.walls,
    required this.trim,
    required this.shutter,
    required this.awning,
    required this.glass,
    required this.lit,
    required this.crowns,
    required this.trunk,
    required this.hedge,
    required this.path,
    required this.kerb,
    required this.road,
    required this.dash,
    required this.post,
  });

  /// All mixed from the palette of a role.
  factory TownColors.of(Pal pal) {
    Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
    final p = pal.primary, b = pal.accent;
    if (pal.isDark) {
      final sky = mix(pal.bg, p, 0.16);
      return TownColors(
        night: true,
        skyTop: mix(pal.bg, p, 0.05),
        skyLow: mix(pal.bg, p, 0.24),
        sun: mix(b, Colors.white, 0.45),
        cloud: mix(sky, p, 0.08),
        far: mix(pal.bg, p, 0.30),
        walls: [
          mix(pal.surface, p, 0.05),
          mix(pal.surface, p, 0.12),
          mix(mix(pal.surface, p, 0.06), b, 0.06),
          mix(pal.surface, p, 0.18),
        ],
        trim: mix(pal.surface, p, 0.30),
        shutter: mix(pal.surface, p, 0.38),
        awning: mix(pal.surface, b, 0.42),
        glass: mix(pal.bg, p, 0.20),
        lit: mix(b, Colors.white, 0.18),
        crowns: [mix(pal.bg, p, 0.38), mix(pal.bg, p, 0.29), mix(mix(pal.bg, p, 0.2), b, 0.3)],
        trunk: mix(pal.bg, pal.ink, 0.16),
        hedge: mix(pal.bg, p, 0.22),
        path: mix(pal.surface, pal.ink, 0.10),
        kerb: mix(pal.surface, pal.ink, 0.22),
        road: mix(pal.bg, pal.ink, 0.06),
        dash: mix(pal.bg, pal.ink, 0.36),
        post: mix(pal.bg, pal.ink, 0.34),
      );
    }
    final sky = pal.soft;
    return TownColors(
      night: false,
      skyTop: sky,
      skyLow: mix(sky, Colors.white, 0.6),
      sun: mix(b, Colors.white, 0.12),
      cloud: mix(sky, Colors.white, 0.86),
      far: mix(sky, p, 0.14),
      walls: [
        Colors.white,
        mix(Colors.white, b, 0.34),
        mix(Colors.white, p, 0.13),
        mix(sky, Colors.white, 0.35),
      ],
      trim: mix(sky, p, 0.34),
      shutter: mix(sky, p, 0.52),
      awning: mix(b, Colors.white, 0.1),
      glass: mix(sky, p, 0.26),
      lit: mix(b, Colors.white, 0.5),
      crowns: [mix(sky, p, 0.38), mix(sky, p, 0.27), mix(sky, b, 0.62)],
      trunk: mix(sky, pal.ink, 0.45),
      hedge: mix(sky, p, 0.26),
      path: mix(sky, Colors.white, 0.42),
      kerb: Colors.white,
      road: mix(sky, pal.ink, 0.30),
      dash: mix(sky, Colors.white, 0.75),
      post: mix(sky, pal.ink, 0.42),
    );
  }

  final bool night;
  final Color skyTop, skyLow, sun, cloud, far;
  final List<Color> walls;
  final Color trim, shutter, awning, glass, lit;
  final List<Color> crowns;
  final Color trunk, hedge, path, kerb, road, dash, post;
}

/// One strip of the street. It is cut into lots; each lot is drawn once from its own
/// number, kept as a picture and reused while it is on screen.
final class _Strip {
  _Strip({
    required this.pace,
    required this.lot,
    required this.seed,
    required this.draw,
    this.within = (0, 0),
  });

  /// Share of the scooter's speed this strip moves at. Far things move less.
  final double pace;

  /// Width of one lot, in scooter units.
  final double lot;
  final int seed;
  final void Function(Canvas canvas, math.Random dice) draw;

  /// The part of a lot that has something standing on it.
  final (double, double) within;

  /// Things may stick out of their lot by this much.
  static const _overhang = 30.0;

  final _pictures = <int, ui.Picture>{};

  void paint(Canvas canvas, Rect view, double travel, {List<(double, double)> clear = const []}) {
    final shift = travel * pace;
    final first = ((view.left + shift - _overhang) / lot).floor();
    final last = ((view.right + shift + _overhang) / lot).floor();
    for (var i = first; i <= last; i++) {
      final left = i * lot - shift;
      if (clear.any((gap) => _fills(gap, left))) continue;
      canvas
        ..save()
        ..translate(left, 0)
        ..drawPicture(_pictures[i] ??= _record(i))
        ..restore();
    }
    if (_pictures.length > last - first + 6) {
      _pictures.removeWhere((i, picture) {
        final gone = i < first - 1 || i > last + 1;
        if (gone) picture.dispose();
        return gone;
      });
    }
  }

  /// Whether what stands in the lot at [left] is in the way of a [gap] in the road. A strip
  /// further back slides past that gap, so what counts is where it will be once the gap is
  /// right at the origin. That way nothing comes or goes while the two move.
  bool _fills((double, double) gap, double left) {
    final (from, to) = gap;
    final then = left + (from + to) / 2 * (1 - pace);
    return then + within.$1 < to && then + within.$2 > from;
  }

  ui.Picture _record(int i) {
    // Neighbouring numbers would throw nearly the same dice, so stir them well first.
    var stirred = (i * 374761393 + seed * 668265263) & 0x7fffffff;
    stirred = ((stirred ^ stirred >> 13) * 1274126177) & 0x7fffffff;
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder), math.Random(stirred ^ stirred >> 16));
    return recorder.endRecording();
  }

  void dispose() {
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
  }
}

/// The endless street behind the scooter, in scooter units: the origin is on the road under
/// it, y points down and 100 units are a metre. Shared by every scene with a road.
final class Street {
  Street(this.colors, {int seed = 5}) {
    _far = _Strip(pace: 0.12, lot: 300, seed: seed, draw: _drawFar);
    _town = _Strip(pace: 0.46, lot: 340, seed: seed + 1, draw: _drawTown);
    _trees = _Strip(pace: 0.8, lot: 260, seed: seed + 2, draw: _drawTrees, within: (2, 244));
    _lamps = _Strip(pace: 1, lot: 310, seed: seed + 3, draw: _drawLamp, within: (180, 218));
    _props = _Strip(pace: 1, lot: 155, seed: seed + 4, draw: _drawProp, within: (37, 125));
  }

  final TownColors colors;
  late final _Strip _far, _town, _trees, _lamps, _props;

  /// Where the houses stand.
  static const back = -34.0;
  static const _kerb = -16.0;

  /// The road below the wheels.
  static const depth = 24.0;

  void dispose() {
    for (final strip in [_far, _town, _trees, _lamps, _props]) {
      strip.dispose();
    }
  }

  /// Paints what [view] can see from [travel].
  ///
  /// No tree, lamp post or bench stands in the gaps of [clear], each given by its left and
  /// right end, so that a scene can put a building of its own there. The birds shrink into the
  /// distance as [birds] goes to 0. They fly in the part of [view] that is [sky], which is all of it
  /// if left out, and so do the clouds and the stars. The sun, or the moon, stands at [sun], as a
  /// share of that.
  void paint(
    Canvas canvas,
    Rect view, {
    required double travel,
    required double time,
    List<(double, double)> clear = const [],
    double birds = 1,
    Rect? sky,
    Offset sun = const Offset(0.78, 0.19),
  }) {
    _backdrop(canvas, view);
    _sky(canvas, sky ?? view, travel, time, birds, sun);
    _far.paint(canvas, view, travel);
    _town.paint(canvas, view, travel);
    _road(canvas, view, travel);
    _trees.paint(canvas, view, travel, clear: clear);
    _lamps.paint(canvas, view, travel, clear: clear);
    _props.paint(canvas, view, travel, clear: clear);
    _leaves(canvas, view, travel, time);
  }

  static final _moon = Path.combine(
    PathOperation.difference,
    Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 20)),
    Path()..addOval(Rect.fromCircle(center: const Offset(-8.5, -5), radius: 17)),
  );

  final _air = Paint();
  double? _airFrom;

  void _backdrop(Canvas canvas, Rect view) {
    if (_airFrom != view.top) {
      _airFrom = view.top;
      _air.shader = ui.Gradient.linear(Offset(0, view.top), const Offset(0, back - 20), [
        colors.skyTop,
        colors.skyLow,
      ]);
    }
    canvas.drawRect(view, _air);
  }

  void _sky(Canvas canvas, Rect view, double travel, double time, double birds, Offset sun) {
    final fill = Paint();
    final at = view.topLeft + sun.scale(view.width, view.height);
    if (colors.night) {
      final dice = math.Random(5);
      for (var i = 0; i < 34; i++) {
        final x = view.left + view.width * dice.nextDouble();
        final y = view.top + view.height * 0.55 * dice.nextDouble();
        final glint = 0.5 + 0.5 * math.sin(time * (0.8 + dice.nextDouble()) + i * 2);
        final size = 0.7 + 0.9 * dice.nextDouble();
        if ((Offset(x, y) - at).distance < 26) continue;
        canvas.drawCircle(
          Offset(x, y),
          size,
          fill..color = Colors.white.withValues(alpha: 0.2 + 0.6 * glint),
        );
      }
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..drawPath(_moon, fill..color = colors.sun)
        ..restore();
    } else {
      canvas.drawCircle(at, 22, fill..color = colors.sun);
      if (birds > 0) _birds(canvas, view, time, birds);
    }
    _clouds(canvas, view, travel * 0.05 + time * 2.2);
  }

  void _clouds(Canvas canvas, Rect view, double shift) {
    final fill = Paint()..color = colors.cloud;
    const every = 210.0;
    final first = ((view.left + shift - 80) / every).floor();
    final last = ((view.right + shift + 80) / every).floor();
    for (var i = first; i <= last; i++) {
      final dice = math.Random(i * 7919 & 0xffffff);
      final w = 40 + dice.nextDouble() * 34;
      canvas
        ..save()
        ..translate(
          i * every - shift + dice.nextDouble() * 90,
          view.top + 30 + dice.nextDouble() * math.max(24, view.height * 0.22),
        )
        ..drawRRect(RRect.fromLTRBR(-w / 2, -11, w / 2, 0, const Radius.circular(5.5)), fill)
        ..drawRRect(RRect.fromLTRBR(-w * 0.28, -19, w * 0.2, -3, const Radius.circular(8)), fill)
        ..restore();
    }
  }

  /// Three birds that flap a few times and then glide.
  void _birds(Canvas canvas, Rect view, double time, double size) {
    final line = Paint()
      ..color = colors.post
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7 * size
      ..strokeCap = StrokeCap.round;
    final span = view.width + 260;
    for (final (i, spot) in const [Offset(0, 0), Offset(-19, 9), Offset(-34, -3)].indexed) {
      final x = view.left - 60 + (time * 13 + view.width * 0.3) % span + spot.dx;
      final beat = math.sin(time * 1.1 + i) > -0.2 ? math.sin(time * 11 + i * 1.7) : 0.35;
      final y = view.top + view.height * 0.3 + spot.dy + math.sin(time * 0.9 + i) * 3;
      canvas.drawPath(
        Path()
          ..moveTo(x - 7 * size, y - 4 * beat * size)
          ..quadraticBezierTo(x - 3 * size, y - 2.6 * size, x, y)
          ..quadraticBezierTo(x + 3 * size, y - 2.6 * size, x + 7 * size, y - 4 * beat * size),
        line,
      );
    }
  }

  void _leaves(Canvas canvas, Rect view, double travel, double time) {
    final fill = Paint();
    final span = view.width + 60;
    for (var i = 0; i < 5; i++) {
      final life = (time / (9 + i * 1.3) + i * 0.37) % 1;
      final y = -150 + 142 * life + math.sin(time * 1.4 + i * 2) * 6;
      final x = view.left - 30 + (i * 173.0 - time * 14 - travel * 1.12) % span;
      final size = math.min(1.0, math.min(life, 1 - life) * 9);
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(time * (1.1 + i * 0.23) + i)
        ..scale(size)
        ..drawPath(_leaf, fill..color = colors.crowns[i % colors.crowns.length])
        ..restore();
    }
  }

  static final _leaf = Path()
    ..moveTo(-5, 0)
    ..quadraticBezierTo(0, -4.6, 5, 0)
    ..quadraticBezierTo(0, 4.6, -5, 0)
    ..close();

  void _road(Canvas canvas, Rect view, double travel) {
    final fill = Paint();
    canvas
      ..drawRect(Rect.fromLTRB(view.left, back, view.right, _kerb), fill..color = colors.path)
      ..drawRect(
        Rect.fromLTRB(view.left, _kerb, view.right, view.bottom),
        fill..color = colors.road,
      )
      ..drawRect(
        Rect.fromLTRB(view.left, _kerb, view.right, _kerb + 3.4),
        fill..color = colors.kerb,
      );
    const every = 74.0;
    final first = ((view.left + travel) / every).floor() * every - travel;
    fill.color = colors.dash;
    for (var x = first; x < view.right; x += every) {
      canvas.drawRRect(_pill(x, 11, x + 34, 14.6), fill);
    }
  }

  static RRect _top(double l, double t, double r, double b, double radius) =>
      RRect.fromLTRBAndCorners(
        l,
        t,
        r,
        b,
        topLeft: Radius.circular(radius),
        topRight: Radius.circular(radius),
      );

  static RRect _pill(double l, double t, double r, double b) =>
      RRect.fromLTRBR(l, t, r, b, Radius.circular(math.min(r - l, b - t) / 2));

  void _drawFar(Canvas canvas, math.Random dice) {
    final fill = Paint()..color = colors.far;
    var x = -6.0;
    while (x < 296) {
      final w = 26 + dice.nextDouble() * 30, h = 50 + dice.nextDouble() * 78;
      canvas.drawRRect(_top(x, back - h, x + w, back + 2, dice.nextInt(3) == 0 ? w / 2 : 5), fill);
      x += w + (dice.nextInt(3) == 0 ? 8 + dice.nextDouble() * 16 : -2);
    }
  }

  void _drawTown(Canvas canvas, math.Random dice) {
    // Never the same front twice in a row, so the street does not look stamped.
    var x = dice.nextDouble() * 12;
    var last = -1;
    while (true) {
      var kind = dice.nextInt(7);
      if (kind == last) kind = (kind + 1 + dice.nextInt(5)) % 7;
      last = kind;
      final w = switch (kind) {
        0 || 1 => 78 + dice.nextDouble() * 20,
        2 => 60 + dice.nextDouble() * 12,
        3 => 52 + dice.nextDouble() * 16,
        4 => 48 + dice.nextDouble() * 8,
        5 => 50 + dice.nextDouble() * 6,
        _ => 56 + dice.nextDouble() * 26,
      };
      if (x + w > 340) break;
      canvas
        ..save()
        ..translate(x, back);
      switch (kind) {
        case 0 || 1:
          _shop(canvas, dice, w);
        case 2:
          _cottage(canvas, dice, w);
        case 3:
          _flats(canvas, dice, w);
        case 4:
          _arch(canvas, dice, w);
        case 5:
          _stall(canvas, dice, w);
        case _:
          _garden(canvas, dice, w);
      }
      canvas.restore();
      x += w + 5 + dice.nextDouble() * 14;
    }
    final fill = Paint()..color = colors.hedge;
    canvas.drawRect(const Rect.fromLTRB(-20, back - 5, 360, back + 1), fill);
    for (var x = dice.nextDouble() * 40; x < 330; x += 26 + dice.nextDouble() * 60) {
      final w = 14 + dice.nextDouble() * 16;
      canvas.drawRRect(_top(x, back - 10 - dice.nextDouble() * 4, x + w, back, w / 2), fill);
    }
  }

  static final _shade = Paint()..color = Colors.black.withValues(alpha: 0.07);

  Color _window(math.Random dice) {
    // Thrown by day as well, so that it is the same town at night.
    final home = dice.nextDouble() < 0.7;
    return colors.night && home ? colors.lit : colors.glass;
  }

  Color _wall(math.Random dice) => colors.walls[dice.nextInt(colors.walls.length)];

  void _door(Canvas canvas, double x, double w, double h) {
    final fill = Paint()..color = colors.shutter;
    canvas
      ..drawRRect(_top(x, -h, x + w, 0, w / 2), fill)
      ..drawRRect(
        _top(x + 3.4, -h + 3.4, x + w - 3.4, -h * 0.55, w / 2 - 3.4),
        fill..color = colors.glass,
      )
      ..drawCircle(Offset(x + w - 3.4, -h * 0.38), 1.1, fill..color = colors.walls.first);
  }

  /// A row of half capsules, two colours in turn.
  void _awning(Canvas canvas, double l, double r, double top, double drop, Color color) {
    final fill = Paint();
    final n = ((r - l) / 10.5).round() | 1;
    final step = (r - l) / n;
    canvas.drawRect(Rect.fromLTRB(l + 3, top + drop - 3, r - 3, top + drop + 3), _shade);
    for (var i = 0; i < n; i++) {
      final x = l + i * step;
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          x,
          top,
          x + step + 0.3,
          top + drop,
          topLeft: Radius.circular(i == 0 ? 3 : 0),
          topRight: Radius.circular(i == n - 1 ? 3 : 0),
          bottomLeft: Radius.circular(step / 2),
          bottomRight: Radius.circular(step / 2),
        ),
        fill..color = i.isEven ? color : colors.walls.first,
      );
    }
  }

  void _shop(Canvas canvas, math.Random dice, double w) {
    final fill = Paint();
    final h = 68 + dice.nextDouble() * 12;
    final left = dice.nextBool();
    const doorW = 15.0;
    final doorX = left ? 8.0 : w - 8 - doorW;
    final winL = left ? doorX + doorW + 6 : 8.0, winR = left ? w - 8 : doorX - 6;
    canvas
      ..drawRRect(_top(0, -h, w, 0, 6), fill..color = _wall(dice))
      ..drawRRect(_pill(-2.5, -h - 4, w + 2.5, -h + 3), fill..color = colors.trim);
    _door(canvas, doorX, doorW, 33);
    canvas.drawRRect(
      RRect.fromLTRBR(winL, -38, winR, -10, const Radius.circular(3)),
      fill..color = _window(dice),
    );
    // Things on display.
    for (var x = winL + 5; x < winR - 9; x += 10 + dice.nextDouble() * 3) {
      final tall = 6 + dice.nextDouble() * 9;
      final color = [colors.walls.first, colors.trim, colors.crowns.last][dice.nextInt(3)];
      canvas.drawRRect(
        dice.nextBool()
            ? _pill(x, -10 - tall, x + 6, -10)
            : RRect.fromLTRBR(x, -10 - tall * 0.8, x + 7, -10, const Radius.circular(1.6)),
        fill..color = color,
      );
    }
    _awning(canvas, -3, w + 3, -h + 20, 17, dice.nextBool() ? colors.awning : colors.shutter);
    final cx = w / 2, cy = -h + 11.5;
    canvas.drawRRect(_pill(cx - 19, cy - 5.5, cx + 19, cy + 5.5), fill..color = colors.trim);
    _sign(canvas, dice.nextInt(4), Offset(cx, cy));
  }

  /// What the shop sells, in a few plain shapes.
  void _sign(Canvas canvas, int kind, Offset at) {
    final fill = Paint()..color = colors.walls.first;
    final Offset(:dx, :dy) = at;
    switch (kind) {
      case 0: // The pharmacy.
        canvas
          ..drawRRect(_pill(dx - 1.3, dy - 4, dx + 1.3, dy + 4), fill)
          ..drawRRect(_pill(dx - 4, dy - 1.3, dx + 4, dy + 1.3), fill);
      case 1: // Flowers.
        for (var i = 0; i < 5; i++) {
          canvas.drawCircle(at + Offset.fromDirection(i * math.pi * 0.4 - 1.57, 2.5), 1.7, fill);
        }
      case 2: // Bread.
        canvas.drawRRect(_top(dx - 5, dy - 3.2, dx + 5, dy + 3, 3.2), fill);
      case _: // Only a name.
        canvas
          ..drawRRect(_pill(dx - 11, dy - 1.4, dx + 3, dy + 1.4), fill)
          ..drawRRect(_pill(dx + 6, dy - 1.4, dx + 11, dy + 1.4), fill);
    }
  }

  void _cottage(Canvas canvas, math.Random dice, double w) {
    final fill = Paint();
    final h = 46 + dice.nextDouble() * 12;
    final roof = Path()
      ..moveTo(-3, -h)
      ..lineTo(w / 2, -h - 25)
      ..lineTo(w + 3, -h)
      ..close();
    canvas
      ..drawRRect(
        RRect.fromLTRBR(w * 0.70, -h - 27, w * 0.70 + 8, -h - 4, const Radius.circular(2)),
        fill..color = colors.trim,
      )
      ..drawRect(Rect.fromLTRB(0, -h - 1, w, 0), fill..color = _wall(dice))
      ..drawRect(Rect.fromLTRB(0, -h, w, -h + 6), _shade)
      ..drawPath(roof, fill..color = colors.shutter)
      ..drawPath(
        roof,
        Paint()
          ..color = colors.shutter
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 5,
      )
      ..drawCircle(Offset(w / 2, -h - 8), 4.6, fill..color = _window(dice));
    _door(canvas, w / 2 - 7.5, 15, 33);
    for (final x in [6.5, w - 6.5 - 12]) {
      canvas
        ..drawRRect(
          RRect.fromLTRBR(x, -34, x + 12, -19, const Radius.circular(3)),
          fill..color = _window(dice),
        )
        ..drawRRect(_pill(x - 1.5, -19.5, x + 13.5, -15.5), fill..color = colors.trim);
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(
          Offset(x + 2 + i * 4, -20.4),
          2.1,
          fill..color = colors.crowns[2 - i % 2],
        );
      }
    }
  }

  void _flats(Canvas canvas, math.Random dice, double w) {
    final fill = Paint();
    final floors = 3 + dice.nextInt(2);
    final h = 28.0 + floors * 23;
    final columns = w > 60 ? 3 : 2;
    final step = w / columns;
    canvas
      // The water tank on the roof.
      ..drawRRect(
        RRect.fromLTRBR(w * 0.58, -h - 12, w * 0.58 + 15, -h + 3, const Radius.circular(4)),
        fill..color = colors.trim,
      )
      ..drawRRect(_top(0, -h, w, 0, 8), fill..color = _wall(dice));
    _door(canvas, w / 2 - 7, 14, 23);
    for (var f = 0; f < floors; f++) {
      final y = -h + 9 + f * 23;
      for (var c = 0; c < columns; c++) {
        final x = step * (c + 0.5);
        canvas.drawRRect(_top(x - 5, y, x + 5, y + 14, 5), fill..color = _window(dice));
        if (dice.nextInt(4) == 0) {
          canvas
            ..drawRRect(_top(x - 5, y + 7, x + 5, y + 14, 4), fill..color = colors.crowns[1])
            ..drawRRect(_pill(x - 7.5, y + 11, x + 7.5, y + 15), fill..color = colors.trim);
        }
      }
      if (f == floors - 1) continue;
      canvas.drawRect(Rect.fromLTRB(0, y + 17.5, w, y + 19), _shade);
    }
  }

  /// Half one colour, half the other, round on top: a capsule with people in it.
  void _arch(Canvas canvas, math.Random dice, double w) {
    final fill = Paint();
    final h = 90 + dice.nextDouble() * 22, seam = -h * 0.5;
    canvas
      ..drawRRect(_top(0, -h, w, 0, w / 2), fill..color = colors.walls[1])
      ..drawRect(Rect.fromLTRB(0, seam, w, 0), fill..color = colors.walls[2])
      ..drawRect(Rect.fromLTRB(0, seam, w, seam + 3), _shade);
    for (final x in [w * 0.31, w * 0.69]) {
      canvas.drawRRect(_top(x - 5, seam - 20, x + 5, seam - 6, 5), fill..color = _window(dice));
    }
    canvas.drawCircle(Offset(w / 2, -h + 14), 4.4, fill..color = _window(dice));
    _door(canvas, w / 2 - 8, 16, 33);
  }

  /// A tea stall: a canopy on two poles over a counter.
  void _stall(Canvas canvas, math.Random dice, double w) {
    final fill = Paint();
    const h = 52.0;
    canvas
      ..drawRect(Rect.fromLTRB(4, -h, 7, 0), fill..color = colors.trunk)
      ..drawRect(Rect.fromLTRB(w - 7, -h, w - 4, 0), fill)
      ..drawRect(Rect.fromLTRB(7, -h + 8, w - 7, -20), fill..color = _window(dice));
    for (var i = 0; i < 3; i++) {
      final x = 13 + i * 9.0;
      canvas.drawRRect(
        _pill(x, -32 + i % 2 * 3, x + 6.4, -18),
        fill..color = [colors.walls.first, colors.trim, colors.crowns.last][i],
      );
    }
    canvas
      ..drawRRect(
        RRect.fromLTRBR(1, -21, w - 1, 0, const Radius.circular(3)),
        fill..color = colors.walls[2],
      )
      ..drawRRect(_pill(-1, -23, w + 1, -18), fill..color = colors.trim);
    _awning(canvas, -5, w + 5, -h - 4, 18, dice.nextBool() ? colors.awning : colors.shutter);
  }

  void _garden(Canvas canvas, math.Random dice, double w) {
    _tree(canvas, dice, w * 0.32, 0.9);
    if (w > 66) _tree(canvas, dice, w * 0.78, 0.7);
    final fence = Paint()..color = colors.night ? colors.trim : colors.walls.first;
    for (var x = 2.0; x < w - 3; x += 7.5) {
      canvas.drawRRect(_top(x, -16, x + 3.6, 0, 1.8), fence);
    }
    canvas.drawRect(Rect.fromLTRB(0, -11.5, w, -9), fence);
  }

  void _drawTrees(Canvas canvas, math.Random dice) {
    canvas.translate(0, back + 5);
    for (var i = 0, count = dice.nextInt(3); i < count; i++) {
      _tree(canvas, dice, 30 + i * 116 + dice.nextDouble() * 70, 1);
    }
  }

  void _tree(Canvas canvas, math.Random dice, double x, double scale) {
    final fill = Paint();
    final crown = colors.crowns[dice.nextInt(colors.crowns.length)];
    final (w, h) = switch (dice.nextInt(3)) {
      0 => (38.0 + dice.nextDouble() * 8, 40.0 + dice.nextDouble() * 6),
      1 => (30.0 + dice.nextDouble() * 5, 60.0 + dice.nextDouble() * 12),
      _ => (48.0 + dice.nextDouble() * 8, 33.0 + dice.nextDouble() * 5),
    };
    final top = -30 - h;
    canvas
      ..save()
      ..translate(x, 0)
      ..scale(scale)
      ..drawRRect(_pill(-2.4, -46, 2.4, 1), fill..color = colors.trunk)
      ..drawRRect(
        _pill(-w / 2, top, w / 2, top + h),
        fill..color = Color.lerp(crown, Colors.black, 0.09)!,
      )
      ..drawRRect(_pill(-w / 2, top, w / 2 - 4, top + h - 5), fill..color = crown)
      ..restore();
  }

  /// The first post stands clear of a scooter that has not left yet.
  void _drawLamp(Canvas canvas, math.Random dice) => _lamp(canvas..translate(0, -21), 185);

  void _drawProp(Canvas canvas, math.Random dice) {
    canvas.translate(62 + dice.nextDouble() * 38, -21);
    switch (dice.nextInt(7)) {
      case 0 || 1:
        _planter(canvas, dice);
      case 2:
        _letterbox(canvas);
      case 3:
        _bench(canvas);
    }
  }

  void _lamp(Canvas canvas, double x) {
    const top = -146.0;
    final fill = Paint()..color = colors.post;
    if (colors.night) {
      canvas.drawPath(
        Path()
          ..moveTo(x + 13, top + 4)
          ..lineTo(x + 31, top + 4)
          ..lineTo(x + 64, 2)
          ..lineTo(x - 20, 2)
          ..close(),
        Paint()..color = colors.lit.withValues(alpha: 0.09),
      );
    }
    canvas
      ..drawPath(
        Path()
          ..moveTo(x, 0)
          ..lineTo(x, top + 13)
          ..quadraticBezierTo(x, top, x + 13, top)
          ..lineTo(x + 18, top),
        Paint()
          ..color = colors.post
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      )
      ..drawRRect(_top(x - 4.5, -9, x + 4.5, 1, 3), fill)
      ..drawRRect(
        _pill(x + 11, top - 2.5, x + 33, top + 4.5),
        fill..color = colors.night ? colors.lit : colors.post,
      );
  }

  void _planter(Canvas canvas, math.Random dice) {
    final fill = Paint();
    final crown = colors.crowns[dice.nextInt(colors.crowns.length)];
    canvas
      ..drawRRect(_pill(-15, -32, 15, -8), fill..color = crown)
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          -12,
          -14,
          12,
          1,
          bottomLeft: const Radius.circular(6),
          bottomRight: const Radius.circular(6),
        ),
        fill..color = colors.shutter,
      )
      ..drawRRect(_pill(-14, -16, 14, -11), fill..color = colors.trim);
  }

  void _letterbox(Canvas canvas) {
    final fill = Paint();
    canvas
      ..drawRect(Rect.fromLTRB(-2, -14, 2, 1), fill..color = colors.post)
      ..drawRRect(_pill(-9, -48, 9, -8), fill..color = colors.shutter)
      ..drawRRect(_top(-9, -48, 9, -28, 9), fill..color = colors.awning)
      ..drawRRect(_pill(-5, -36, 5, -33), fill..color = colors.post);
  }

  void _bench(Canvas canvas) {
    final fill = Paint()..color = colors.post;
    canvas
      ..drawRect(Rect.fromLTRB(-17, -14, -14, 1), fill)
      ..drawRect(Rect.fromLTRB(14, -14, 17, 1), fill)
      ..drawRRect(_pill(-23, -30, 23, -24), fill..color = colors.trim)
      ..drawRRect(_pill(-25, -16, 25, -11), fill..color = colors.shutter);
  }
}

/// A value pulled towards a target by a spring, stepped by hand so that several of them can
/// push each other.
final class _Spring {
  _Spring(this.value, {required this.speed, required this.damping});

  double value;
  double velocity = 0;

  /// Radians a second. Higher is stiffer.
  final double speed;

  /// 1 settles without overshoot, less than that swings.
  final double damping;

  void step(double target, double dt) {
    velocity += (speed * speed * (target - value) - 2 * damping * speed * velocity) * dt;
    value += velocity * dt;
  }

  void rest(double at) {
    value = at;
    velocity = 0;
  }
}

/// The feel of the ride. The speed eases to what is asked for, and everything else follows
/// from it: pulling away lifts the nose, braking dips it, and once the wheels are still the
/// scooter rocks back onto its stand.
final class Ride {
  Ride(double speed, {bool rider = true})
    : _pace = _Spring(speed, speed: 4, damping: 1),
      _stand = _Spring(speed == 0 ? 1 : 0, speed: 13, damping: 0.42),
      _hop = rider ? 0 : 1;

  final _Spring _pace, _stand;
  final _lean = _Spring(0, speed: 11, damping: 0.36);
  final _squash = _Spring(0, speed: 15, damping: 0.3);
  double _hop;
  double _now = 0;
  double _nextBump = 260;

  /// Scooter units covered so far.
  double travel = 0;

  /// Units a second at speed 1.
  static const _cruise = 150.0;

  /// Units for each metre of a measured distance. At 30 km/h it looks the same as speed 1.
  static const _metre = 18.0;

  /// Where the street was when the measured distance was 0.
  double? _origin;

  void advance(double now, {required double speed, bool rider = true, double? distance}) {
    // After a pause, such as a hidden page, carry on instead of catching up.
    var left = math.min(now - _now, 0.06);
    _now = now;
    while (left > 0.0001) {
      final dt = math.min(left, 1 / 240);
      left -= dt;
      _step(dt, speed, rider, distance);
    }
  }

  void _step(double dt, double speed, bool rider, double? distance) {
    // The stand has to be up before it can go, and it only comes down once it has stopped.
    final ready = _stand.value < 0.35;
    if (distance == null || !ready) {
      _origin = null;
      _pace.step(ready ? speed : 0, dt);
      if (speed == 0 && _pace.value.abs() < 0.004) _pace.rest(0);
    } else {
      _follow(distance * _metre, dt);
    }
    travel += _pace.value * _cruise * dt;

    _stand.step(speed == 0 && _pace.value < 0.05 ? 1 : 0, dt);
    if (_stand.value < 0) {
      // The front wheel is back on the road, so the suspension takes the rest of the fall.
      _lean.velocity -= _stand.velocity * 0.7;
      _squash.velocity -= _stand.velocity * 0.6;
      _stand.rest(0);
    }

    _lean.step((-_pace.velocity * 0.75).clamp(-1.3, 1.3), dt);
    if (travel > _nextBump) {
      _squash.velocity += 3.4 * _pace.value.clamp(0, 1.4);
      _nextBump = travel + 210 + (travel * 7.3) % 260;
    }
    _squash.step(0, dt);

    if (rider && _hop > 0) {
      _hop = math.max(0, _hop - dt / 0.34);
      if (_hop == 0) _squash.velocity += 13;
    } else if (!rider && _hop < 1) {
      if (_hop == 0) _squash.velocity += 8;
      _hop = math.min(1, _hop + dt / 0.3);
    }
  }

  /// Keeps up with a distance that is measured elsewhere, smoothing over the time between two
  /// readings: a spring that never overshoots pulls the scooter there. The street has no end, so
  /// after a long gap it only moves on by a little.
  void _follow(double at, double dt) {
    const pull = 2.2, most = 900.0;
    var gap = at + (_origin ??= travel - at) - travel;
    if (gap.abs() > most) {
      gap = most * gap.sign;
      _origin = travel + gap - at;
    }
    _pace
      ..velocity = pull * pull * gap / _cruise - 2 * pull * _pace.value
      ..value += _pace.velocity * dt;
  }

  /// Jumps to where it would end up, for when less movement is asked for.
  void settle({required double speed, bool rider = true, double? distance}) {
    _pace.rest(speed);
    _stand.rest(speed == 0 ? 1 : 0);
    _lean.rest(0);
    _squash.rest(0);
    _hop = rider ? 0 : 1;
    _origin = null;
    if (distance != null) travel = distance * _metre;
  }

  /// How it is held. [ahead] is how far the scooter has moved across the picture by itself, which
  /// turns the wheels as well.
  ScooterPose pose(double time, {double ahead = 0}) {
    final going = _pace.value.clamp(0.0, 1.2);
    final idle = 1 - going.clamp(0.0, 1.0);
    return ScooterPose(
      wheels: (travel + ahead) / ScooterPainter.wheelRadius,
      lean: _lean.value,
      squash:
          _squash.value +
          math.sin(travel * 0.05) * 0.10 * going +
          math.sin(time * 1.9) * 0.05 * idle,
      stand: _stand.value,
      foot: _stand.value.clamp(0, 1),
      wind: going.clamp(0, 1),
      time: time,
      hop: _hop * _hop,
    );
  }
}

/// A scooter riding through town. The scooter stays put and the street goes by, in daylight
/// in the light theme and at night in the dark one, in the colours of the role on screen.
///
/// Set [speed] and the rest follows: it pulls away, brakes, and at 0 rocks back onto its stand
/// with a foot on the ground. Use it on the rider's home screen, above an order that is on its
/// way, and wherever else something is moving.
///
/// ```dart
/// RideScene(speed: online ? 1 : 0, rider: online)
/// RideScene(height: 180, speed: 1, distance: metresRidden, label: 'Your order is on its way')
/// ```
class RideScene extends StatefulWidget {
  const RideScene({
    super.key,
    this.height = 240,
    required this.speed,
    this.rider = true,
    this.light,
    this.distance,
    this.foreground,
    this.label,
  });

  /// Anything from about 110. The picture fits the height and fills the width.
  final double height;

  /// 0 is parked, 1 a calm ride through town and 2 in a hurry. Changes ease in.
  final double speed;

  /// Whether somebody is on it. They hop on and off.
  final bool rider;

  /// The headlight. Left out, it is on while riding at night.
  final bool? light;

  /// Metres covered so far, for a ride whose progress is known. The street then moves on by
  /// this much, smoothly, however far apart the readings are. A [speed] of 0 still parks it.
  final double? distance;

  /// Drawn over the street, such as an address or the minutes left.
  final Widget? foreground;

  /// What a screen reader says. Leave it out when the words beside the picture say it already.
  final String? label;

  @override
  State<RideScene> createState() => _RideSceneState();
}

class _RideSceneState extends State<RideScene> {
  late final _ride = Ride(widget.speed, rider: widget.rider);
  Street? _street;
  Pal? _pal;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pal = context.pal;
    if (pal != _pal) {
      _pal = pal;
      _street?.dispose();
      _street = Street(TownColors.of(pal));
    }
  }

  @override
  void dispose() {
    _street?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = ScooterLook.of(context.pal);
    final light = widget.light ?? (context.pal.isDark && widget.speed > 0);
    final still = Motion.reduced(context);
    return Pictured(
      label: widget.label,
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: ClipRect(
          child: Ambient(
            builder: (context, seconds, child) {
              final RideScene(:speed, :rider, :distance) = widget;
              still
                  ? _ride.settle(speed: speed, rider: rider, distance: distance)
                  : _ride.advance(seconds, speed: speed, rider: rider, distance: distance);
              return CustomPaint(
                painter: _RidePainter(
                  street: _street!,
                  look: look,
                  pose: _ride.pose(seconds),
                  seconds: seconds,
                  travel: _ride.travel,
                  light: light,
                ),
                child: child,
              );
            },
            child: widget.foreground,
          ),
        ),
      ),
    );
  }
}

class _RidePainter extends CustomPainter {
  const _RidePainter({
    required this.street,
    required this.look,
    required this.pose,
    required this.seconds,
    required this.travel,
    required this.light,
  });

  final Street street;
  final ScooterLook look;
  final ScooterPose pose;
  final double seconds, travel;
  final bool light;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.height / 240, size.width / 300);
    final cx = size.width * 0.42;
    final ground = size.height - Street.depth * s;
    canvas
      ..save()
      ..translate(cx, ground)
      ..scale(s);
    final view = Rect.fromLTRB(-cx / s, -ground / s, (size.width - cx) / s, Street.depth);
    street.paint(canvas, view, travel: travel, time: seconds);
    ScooterPainter(look: look, light: light, pose: pose).draw(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RidePainter old) =>
      street != old.street ||
      look != old.look ||
      pose != old.pose ||
      seconds != old.seconds ||
      travel != old.travel ||
      light != old.light;
}
