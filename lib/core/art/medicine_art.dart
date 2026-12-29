// Pictures of medicine packs. [Lit] is the brush. Each kind of pack has a painter of its own,
// [MedicineArt] picks the right one for a product, and [MedicineTile] puts it on a shelf together
// with the marks that a shopper has to see.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../theme/app_theme.dart';
import '../widgets/capsule.dart';
import '../widgets/motion.dart';

/// Draws flat, solid shapes under one light, the way [CapsulePainter] lights the logo: a
/// soft darker underside and one bright line near the top left.
///
/// Every piece of shop artwork is drawn through this in a 100 by 100 box, so they all look
/// as if they stand on the same shelf.
final class Lit {
  Lit(this._canvas, {this.detail = 1, this._stills});

  static const paper = Color(0xFFFFFFFF);
  static const foil = Color(0xFFD3DDDA);

  /// Nearly black. For print and dark parts, and to darken other colours.
  static const night = Color(0xFF1F302A);

  /// The display of a thermometer or a meter.
  static const screen = Color(0xFFD6E8DC);
  static const glass = Color(0x73BFD3D6);

  /// [color] for a picture that stands straight on a card, with no well behind it. White
  /// would vanish there in light, and black in dark, so paints that close to the card are
  /// moved a little away from it.
  static Color onCard(Color color, Brightness brightness) {
    final light = color.computeLuminance();
    return switch (brightness) {
      Brightness.light when light > 0.72 => Color.lerp(color, night, (light - 0.72) * 0.5)!,
      Brightness.dark when light < 0.05 => Color.lerp(color, paper, (0.05 - light) * 5)!,
      _ => color,
    };
  }

  /// How much small print to show, from 0 on a thumbnail to 1 at full size. It fades in
  /// rather than switching on, so a picture that grows gains detail smoothly.
  final double detail;

  /// For what has no method here. Ask for it each time: [still] and [repeat] draw on another one.
  Canvas get canvas => _canvas;
  Canvas _canvas;
  final Map<String, ui.Picture>? _stills;
  double _turn = 0;

  /// A closed shape through [corners], each `(x, y, radius)`.
  static Path soft(List<(double, double, double)> corners) {
    final path = Path();
    final n = corners.length;
    for (var i = 0; i < n; i++) {
      final (x, y, r) = corners[i];
      final (px, py, _) = corners[(i + n - 1) % n];
      final (nx, ny, _) = corners[(i + 1) % n];
      final at = Offset(x, y);
      final back = Offset(px, py) - at, on = Offset(nx, ny) - at;
      final u = back / back.distance, v = on / on.distance;
      final half = math.acos((u.dx * v.dx + u.dy * v.dy).clamp(-1.0, 1.0)) / 2;
      final reach = math.min(r / math.tan(half), math.min(back.distance, on.distance) / 2);
      final from = at + u * reach, to = at + v * reach;
      i == 0 ? path.moveTo(from.dx, from.dy) : path.lineTo(from.dx, from.dy);
      path.conicTo(x, y, to.dx, to.dy, math.sin(half));
    }
    return path..close();
  }

  static Path disc(Offset at, double r) => Path()..addOval(Rect.fromCircle(center: at, radius: r));

  static Path block(Rect box, [double r = 0]) =>
      Path()..addRRect(RRect.fromRectAndRadius(box, Radius.circular(r)));

  static Path pill(Rect box) => block(box, box.shortestSide / 2);

  /// A plus of two crossed capsules, reaching [r] from its middle.
  static Path plus(Offset at, double r, double thick) => Path.combine(
    PathOperation.union,
    pill(Rect.fromCenter(center: at, width: r * 2, height: thick)),
    pill(Rect.fromCenter(center: at, width: thick, height: r * 2)),
  );

  static Path heart(Offset at, double r) =>
      (Path()
            ..moveTo(0, r * 1.05)
            ..cubicTo(-r * 1.7, -r * 0.1, -r * 1.1, -r * 1.3, 0, -r * 0.45)
            ..cubicTo(r * 1.1, -r * 1.3, r * 1.7, -r * 0.1, 0, r * 1.05)
            ..close())
          .shift(at);

  /// [shape] with a [hole] through it, which has to lie wholly inside.
  static Path pierced(Path shape, Path hole) => Path()
    ..fillType = PathFillType.evenOdd
    ..addPath(shape, Offset.zero)
    ..addPath(hole, Offset.zero);

  /// [length] towards the light, as seen from the current, possibly turned, frame.
  Offset toLight(double length) => Offset.fromDirection(-math.pi * 3 / 4 - _turn, length);

  /// Draws in a frame moved to [at] and turned by [angle]. The light stays where it is.
  void turned(Offset at, double angle, VoidCallback draw, {double scale = 1}) {
    _canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle)
      ..scale(scale);
    _turn += angle;
    draw();
    _turn -= angle;
    _canvas.restore();
  }

  /// Records [draw] the first time and replays it after that. For the parts of a living
  /// picture that never move, so only the moving parts cost anything per frame.
  void still(String name, VoidCallback draw) {
    final stills = _stills;
    if (stills == null) return draw();
    _canvas.drawPicture(stills[name] ??= _record(draw));
  }

  /// Draws the same thing at each of [places] for the price of working it out once.
  void repeat(Iterable<Offset> places, VoidCallback draw) {
    final picture = _record(draw);
    for (final at in places) {
      _canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..drawPicture(picture)
        ..restore();
    }
    picture.dispose();
  }

  ui.Picture _record(VoidCallback draw) {
    final live = _canvas;
    final recorder = ui.PictureRecorder();
    _canvas = Canvas(recorder);
    draw();
    _canvas = live;
    return recorder.endRecording();
  }

  void fill(Path shape, Color color) => _canvas.drawPath(shape, Paint()..color = color);

  /// Draws only where [shape] is.
  void inside(Path shape, VoidCallback draw) {
    _canvas
      ..save()
      ..clipPath(shape);
    draw();
    _canvas.restore();
  }

  /// A solid object: its colour, and an underside [depth] thick.
  void solid(Path shape, Color color, {double depth = 4, double shade = 0.1}) {
    fill(shape, color);
    under(shape, depth, shade);
  }

  /// Fills [shape] with [base], if it has one, and wraps [bands] around it.
  void banded(Path shape, Color? base, List<(Rect, Color)> bands) => inside(shape, () {
    final layers = [if (base != null) (shape.getBounds().inflate(1), base), ...bands];
    for (final (i, (box, color)) in layers.indexed) {
      _canvas.save();
      // Left out under what comes on top, so it never shows as a thin rim along the edge.
      for (final (above, _) in layers.skip(i + 1)) {
        _canvas.clipRect(above.deflate(0.3), clipOp: ui.ClipOp.difference);
      }
      _canvas
        ..drawRect(box, Paint()..color = color)
        ..restore();
    }
  });

  /// Darkens the edge of [shape] that faces away from the light.
  void under(Path shape, double depth, [double shade = 0.1]) =>
      edge(shape, depth, Colors.black.withValues(alpha: shade));

  /// Paints the edge of [shape] that faces away from the light, [depth] wide. When [depth]
  /// is below zero it is the edge that faces the light, as inside a hole.
  void edge(Path shape, double depth, Color color) => inside(shape, () {
    // Not Path.combine: at a few angles it returns the edge on both sides.
    final rest = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(shape.getBounds().inflate(depth.abs() + 1))
      ..addPath(shape, toLight(depth));
    fill(rest, color);
  });

  void line(Offset from, Offset to, double width, Color color) => _canvas.drawLine(
    from,
    to,
    Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round,
  );

  void stroke(Path path, double width, Color color) => _canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );

  /// The bright line along a lit edge.
  void gloss(Offset from, Offset to, double width, [double alpha = 0.42]) =>
      line(from, to, width, Colors.white.withValues(alpha: alpha));

  /// The bright line on something round, on the side facing the light.
  void glint(Offset at, double r, double width, [double alpha = 0.42, double sweep = 1.3]) =>
      _canvas.drawArc(
        Rect.fromCircle(center: at, radius: r),
        toLight(1).direction - sweep / 2,
        sweep,
        false,
        Paint()
          ..color = Colors.white.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );

  /// A darker line pressed into a surface: ribs on a cap, ridges on a seal.
  void groove(Offset from, Offset to, double width, [double alpha = 0.12]) {
    if (detail > 0) line(from, to, width, Colors.black.withValues(alpha: alpha * detail));
  }

  /// Two-tone capsule, [thick] across, drawn exactly like the logo.
  void capsule(
    Offset at,
    double thick,
    Color a,
    Color b, {
    double angle = -math.pi / 4,
    double aspect = 2.3,
    double split = 0,
    bool gloss = true,
  }) {
    // The logo is lit along its own top edge. Turned past the light, it is drawn the other
    // way round so that edge faces the light again.
    final lit = math.cos(angle + _turn + math.pi / 4) >= 0;
    final reach = aspect * (1 + split * 0.42) - 1;
    final across = math.max(math.cos(angle).abs(), math.sin(angle).abs());
    final side = thick * (reach * across + 1);
    _canvas
      ..save()
      ..translate(at.dx - side / 2, at.dy - side / 2);
    CapsulePainter(
      a: lit ? a : b,
      b: lit ? b : a,
      split: split,
      grains: split,
      angle: lit ? angle : angle + math.pi,
      aspect: aspect,
      gloss: gloss,
    ).paint(_canvas, Size.square(side));
    _canvas.restore();
  }

  /// A tablet with its rim and score line. Round, or [long] times as long as it is wide.
  /// [mark] turns the score on a round one.
  void tablet(Offset at, double r, Color color, {double mark = -0.5, double long = 1}) {
    Path shape(Offset at, double r) =>
        pill(Rect.fromCenter(center: at, width: r * 2 * long, height: r * 2));
    fill(shape(at - toLight(r * 0.2), r), Color.alphaBlend(const Color(0x2E000000), color));
    fill(shape(at, r), color);
    under(shape(at, r * 0.82), r * 0.12, 0.08);
    final along = Offset.fromDirection(long > 1 ? math.pi / 2 : mark, r * 0.52);
    line(at - along, at + along, r * 0.14, Colors.black.withValues(alpha: 0.12));
    if (long > 1) {
      final left = at.dx - r * long;
      gloss(Offset(left + r * 0.8, at.dy - r * 0.6), Offset(at.dx, at.dy - r * 0.6), r * 0.17, 0.8);
    } else {
      glint(at, r * 0.72, r * 0.15, 0.8);
    }
  }

  /// Bars where words would be. Real names never appear on a pack.
  void words(Offset at, List<double> widths, double height, Color color, {bool centred = false}) {
    if (detail <= 0) return;
    final ink = color.withValues(alpha: color.a * detail);
    for (final (i, w) in widths.indexed) {
      final left = centred ? at.dx - w / 2 : at.dx;
      fill(pill(Rect.fromLTWH(left, at.dy + i * height * 1.9, w, height)), ink);
    }
  }

  /// Digits on a small screen, centred on [at]. Every segment is a little capsule.
  void digits(String text, Offset at, double height, Color color) {
    // Bits: top, top right, bottom right, bottom, bottom left, top left, middle.
    const lit = {
      '0': 0x3F, '1': 0x06, '2': 0x5B, '3': 0x4F, '4': 0x66, //
      '5': 0x6D, '6': 0x7D, '7': 0x07, '8': 0x7F, '9': 0x6F,
    };
    final w = height * 0.46, h = height / 2, thick = height * 0.15, g = thick * 0.62;
    final segments = [
      (Offset(g, 0), Offset(w - g, 0)),
      (Offset(w, g), Offset(w, h - g)),
      (Offset(w, h + g), Offset(w, height - g)),
      (Offset(g, height), Offset(w - g, height)),
      (Offset(0, h + g), Offset(0, height - g)),
      (Offset(0, g), Offset(0, h - g)),
      (Offset(g, h), Offset(w - g, h)),
    ];
    double wide(String c) => switch (c) {
      '.' => 0,
      '1' => thick * 0.8,
      _ => w,
    };
    final gap = thick * 1.9;
    final total = text.split('').fold(-gap, (sum, c) => sum + wide(c) + gap);
    var x = at.dx - total / 2;
    for (final c in text.split('')) {
      if (c == '.') {
        fill(disc(Offset(x, at.dy + h), thick * 0.62), color);
      } else {
        final left = x + wide(c) - w;
        for (final (i, (from, to)) in segments.indexed) {
          if ((lit[c] ?? 0) >> i & 1 == 0) continue;
          line(from.translate(left, at.dy - h), to.translate(left, at.dy - h), thick, color);
        }
      }
      x += wide(c) + gap;
    }
  }

  /// Liquid up to [level] inside [vessel]. [sway] tips its surface.
  void liquid(Path vessel, double level, Color color, {double sway = 0}) {
    final box = vessel.getBounds();
    final top = Path()
      ..moveTo(box.left, level + sway)
      ..cubicTo(
        box.left + box.width * 0.33,
        level + sway * 1.1,
        box.right - box.width * 0.33,
        level - sway * 1.1,
        box.right,
        level - sway,
      );
    inside(vessel, () {
      fill(
        Path.from(top)
          ..lineTo(box.right, box.bottom)
          ..lineTo(box.left, box.bottom)
          ..close(),
        color,
      );
      stroke(top, 2.2, Color.lerp(color, paper, 0.35)!);
    });
  }

  /// A first-aid box that fills the frame.
  void aidBox(Color a, Color b) {
    final handle = Path()
      ..moveTo(33, 32)
      ..lineTo(33, 21)
      ..quadraticBezierTo(33, 13, 41, 13)
      ..lineTo(59, 13)
      ..quadraticBezierTo(67, 13, 67, 21)
      ..lineTo(67, 32);
    stroke(handle, 8, Color.lerp(a, night, 0.35)!);
    solid(block(const Rect.fromLTRB(5, 27, 95, 93), 15), a, depth: 8);
    line(const Offset(6, 44), const Offset(94, 44), 2.2, Colors.black.withValues(alpha: 0.14));
    for (final x in const [16.0, 73.0]) {
      solid(block(Rect.fromLTWH(x, 39, 11, 11), 3.4), b, depth: 2);
    }
    solid(disc(const Offset(50, 60), 23), paper, depth: 4);
    // A red cross on white is the protected emblem of the Red Cross, so a red box gets a
    // green one.
    final hue = HSLColor.fromColor(a).hue;
    fill(plus(const Offset(50, 60), 14, 9.4), hue < 28 || hue > 320 ? const Color(0xFF12855A) : a);
    gloss(const Offset(20, 33), const Offset(44, 33), 3.4);
  }

  /// A screw cap with ribs down its side.
  void cap(Rect box, Color color, {double r = 3, double depth = 3}) {
    solid(block(box, r), color, depth: depth);
    final n = (box.width / 3.6).floor();
    for (var i = 1; i < n; i++) {
      final x = box.left + box.width * i / n;
      groove(Offset(x, box.top + r), Offset(x, box.bottom - r * 0.6), 0.9);
    }
    gloss(
      Offset(box.left + box.width * 0.16, box.top + r + 1),
      Offset(box.left + box.width * 0.16, box.bottom - r),
      box.width * 0.07,
    );
  }
}

