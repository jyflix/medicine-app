import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'medicine_art.dart';

/// A painted snapshot of a paper prescription, standing in for a photo in the demo. Show it
/// wherever a prescription's photo starts with `sample:`.
///
/// `sample:1`, `sample:2` and `sample:3` are the three a customer can pick from. What the
/// doctor wrote matches the medicines the demo dispenses for that sample. The third one is
/// photographed badly on purpose: its date and stamp run off the bottom. Records of the demo's
/// other customers spell out what is on their paper, see `demoPaper` in pharmacy_core.
///
/// It takes a 3:4 shape when it may choose, and otherwise fills its box like a photo that
/// covers it. Every line is drawn, so it stays sharp however far someone zooms in.
class SamplePrescription extends StatelessWidget {
  const SamplePrescription(this.photo, {super.key});

  /// The photo reference in the record.
  final String photo;

  /// Whether [photo] is the name of one of these, and not the id of a real photo.
  static bool standsFor(String photo) => photo.startsWith('sample:');

  @override
  Widget build(BuildContext context) {
    final sheet = _Sheet.of(photo);
    return Semantics(
      image: true,
      label: 'Sample prescription from ${sheet.doctor}: ${sheet.says}',
      child: AspectRatio(
        aspectRatio: _width / _height,
        child: CustomPaint(painter: _PhotoPainter(sheet, MediaQuery.devicePixelRatioOf(context))),
      ),
    );
  }
}

// Every drawing below is measured in a photo of this size.
const _width = 300.0, _height = 400.0;

/// What a doctor wrote: each medicine with how to take it, and for how long.
typedef _Orders = ({List<(String medicine, String dose)> lines, String days});

const _Orders _month = (
  lines: [
    ('Tab Metformin 500', '1 - 0 - 1'),
    ('Tab Telmisartan 40', '1 - 0 - 0'),
    ('Tab Atorvastatin 10', '0 - 0 - 1'),
  ],
  days: '30 days',
);
const _Orders _infection = (
  lines: [
    ('Tab Azithromycin 500', '1 - 0 - 0  × 5 days'),
    ('Tab Cetirizine 10', '0 - 0 - 1  × 10 days'),
  ],
  days: '',
);

/// One painted prescription: who wrote it, what a screen reader says about it, and its picture.
final class _Sheet {
  _Sheet(this.doctor, this.says, this._draw);

  /// The sheet for a photo reference. Drawn once for as long as the app runs.
  factory _Sheet.of(String photo) => _sheets[photo] ??= switch (photo) {
    'sample:1' => _Sheet(
      'Dr. S. Hegde',
      'metformin 500, telmisartan 40 and atorvastatin 10, for 30 days.',
      (photo, doctor) => _clinic(photo, doctor, _month),
    ),
    'sample:2' => _Sheet(
      'Dr. Anita Paul',
      'azithromycin 500 for 5 days and cetirizine 10 for 10 days.',
      (photo, doctor) => _practice(photo, doctor, _infection, 'Review in 5 days'),
    ),
    'sample:3' => _Sheet(
      'Dr. K. Srinivas',
      'salbutamol inhaler, 2 puffs when needed. The date and stamp are cut off.',
      _pad,
    ),
    _ => _Sheet._written(photo.substring('sample:'.length).split('|')),
  };

  /// For the sheets that spell out what is on them: the doctor, for how long, and then each
  /// medicine with how to take it.
  factory _Sheet._written(List<String> words) {
    final [doctor, days, ...rest] = [...words, if (words.length < 2) ''];
    final _Orders orders = (
      lines: [for (var i = 0; i + 1 < rest.length; i += 2) (rest[i], rest[i + 1])],
      days: days,
    );
    // The same doctor always writes on the same paper.
    return _Sheet(
      doctor,
      '${[for (final (name, _) in orders.lines) name.split(' ').skip(1).join(' ')].join(', ')}. '
      '$days.',
      switch (doctor) {
        // This paper always shows the inhaler. In the demo he prescribes nothing else.
        'Dr. K. Srinivas' => (photo, doctor) => _pad(photo, doctor, whole: true),
        'Dr. Anita Paul' => (photo, doctor) => _practice(photo, doctor, orders),
        'Dr. S. Hegde' => (photo, doctor) => _clinic(photo, doctor, orders, age: 'uv'),
        _ => (photo, doctor) => _clinic(
          photo,
          doctor,
          orders,
          desk: const Color(0xFF9FB4A6),
          main: const Color(0xFF8A3B62),
          spot: const Color(0xFFF2B8A0),
          angle: 0.024,
          age: 'uv',
          sign: _menonSign,
        ),
      },
    );
  }