/// The pack a product comes in. Forms such as "device" cover several things, so the words in
/// a product's name and pack decide which one is drawn.
enum _Kind {
  strip,
  capsules,
  jar,
  capsuleJar,
  syrup,
  bottle,
  cream,
  drops,
  pen,
  vial,
  inhaler,
  sachet,
  spray,
  thermometer,
  pressure,
  glucose,
  oximeter,
  nebuliser,
  pump,
  roll,
  wipes,
  plaster,
  kit,
  diapers,
  pads,

  /// A plain box, for anything whose name gives no clue. A wrong picture is worse.
  carton;

  static final _loose = RegExp(r'\b(bottle|jar|tub)\b');
  static final _injections = [
    (vial, RegExp(r'vial|ampoule')),
    (pen, RegExp(r'\bpens?\b|insulin|cartridge')),
  ];
  static final _devices = [
    (thermometer, RegExp(r'thermo|temperature')),
    (pressure, RegExp(r'\bbp\b|pressure')),
    (glucose, RegExp(r'gluco|sugar|test strip|lancet')),
    (oximeter, RegExp(r'oximeter|oxygen')),
    (nebuliser, RegExp(r'nebuli[sz]er|vapou?ri[sz]er|steam')),
  ];
  static final _care = [
    (kit, RegExp(r'first.?aid|\bkit\b')),
    (plaster, RegExp(r'plaster|band.?aid|adhesive')),
    (roll, RegExp(r'bandage|gauze|crepe|\btape\b|cotton')),
    (diapers, RegExp(r'diaper|napp(y|ies)')),
    (pads, RegExp(r'\bpads?\b|napkin')),
    (wipes, RegExp(r'wipe|tissue')),
    (cream, RegExp(r'sunscreen|\bspf\b|paste|cream|balm|ointment')),
    (bottle, RegExp(r'antiseptic|disinfect|mouth|\boil\b|spirit|solution')),
    (pump, RegExp(r'lotion|wash|saniti|pump|moistur|shampoo|soap|gel\b')),
  ];
  static _Kind of(DosageForm form, String? hint, int seed) {
    final words = hint?.toLowerCase();
    _Kind pick(List<(_Kind, RegExp)> kinds, {_Kind or = carton}) {
      if (words == null) return kinds[seed % kinds.length].$1;
      for (final (kind, clue) in kinds) {
        if (clue.hasMatch(words)) return kind;
      }
      return or;
    }

    return switch (form) {
      DosageForm.tablet => words != null && _loose.hasMatch(words) ? jar : strip,
      DosageForm.capsule => words != null && _loose.hasMatch(words) ? capsuleJar : capsules,
      DosageForm.syrup => syrup,
      DosageForm.cream => cream,
      DosageForm.drops => drops,
      DosageForm.injection => pick(_injections, or: vial),
      DosageForm.inhaler => inhaler,
      DosageForm.sachet => sachet,
      DosageForm.spray => spray,
      DosageForm.device => pick(_devices),
      DosageForm.care => pick(_care),
    };
  }

  _ArtPainter painter(_Look look, [double t = 0, Map<String, ui.Picture>? stills]) =>
      switch (this) {
        strip => _StripPainter(look, t, stills),
        capsules => _CapsulesPainter(look, t, stills),
        jar => _JarPainter(look, t, stills),
        capsuleJar => _JarPainter(look, t, stills, capsules: true),
        syrup => _BottlePainter(look, t, stills, cup: true),
        bottle => _BottlePainter(look, t, stills),
        cream => _CreamPainter(look, t, stills),
        drops => _DropsPainter(look, t, stills),
        pen => _PenPainter(look, t, stills),
        vial => _VialPainter(look, t, stills),
        inhaler => _InhalerPainter(look, t, stills),
        sachet => _SachetPainter(look, t, stills),
        spray => _SprayPainter(look, t, stills),
        thermometer => _ThermometerPainter(look, t, stills),
        pressure => _PressurePainter(look, t, stills),
        glucose => _GlucosePainter(look, t, stills),
        oximeter => _OximeterPainter(look, t, stills),
        nebuliser => _NebuliserPainter(look, t, stills),
        pump => _PumpPainter(look, t, stills),
        roll => _RollPainter(look, t, stills),
        wipes => _WipesPainter(look, t, stills),
        plaster => _PlasterPainter(look, t, stills),
        kit => _KitPainter(look, t, stills),
        diapers => _SoftPackPainter(look, t, stills),
        pads => _SoftPackPainter(look, t, stills, pads: true),
        carton => _CartonPainter(look, t, stills),
      };
}

/// A picture of a medicine's pack in its own two colours. Every medicine has one, so use this
/// wherever a medicine appears: rows, baskets, bills, reminders. A photo that the pharmacy took
/// only stands beside it on the product's own page.
///
/// For a product on a shelf or its own page use [MedicineTile], which adds the soft well
/// behind it and the stock and prescription marks.
class MedicineArt extends StatelessWidget {
  const MedicineArt({
    super.key,
    required this.form,
    required this.a,
    required this.b,
    this.size = 72,
    this.seed = 0,
    this.hint,
    this.alive = false,
    this.onWell = false,
  });

  MedicineArt.product(Product p, {super.key, this.size = 72, this.onWell = false})
    : form = p.form,
      a = Color(p.colorA),
      b = Color(p.colorB),
      seed = seedOf(p.id),
      hint = '${p.name} ${p.pack}',
      alive = false;

  /// Looks the same as the product did, even if the product has changed since.
  MedicineArt.line(OrderLine l, {super.key, this.size = 72, this.onWell = false})
    : form = l.form,
      a = Color(l.colorA),
      b = Color(l.colorB),
      seed = seedOf(l.productId),
      hint = '${l.name} ${l.pack}',
      alive = false;

  /// The medicine someone set a reminder for.
  MedicineArt.reminder(Reminder r, {super.key, this.size = 72})
    : form = r.form,
      a = Color(r.colorA),
      b = Color(r.colorB),
      seed = seedOf(r.productId ?? r.medicine),
      hint = r.medicine,
      alive = false,
      onWell = false;

  final DosageForm form;

  /// The pack's two colours.
  final Color a;
  final Color b;
  final double size;

  /// Varies small things such as the tilt and the label, so neighbours differ.
  final int seed;

  /// The product's name and pack. Words in it decide what is drawn for forms that cover
  /// several things, so a thermometer looks like a thermometer.
  final String? hint;

  /// Lets it move a little every few seconds. For the one large picture on a page.
  final bool alive;

  /// Set this when there is a colour behind it, such as the circle around an order's packs,
  /// and white stays pure white. Straight on a card it is drawn slightly grey, or it would
  /// vanish there.
  final bool onWell;

  /// The same number for the same id on every phone, which `hashCode` does not promise.
  static int seedOf(String id) => id.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x3FFFFFFF);

  @override
  Widget build(BuildContext context) {
    final look = _look(context.pal.brightness);
    if (alive) return _LivingArt(kind: _kind, look: look, size: size);
    if (size < 1) return SizedBox.square(dimension: size);
    final needed = size * MediaQuery.devicePixelRatioOf(context);
    return Image(
      // Small ones are printed finer than they need to be. They seldom land exactly on the
      // screen's own pixels, and would look a little soft.
      image: _Print(_kind, look, size, math.max(needed, math.min(needed * 2, 256)).ceil()),
      filterQuality: FilterQuality.low,
      width: size,
      height: size,
      excludeFromSemantics: true,
      // A shelf flung past at speed is drawn once it slows down, and fades in.
      frameBuilder: (_, child, frame, atOnce) => atOnce
          ? child
          : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: Motion.quick, child: child),
    );
  }

  _Kind get _kind => _Kind.of(form, hint, seed);

  _Look _look(Brightness brightness) {
    Color seen(Color color) => onWell ? color : Lit.onCard(color, brightness);
    return (a: seen(a), b: seen(b), white: seen(Lit.paper), seed: seed);
  }
}

typedef _Look = ({Color a, Color b, Color white, int seed});

/// A finished picture as an image. One pack is made of up to eighty shapes and a shelf shows
/// fifteen packs, which is too much to draw on every frame of a scroll. So each is drawn once
/// and then only copied, and the app's image cache keeps it or drops it like any photo.
@immutable
final class _Print extends ImageProvider<_Print> {
  const _Print(this.kind, this.look, this.size, this.pixels);

  final _Kind kind;
  final _Look look;

  /// How large it is shown, which decides how much small print it gets.
  final double size;

  /// How many pixels wide it is printed.
  final int pixels;

  @override
  Future<_Print> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Print key, ImageDecoderCallback decode) {
    final scale = pixels / size;
    final recorder = ui.PictureRecorder();
    kind.painter(look).paint(Canvas(recorder)..scale(scale), Size.square(size));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(pixels, pixels);
    picture.dispose();
    return OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image, scale: scale)));
  }

  @override
  bool operator ==(Object other) =>
      other is _Print &&
      other.kind == kind &&
      other.look == look &&
      other.size == size &&
      other.pixels == pixels;

  @override
  int get hashCode => Object.hash(kind, look, size, pixels);
}

class _LivingArt extends StatefulWidget {
  const _LivingArt({required this.kind, required this.look, required this.size});

  final _Kind kind;
  final _Look look;
  final double size;

  @override
  State<_LivingArt> createState() => _LivingArtState();
}

class _LivingArtState extends State<_LivingArt> {
  // Seconds: a pause so a page can settle first, one small movement, then a long rest.
  static const _wait = 1.0, _move = 2.0, _period = 6.5;

  final Map<String, ui.Picture> _stills = {};

  void _forget() {
    for (final picture in _stills.values) {
      picture.dispose();
    }
    _stills.clear();
  }

  @override
  void didUpdateWidget(_LivingArt old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind || old.look != widget.look || old.size != widget.size) _forget();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Ambient(
      builder: (context, seconds, _) {
        final t = ((seconds % _period - _wait) / _move).clamp(0.0, 1.0);
        return CustomPaint(
          size: Size.square(widget.size),
          painter: widget.kind.painter(widget.look, t == 1 ? 0 : t, _stills),
        );
      },
    ),
  );
}

/// Paints one kind of pack in a 100 by 100 box.
abstract base class _ArtPainter extends CustomPainter {
  const _ArtPainter(this.look, this.t, this.stills);

  final _Look look;

  /// How far through its small movement it is. Rest is 0, and it is back at rest by 1.
  final double t;
  final Map<String, ui.Picture>? stills;

  Color get a => look.a;
  Color get b => look.b;

  /// For white things that reach the outline of the picture. Labels well inside it can stay
  /// [Lit.paper].
  Color get white => look.white;

  /// [a], dark enough to be small print on white paper.
  Color get ink => _deep(a);

  static Color _deep(Color color) {
    final hsl = HSLColor.fromColor(color);
    return hsl.withLightness(math.min(hsl.lightness, 0.36)).toColor();
  }

  /// A number from 0 to 1 that depends only on the seed and [what] is being varied.
  double vary(int what) {
    var h = look.seed + what * 0x9E3779B1 & 0xFFFFFFFF;
    h = (h ^ h >> 16) * 0x45D9F3B & 0xFFFFFFFF;
    h = (h ^ h >> 16) * 0x45D9F3B & 0xFFFFFFFF;
    return (h ^ h >> 16) % 1000 / 999;
  }

  /// Heads or tails, from the seed.
  bool toss(int what) => vary(what) > 0.5;

  /// Progress through the part of the movement between [from] and [to].
  double part(double from, double to, [Curve curve = Curves.linear]) =>
      curve.transform(((t - from) / (to - from)).clamp(0, 1));

  /// Out and back: 0, then 1, then 0 again.
  double swing(double from, double to) => math.sin(part(from, to) * math.pi);

  /// A slosh that dies away.
  double get slosh => math.sin(t * math.pi * 5) * (1 - t);

  void draw(Lit l);

  /// The capsule printed on every pack where a brand would be. When both its halves are pale
  /// the first turns dark, or only the shine would show on a white pack.
  void mark(
    Lit l,
    Offset at,
    double thick,
    Color first,
    Color second, {
    double angle = -math.pi / 4,
  }) {
    final faint = math.min(first.computeLuminance(), second.computeLuminance()) > 0.72;
    l.capsule(at, thick, faint ? _deep(first) : first, second, angle: angle);
  }

  /// A label wrapped around something round, over [box]: paper, a block of colour, the
  /// capsule mark and some words. Three layouts, so two bottles side by side are not twins.
  /// Paints [shape] in [base] first, unless something else already has.
  void wrap(Lit l, Path shape, Rect box, [Color? base]) {
    final Rect(:left, :top, :right, :bottom, :width, :height) = box;
    final style = (vary(5) * 2.99).floor();
    // The colours run past the sides and are cut to the shape, so they reach its edge.
    final paper = Rect.fromLTRB(left - 9, top, right + 9, bottom);
    final block = switch (style) {
      0 => Rect.fromLTRB(paper.left, bottom - height * 0.24, paper.right, bottom),
      1 => Rect.fromLTRB(paper.left, top, paper.right, top + height * 0.24),
      _ => Rect.fromLTRB(paper.left, top, left + width * 0.42, bottom),
    };
    l.banded(shape, base, [(paper, white), (block, b)]);
    final split = style == 2;
    final (free, middle) = switch (style) {
      0 => (height * 0.76, top + height * 0.38),
      1 => (height * 0.76, bottom - height * 0.38),
      _ => (height, box.center.dy),
    };
    // On a thumbnail the mark sits alone in the middle. It moves over as the words appear.
    final side = Offset(left + width * (split ? 0.22 : 0.28), middle);
    mark(
      l,
      split ? side : Offset.lerp(Offset(box.center.dx, middle), side, l.detail)!,
      math.min(free * 0.38, width * 0.165) * (split ? 1 : 1.3 - 0.3 * l.detail),
      a,
      split ? Lit.paper : b,
    );
    l.words(
      Offset(left + width * (split ? 0.52 : 0.49), middle - 5.4),
      [width * 0.34, width * 0.34, width * 0.2],
      2.3,
      ink,
    );
  }

  /// A label on the front of a flat pack, the mark above the words. Two layouts.
  void panel(Lit l, Rect box, {double r = 5}) {
    final Rect(:left, :top, :right, :center, :width, :height) = box;
    final sheet = Lit.block(box, r);
    final blocked = vary(5) > 0.5;
    if (blocked) {
      l.banded(sheet, Lit.paper, [
        (
          Rect.fromLTRB(left - 9, top - 9, right + 9, top + height * (0.5 + 0.5 * (1 - l.detail))),
          b,
        ),
      ]);
    } else {
      l.fill(sheet, Lit.paper);
    }
    mark(
      l,
      center.translate(0, -height * (blocked ? 0.25 : 0.19) * l.detail),
      math.min(width * 0.27, height * (blocked ? 0.2 : 0.24)) * (1.4 - 0.4 * l.detail),
      a,
      blocked ? Lit.paper : b,
    );
    l.words(
      center.translate(0, height * (blocked ? 0.13 : 0.1)),
      [width * 0.66, width * 0.66, width * 0.38],
      2.3,
      ink,
      centred: true,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      ..scale(side / 100);
    draw(Lit(canvas, detail: ((side - 48) / 48).clamp(0, 1), stills: stills));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ArtPainter old) => t != old.t || look != old.look;
}

/// The hole left in foil when something has been pushed through it, and its torn edge.
({Path hole, Path edge}) _tear(Offset at, double rx, double ry, double Function(int) vary) {
  Path ring(double low, double high, int salt) => Path()
    ..addPolygon([
      for (var i = 0; i < 14; i++)
        () {
          final d = Offset.fromDirection(
            i * math.pi / 7 + vary(i + salt) * 0.2,
            i.isEven ? high - vary(i + salt + 20) * 0.12 : low + vary(i + salt + 40) * 0.12,
          );
          return at + Offset(d.dx * rx, d.dy * ry);
        }(),
    ], true);
  final hole = ring(0.5, 0.74, 100);
  return (hole: hole, edge: Lit.pierced(ring(0.8, 1, 200), hole));
}

/// Tablets under clear domes on a tilted strip. One has been used, and lies in front.
final class _StripPainter extends _ArtPainter {
  const _StripPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    final way = vary(2) > 0.5 ? 1.0 : -1.0;
    final long = vary(8) < 0.3;
    final columns = !long && vary(6) > 0.55 ? 4 : 3;
    final (pitch, r, row) = columns == 4 ? (16.4, 7.5, 9.6) : (21.4, 9.4, 11.0);
    // Printed all over, or bare foil with a printed end.
    final bare = vary(9) < 0.35;
    final (body, band) = bare ? (Lit.foil, a) : (a, b);
    final tablet = !bare && vary(3) > 0.5 ? white : Color.lerp(b, white, 0.2)!;
    final score = -0.4 - vary(4) * 0.8;
    const w = 90.0, h = 48.0, end = 20.0;
    Offset dome(int i) => Offset(
      way * (end / 2 + (i % columns - (columns - 1) / 2) * pitch),
      i < columns ? -row : row,
    );
    void put(Offset at, double scale) => long
        ? l.tablet(at, 5 * scale, tablet, long: 1.62)
        : l.tablet(at, r * 0.74 * scale, tablet, mark: score);
    void shine(Offset at, double alpha) => long
        ? l.gloss(at.translate(-4.6, -5.2), at.translate(1.4, -5.2), 1.3, alpha)
        : l.glint(at, r * 0.86, 1.3, alpha);
    final used = columns + 1;
    const lively = 1;

    l.turned(const Offset(50, 41), -0.5 + vary(1) * 0.14, scale: 0.98, () {
      l.still('strip', () {
        final tear = _tear(dome(used), long ? 7.4 : r * 0.82, long ? 5 : r * 0.82, vary);
        final strip = Lit.pierced(
          Lit.block(Rect.fromCenter(center: Offset.zero, width: w, height: h), 7),
          tear.hole,
        );
        final x = way * (-w / 2 + end / 2);
        l
          ..banded(strip, body, [
            (Rect.fromCenter(center: Offset(x - way * 2, 0), width: end + 4, height: h + 4), band),
          ])
          ..under(strip, 2.8)
          ..gloss(const Offset(-w / 2 + 7, -h / 2 + 3), const Offset(w / 2 - 7, -h / 2 + 3), 1.6)
          ..words(Offset(x, 6), [11, 11, 7], 2.2, bare ? Lit.paper : ink, centred: true);
        mark(l, Offset(x, -8 * l.detail), 6.6, bare ? b : a, Lit.paper, angle: -math.pi / 2);
        Path bump(Offset at) => long
            ? Lit.pill(Rect.fromCenter(center: at, width: 19.6, height: 13.8))
            : Lit.disc(at, r);
        final clear = Color.lerp(body, Lit.paper, bare ? 0.6 : 0.26)!;
        void pocket() => l
          ..fill(bump(-l.toLight(1.3)), Colors.black.withValues(alpha: 0.12))
          ..fill(bump(Offset.zero), clear);
        l
          ..repeat(
            [
              for (var i = 0; i < columns * 2; i++)
                if (i != used && i != lively) dome(i),
            ],
            () {
              pocket();
              put(Offset.zero, 1);
              shine(Offset.zero, 0.55);
            },
          )
          ..repeat([dome(lively)], pocket)
          ..fill(bump(dome(used)).shift(-l.toLight(1.3)), Colors.black.withValues(alpha: 0.12))
          ..fill(Lit.pierced(bump(dome(used)), tear.hole), clear)
          ..solid(tear.edge, bare ? const Color(0xFFBECAC6) : Lit.foil, depth: 1);
      });
      final up = swing(0.05, 0.6), land = swing(0.6, 0.8) * 0.07;
      final at = dome(lively);
      if (up > 0) l.fill(Lit.disc(at, r * 0.6), Colors.black.withValues(alpha: 0.14));
      put(at + l.toLight(up * 13), 1 + up * 0.45 - land);
      shine(at, 0.55 * (1 - up));
    });
    l.still('loose', () {
      l.turned(const Offset(74, 82), long ? -0.3 : 0, () {
        long
            ? l.tablet(Offset.zero, 8, tablet, long: 1.62)
            : l.tablet(Offset.zero, 11.4, tablet, mark: score);
      });
    });
  }
}