  static final _sheets = <String, _Sheet>{};

  final String doctor;
  final String says;
  final void Function(_Snapshot photo, String doctor) _draw;

  /// Drawn once and replayed at any scale, so growing from a thumbnail costs nothing.
  late final ui.Picture picture = () {
    final recorder = ui.PictureRecorder();
    _draw(_Snapshot(Canvas(recorder)), doctor);
    return recorder.endRecording();
  }();

  final _copies = <int, ui.Image>{};

  /// A small copy for thumbnails, halved [times] times. Handwriting is thousands of short
  /// curves, too much for a list of prescriptions to draw while it scrolls.
  ui.Image copy(int times) => _copies[times] ??= () {
    final parts = 1 << times;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(1 / parts)
      ..drawPicture(picture);
    final small = recorder.endRecording();
    final image = small.toImageSync(_width ~/ parts, _height ~/ parts);
    small.dispose();
    return image;
  }();
}

class _PhotoPainter extends CustomPainter {
  const _PhotoPainter(this.sheet, this.ratio);

  final _Sheet sheet;

  /// Real pixels to a logical one.
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.max(size.width / _width, size.height / _height);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      // A wide box shows the upper part, where the name and the first medicine are.
      ..translate((size.width - _width * scale) / 2, (size.height - _height * scale) * 0.05)
      ..scale(scale);
    final sharp = scale * ratio;
    if (sharp > 1) {
      canvas.drawPicture(sheet.picture);
    } else {
      final copy = sheet.copy(sharp > 0.5 ? 0 : (sharp > 0.25 ? 1 : 2));
      canvas.drawImageRect(
        copy,
        Rect.fromLTWH(0, 0, copy.width.toDouble(), copy.height.toDouble()),
        const Rect.fromLTWH(0, 0, _width, _height),
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PhotoPainter old) => old.sheet != sheet || old.ratio != ratio;
}

/// A tidy clinic letterhead, folded once. Medicines for a month or so.
void _clinic(
  _Snapshot photo,
  String doctor,
  _Orders orders, {
  Color desk = const Color(0xFFD9B594),
  Color main = const Color(0xFF0B7A6B),
  Color spot = const Color(0xFFF5C243),
  double angle = -0.02,
  String age = '68',
  String sign = _hegdeSign,
}) {
  const pen = Color(0xFF2B3FA6);
  final (:lines, :days) = orders;
  photo
    ..desk(desk, boards: 3)
    ..paper(const Rect.fromLTWH(19, 15, 262, 370), angle: angle, fold: 195.6, () {
      Lit(photo.canvas).capsule(const Offset(34, 36), 13.5, main, spot);
      photo
        ..type(doctor, const Offset(58, 19), 16.5, main)
        ..bars(const Offset(58, 44), const [92, 64], main, alpha: 0.4)
        ..bars(
          const Offset(246, 24),
          doctor.length > 13 ? const [24, 18, 21] : const [46, 38, 42],
          main,
          alpha: 0.28,
          end: true,
        )
        ..rule(16, 176, 66, main, 3)
        ..rule(180, 246, 66, spot, 3)
        ..field('Patient', 16, 42, 138, 90, pen, 'Lurnumru Rmun')
        ..field('Age', 146, 162, 184, 90, pen, age)
        ..field('Date', 192, 210, 248, 90, pen, '1u/v/2n')
        ..rx(const Offset(18, 106), 0.82, main);
      for (final (i, (name, dose)) in lines.indexed) {
        photo
          ..write('${i + 1})', Offset(52, 131.0 + i * 41), 6.4, pen, seed: i)
          ..write(name, Offset(67, 131.0 + i * 41), 7.4, pen, seed: i + 3)
          ..write(dose, Offset(82, 148.0 + i * 41), 6.2, pen, seed: i + 7);
      }
      // How long, beside everything it goes for.
      final height = lines.length * 41.0 - 11, middle = 118 + height / 2;
      final number = days.split(' ').first, unit = days.substring(number.length).trim();
      photo
        ..brace(const Offset(205, 118), height, pen)
        ..write(number, Offset(219, middle - 2), 7, pen, seed: 4)
        ..write(unit, Offset(217, middle + 15), 6.4, pen, seed: 5)
        ..stamp(const Offset(64, 296), 34, const Color(0xFF6A3FB0), -0.24)
        ..sign(sign, const Offset(158, 302), 0.86, pen)
        ..rule(150, 246, 318, Lit.night, 0.7, 0.35)
        ..type('Signature', const Offset(150, 321), 6.4, Lit.night, alpha: 0.6)
        ..rule(16, 246, 344, main, 0.8, 0.4)
        ..bars(const Offset(131, 350), const [150, 96], main, alpha: 0.28, middle: true);
    });
}

/// A blue sheet with a side panel and ruled lines, folded in four.
void _practice(_Snapshot photo, String doctor, _Orders orders, [String note = '']) {
  const blue = Color(0xFF2857B8), pale = Color(0xFFE4ECFB), pen = Color(0xFF1F2A44);
  photo
    ..desk(const Color(0xFF3E6F73), weave: true)
    ..paper(
      const Rect.fromLTWH(17, 17, 266, 368),
      angle: 0.026,
      fold: 190,
      foldAcross: 133,
      bleed: const [(Rect.fromLTRB(-9, 60, 58, 380), pale), (Rect.fromLTRB(-9, -9, 280, 66), blue)],
      () {
        photo
          ..mark(Lit.disc(const Offset(33, 33), 15), Lit.paper)
          ..mark(Lit.plus(const Offset(33, 33), 9, 6), blue)
          ..type(doctor, const Offset(60, 15), 17.5, Lit.paper)
          ..bars(const Offset(60, 41), const [104, 76], Lit.paper, alpha: 0.6)
          ..field('Patient', 68, 93, 168, 88, pen, 'Kurnnrum Rmun')
          ..field('Date', 176, 194, 252, 88, pen, '2n/1u/2v');
        for (final (y, widths) in const [
          (84.0, [34.0, 26.0, 30.0]), (118.0, [30.0, 36.0]), //
          (146.0, [36.0, 24.0, 32.0, 28.0]), (188.0, [28.0, 34.0]),
        ]) {
          photo.bars(Offset(12, y), widths, blue, alpha: 0.3);
        }
        for (var y = 142.0; y < 280; y += 22) {
          photo.rule(68, 252, y, blue, 0.6, 0.28);
        }
        for (final (i, (name, dose)) in orders.lines.indexed) {
          photo
            ..write(name, Offset(78, 161 + i * 45), 8.2, pen, seed: 11 + i * 2, slant: 0.1)
            ..write(dose, Offset(100, 183 + i * 44), 7, pen, seed: 12 + i * 2, slant: 0.1);
        }
        photo
          ..write(note, const Offset(78, 262), 6.6, pen, seed: 15, slant: 0.1)
          ..rx(const Offset(68, 100), 0.7, blue)
          ..sign(_paulSign, const Offset(166, 318), 0.9, pen)
          ..stamp(const Offset(132, 316), 35, const Color(0xFFC03A56), 0.2)
          ..rule(164, 252, 336, Lit.night, 0.7, 0.35)
          ..type('Signature', const Offset(164, 339), 6.4, Lit.night, alpha: 0.6);
      },
    );
}

/// A small sheet torn from a pad, for an inhaler. Photographed too close, unless [whole].
void _pad(_Snapshot photo, String doctor, {bool whole = false}) {
  const plum = Color(0xFF7D2E4F), pen = Color(0xFF1D46B4);
  photo
    ..desk(const Color(0xFF55606B))
    ..paper(
      whole ? const Rect.fromLTWH(32, 16, 236, 366) : const Rect.fromLTWH(30, 28, 236, 420),
      angle: whole ? 0.03 : -0.055,
      color: const Color(0xFFFFF7DF),
      torn: true,
      () {
        photo
          ..mark(Lit.heart(const Offset(118, 32), 9), plum)
          ..type(doctor, const Offset(118, 43), 16, plum, middle: true)
          ..bars(const Offset(118, 67), const [84, 58], plum, alpha: 0.36, middle: true)
          ..rule(18, 218, 88, plum, 1.6)
          ..rule(18, 218, 91.6, plum, 0.6)
          ..field('Patient', 18, 44, 160, 112, pen, 'Vnrumun Rumr')
          ..field('Age', 170, 186, 218, 112, pen, whole ? 'uv' : '7')
          ..rx(const Offset(20, 128), 1, plum)
          ..write('Salbutamol', const Offset(64, 160), 11, pen, seed: 21, slant: 0.36, nib: 0.13)
          ..write('inhaler', const Offset(92, 189), 11, pen, seed: 22, slant: 0.36, nib: 0.13)
          ..write('100 mcg', const Offset(66, 218), 7.6, pen, seed: 23, slant: 0.36, nib: 0.13)
          ..write(
            '2 puffs when needed',
            const Offset(44, 248),
            8.2,
            pen,
            seed: 24,
            slant: 0.36,
            nib: 0.13,
          )
          ..sign(_srinivasSign, const Offset(120, 300), 1, pen)
          ..rule(116, 218, 318, Lit.night, 0.7, 0.35)
          ..type('Signature', const Offset(116, 321), 6.4, Lit.night, alpha: 0.6)
          ..stamp(Offset(66, whole ? 306 : 350), whole ? 34 : 37, const Color(0xFF1F7A5C), -0.1)
          ..field('Date', 124, 142, 218, whole ? 346 : 377, pen, '1v/1u/2n');
      },
    );
}

/// Paints one photo: the desk, the paper, what is printed on it and what is written on it.
final class _Snapshot {
  _Snapshot(this.canvas);

  final Canvas canvas;
  Color _paper = Lit.paper;

  /// What the paper lies on.
  void desk(Color color, {int boards = 0, bool weave = false}) {
    canvas.drawRect(const Rect.fromLTWH(0, 0, _width, _height), Paint()..color = color);
    final seam = Paint()
      ..color = Colors.black.withValues(alpha: 0.09)
      ..strokeWidth = 1.4;
    for (var i = 1; i < boards; i++) {
      final x = _width * i / boards;
      canvas.drawLine(Offset(x, 0), Offset(x, _height), seam);
    }
    if (!weave) return;
    seam.strokeWidth = 5;
    for (var y = 14.0; y < _height; y += 26) {
      canvas.drawLine(Offset(0, y), Offset(_width, y), seam);
    }
    for (var x = 14.0; x < _width; x += 26) {
      canvas.drawLine(Offset(x, 0), Offset(x, _height), seam);
    }
  }

  /// A sheet torn from a pad along its row of holes.
  static Path _tornOff(Size size) {
    final path = Path()..moveTo(0, 0);
    for (var x = 6.0; x < size.width - 3; x += 9.3) {
      path
        ..lineTo(x - 2.6, 0)
        ..arcToPoint(Offset(x + 2.6, 0), radius: const Radius.circular(2.6), clockwise: false);
    }
    return path
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  /// Lays a sheet on the desk and calls [draw] with the origin at its top left corner.
  /// Blocks of colour that run off the sheet belong in [bleed], or the paper would show as a
  /// thin rim around them.
  void paper(
    Rect box,
    VoidCallback draw, {
    required double angle,
    Color color = const Color(0xFFFDFDFB),
    List<(Rect, Color)> bleed = const [],
    double? fold,
    double? foldAcross,
    bool torn = false,
  }) {
    _paper = color;
    final sheet = Offset.zero & box.size;
    final shape = torn ? _tornOff(box.size) : Lit.block(sheet, 1.5);
    canvas
      ..save()
      ..translate(box.center.dx, box.center.dy)
      ..rotate(angle)
      ..translate(-box.width / 2, -box.height / 2)
      ..drawPath(
        shape.shift(const Offset(3.4, 5)),
        Paint()..color = Colors.black.withValues(alpha: 0.2),
      );
    Lit(canvas).banded(shape, color, bleed);
    canvas.clipPath(shape);
    draw();
    // A folded sheet does not lie flat, so each part catches the light a little differently.
    final shade = Paint()..color = Colors.black.withValues(alpha: 0.03);
    if (fold != null) {
      canvas.drawRect(Rect.fromLTRB(0, fold, box.width, box.height), shade);
      rule(0, box.width, fold, Colors.black, 0.6, 0.1);
    }
    if (foldAcross != null) {
      canvas
        ..drawRect(Rect.fromLTRB(foldAcross, 0, box.width, box.height), shade)
        ..drawRect(
          Rect.fromLTWH(foldAcross, 0, 0.6, box.height),
          Paint()..color = Colors.black.withValues(alpha: 0.1),
        );
    }
    canvas.restore();
  }

  void mark(Path shape, Color color) => canvas.drawPath(shape, Paint()..color = color);

  void rule(double from, double to, double y, Color color, double thick, [double alpha = 1]) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(from, y, to, y + thick), Radius.circular(thick / 2)),
        Paint()..color = color.withValues(alpha: alpha),
      );