/// Two-tone capsules in a foil strip, and one that has come out.
final class _CapsulesPainter extends _ArtPainter {
  const _CapsulesPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    const w = 92.0, h = 45.0, end = 20.0;
    final way = vary(2) > 0.4 ? 1.0 : -1.0;
    final many = vary(6) > 0.6;
    final (count, pitch, thick) = many ? (5, 13.4, 8.6) : (4, 16.6, 10.8);
    l.still('strip', () {
      l.turned(const Offset(50, 39), 0.32 + vary(1) * 0.14, scale: 0.98, () {
        Offset dome(int i) => Offset(-way * end / 2 + (i - (count - 1) / 2) * pitch, 0.4);
        final tear = _tear(dome(0), thick * 0.52, 13, vary);
        final strip = Lit.pierced(
          Lit.block(Rect.fromCenter(center: Offset.zero, width: w, height: h), 7),
          tear.hole,
        );
        final x = way * (w / 2 - end / 2);
        l
          ..banded(strip, Lit.foil, [
            (Rect.fromCenter(center: Offset(x + way * 2, 0), width: end + 4, height: h + 4), a),
          ])
          ..under(strip, 2.8)
          ..gloss(
            const Offset(-w / 2 + 7, -h / 2 + 3),
            const Offset(w / 2 - 7, -h / 2 + 3),
            1.6,
            0.7,
          )
          ..words(Offset(x, 6), [11, 11, 7], 2.2, Lit.paper, centred: true);
        mark(l, Offset(x, -7.6 * l.detail), 6.6, b, Lit.paper, angle: -math.pi / 2);
        Path bump(Offset at) =>
            Lit.pill(Rect.fromCenter(center: at, width: thick + 3.2, height: thick * 1.6 + 16.6));
        final shadow = Colors.black.withValues(alpha: 0.12);
        l
          ..repeat([for (var i = 1; i < count; i++) dome(i)], () {
            l
              ..fill(bump(-l.toLight(1.2)), shadow)
              ..fill(bump(Offset.zero), Color.lerp(Lit.foil, Lit.paper, 0.65)!)
              ..capsule(Offset.zero, thick, a, b, angle: -math.pi / 2, aspect: many ? 3 : 2.7);
          })
          ..fill(bump(dome(0) - l.toLight(1.2)), shadow)
          ..fill(Lit.pierced(bump(dome(0)), tear.hole), Color.lerp(Lit.foil, Lit.paper, 0.4)!)
          ..solid(tear.edge, const Color(0xFFBECAC6), depth: 1);
      });
    });
    final open = part(0.05, 0.35, Motion.out) * (1 - part(0.55, 0.8, Motion.travel));
    l.capsule(const Offset(27, 77), 15.5, a, b, split: open * 0.6);
  }
}

/// Tablets or capsules sold loose, in a jar with a wide cap. Two have been tipped out, on
/// one side of it or the other.
final class _JarPainter extends _ArtPainter {
  const _JarPainter(super.look, super.t, super.stills, {this.capsules = false});

  final bool capsules;

  @override
  void draw(Lit l) {
    final hop = swing(0.05, 0.5) * 9 + swing(0.5, 0.7) * 2;
    final way = toss(6) ? 1.0 : -1.0;
    final x = 50 - 5 * way;
    final tablet = Color.lerp(b, white, 0.35)!;
    void loose(Offset at, double angle) => capsules
        ? l.capsule(at, 11.4, a, b, angle: angle * way)
        : l.tablet(at, 9.6, tablet, mark: angle * way);

    l.still('jar', () {
      final jar = Lit.soft([
        (x - 27, 95, 9),
        (x - 27, 38, 9),
        (x - 21, 32, 2),
        (x + 21, 32, 2),
        (x + 27, 38, 9),
        (x + 27, 95, 9),
      ]);
      wrap(l, jar, Rect.fromLTRB(x - 27, 47, x + 27, 83), a);
      l
        ..under(jar, 7)
        ..gloss(Offset(x - 20.6, 43), Offset(x - 20.6, 86), 2.8)
        ..cap(Rect.fromLTRB(x - 25, 7, x + 25, 33), b, r: 4.4, depth: 4);
      loose(Offset(x + 40 * way, capsules ? 72 : 77), -1.2);
    });
    loose(Offset(x + (capsules ? 34 : 31) * way, 87 - hop), -0.4);
  }
}

/// A bottle with its liquid showing. Syrups stand beside a measuring cup.
final class _BottlePainter extends _ArtPainter {
  const _BottlePainter(super.look, super.t, super.stills, {this.cup = false});

  final bool cup;

  static Path _shape(double x, double inset) => Lit.soft([
    (x - 24 + inset, 96 - inset, 8 - inset * 0.6),
    (x - 24 + inset, 43 + inset * 0.4, 14),
    (x - 9 + inset, 32, 7),
    (x - 9 + inset, 22, 0),
    (x + 9 - inset, 22, 0),
    (x + 9 - inset, 32, 7),
    (x + 24 - inset, 43 + inset * 0.4, 14),
    (x + 24 - inset, 96 - inset, 8 - inset * 0.6),
  ]);

  @override
  void draw(Lit l) {
    // The cup stands on one side of the bottle or the other.
    final left = toss(6);
    final x = !cup ? 50.0 : (left ? 61.0 : 39.0);
    final shape = _shape(x, 0);
    l
      ..still('glass', () => l.fill(shape, Color.lerp(a, white, 0.62)!))
      ..liquid(_shape(x, 2.6), 46.5 + vary(7) * 6, a, sway: slosh * 3.2)
      ..still('front', () {
        wrap(l, shape, Rect.fromLTRB(x - 24, 57, x + 24, 87));
        l
          ..inside(Lit.block(const Rect.fromLTRB(0, 34, 100, 100)), () => l.under(shape, 7))
          ..stroke(
            Path()
              ..moveTo(x - 13, 40.4)
              ..quadraticBezierTo(x - 18.6, 43, x - 18.6, 50)
              ..lineTo(x - 18.6, 88),
            2.6,
            Colors.white.withValues(alpha: 0.42),
          )
          ..cap(Rect.fromLTRB(x - 13, 6, x + 13, 23), b)
          ..solid(Lit.block(Rect.fromLTRB(x - 11.5, 23.6, x + 11.5, 27.4), 1.6), b, depth: 1.6);
      });
    if (!cup) return;
    final beaker = Lit.soft([(66, 68, 2), (94, 68, 2), (90.5, 96, 4), (69.5, 96, 4)]);
    l.canvas
      ..save()
      ..translate(left ? -60 : 0, 0);
    l
      ..still('cup', () => l.fill(beaker, Lit.glass))
      ..liquid(
        Lit.soft([(68, 70, 1), (92, 70, 1), (88.8, 94, 3), (71.2, 94, 3)]),
        78 + vary(8) * 8,
        a,
        sway: slosh * -1.6,
      )
      ..still('cup front', () {
        l.under(beaker, 4);
        for (var i = 0; i < 3; i++) {
          l.groove(Offset(83, 75.0 + i * 5), Offset(87.4 - i * 0.6, 75.0 + i * 5), 1);
        }
        l
          ..solid(Lit.pill(const Rect.fromLTRB(64, 66, 96, 70)), white, depth: 1.4)
          ..gloss(const Offset(72, 75), const Offset(73.6, 89), 2);
      });
    l.canvas.restore();
  }
}

/// A squeezed tube with its cap off and a curl of cream on the way out.
final class _CreamPainter extends _ArtPainter {
  const _CreamPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    final cream = Color.lerp(b, white, 0.78)!;
    final p = swing(0.05, 0.75);
    // Leans to the right, or to the left.
    final way = toss(6) ? 1.0 : -1.0;
    double x(double right) => 50 + (right - 50) * way;
    final curl = Path()
      ..moveTo(x(41), 71)
      ..cubicTo(x(33), 79, x(14 - p * 3), 74 - p, x(13 - p * 3), 85)
      ..cubicTo(x(13 - p * 2), 95, x(31), 95, x(32 + p * 2), 88)
      ..cubicTo(x(32.4 + p * 2), 83.6, x(26.6), 82, x(24 - p), 84.6);
    l
      ..stroke(curl, 9, Color.alphaBlend(const Color(0x24000000), cream))
      ..stroke(curl.shift(l.toLight(1.3)), 7.2, cream)
      ..stroke(curl.shift(l.toLight(2.6)), 1.6, Colors.white.withValues(alpha: 0.8))
      ..still('tube', () {
        l.turned(Offset(x(58), 48), way * (0.6 + vary(1) * 0.08), scale: 0.9, () {
          final tube = Lit.soft([
            (-19, -41, 0),
            (19, -41, 0),
            (17.4, 17, 9),
            (6, 25, 3),
            (-6, 25, 3),
            (-17.4, 17, 9),
          ]);
          l.solid(Lit.block(const Rect.fromLTRB(-5, 22, 5, 33), 1.6), white, depth: 3);
          for (var y = 26.5; y < 32; y += 2.6) {
            l.groove(Offset(-4.4, y), Offset(4.4, y), 1);
          }
          l.banded(tube, a, [(Rect.fromLTRB(-30, -8 + vary(7) * 12, 30, 30), b)]);
          panel(l, const Rect.fromLTRB(-11.5, -28, 11.5, 9), r: 4);
          l
            ..under(tube, 6)
            ..gloss(const Offset(-14.6, -29), const Offset(-13.6, 11), 2.4);
          final crimp = Lit.block(const Rect.fromLTRB(-20, -48, 20, -39), 1.6);
          l.solid(crimp, Color.lerp(a, Lit.night, 0.12)!, depth: 1.6);
          for (var x = -17.0; x < 18; x += 3.4) {
            l.groove(Offset(x, -46), Offset(x, -41), 1);
          }
        });
        l.turned(Offset(x(74), 88), 0, () {
          final cap = Lit.soft([(-7.4, -8, 2.6), (7.4, -8, 2.6), (10, 8, 2), (-10, 8, 2)]);
          l.solid(cap, b, depth: 3);
          for (var i = -2; i < 3; i++) {
            l.groove(Offset(i * 2.6, -5), Offset(i * 3.3, 5.6), 1);
          }
          l.gloss(const Offset(-5.4, -4.6), const Offset(-7, 5), 1.7);
        });
      });
  }
}

/// A squeeze bottle held upside down, and the drop it is about to let go.
final class _DropsPainter extends _ArtPainter {
  const _DropsPainter(super.look, super.t, super.stills);

  static Path _drop(Offset top, double r) {
    final c = top.translate(0, r * 2.1);
    return Path()
      ..moveTo(top.dx, top.dy)
      ..cubicTo(top.dx + r * 0.2, top.dy + r * 0.7, c.dx + r, c.dy - r * 0.7, c.dx + r, c.dy)
      ..arcToPoint(Offset(c.dx - r, c.dy), radius: Radius.circular(r))
      ..cubicTo(c.dx - r, c.dy - r * 0.7, top.dx - r * 0.2, top.dy + r * 0.7, top.dx, top.dy)
      ..close();
  }

  @override
  void draw(Lit l) {
    // Held from the right, or from the left.
    final way = toss(6) ? 1.0 : -1.0;
    final tip = Offset(50 - 17 * way, 62);
    const size = 9.8;
    final water = Color.lerp(a, Lit.paper, 0.22)!;
    void drop(Offset top, double r, double alpha) {
      if (r <= 0.2 || alpha <= 0) return;
      l
        ..solid(
          _drop(top, r),
          water.withValues(alpha: alpha),
          depth: r * 0.42,
          shade: 0.12 * alpha,
        )
        ..glint(top.translate(0, r * 2.1), r * 0.62, r * 0.24, 0.75 * alpha, 1.1);
    }

    final fall = part(0.1, 0.36, Curves.easeInQuad);
    if (fall < 1) drop(tip.translate(0, fall * 26), size * (1 - fall * 0.1), 1 - part(0.28, 0.36));
    drop(tip, size * part(0.45, 0.85, Motion.out), 1);

    l.still('bottle', () {
      l.turned(Offset(50 + 8 * way, 37), way * (-2.36 + vary(1) * 0.08), scale: 1.04, () {
        final body = Lit.soft([
          (-17, 36, 8),
          (-17, -4, 9),
          (-7, -13, 4),
          (7, -13, 4),
          (17, -4, 9),
          (17, 36, 8),
        ]);
        l.solid(
          Lit.soft([(-6.4, -14, 1), (-2.6, -35, 2.4), (2.6, -35, 2.4), (6.4, -14, 1)]),
          white,
          depth: 3,
        );
        wrap(l, body, const Rect.fromLTRB(-17, 2, 17, 28), a);
        l
          ..under(body, 6)
          ..solid(Lit.block(const Rect.fromLTRB(-10, -17, 10, -11), 2), b, depth: 2)
          ..gloss(Offset(12.4 * way, 0), Offset(12.4 * way, 30), 2.4);
      });
    });
  }
}

/// An injection pen, needle out.
final class _PenPainter extends _ArtPainter {
  const _PenPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    final milk = Color.lerp(a, white, 0.72)!;
    // Two digits, because a lone 6 on a tilted pen reads as a 9.
    final dose = 10 + (vary(6) * 7).round() * 2;
    final plunger = -24 + vary(7) * 8;
    // Pressed home, the button goes in and the dose counts down to nothing. Then it is
    // dialled up again.
    final dialled = 1 - part(0.05, 0.4) + part(0.58, 0.92);
    const middle = Offset(50, 49);
    final lean = -math.pi / 4 + vary(1) * 0.08;
    final tip = middle - Offset.fromDirection(lean, 60);
    final bead = 3 * part(0.08, 0.4), fall = 7 * part(0.42, 0.56, Motion.exit);
    l
      ..turned(middle, lean, () {
        l.still('tip', () {
          final holder = Lit.block(const Rect.fromLTRB(-39, -8.4, -8, 8.4), 3.6);
          l
            ..line(const Offset(-60, 0), const Offset(-48, 0), 1.5, const Color(0xFF93A5A0))
            ..solid(
              Lit.soft([(-49, -2.8, 1), (-38, -6, 1), (-38, 6, 1), (-49, 2.8, 1)]),
              white,
              depth: 2,
            )
            ..fill(holder, milk)
            ..fill(
              Lit.block(Rect.fromLTRB(-37, -5.8, plunger, 5.8), 2),
              Color.lerp(a, Lit.paper, 0.32)!,
            )
            ..fill(Lit.block(Rect.fromLTRB(plunger, -5.8, plunger + 4.4, 5.8), 1), Lit.night)
            ..under(holder, 3)
            ..gloss(const Offset(-34, -4.6), const Offset(-15, -4.6), 1.9, 0.75);
        });
        l
          ..solid(
            Lit.block(const Rect.fromLTRB(30, -8.4, 51, 8.4).translate(-7 * (1 - dialled), 0), 4),
            b,
            depth: 3.4,
          )
          ..still('body', () {
            final body = Lit.block(const Rect.fromLTRB(-11, -11.6, 41, 11.6), 5);
            l
              ..banded(body, a, [(const Rect.fromLTRB(28.6, -20, 60, 20), b)])
              ..under(body, 5);
            for (var x = 31.4; x < 40; x += 2.6) {
              l.groove(Offset(x, -8.6), Offset(x, 8.6), 0.9);
            }
            l
              ..fill(Lit.pill(const Rect.fromLTRB(-6, -2, 13, 7)), Lit.paper)
              ..gloss(const Offset(-5, -7), const Offset(24, -7), 2.3);
            mark(l, const Offset(20.4, 2.5), 5.4, b, Lit.paper, angle: 0);
          });
        l.digits('${(dose * dialled).round()}', const Offset(3.5, 2.5), 5, Lit.night);
      })
      ..fill(
        Lit.disc(tip.translate(0, bead * 0.8 + fall), bead),
        Color.lerp(a, Lit.paper, 0.3)!.withValues(alpha: 1 - part(0.44, 0.56)),
      );
  }
}

/// A glass vial with a crimped metal collar.
final class _VialPainter extends _ArtPainter {
  const _VialPainter(super.look, super.t, super.stills);

  static Path _glass(double inset) => Lit.soft([
    (27 + inset, 95 - inset, 8),
    (27 + inset, 40 + inset, 9),
    (39 + inset, 33, 3),
    (39 + inset, 24, 0),
    (61 - inset, 24, 0),
    (61 - inset, 33, 3),
    (73 - inset, 40 + inset, 9),
    (73 - inset, 95 - inset, 8),
  ]);

  @override
  void draw(Lit l) {
    final glass = _glass(0);
    l
      ..still('glass', () => l.fill(glass, Color.lerp(a, white, 0.72)!))
      ..liquid(_glass(2.6), 45 + vary(7) * 8, Color.lerp(a, Lit.paper, 0.38)!, sway: slosh * 3.6)
      ..still('front', () {
        wrap(l, glass, const Rect.fromLTRB(27, 56, 73, 87));
        l
          ..inside(Lit.block(const Rect.fromLTRB(0, 35, 100, 100)), () => l.under(glass, 7))
          ..gloss(const Offset(33, 46), const Offset(33, 88), 2.6)
          ..solid(Lit.block(const Rect.fromLTRB(35, 13, 65, 28), 2.4), Lit.foil, depth: 4)
          ..gloss(const Offset(40, 17.4), const Offset(40, 24), 2, 0.8)
          ..groove(const Offset(36.4, 24.8), const Offset(63.6, 24.8), 0.9)
          ..solid(Lit.block(const Rect.fromLTRB(33.5, 5, 66.5, 14.4), 3.6), b, depth: 2.6)
          ..gloss(const Offset(38.4, 8), const Offset(60, 8), 1.8);
      });
  }
}

/// The familiar L: a metal canister in a plastic boot.
final class _InhalerPainter extends _ArtPainter {
  const _InhalerPainter(super.look, super.t, super.stills);

  static const _mist = [
    (x: -5.0, y: 0.0, r: 2.6), (x: -11.0, y: -6.0, r: 2.0), (x: -11.0, y: 5.0, r: 2.2), //
    (x: -17.0, y: -1.0, r: 2.4), (x: -19.0, y: -10.0, r: 1.6), (x: -19.0, y: 9.0, r: 1.7),
  ];

  @override
  void draw(Lit l) {
    final press = swing(0.05, 0.4);
    // The mouthpiece points left, or right.
    final flip = toss(6);
    double x(double left) => flip ? 8 - left : left;
    Rect box(double left, double top, double right, double bottom) =>
        Rect.fromPoints(Offset(x(left), top), Offset(x(right), bottom));
    final lean = 0.1 + vary(1) * 0.08;
    l.turned(Offset(flip ? 43 : 57, 52), flip ? -lean : lean, () {
      final puff = part(0.14, 0.7, Motion.out);
      final fade = 1 - part(0.4, 0.75);
      if (puff > 0 && fade > 0) {
        for (final m in _mist) {
          l.fill(
            Lit.disc(Offset(x(-37 + m.x * puff), 27 + m.y * puff * 1.4), m.r * (0.6 + puff)),
            Color.lerp(a, Lit.paper, 0.4)!.withValues(alpha: fade),
          );
        }
      }
      l.canvas
        ..save()
        ..translate(0, press * 5);
      l.still('canister', () {
        final can = Lit.block(const Rect.fromLTRB(-9, -47, 17, -8), 7);
        l
          ..banded(can, Lit.foil, [
            (const Rect.fromLTRB(-20, -36, 30, -26), white),
            (const Rect.fromLTRB(-20, -29, 30, -26), b),
          ])
          ..under(can, 6)
          ..gloss(const Offset(-4, -41), const Offset(-4, -22), 2.6, 0.85);
      });
      l.canvas.restore();
      l.still('boot', () {
        final boot = Lit.soft([
          (x(-14), -21, 4),
          (x(22), -21, 4),
          (x(22), 42, 18),
          (x(-38), 42, 4),
          (x(-38), 12, 4),
          (x(-14), 12, 10),
        ]);
        l
          ..banded(boot, a, [(box(-60, 0, -21, 60), b)])
          ..under(boot, 6)
          ..fill(Lit.pill(box(-37, 16, -34.4, 38)), Lit.night.withValues(alpha: 0.35))
          ..gloss(const Offset(-8.6, -14.6), const Offset(-8.6, 8), 2.6)
          ..solid(Lit.block(box(-3, -14, 16, -3), 3.4), Lit.paper, depth: -1, shade: 0.1)
          // Puffs left.
          ..digits('${120 + (vary(7) * 8).round() * 10}', Offset(x(6.5), -8.5), 5.4, Lit.night);
        mark(l, Offset(x(6.5), 10), 8, b, Lit.paper);
        for (var i = 0; i < 3; i++) {
          l.groove(Offset(x(-1), 27.0 + i * 3.6), Offset(x(11), 27.0 + i * 3.6), 1.3);
        }
      });
    });
  }
}

/// A sachet with its top torn off.
final class _SachetPainter extends _ArtPainter {
  const _SachetPainter(super.look, super.t, super.stills);

  static const _left = -28.0, _right = 28.0, _teeth = 9;

  /// A saw-toothed edge from the right to the left, [deep] deep.
  static void _saw(Path path, double y, double deep) {
    const step = (_right - _left) / _teeth;
    for (var i = 0; i < _teeth; i++) {
      path
        ..lineTo(_right - step * (i + 0.5), y + deep)
        ..lineTo(_right - step * (i + 1), y);
    }
  }

  static const _torn = [(0.0, -26.0), (13.0, -30.0), (20.0, -27.0), (33.0, -33.0), (41.0, -31.0)];

  @override
  void draw(Lit l) {
    const bottom = 41.0;
    l.turned(const Offset(49.5, 53.6), -0.1 + vary(1) * 0.2, scale: 0.93, () {
      l.still('pouch', () {
        final back = Lit.soft([
          (_left + 2, -33, 2),
          (_right - 2, -40, 2),
          (_right - 2, 0, 0),
          (_left + 2, 0, 0),
        ]);
        l.fill(back, Color.lerp(a, Lit.night, 0.35)!);
        final pouch = Path()..moveTo(_left, bottom);
        for (final (x, y) in _torn) {
          pouch.lineTo(_left + x, y);
        }
        pouch
          ..lineTo(_right, -37)
          ..lineTo(_right, bottom);
        _saw(pouch, bottom, 3.4);
        pouch.close();
        l.banded(pouch, a, [(const Rect.fromLTRB(-40, 16, 40, 60), b)]);
        panel(l, const Rect.fromLTRB(-19, -19, 19, 22));
        l
          ..under(pouch, 4.6)
          ..gloss(const Offset(_left + 4.8, -18), const Offset(_left + 4.8, bottom - 11), 2.2);
        for (var x = _left + 3.4; x < _right - 1; x += 3.6) {
          l.groove(Offset(x, bottom - 6), Offset(x, bottom - 1), 1);
        }
      });
      final lift = swing(0.05, 0.7);
      l.turned(Offset(-1 + lift * 2, -45 - lift * 3), 0.06 + lift * 0.14, () {
        l.still('strip', () {
          final strip = Path()..moveTo(_right, -3);
          _saw(strip, -3, -3.4);
          for (final (x, y) in _torn) {
            strip.lineTo(_left + x, y + 36);
          }
          strip
            ..lineTo(_right, -1)
            ..close();
          l.solid(strip, a, depth: 2);
        });
      });
    });
  }
}