  /// Printed words.
  void type(
    String text,
    Offset at,
    double size,
    Color color, {
    double alpha = 1,
    bool middle = false,
  }) {
    final line = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: kDisplayFont,
          fontWeight: FontWeight.w700,
          fontSize: size,
          height: 1.2,
          color: color.withValues(alpha: alpha),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    line
      ..paint(canvas, at.translate(middle ? -line.width / 2 : 0, 0))
      ..dispose();
  }

  /// Small print nobody needs to read: degrees, an address, opening hours.
  void bars(
    Offset at,
    List<double> widths,
    Color color, {
    double alpha = 1,
    bool middle = false,
    bool end = false,
  }) {
    for (final (i, w) in widths.indexed) {
      final left = at.dx - (middle ? w / 2 : 0) - (end ? w : 0);
      rule(left, left + w, at.dy + i * 7, color, 3, alpha);
    }
  }

  /// A printed label and a line to write on, with a [scrawl] on it. Several people send the
  /// same sample, so whose name it is cannot be made out.
  void field(String label, double x, double from, double to, double y, Color pen, String scrawl) {
    type(label, Offset(x, y - 7.4), 6.4, Lit.night, alpha: 0.6);
    rule(from, to, y, Lit.night, 0.6, 0.35);
    write(scrawl, Offset(from + 4, y - 1.6), 5.4, pen, seed: scrawl.length, haste: 0.86);
  }

  /// The sign that starts every prescription.
  void rx(Offset at, double scale, Color color) {
    final sign = Path()
      ..moveTo(4, 32)
      ..lineTo(4, 2)
      ..lineTo(14, 2)
      ..cubicTo(26, 2, 26, 18, 14, 18)
      ..lineTo(4, 18)
      ..moveTo(12, 18)
      ..lineTo(33, 44)
      ..moveTo(33, 22)
      ..lineTo(15, 44);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(scale)
      ..drawPath(sign, _pen(color, 4))
      ..restore();
  }

  /// Handwriting. [size] is the height of a small letter and [at] the start of the line.
  void write(
    String text,
    Offset at,
    double size,
    Color color, {
    required int seed,
    double slant = 0.24,
    double haste = 0.24,
    double nib = 0.115,
  }) => _ink(
    _Hand.write(text, slant: slant, haste: haste, seed: seed),
    at,
    size / 10,
    math.max(0.72, size * nib),
    color,
  );

  /// A signature, in the same code as the letters of [_Hand].
  void sign(String code, Offset at, double scale, Color color) {
    final path = Path();
    for (final stroke in _Hand.read(code).strokes) {
      _Hand.join(path, [for (final p in stroke) Offset(p.dx, -p.dy)]);
    }
    _ink(path, at, scale, 1.05, color);
  }

  void _ink(Path path, Offset at, double scale, double width, Color color) {
    final pen = _pen(color, width / scale);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(scale)
      ..drawPath(path, pen)
      // Drawn again a hair to the side, so slanting strokes come out thicker, as from a pen.
      ..drawPath(path.shift(Offset(0.28 / scale, 0.28 / scale)), pen)
      ..restore();
  }

  /// A tall curly brace, to say one thing about several lines.
  void brace(Offset at, double height, Color color) {
    final half = height / 2;
    final path = Path();
    _Hand.join(path, [
      const Offset(0, 1),
      const Offset(5, 4),
      Offset(5, half * 0.5),
      Offset(5.6, half * 0.86),
      Offset(11, half),
      Offset(5.2, half * 1.12),
      Offset(4.4, half * 1.6),
      Offset(4, height - 5),
      Offset(-1, height),
    ]);
    _ink(path, at, 1, 0.8, color);
  }