/// A nasal spray and the fine mist it makes.
final class _SprayPainter extends _ArtPainter {
  const _SprayPainter(super.look, super.t, super.stills);

  static final _mist = [
    for (var row = 0, r = math.Random(5); row < 5; row++)
      for (var i = 0; i <= row; i++)
        (
          far: 5.5 + row * 5.5 + r.nextDouble() * 1.6,
          turn: ((i + 0.5) / (row + 1) - 0.5) * 0.92 + (r.nextDouble() - 0.5) * 0.1,
          size: 2.3 - row * 0.28,
          alpha: 1 - row * 0.13,
        ),
  ];

  @override
  void draw(Lit l) {
    final press = swing(0.05, 0.35);
    final fog = Color.lerp(a, Lit.paper, 0.3)!;
    // Sprays to the right, or to the left.
    final way = toss(6) ? 1.0 : -1.0;
    l.turned(Offset(50 - 14 * way, 63.2), way * (0.46 + vary(1) * 0.08), scale: 0.84, () {
      final far = t == 0 ? 1.0 : part(0.16, 0.6, Motion.out);
      final seen = t == 0 ? 1.0 : math.max(1 - part(0, 0.12), part(0.16, 0.24));
      for (final m in _mist) {
        l.fill(
          Lit.disc(
            Offset.fromDirection(m.turn - math.pi / 2, m.far * far).translate(0, -48),
            m.size,
          ),
          fog.withValues(alpha: seen * m.alpha),
        );
      }
      l.canvas
        ..save()
        ..translate(0, press * 5);
      l.still('nozzle', () {
        l
          ..solid(
            Lit.soft([(-8.4, -16, 2), (-3.8, -48, 3.6), (3.8, -48, 3.6), (8.4, -16, 2)]),
            white,
            depth: 4.4,
          )
          ..solid(Lit.block(const Rect.fromLTRB(-18, -21, 18, -13), 4), b, depth: 2.8)
          ..gloss(const Offset(-13, -18.4), const Offset(8, -18.4), 1.6);
      });
      l.canvas.restore();
      l.still('bottle', () {
        final body = Lit.soft([
          (-19, 36, 8),
          (-19, -4, 10),
          (-10, -14, 3),
          (10, -14, 3),
          (19, -4, 10),
          (19, 36, 8),
        ]);
        wrap(l, body, const Rect.fromLTRB(-19, 2, 19, 28), a);
        l
          ..under(body, 6)
          ..gloss(const Offset(-14, -2), const Offset(-14, 29), 2.5);
      });
    });
  }
}

/// A digital thermometer. It counts up to a healthy reading.
final class _ThermometerPainter extends _ArtPainter {
  const _ThermometerPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    l.turned(const Offset(52, 48), -0.86 + vary(1) * 0.22, () {
      l.still('stick', () {
        final body = Path()
          ..moveTo(-28, -5.6)
          ..cubicTo(-18, -5.6, -14, -12.6, -2, -12.6)
          ..lineTo(35.4, -12.6)
          ..arcToPoint(const Offset(35.4, 12.6), radius: const Radius.circular(12.6))
          ..lineTo(-2, 12.6)
          ..cubicTo(-14, 12.6, -18, 5.6, -28, 5.6)
          ..close();
        l
          ..solid(Lit.block(const Rect.fromLTRB(-60, -3.4, -42, 3.4), 3.4), Lit.foil, depth: 2.4)
          ..gloss(const Offset(-56, -1), const Offset(-47, -1), 1.2, 0.9)
          ..solid(
            Lit.soft([(-46, -3.4, 1), (-24, -5, 1), (-24, 5, 1), (-46, 3.4, 1)]),
            white,
            depth: 3,
          )
          ..banded(body, a, [(const Rect.fromLTRB(28, -20, 60, 20), b)])
          ..under(body, 5)
          ..gloss(const Offset(-10, -8.6), const Offset(36, -8.6), 2.2)
          ..solid(
            Lit.block(const Rect.fromLTRB(-12, -5, 23, 8.4), 4),
            Lit.screen,
            depth: -1.4,
            shade: 0.12,
          )
          ..solid(Lit.disc(const Offset(37, 1), 5), Lit.paper, depth: 1.8);
      });
      final healthy = 36.4 + vary(6) * 0.6;
      final read = t == 0 ? healthy : 35 + (healthy - 35) * part(0.1, 0.7, Motion.out);
      l.digits(read.toStringAsFixed(1), const Offset(5.5, 1.8), 8, Lit.night);
    });
  }
}

/// A blood pressure monitor and its arm cuff.
final class _PressurePainter extends _ArtPainter {
  const _PressurePainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    final squeeze = 1 + 0.05 * (swing(0.05, 0.25) + swing(0.3, 0.5) + swing(0.55, 0.75));
    l.turned(const Offset(70, 28), 0, scale: squeeze, () {
      l.still('cuff', () {
        final arm = Lit.disc(Offset.zero, 14);
        final ring = Lit.pierced(Lit.disc(Offset.zero, 25.6), arm);
        final strap = Path()
          ..addArc(Rect.fromCircle(center: Offset.zero, radius: 19.8), -1.15 + vary(6), 1.1);
        l
          ..edge(arm, -4.6, Color.lerp(a, Lit.night, 0.4)!)
          ..fill(ring, a)
          ..stroke(strap, 6.4, b)
          ..under(ring, 4)
          ..glint(Offset.zero, 21, 2.4);
      });
    });
    l.still('monitor', () {
      final tube = Path()
        ..moveTo(86, 46)
        ..cubicTo(94, 58, 92, 76, 70, 77);
      l.stroke(tube, 4, Color.lerp(a, Lit.night, 0.25)!);
      final box = Lit.block(const Rect.fromLTRB(5, 38, 74, 95), 13);
      l
        ..solid(box, white, depth: 5)
        ..solid(
          Lit.block(const Rect.fromLTRB(13, 45.6, 52, 87.4), 6.4),
          Lit.screen,
          depth: -1.6,
          shade: 0.12,
        )
        ..solid(Lit.disc(const Offset(62.4, 77), 6.6), a, depth: 2.4)
        ..glint(const Offset(62.4, 77), 4.2, 1.4)
        ..solid(Lit.disc(const Offset(62.4, 58), 4), b, depth: 1.4)
        // Always a healthy reading.
        ..digits('${108 + (vary(7) * 10).round()}', const Offset(33, 57.6), 14, Lit.night)
        ..digits('${68 + (vary(8) * 10).round()}', const Offset(36.6, 76), 11, Lit.night);
    });
    final beat = 1 + 0.3 * (swing(0.05, 0.2) + swing(0.3, 0.45) + swing(0.55, 0.7));
    l.turned(const Offset(21.6, 76), 0, scale: beat, () => l.fill(Lit.heart(Offset.zero, 4), a));
  }
}

/// A blood sugar meter with a test strip in it.
final class _GlucosePainter extends _ArtPainter {
  const _GlucosePainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    l.turned(const Offset(50, 47), (toss(6) ? 1 : -1) * (0.09 + vary(1) * 0.1), () {
      l.still('meter', () {
        final body = Lit.soft([(-27, -43, 21), (27, -43, 21), (22, 32, 18), (-22, 32, 18)]);
        l
          ..banded(Lit.block(const Rect.fromLTRB(-6.4, 24, 6.4, 50), 2.4), white, [
            (const Rect.fromLTRB(-10, 43, 10, 60), b),
          ])
          ..under(Lit.block(const Rect.fromLTRB(-6.4, 24, 6.4, 50), 2.4), 2)
          ..solid(body, a, depth: 6)
          ..gloss(const Offset(-20.8, -22), const Offset(-19, 8), 2.6)
          ..solid(
            Lit.block(const Rect.fromLTRB(-16, -33, 18, 2), 7),
            Lit.screen,
            depth: -1.8,
            shade: 0.12,
          )
          ..solid(Lit.pill(const Rect.fromLTRB(-10, 11, 11, 21)), b, depth: 2);
      });
      // Counts down while it measures, as real ones do, then shows a healthy reading.
      final left = t == 0 ? 0 : 3 - (part(0, 0.57) * 3).floor();
      final read = 92 + (vary(7) * 14).round();
      l.digits('${left > 0 ? left : read}', const Offset(1.4, -15.4), 14.5, Lit.night);
    });
  }
}

/// A pump bottle for lotions and washes.
final class _PumpPainter extends _ArtPainter {
  const _PumpPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    final press = swing(0.05, 0.45) * 6;
    final blob = part(0.2, 0.45, Motion.out), gone = part(0.6, 0.95, Curves.easeInQuad);
    // The spout points left or right.
    final flip = toss(6);
    double x(double left) => flip ? 101 - left : left;
    if (blob > 0 && gone < 1) {
      l.solid(
        Lit.disc(Offset(x(24), 24 + press + blob * 4 + gone * 34), 4.2 * blob * (1 - gone * 0.4)),
        Color.lerp(b, white, 0.6)!.withValues(alpha: 1 - part(0.85, 0.95)),
        depth: 1.6,
      );
    }
    l.canvas
      ..save()
      ..translate(0, press);
    l.still('head', () {
      l
        ..solid(Lit.block(const Rect.fromLTRB(46.5, 16, 54.5, 40)), Lit.foil, depth: 3)
        ..solid(
          Lit.soft([
            for (final (left, y, r) in const [
              (19.0, 24.0, 2.0), (19.0, 12.0, 6.0), (66.0, 6.0, 5.0), //
              (66.0, 20.0, 5.0), (30.0, 20.0, 3.0), (28.0, 24.0, 2.0),
            ])
              (x(left), y, r),
          ]),
          white,
          depth: 3,
        );
    });
    l.canvas.restore();
    l.still('bottle', () {
      final shoulder = 8 + vary(7) * 12;
      // Straight sides, or wider at the foot.
      final taper = toss(8) ? 6.0 : 0.0;
      final body = Lit.soft([
        (25 - taper * 0.5, 96, 10),
        (25 + taper, 44, shoulder),
        (77 - taper, 44, shoulder),
        (77 + taper * 0.5, 96, 10),
      ]);
      l
        ..cap(const Rect.fromLTRB(38, 32, 63, 47), b)
        ..solid(body, a, depth: 7);
      panel(l, const Rect.fromLTRB(35, 52, 67, 88), r: 6);
      l.gloss(Offset(30.6 + taper * 0.2, 56), Offset(30.6 - taper * 0.5, 86), 2.6);
    });
  }
}

/// A rolled bandage seen from its end, with the tail ready to pull.
final class _RollPainter extends _ArtPainter {
  const _RollPainter(super.look, super.t, super.stills);

  static const _at = Offset(43, 47), _outer = 40.0, _layer = 6.8;