  /// The round rubber stamp that keeps anyone from using this as the real thing.
  void stamp(Offset at, double r, Color color, double angle) {
    final ink = color.withValues(alpha: 0.82);
    final band = Lit.block(
      Rect.fromCenter(center: Offset.zero, width: r * 2.14, height: r * 0.52),
      r * 0.12,
    );
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle)
      ..save()
      ..clipPath(Lit.pierced(Lit.disc(Offset.zero, r * 1.2), band))
      ..drawCircle(Offset.zero, r, _pen(ink, 1.8))
      ..drawCircle(Offset.zero, r * 0.92, _pen(ink, 0.6))
      ..drawCircle(Offset.zero, r * 0.64, _pen(ink, 0.6));
    _around('NOT A REAL', r * 0.72, r * 0.17, ink, top: true);
    _around('PRESCRIPTION', r * 0.72, r * 0.17, ink, top: false);
    canvas
      ..restore()
      ..drawPath(band, _pen(ink, 1.5));
    type('SAMPLE', Offset(0, -r * 0.25), r * 0.42, color, alpha: 0.88, middle: true);
    // Rubber never prints evenly.
    final gaps = math.Random(r.round());
    final bare = Paint()..color = _paper.withValues(alpha: 0.8);
    for (var i = 0; i < 26; i++) {
      final spot = Offset.fromDirection(
        gaps.nextDouble() * math.pi * 2,
        r * math.sqrt(gaps.nextDouble()),
      );
      canvas.drawCircle(spot, 0.3 + gaps.nextDouble() * 0.45, bare);
    }
    canvas.restore();
  }

  /// Letters around a circle of radius [r], reading left to right at the [top] or bottom.
  void _around(String text, double r, double size, Color color, {required bool top}) {
    final step = size * 0.92 / r * (top ? 1 : -1);
    for (final (i, letter) in text.split('').indexed) {
      canvas
        ..save()
        ..rotate((i - (text.length - 1) / 2) * step)
        ..translate(0, top ? -r - size : r - size * 0.2);
      type(letter, Offset.zero, size, color, middle: true);
      canvas.restore();
    }
  }

  static Paint _pen(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
}

/// One letter: how far it moves the pen along the line, and the strokes it is made of.
typedef _Glyph = ({double width, List<List<Offset>> strokes});