  /// A point on the roll after [turns] turns inwards from where the tail leaves it.
  static Offset _wound(double turns) =>
      _at + Offset.fromDirection(math.pi / 2 + turns * 2 * math.pi, _outer - _layer * turns);

  static final _outline = [for (var i = 0; i <= 90; i++) _wound(i / 90)];
  static final _inside = () {
    final path = Path();
    for (var i = 0; i <= 240; i++) {
      final at = _wound(1 + i / 90);
      i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
    }
    return path;
  }();

  @override
  void draw(Lit l) {
    final cloth = Color.lerp(b, white, 0.72)!;
    final lift = swing(0.05, 0.6) * 9;
    final bottom = _at.dy + _outer;
    final end = 84 + vary(6) * 12, core = 11.4 + vary(7) * 4;
    // Some are woven with a coloured thread along the edge.
    final thread = toss(8) ? a.withValues(alpha: 0.5) : Colors.black.withValues(alpha: 0.13);
    final shape = Path()
      ..addPolygon(_outline, false)
      ..cubicTo(
        62,
        bottom - _layer,
        74,
        bottom - _layer - lift * 0.4,
        end,
        bottom - _layer - 1 - lift,
      )
      ..lineTo(end, bottom - 1 - lift)
      ..cubicTo(74, bottom - lift * 0.4, 62, bottom, _at.dx, bottom)
      ..close();
    l
      ..solid(shape, cloth, depth: 3.2)
      ..still('roll', () {
        l
          ..stroke(_inside, 1.5, thread)
          ..glint(_at, _outer - 5, 2.6, 0.9, 1)
          ..solid(Lit.disc(_at, core), a, depth: 3.4)
          ..glint(_at, core - 3.4, 1.7)
          ..fill(Lit.disc(_at, core * 0.49), Color.lerp(a, Lit.night, 0.55)!);
      });
  }
}

/// A flat pack of wipes with the next one ready.
final class _WipesPainter extends _ArtPainter {
  const _WipesPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    final up = vary(8) * 7 + swing(0.05, 0.6) * 6;
    // The tissue leans one way or the other, and the label is set the other way round.
    final flip = toss(6);
    double x(double left) => flip ? 100 - left : left;
    l.still('pack', () {
      final pack = Lit.block(const Rect.fromLTRB(4, 42, 96, 95), 10);
      // Some have pale ends where the pack is sealed.
      final ends = toss(7) ? Color.lerp(a, b, 0.6)! : a;
      l
        ..banded(pack, a, [
          (const Rect.fromLTRB(0, 0, 15, 100), ends),
          (const Rect.fromLTRB(85, 0, 100, 100), ends),
        ])
        ..under(pack, 5)
        ..gloss(const Offset(15, 47.4), const Offset(74, 47.4), 2.4);
      for (var y = 50.0; y < 90; y += 4) {
        l
          ..groove(Offset(7, y), Offset(10.4, y), 1.1)
          ..groove(Offset(89.4, y), Offset(92.8, y), 1.1);
      }
      l
        ..solid(Lit.block(const Rect.fromLTRB(21, 52, 79, 88), 11), b, depth: 3)
        ..fill(Lit.pill(const Rect.fromLTRB(30, 57, 70, 69)), Color.lerp(a, Lit.night, 0.45)!)
        ..words(Offset(flip ? 30.6 : 47.4, 75), [22, 14], 2.4, ink);
      mark(l, Offset(x(50 - 13 * l.detail), 78.6), 6, a, Lit.paper, angle: 0);
    });
    final wipe = Path()
      ..moveTo(x(35), 64)
      ..cubicTo(x(33), 48, x(22), 40 - up, x(27), 22 - up)
      ..cubicTo(x(38), 27 - up, x(42), 12 - up, x(53), 16 - up)
      ..cubicTo(x(60), 18 - up, x(66), 12 - up, x(73), 17 - up)
      ..cubicTo(x(75), 36 - up, x(66), 46, x(65), 64)
      ..cubicTo(x(56), 67, x(44), 67, x(35), 64)
      ..close();
    Path fold(double from, double bend, double to) => Path()
      ..moveTo(x(from), 60)
      ..quadraticBezierTo(x(bend), 43, x(to), 31 - up);
    final crease = Colors.black.withValues(alpha: 0.09);
    l
      ..solid(wipe, white, depth: 4)
      ..stroke(fold(47, 41, 44), 1.5, crease)
      ..stroke(fold(56, 60, 58), 1.5, crease);
  }
}

/// Two sticking plasters, crossed.
final class _PlasterPainter extends _ArtPainter {
  const _PlasterPainter(super.look, super.t, super.stills);

  void _plaster(Lit l, Color color, {bool pad = true}) {
    l
      ..solid(Lit.pill(const Rect.fromLTRB(-47, -14.5, 47, 14.5)), color, depth: 3.6)
      ..gloss(const Offset(-36, -9), const Offset(-18, -9), 2.2);
    if (pad) {
      l.solid(
        Lit.block(const Rect.fromLTRB(-15, -11, 15, 11), 4),
        Color.lerp(color, Lit.paper, 0.5)!,
        depth: 1.2,
      );
    }
    for (final side in const [-1, 1]) {
      for (final (x, y) in const [
        (22.0, -5.5), (22.0, 1.5), (22.0, 8.0), (29.0, -5.5), //
        (29.0, 1.5), (29.0, 8.0), (36.0, -3.0), (36.0, 4.5),
      ]) {
        l.fill(Lit.disc(Offset(x * side, y), 1.3), Colors.black.withValues(alpha: 0.14));
      }
    }
  }

  @override
  void draw(Lit l) {
    final tap = swing(0.05, 0.45) * 0.1 - swing(0.45, 0.8) * 0.03;
    // Which way the top one lies.
    final way = toss(6) ? 1.0 : -1.0;
    final back = way * (0.54 + vary(1) * 0.18), front = -way * (0.64 + vary(2) * 0.18 + tap);
    l
      ..still('back', () => l.turned(const Offset(50, 50), back, () => _plaster(l, a, pad: false)))
      ..turned(const Offset(50, 50), front, () => l.still('front', () => _plaster(l, b)));
  }
}

/// A fingertip oximeter with a dark screen. Its heart keeps the pulse.
final class _OximeterPainter extends _ArtPainter {
  const _OximeterPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    l.turned(const Offset(50, 49), (toss(6) ? 1 : -1) * (0.05 + vary(1) * 0.1), () {
      l.still('clip', () {
        final top = Lit.block(const Rect.fromLTRB(-30, -45, 28, 40), 18);
        l
          ..solid(Lit.block(const Rect.fromLTRB(-26, -38, 32, 46), 18), b, depth: 5)
          ..solid(top, a, depth: 5)
          // Where the finger goes in.
          ..inside(
            top,
            () => l.fill(Lit.disc(const Offset(-1, 45), 15), Color.lerp(a, Lit.night, 0.6)!),
          )
          ..solid(Lit.block(const Rect.fromLTRB(-20, -33, 18, 7), 7), Lit.night, depth: 0.1)
          ..digits('${97 + (vary(7) * 2).round()}', const Offset(-1, -17), 16, Lit.screen)
          ..fill(Lit.pill(const Rect.fromLTRB(-3, -2.6, 13, 0.6)), b)
          ..solid(Lit.pill(const Rect.fromLTRB(-8, 13, 6, 21)), b, depth: 2)
          ..gloss(const Offset(-25, -22), const Offset(-25, 14), 2.4);
      });
      final beat = 1 + 0.3 * (swing(0.05, 0.2) + swing(0.3, 0.45) + swing(0.55, 0.7));
      l.turned(const Offset(-11, -1.2), 0, scale: beat, () {
        l.fill(Lit.heart(Offset.zero, 3.6), b);
      });
    });
  }
}

/// A nebuliser: the compressor, its tube, and the mask breathing out mist.
final class _NebuliserPainter extends _ArtPainter {
  const _NebuliserPainter(super.look, super.t, super.stills);

  static const _mist = [
    (x: 42.0, y: 30.0, r: 3.2), (x: 36.0, y: 20.0, r: 2.8), (x: 30.0, y: 33.0, r: 2.8), //
    (x: 25.0, y: 23.0, r: 2.4), (x: 28.0, y: 11.0, r: 2.0), (x: 18.0, y: 34.0, r: 2.0),
    (x: 14.0, y: 20.0, r: 1.7),
  ];

  @override
  void draw(Lit l) {
    final fog = Color.lerp(a, Lit.paper, 0.45)!;
    for (final (i, m) in _mist.indexed) {
      // At rest the mist hangs in the air. Breathing sends a wave through it.
      final wave = swing(0.05 + i * 0.07, 0.4 + i * 0.07);
      final at = Offset(m.x + vary(i + 10) * 3 - wave * 3, m.y + vary(i + 20) * 3);
      l.fill(Lit.disc(at, m.r * (0.85 + vary(i + 30) * 0.35 + wave * 0.5)), fog);
    }
    l.still('machine', () {
      final tube = Path()
        ..moveTo(71, 60)
        ..cubicTo(72, 76, 96, 66, 92, 82)
        ..cubicTo(89, 93, 72, 86, 56, 84);
      final cushion = Lit.soft([(71, -7, 10), (106, 53, 11), (36, 53, 11)]);
      final shell = Lit.soft([(71, 10, 6), (91, 45, 7), (51, 45, 7)]);
      l
        ..stroke(tube, 4.4, Color.lerp(b, Lit.night, 0.2)!)
        ..solid(Lit.block(const Rect.fromLTRB(63, 46, 79, 65), 4), b, depth: 3)
        ..solid(cushion, b, depth: 5)
        ..fill(shell, Color.lerp(b, Lit.paper, 0.6)!)
        ..gloss(const Offset(63.6, 13.4), const Offset(50, 37), 2.6, 0.75);
      for (final x in const [66.0, 71.0, 76.0]) {
        l.line(Offset(x, 34), Offset(x, 39.4), 2.2, Color.lerp(a, b, 0.3)!);
      }
      l
        ..solid(Lit.block(const Rect.fromLTRB(4, 50, 62, 96), 13), a, depth: 6)
        ..gloss(const Offset(16, 56), const Offset(43, 56), 2.6)
        ..solid(Lit.disc(const Offset(47.4, 74), 7.4), b, depth: 2.6)
        ..line(
          const Offset(47.4, 74),
          const Offset(47.4, 74) + Offset.fromDirection(-math.pi * (0.1 + vary(6) * 0.8), 5),
          2,
          Lit.night.withValues(alpha: 0.5),
        );
      for (var y = 67.0; y < 84; y += 6.4) {
        l.line(Offset(13, y), Offset(31, y), 3, Color.lerp(a, Lit.night, 0.4)!);
      }
    });
  }
}

/// A first-aid box.
final class _KitPainter extends _ArtPainter {
  const _KitPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    final hop = swing(0.05, 0.4);
    final lean = -0.05 + vary(1) * 0.1;
    final rock = swing(0.05, 0.25) * -0.05 + swing(0.4, 0.6) * 0.02;
    l.turned(Offset(50, 94 - hop * 5), lean + rock, () {
      l.canvas.translate(-50, -94);
      l.still('box', () => l.aidBox(a, b));
    });
  }
}

/// A soft plastic pack with its contents pictured on the front: diapers or pads.
final class _SoftPackPainter extends _ArtPainter {
  const _SoftPackPainter(super.look, super.t, super.stills, {this.pads = false});

  final bool pads;