/// A doctor's handwriting. Each letter is the path of a pen: its width, then the points the
/// pen passes through, with `;` where it lifts. Small letters are 10 tall and stand on 0.
abstract final class _Hand {
  static const _codes = {
    'a': '11 8.4,9 4.6,10 1,6.4 1.6,1.2 5,.8 8.2,6 8.6,9.6 8.2,3.4 9,.6 11,2',
    'b': '10 1,3 4,12 5,19 3.4,20 2.2,13 2,2 4,0 7.4,1.6 7.6,6.4 5,8 4.4,6.6 10,7.6',
    'c': '8.5 7.6,8.6 4.6,10 1.2,6.6 1.6,1.6 4.6,0 8.5,2.4',
    'd': '11.5 8.2,8.8 4.6,10 1,6.2 1.8,1 5,.8 8.2,6.4 9.6,20 8.4,6 8.8,1 11.5,2',
    'e': '8.5 1.2,4.4 5.4,6 6.4,8.8 4,10 1.6,7 1.6,2 4.4,0 8.5,2.6',
    'f': '7.5 1,4 4.6,11 6.4,18.6 4.6,20 3.4,14 3,0 2.6,-8 4.6,-8.4 5,-2 4.4,1 7.5,4.4',
    'g': '10.5 8.2,8.8 4.6,10 1,6.4 1.8,1.4 5,1.2 8.2,6.4 8.4,9.6 8,-2 6,-8.6 3,-7.6 5,-2.6 10.5,2.6',
    'h': '10.5 1,3 4.4,12 5.2,19 3.6,20 2.2,13 2,.2 3,6 6,9.8 8,7.6 8,2 9,.6 10.5,2',
    'i': '5.5 1.4,5 2.4,9.8 2.2,2.4 3.4,.4 5.5,2.4;3.4,15.4 4,15',
    'l': '5.5 1,3 4,12 4.6,19 3.2,20 2,13 2,3 3.2,.4 5.5,2.4',
    'm': '14 .4,7 1.8,9.8 2.2,6 2,.2 3,6 5.4,9.8 6.8,7.4 6.8,.2 7.8,6 10.2,9.8 11.6,7.6 11.6,2 12.4,.6 14,2',
    'n': '10 .4,7 1.8,9.8 2.2,6 2,.2 3,6 5.8,9.8 7.6,7.6 7.6,2 8.4,.6 10,2',
    'o': '10 6,9.8 2.6,8.8 1,4.6 3,.4 6.6,1.2 8,5.6 6,9.6 5,8.4 10,8.6',
    'p': '10 .4,6 2,9.8 1.8,0 1,-8.6 2,0 3,7 5.8,9.8 8,6.4 6.6,1.2 3,1.2 10,2.4',
    'r': '8 .4,5 2,9 2.6,11 4.4,9.2 6.4,9 5.8,3 6.6,.6 8,2',
    's': '7.5 .6,3 3.6,9 4.2,10.6 5.8,5.4 5,1 2.2,0 1,1.6 7.5,2.2',
    't': '7 1,3.6 3.8,15 3,5 3.6,.8 7,2.4;.2,11.6 6.8,12.6',
    'u': '10.5 .4,7 1.8,9.6 1.8,3.4 3.6,.4 6.4,2.4 8,9.8 7.8,3 8.6,.6 10.5,2.2',
    'v': '9 .4,7 1.8,9.6 3.6,.6 5,2 7,9.8 9,8.8',
    'w': '13 .4,7 1.6,9.6 2.4,1.8 4,.6 6.2,8 6.8,1.6 8.4,.8 10.8,9.8 13,8.8',
    'x': '9.5 .4,7 1.8,9.4 3.4,6 5.6,1 7,.6 9.5,2.4;7.8,9.8 4.4,5 .8,.4',
    'y': '10.5 .4,7 1.8,9.6 2.2,3.6 4.4,1.6 7,4 8,9.8 7.4,-2 5.4,-8.6 2.6,-7.4 4.6,-2.6 10.5,2.6',
    'z': '8.5 .6,8.4 3,9.8 7,9.6 1.2,.8 4,1.4 8.5,1.2',
    'A': '13.5 0,0 4.6,11 8.4,19.6 9.6,9 11.6,0;2,6.4 12.6,7.6',
    'C': '12.5 12,15.6 9,19.4 3.4,16 .8,8 3.4,1 8.4,0 12.5,3',
    'G': '13.5 12,15.6 9,19.4 3.4,16 .8,8 3.4,1 8.2,0 11.6,3.6 11.8,8.6;7.2,8.4 13.4,8.8',
    'I': '8 4.6,19.4 3.6,9 3,.4;1,19 8,19.8;0,.2 6,.6',
    'K': '12 2.4,19.6 1.8,9 1.4,0;11,19 2,9.4 6,7.6 12,.2',
    'L': '10.5 6,17 4,20 2.4,15 2,2 .6,.6 4,1.4 10.5,1',
    'M': '17 0,0 2.6,12 3.6,19 7.8,4 14.2,19.4 14.6,6 16,.4',
    'P': '12 3,18 2.4,9 1.6,0;.4,16 5,19.8 11.4,17 9.4,10.6 3.4,9.4',
    'R': '13.5 3,18 2.4,9 1.6,0;.4,16 5,19.8 11,17.4 9.4,11 4,9.6 7.6,6 13.5,.2',
    'S': '11 10,16.6 7,19.8 3,17 4.8,11.6 9,7.6 7.8,1.2 3.4,-.2 0,3',
    'T': '9 7.6,19 5.4,9 5,.4;0,17.6 5,19.4 14,19',
    'V': '12 0,19 2.6,12 5,.4 8,10 12.6,19.6',
    '0': '10 5.4,15.6 1.4,12 1.4,3.6 4.6,0 8,4 8,12 5.2,15.8 4,15',
    '1': '7 1.4,11.6 4.4,15.8 4,0',
    '2': '10 1,12 3.6,15.8 7.2,13.6 5.8,8 .8,.4 4,1 9,.2',
    '3': '9.5 1,14 4.6,15.8 7.2,12.6 3.8,8.6 7.8,6 6,.8 2.4,0 .4,2.4',
    '4': '10 5.6,16 .6,5.6 9,6.2;6.6,10 5.8,0',
    '5': '10 8,16 2.6,15.4 1.8,9 5.4,9.6 8,5.4 5.4,.6 2,0 .2,2',
    '6': '10 7.4,15.8 3.8,12 1.6,6 2.4,1 5.2,0 7.8,3 7,7.2 4.4,7.8 2,4.6',
    '7': '9.5 .8,14.4 4.6,15.2 8.8,15.4;8.8,15.4 5.8,8.4 3.8,0',
    '8': '10 7.8,13 5,15.8 2.4,13.4 4.6,9 7.6,5 6.2,.8 3.2,.4 1.6,3.6 4.2,8 7.4,11 7.6,13.6',
    '9': '10 7.8,13.4 5,15.8 1.8,12.6 3.2,8.8 6.4,9.4 8,14 7.6,6 5.6,0',
    '-': '8 1.6,7 7,7.4',
    '/': '7 .6,-2 5.6,17',
    '×': '9 1,9.6 7.6,1.4;7.4,9.8 1,1',
    ')': '6 1,17 4.4,11 4.4,4 1,-2',
  };

  static final _glyphs = {for (final MapEntry(:key, :value) in _codes.entries) key: read(value)};

  static _Glyph read(String code) {
    final [width, ...rest] = code.split(' ');
    return (
      width: double.parse(width),
      strokes: [
        for (final stroke in rest.join(' ').split(';'))
          [
            for (final point in stroke.split(' '))
              if (point.split(',') case [final x, final y])
                Offset(double.parse(x), double.parse(y)),
          ],
      ],
    );
  }

  /// Adds a smooth line through [points] to [path].
  static void join(Path path, List<Offset> points) {
    path.moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final from = points[i], to = points[i + 1];
      final before = points[math.max(i - 1, 0)];
      final after = points[math.min(i + 2, points.length - 1)];
      final a = from + (to - before) / 6, b = to - (after - from) / 6;
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, to.dx, to.dy);
    }
  }

  /// [text] as pen strokes that start at the origin. Small letters flow into each other and
  /// get flatter towards the end of a word: [haste] says how much.
  static Path write(
    String text, {
    required double slant,
    required double haste,
    required int seed,
  }) {
    final shake = math.Random(seed);
    final path = Path();
    var x = 0.0;
    for (final word in text.split(' ')) {
      var flowing = <Offset>[];
      // Dots and bars are added once the word is down.
      final later = <List<Offset>>[];
      void lift() {
        if (flowing.isNotEmpty) join(path, flowing);
        flowing = [];
      }

      for (final (i, letter) in word.split('').indexed) {
        final glyph = _glyphs[letter];
        if (glyph == null) continue;
        final small = letter.toLowerCase() == letter && letter.toUpperCase() != letter;
        final flat = small ? 1 - haste * i / word.length : 1.0;
        final thin = small ? 1 - haste * 0.4 * i / word.length : 1.0;
        final start = x;
        List<Offset> put(List<Offset> stroke) => [
          for (final p in stroke)
            Offset(
              start + p.dx * thin + p.dy * flat * slant + (shake.nextDouble() - 0.5) * 0.9,
              -p.dy * flat + math.sin(start * 0.05 + seed) * 0.9 + (shake.nextDouble() - 0.5) * 0.9,
            ),
        ];
        final [first, ...others] = glyph.strokes;
        if (small) {
          // Joined from below, a c would close into an e.
          if (letter == 'c') lift();
          flowing.addAll(put(first));
          later.addAll(others.map(put));
        } else {
          lift();
          for (final stroke in glyph.strokes) {
            join(path, put(stroke));
          }
        }
        x += glyph.width * thin;
      }
      lift();
      for (final stroke in later) {
        join(path, stroke);
      }
      x += 6.5;
    }
    return path;
  }
}

// The signatures, in the same code as the letters.

const _hegdeSign =
    '0 2,2 10,18 20,34 18,38 12,30 10,12 14,2 22,10 30,24 33,20 30,6 36,4 44,16 46,10 45,4 '
    '52,8 56,12 57,6 64,8 72,10 90,14;0,-6 30,-1 66,1 98,9';
const _menonSign =
    '0 2,-3 6,24 12,6 20,27 23,2 30,10 36,3 41,11 47,4 52,10 58,5 66,9 92,16;8,-6 44,-3 88,-8';
const _paulSign =
    '0 6,-4 12,20 18,34 24,30 22,18 12,14 26,12 34,16 36,8 42,14 46,8 52,13 56,8 60,30 62,34 '
    '60,16 60,6 70,10 86,12;20,-7 52,-4 84,-8';
const _srinivasSign =
    '0 4,30 2,14 3,-2;22,32 5,14 14,10 26,-1 32,8 34,14 36,4 40,2 46,12 48,4 54,3 58,11 62,4 70,9 '
    '78,5 96,16;10,-8 50,-3 92,-2';