  static final _diaper = Path()
    ..moveTo(-20, -15)
    ..lineTo(20, -15)
    ..lineTo(20, -5)
    ..cubicTo(10, -3, 7, 6, 7.4, 14)
    ..quadraticBezierTo(0, 18, -7.4, 14)
    ..cubicTo(-7, 6, -10, -3, -20, -5)
    ..close();
  static final _pad = Path.combine(
    PathOperation.union,
    Lit.pill(const Rect.fromLTRB(-8.4, -20, 8.4, 20)),
    Lit.block(const Rect.fromLTRB(-16, -7.4, 16, 7.4), 6),
  );

  @override
  void draw(Lit l) {
    final squeeze = swing(0.05, 0.4) * 0.05 - swing(0.4, 0.7) * 0.02;
    l.turned(const Offset(50, 96), -0.05 + vary(1) * 0.1, () {
      l.canvas
        ..scale(1 + squeeze * 0.5, 1 - squeeze)
        ..translate(-50, -96);
      l.still('pack', () {
        final neck = Lit.soft([(27, 5, 5), (73, 5, 5), (80, 30, 4), (20, 30, 4)]);
        final pack = Lit.soft([
          (18, 22, 11),
          (82, 22, 11),
          (90, 60, 40),
          (87, 96, 11),
          (13, 96, 11),
          (10, 60, 40),
        ]);
        final window = Lit.disc(const Offset(50, 61), 26);
        l
          ..solid(neck, Color.lerp(a, Lit.night, 0.16)!, depth: 3)
          ..fill(Lit.pill(const Rect.fromLTRB(39, 10, 61, 17)), Color.lerp(a, Lit.night, 0.55)!)
          ..banded(pack, a, [
            (
              toss(6) ? const Rect.fromLTRB(0, 76, 100, 100) : const Rect.fromLTRB(0, 0, 100, 44),
              b,
            ),
          ])
          ..under(pack, 6)
          ..gloss(const Offset(20.4, 38), const Offset(19, 72), 2.8)
          ..solid(window, Color.lerp(b, Lit.paper, 0.36)!, depth: -2);
        l.turned(const Offset(50, 61), pads ? 0.5 : 0, () {
          l.solid(pads ? _pad : _diaper, Lit.paper, depth: 2.6);
          if (pads) {
            l.stroke(
              Lit.pill(const Rect.fromLTRB(-4.4, -14.6, 4.4, 14.6)),
              1.5,
              a.withValues(alpha: 0.55),
            );
          } else {
            l
              ..fill(Lit.block(const Rect.fromLTRB(-20, -15, 20, -10.6)), a)
              ..fill(Lit.pill(const Rect.fromLTRB(-19, -8.6, -10, -5)), a)
              ..fill(Lit.pill(const Rect.fromLTRB(10, -8.6, 19, -5)), a);
          }
        });
      });
    });
  }
}

/// A closed carton.
final class _CartonPainter extends _ArtPainter {
  const _CartonPainter(super.look, super.t, super.stills);

  @override
  void draw(Lit l) {
    final hop = swing(0.05, 0.45) * 4;
    l.turned(Offset(50, 52 - hop), -0.08 + vary(1) * 0.16, () {
      l.still('box', () {
        final front = Lit.block(const Rect.fromLTRB(-35, -42, 25, 42), 2);
        final side = Lit.soft([(24, -42, 0), (36, -42, 2), (36, 42, 2), (24, 42, 0)]);
        const foot = Rect.fromLTRB(-50, 16, 50, 60);
        l
          ..banded(side, Color.lerp(a, Lit.night, 0.28)!, [(foot, Color.lerp(b, Lit.night, 0.2)!)])
          ..banded(front, a, [(foot, b)]);
        panel(l, const Rect.fromLTRB(-25, -22, 15, 27), r: 6);
        l
          ..groove(const Offset(-33, -33), const Offset(23.4, -33), 1, 0.18)
          ..inside(
            front,
            () => l.fill(Lit.disc(const Offset(-5, -42), 5), Color.lerp(a, Lit.night, 0.45)!),
          )
          ..under(front, 2.6)
          ..gloss(const Offset(-30, -28), const Offset(-30, 36), 2.4);
      });
    });
  }
}

/// A product's picture on a soft well tinted with its own colours, for shelves, search
/// results and the top of the product page.
///
/// It says what a shopper must know before tapping: a badge when a prescription is needed or
/// when it is not for young children, and a ribbon over a grey picture when it is out of stock.
/// Set [hero] on both screens and it flies from one to the other.
class MedicineTile extends StatelessWidget {
  const MedicineTile({
    super.key,
    required this.product,
    this.size = 96,
    this.hero = false,
    this.alive = false,
  });

  final Product product;

  /// Width and height. Corners, badge and ribbon follow it. Below about 64 the words on them
  /// get very small, so say the same in the text beside it.
  final double size;

  /// Fly to the same product's tile on the next screen. Only one tile per product on each
  /// screen may set this.
  final bool hero;

  /// Lets the picture move a little every few seconds. For the product page.
  final bool alive;

  /// The soft colour behind a pack: its own hue, always pale in light and deep in dark, so
  /// the pack stands out whatever its colours are.
  static Color wellOf(Product product, Brightness brightness) =>
      wellFor(Color(product.colorA), Color(product.colorB), brightness);

  /// The same for a pack of which only the two colours are known, such as one in an order.
  static Color wellFor(Color a, Color b, Brightness brightness) {
    double grey(Color c) => HSLColor.fromColor(c).saturation < 0.12 ? 1 : 0;
    // A grey has no hue to borrow. If both are grey the well takes the app's own faint green.
    final hue = grey(a) == 0 ? HSLColor.fromColor(a).hue : HSLColor.fromColor(b).hue;
    final (from, strength) = grey(a) + grey(b) == 2 ? (150.0, 0.25) : (hue, 1.0);
    final light = math.max(a.computeLuminance(), b.computeLuminance());
    final dark = math.min(a.computeLuminance(), b.computeLuminance());
    return switch (brightness) {
      // A white pack needs a slightly deeper well, and a navy one a slightly paler.
      Brightness.light => HSLColor.fromAHSL(
        1,
        from,
        0.48 * strength,
        0.9 - 0.06 * ((dark - 0.6) / 0.3).clamp(0, 1),
      ),
      Brightness.dark => HSLColor.fromAHSL(
        1,
        from,
        0.26 * strength,
        0.2 + 0.12 * (1 - light / 0.08).clamp(0, 1),
      ),
    }.toColor();
  }

  @override
  Widget build(BuildContext context) {
    final face = _TileFace(product: product, alive: alive);
    return SizedBox.square(
      dimension: size,
      // A picture crossing the whole screen is exactly what "less movement" asks to leave out.
      child: !hero || Motion.reduced(context)
          ? face
          : Hero(
              tag: 'product-${product.id}',
              // Width and height grow together, or the tile would be stretched on the way.
              createRectTween: (from, to) => MaterialRectCenterArcTween(begin: from, end: to),
              flightShuttleBuilder: (_, flight, direction, _, _) => AnimatedBuilder(
                animation: flight,
                builder: (context, child) {
                  final t = direction == HeroFlightDirection.push ? flight.value : 1 - flight.value;
                  return Transform.rotate(
                    // Leans into the flight, swings back a little past upright and settles.
                    angle: -0.17 * math.sin(t * math.pi * 1.6) * (1 - t),
                    child: child,
                  );
                },
                // Text needs a Material above it, and there is none between two pages.
                child: Material(
                  type: MaterialType.transparency,
                  child: _TileFace(product: product, flying: true),
                ),
              ),
              child: face,
            ),
    );
  }
}

/// Everything on a [MedicineTile], drawn to fill whatever room it gets.
class _TileFace extends StatelessWidget {
  const _TileFace({required this.product, this.alive = false, this.flying = false});

  final Product product;
  final bool alive;

  /// On its way between two pages, and a different size on every frame.
  final bool flying;

  static Color _faded(int argb) {
    final hsl = HSLColor.fromColor(Color(argb));
    return hsl
        .withSaturation(hsl.saturation * 0.08)
        .withLightness(0.35 + hsl.lightness * 0.5)
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final inStock = product.inStock;
    return LayoutBuilder(
      builder: (context, box) {
        final side = box.biggest.shortestSide;
        final radius = BorderRadius.circular((side * 0.26).clamp(Corner.s, Corner.l));
        final art = MedicineArt(
          form: product.form,
          a: inStock ? Color(product.colorA) : _faded(product.colorA),
          b: inStock ? Color(product.colorB) : _faded(product.colorB),
          seed: MedicineArt.seedOf(product.id),
          hint: '${product.name} ${product.pack}',
          size: side * 0.82,
          alive: alive && inStock,
          onWell: true,
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: inStock ? MedicineTile.wellOf(product, pal.brightness) : pal.sunken,
            borderRadius: radius,
          ),
          // The marks follow the person's text size, but never so far that they hide the pack.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: (side / 43).clamp(1, 1.3),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Its size changes on every frame of a flight, so there it is drawn directly.
                flying
                    ? CustomPaint(
                        size: Size.square(art.size),
                        painter: art._kind.painter(art._look(pal.brightness)),
                      )
                    : art,
                if (!inStock)
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: radius,
                      child: _Ribbon(side: side),
                    ),
                  ),
                // For a medicine on prescription the doctor decides about the age too.
                if (product.needsRx || product.fromYears != null)
                  Positioned(
                    top: side * 0.06,
                    left: side * 0.06,
                    child: _Badge(
                      product.needsRx ? 'Rx' : '${product.fromYears}+',
                      spoken: product.needsRx
                          ? 'Prescription needed'
                          : 'From ${product.fromYears} years',
                      height: (side * 0.2).clamp(15, 26),
                      onArt: true,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Runs across the lower right corner of a tile of the given [side].
class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.side});

  final double side;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final thick = MediaQuery.textScalerOf(context).scale((side * 0.18).clamp(14, 30));
    return Transform.translate(
      offset: Offset(side * 0.11, side * 0.11),
      child: Transform.rotate(
        angle: -math.pi / 4,
        child: Center(
          child: OverflowBox(
            maxWidth: side * 1.5,
            minWidth: side * 1.5,
            child: Container(
              height: thick,
              color: pal.muted,
              padding: EdgeInsets.symmetric(horizontal: side * 0.27, vertical: thick * 0.18),
              child: FittedBox(
                child: Text(
                  'Out of stock',
                  textScaler: TextScaler.noScaling,
                  style: context.text.labelMedium!.copyWith(color: pal.surface, height: 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The mark on anything that cannot be sold without a prescription. [MedicineTile] already
/// wears one. Use it alone beside a name where there is no picture.
class RxBadge extends StatelessWidget {
  const RxBadge({super.key, this.height = 20});

  /// Before the person's text size, which it follows.
  final double height;

  @override
  Widget build(BuildContext context) =>
      _Badge('Rx', spoken: 'Prescription needed', height: height, onArt: false);
}

/// Two or three signs in a small capsule: "Rx", or "12+" for what is not for children.
class _Badge extends StatelessWidget {
  const _Badge(this.signs, {required this.spoken, required this.height, required this.onArt});

  final String signs;
  final String spoken;
  final double height;

  /// On a picture it is plain, so it stands out from any pack. On a card that would vanish.
  final bool onArt;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, front) = onArt ? (pal.surface, pal.ink) : (pal.infoSoft, pal.info);
    final tall = MediaQuery.textScalerOf(context).scale(height);
    return Semantics(
      label: spoken,
      child: ExcludeSemantics(
        child: Container(
          height: tall,
          padding: EdgeInsets.symmetric(horizontal: tall * 0.36),
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: back),
          child: Center(
            widthFactor: 1,
            child: Text(
              signs,
              textScaler: TextScaler.noScaling,
              style: numberStyle(tall * 0.58, color: front).copyWith(height: 1),
            ),
          ),
        ),
      ),
    );
  }
}
