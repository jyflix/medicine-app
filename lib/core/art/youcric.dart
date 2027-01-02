import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'ride_scene.dart';
import 'scooter.dart';

/// YouCric, who made the demo: the website, the colours and the logo.
///
/// Name, colours and letters come from the brand kit of the company and belong to it. Its rules:
/// the logo is never drawn again or changed, red is for the eyes alone, and words on yellow are in
/// [ink].
abstract final class YouCric {
  static const site = 'youcric.in';

  static const yellow = Color(0xFFFFC21A);
  static const ink = Color(0xFF15140F);
  static const black = Color(0xFF16150F);
  static const red = Color(0xFFE8412A);

  /// The typeface of the company. Only the plain letters of English are in the app.
  static const font = 'Outfit';

  /// The town by day: everything in yellow, white and ink.
  static const dayTown = TownColors(
    night: false,
    skyTop: yellow,
    skyLow: yellow,
    sun: Color(0xFFFFF6DC),
    cloud: Color(0xFFFFD65E),
    far: Color(0xFFF7B60C),
    walls: [Color(0xFFFFFFFF), Color(0xFFFFF6DC), Color(0xFFFFEBB5), Color(0xFFFFF6DC)],
    trim: Color(0xFFE3A00A),
    shutter: ink,
    awning: ink,
    glass: Color(0xFFFFD45C),
    lit: Color(0xFFFFE79E),
    crowns: [Color(0xFFD99700), Color(0xFFE5A200), Color(0xFFC78900)],
    trunk: Color(0xFF8A6200),
    hedge: Color(0xFFE8A500),
    path: Color(0xFFFFDB73),
    kerb: Color(0xFFFFFFFF),
    road: Color(0xFFF2AE00),
    dash: Color(0xFFFFE9B0),
    post: ink,
  );
  static const dayScooter = ScooterLook(
    a: ink,
    b: Color(0xFFFFFFFF),
    dark: ink,
    cloth: Color(0xFF5C5647),
    pale: Color(0xFFFFF6DC),
    signal: Color(0xFFFFFFFF),
    beam: Color(0xFFFFF6DC),
  );

  /// The same town by night, in black, with yellow windows and a yellow scooter.
  static const nightTown = TownColors(
    night: true,
    skyTop: black,
    skyLow: black,
    sun: Color(0xFFFFD96B),
    cloud: Color(0xFF2E2B21),
    far: Color(0xFF232118),
    walls: [Color(0xFF3A3628), Color(0xFF322F23), Color(0xFF443F2E), Color(0xFF2D2A20)],
    trim: Color(0xFF575039),
    shutter: Color(0xFF665D40),
    awning: Color(0xFFE2A412),
    glass: Color(0xFF211F17),
    lit: Color(0xFFFFCB3D),
    crowns: [Color(0xFF4A4427), Color(0xFF3D3924), Color(0xFF6E5A1B)],
    trunk: Color(0xFF29261B),
    hedge: Color(0xFF302D20),
    path: Color(0xFF322F24),
    kerb: Color(0xFF5B5542),
    road: Color(0xFF26241C),
    dash: Color(0xFF6F6850),
    post: Color(0xFF7A7258),
  );
  static const nightScooter = ScooterLook(
    a: yellow,
    b: Color(0xFFFFFFFF),
    dark: Color(0xFF45402F),
    cloth: Color(0xFF8A826A),
    pale: Color(0xFFFFF6DC),
    signal: Color(0xFFF2AE00),
    beam: Color(0xFFFFE9A8),
  );
}

/// The logo with the web address, alive: the letters hop in one after the other, two eyes land on
/// the u, look around and wink. After that a small hop runs through the letters every now and then,
/// and the eyes do it again.
///
/// The times are those of the animated logo in the brand kit. At [arrived] it is the still logo.
class YouCricLogo extends StatelessWidget {
  const YouCricLogo({
    super.key,
    required this.width,
    required this.seconds,
    required this.letters,
    required this.eyes,
  });

  final double width;

  /// How long it has been there.
  final double seconds;
  final Color letters, eyes;

  /// When everything has come to rest for the first time.
  static const arrived = 5.0;

  /// From one hop through the letters to the next.
  static const _every = 6.0;

  /// Where the kit has the letters: they stand on 100, and the eyes are above 0.
  static const _frame = Rect.fromLTWH(-2, -44.5, 818.57, 186.5);

  static double heightFor(double width) => width * _frame.height / _frame.width;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, heightFor(width)),
    painter: _LogoPainter(seconds: seconds, letters: letters, eyes: eyes),
  );
}

/// One way to go and another to come back, as the kit has it: quick to start and soft to land, and
/// the other way round.
const _rise = Cubic(0.2, 0.7, 0.4, 1), _fall = Cubic(0.6, 0, 0.85, 0.4);
const _soft = Curves.ease, _look = Curves.easeInOut;

/// The value at [t] of something that passes through [stops]. Each of them says when, how much, and
/// how it goes on from there.
double _along(double t, List<(double, double, Curve)> stops) {
  if (t <= stops.first.$1) return stops.first.$2;
  for (var i = 1; i < stops.length; i++) {
    if (t >= stops[i].$1) continue;
    final (from, start, curve) = stops[i - 1];
    final (to, end, _) = stops[i];
    return lerpDouble(start, end, curve.transform((t - from) / (to - from)))!;
  }
  return stops.last.$2;
}

/// How the face on the u is held at one moment. Left out, it is the still logo: one eye open, the
/// other one winking.
final class _Face {
  const _Face({
    this.left = 0,
    this.leftShown = 1,
    this.right = 0,
    this.rightOpen = 1,
    this.rightShown = 0,
    this.smile = const Offset(1, 1),
    this.smileShown = 1,
    this.look = 0,
    this.turn = 0,
    this.size = const Offset(1, 1),
    this.dot = 0,
  });

  /// The five seconds in which it arrives, with [t] in hundredths of them.
  factory _Face.arriving(double t) => _Face(
    left: _along(t, const [(34, -90, _fall), (40, 0, _rise), (43, -16, _fall), (46, 0, _soft)]),
    leftShown: _along(t, const [(34, 0, _fall), (35, 1, _soft)]),
    right: _along(t, const [(37, -90, _fall), (43, 0, _rise), (46, -16, _fall), (49, 0, _soft)]),
    rightOpen: _along(t, const [(63, 1, _soft), (64.6, 0.25, _soft)]),
    rightShown: t < 64.65 ? _along(t, const [(37, 0, _fall), (38, 1, _soft)]) : 0,
    smile: Offset(
      _along(t, const [(64.7, 0.85, _soft), (67, 1.12, _soft), (70, 1, _soft)]),
      _along(t, const [(64.7, 0.5, _soft), (67, 1.1, _soft), (70, 1, _soft)]),
    ),
    smileShown: t < 64.65 ? 0 : 1,
    look: _along(t, const [
      (51, 0, _look),
      (53, -6, _look),
      (56, -6, _look),
      (58, 6, _look),
      (61, 6, _look),
      (63, 0, _look),
    ]),
    turn: _along(t, const [(63, 0, _look), (67, 4, _look), (72, -2, _look), (76, 0, _look)]),
    size: Offset(
      _along(t, const [
        (40, 1, _look),
        (41.5, 1.05, _look),
        (44.5, 1.05, _look),
        (48, 1, _look),
        (63, 1, _look),
        (67, 1.02, _look),
        (72, 1, _look),
      ]),
      _along(t, const [
        (40, 1, _look),
        (41.5, 0.93, _look),
        (44.5, 0.94, _look),
        (48, 1, _look),
        (63, 1, _look),
        (67, 1.02, _look),
        (72, 1, _look),
      ]),
    ),
    dot: _along(t, const [
      (68, 0, _rise),
      (73, -26, _fall),
      (78, 0, _rise),
      (80, -6, _fall),
      (82, 0, _soft),
    ]),
  );

  /// Every round after that, with [t] in hundredths of it: the eye opens, both look around, and it
  /// winks again.
  factory _Face.living(double t) {
    final open = t > 33 && t < 58.65;
    return _Face(
      rightOpen: _along(t, const [
        (33, 0.25, _soft),
        (35, 1, _soft),
        (57, 1, _soft),
        (58.6, 0.25, _soft),
      ]),
      rightShown: open ? 1 : 0,
      smile: t < 45
          ? Offset(
              _along(t, const [(31.4, 1, _soft), (33, 0.9, _soft)]),
              _along(t, const [(31.4, 1, _soft), (33, 0.5, _soft)]),
            )
          : Offset(
              _along(t, const [(58.7, 0.85, _soft), (61, 1.12, _soft), (64, 1, _soft)]),
              _along(t, const [(58.7, 0.5, _soft), (61, 1.1, _soft), (64, 1, _soft)]),
            ),
      smileShown: open ? 0 : 1,
      look: _along(t, const [
        (38, 0, _look),
        (41, -6, _look),
        (45, -6, _look),
        (48, 6, _look),
        (52, 6, _look),
        (55, 0, _look),
      ]),
      turn: _along(t, const [(57, 0, _look), (61, 4, _look), (66, -2, _look), (70, 0, _look)]),
      size: Offset.lerp(
        const Offset(1, 1),
        const Offset(1.02, 1.02),
        _along(t, const [(57, 0, _look), (61, 1, _look), (66, 0, _look)]),
      )!,
      dot: _along(t, const [
        (62, 0, _rise),
        (66.5, -26, _fall),
        (71, 0, _rise),
        (73, -6, _fall),
        (75, 0, _soft),
      ]),
    );
  }

  /// How far each eye is above its place, and how much of it there is to see.
  final double left, leftShown, right, rightShown;

  /// 1 wide open, less while it closes.
  final double rightOpen;

  /// The winking eye.
  final Offset smile;
  final double smileShown;

  /// How far both eyes look to the side.
  final double look;

  /// Degrees that the head is tilted, and its size.
  final double turn;
  final Offset size;

  /// How far the dot of the i is above its place.
  final double dot;
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter({required this.seconds, required this.letters, required this.eyes});

  final double seconds;
  final Color letters, eyes;

  @override
  void paint(Canvas canvas, Size size) {
    final t = seconds / YouCricLogo.arrived * 100, since = seconds - YouCricLogo.arrived;
    final face = since < 0
        ? _Face.arriving(t)
        : _Face.living(since % YouCricLogo._every / YouCricLogo._every * 100);
    final fill = Paint();
    void draw(Path shape, Color color, [double shown = 1]) {
      if (shown > 0) canvas.drawPath(shape, fill..color = color.withValues(alpha: shown));
    }

    canvas
      ..save()
      ..scale(size.width / YouCricLogo._frame.width)
      ..translate(-YouCricLogo._frame.left, -YouCricLogo._frame.top);
    for (final (i, shapes) in _letters.indexed) {
      final from = 3 + 2.6 * i;
      final shown = _along(t, [(from, 0, _rise), (from + 6, 1, _soft)]);
      if (shown == 0) continue;
      canvas
        ..save()
        ..translate(0, since < 0 ? _in(t - from) : _again(since - 0.07 * i));
      if (i == 2) {
        _head(canvas, face, () => draw(shapes.first, letters, shown), draw);
      } else {
        draw(shapes.first, letters, shown);
        // The dot of an i. The first of them hops on its own.
        if (shapes.length > 1) {
          if (i == 5) canvas.translate(0, face.dot);
          draw(shapes.last, letters, shown);
        }
      }
      canvas.restore();
    }
    canvas.restore();
  }

  /// A letter that hops in from below.
  static double _in(double t) => _along(t, const [(0, 46, _rise), (6, -9, _soft), (10, 0, _soft)]);

  /// The small hop that runs through all of them, [seconds] after the first round began.
  static double _again(double seconds) => seconds < 0
      ? 0
      : _along(seconds % YouCricLogo._every / YouCricLogo._every * 100, const [
          (0, 0, _rise),
          (2.8, -16, _fall),
          (5.4, 0, _rise),
          (6.8, -4, _fall),
          (8.2, 0, _soft),
        ]);

  /// The u with its eyes, which tilts on its foot.
  void _head(
    Canvas canvas,
    _Face face,
    VoidCallback letter,
    void Function(Path shape, Color color, [double shown]) draw,
  ) {
    void about(Offset at, {double turn = 0, Offset size = const Offset(1, 1)}) => canvas
      ..translate(at.dx, at.dy)
      ..rotate(turn * math.pi / 180)
      ..scale(size.dx, size.dy)
      ..translate(-at.dx, -at.dy);

    about(const Offset(276, 100), turn: face.turn, size: face.size);
    letter();
    canvas
      ..translate(face.look, 0)
      ..save()
      ..translate(0, face.left);
    draw(_leftEye, eyes, face.leftShown);
    canvas
      ..restore()
      ..save()
      ..translate(0, face.right);
    about(const Offset(296, -27), size: Offset(1, face.rightOpen));
    draw(_rightEye, eyes, face.rightShown);
    canvas.restore();
    about(const Offset(296, -26.7), size: face.smile);
    draw(_smile, eyes, face.smileShown);
  }

  @override
  bool shouldRepaint(_LogoPainter old) =>
      seconds != old.seconds || letters != old.letters || eyes != old.eyes;
}

/// Reads an outline the way the files of the kit have it: a letter for each step, and then its
/// points.
Path _outline(String steps) {
  final path = Path();
  var x = 0.0, y = 0.0;
  for (final step in RegExp('([A-Z])([^A-Z]*)').allMatches(steps)) {
    final n = [for (final m in RegExp(r'-?[\d.]+').allMatches(step[2]!)) double.parse(m[0]!)];
    switch (step[1]) {
      case 'M':
        path.moveTo(n[0], n[1]);
      case 'L':
        path.lineTo(n[0], n[1]);
      case 'H':
        path.lineTo(n[0], y);
      case 'V':
        path.lineTo(x, n[0]);
      case 'Q':
        path.quadraticBezierTo(n[0], n[1], n[2], n[3]);
      case 'C':
        path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5]);
      case 'Z':
        path.close();
        continue;
    }
    (x, y) = switch (step[1]) {
      'H' => (n[0], y),
      'V' => (x, n[0]),
      _ => (n[n.length - 2], n.last),
    };
  }
  return path;
}

// The shapes below are those of the brand kit, number for number.

/// y, o, u, c, r, i, c, a point, i and n.
final _letters = [
  [
    _outline(
      'M25 0V50Q25 60.36 32.32 67.68Q39.64 75 50 75Q60.36 75 67.68 67.68Q75 60.36 75 50V0H100V90'
      'Q100 110.71 85.36 125.36Q70.71 140 50 140H26V115H50Q60.36 115 67.68 107.68'
      'Q73.7 101.65 74.77 93.58Q63.71 100 50 100Q29.29 100 14.64 85.36Q0 70.71 0 50V0Z',
    ),
  ],
  [
    _outline(
      'M213 50C213 63.26 207.73 75.98 198.36 85.36C188.98 94.73 176.26 100 163 100'
      'C149.74 100 137.02 94.73 127.64 85.36C118.27 75.98 113 63.26 113 50'
      'C113 36.74 118.27 24.02 127.64 14.64C137.02 5.27 149.74 0 163 0'
      'C176.26 0 188.98 5.27 198.36 14.64C207.73 24.02 213 36.74 213 50ZM188 50'
      'C188 43.37 185.37 37.01 180.68 32.32C175.99 27.63 169.63 25 163 25'
      'C156.37 25 150.01 27.63 145.32 32.32C140.63 37.01 138 43.37 138 50'
      'C138 56.63 140.63 62.99 145.32 67.68C150.01 72.37 156.37 75 163 75'
      'C169.63 75 175.99 72.37 180.68 67.68C185.37 62.99 188 56.63 188 50Z',
    ),
  ],
  [
    _outline(
      'M251 0V50Q251 60.36 258.32 67.68Q265.64 75 276 75Q286.36 75 293.68 67.68Q301 60.36 301 50V0'
      'H326V50Q326 70.71 311.36 85.36Q296.71 100 276 100Q255.29 100 240.64 85.36Q226 70.71 226 50V0'
      'Z',
    ),
  ],
  [
    _outline(
      'M419.78 89.4Q404.4 101.42 384.93 99.83Q365.47 98.25 352.23 83.89Q339 69.53 339 50'
      'Q339 30.47 352.23 16.11Q365.47 1.75 384.93 0.17Q404.4 -1.42 419.78 10.6L404.39 30.3'
      'Q396.7 24.29 386.97 25.08Q377.23 25.88 370.62 33.06Q364 40.24 364 50Q364 59.76 370.62 66.94'
      'Q377.23 74.12 386.97 74.92Q396.7 75.71 404.39 69.7Z',
    ),
  ],
  [
    _outline(
      'M432.78 100V50Q432.78 29.29 447.43 14.64Q462.07 0 482.78 0H486.78V25H482.78'
      'Q472.43 25 465.11 32.32Q457.78 39.64 457.78 50V100Z',
    ),
  ],
  [
    _outline('M524.78 0V100H499.78V0H524.78Z'),
    _outline(
      'M527.78 -27C527.78 -22.89 526.15 -18.95 523.24 -16.04'
      'C520.34 -13.13 516.39 -11.5 512.28 -11.5C508.17 -11.5 504.23 -13.13 501.32 -16.04'
      'C498.42 -18.95 496.78 -22.89 496.78 -27C496.78 -31.11 498.42 -35.05 501.32 -37.96'
      'C504.23 -40.87 508.17 -42.5 512.28 -42.5C516.39 -42.5 520.34 -40.87 523.24 -37.96'
      'C526.15 -35.05 527.78 -31.11 527.78 -27Z',
    ),
  ],
  [
    _outline(
      'M618.57 89.4Q603.18 101.42 583.72 99.83Q564.25 98.25 551.02 83.89Q537.78 69.53 537.78 50'
      'Q537.78 30.47 551.02 16.11Q564.25 1.75 583.72 0.17Q603.18 -1.42 618.57 10.6L603.17 30.3'
      'Q595.48 24.29 585.75 25.08Q576.02 25.88 569.4 33.06Q562.78 40.24 562.78 50'
      'Q562.78 59.76 569.4 66.94Q576.02 74.12 585.75 74.92Q595.48 75.71 603.17 69.7Z',
    ),
  ],
  [
    _outline(
      'M661.57 86C661.57 89.71 660.09 93.27 657.47 95.9C654.84 98.53 651.28 100 647.57 100'
      'C643.85 100 640.29 98.53 637.67 95.9C635.04 93.27 633.57 89.71 633.57 86'
      'C633.57 82.29 635.04 78.73 637.67 76.1C640.29 73.47 643.85 72 647.57 72'
      'C651.28 72 654.84 73.47 657.47 76.1C660.09 78.73 661.57 82.29 661.57 86Z',
    ),
  ],
  [
    _outline('M676.57 0H701.57V100H676.57Z'),
    _outline(
      'M704.57 -27C704.57 -22.89 702.93 -18.95 700.03 -16.04'
      'C697.12 -13.13 693.18 -11.5 689.07 -11.5C684.96 -11.5 681.01 -13.13 678.11 -16.04'
      'C675.2 -18.95 673.57 -22.89 673.57 -27C673.57 -31.11 675.2 -35.05 678.11 -37.96'
      'C681.01 -40.87 684.96 -42.5 689.07 -42.5C693.18 -42.5 697.12 -40.87 700.03 -37.96'
      'C702.93 -35.05 704.57 -31.11 704.57 -27Z',
    ),
  ],
  [
    _outline(
      'M789.57 100V50Q789.57 39.64 782.24 32.32Q774.92 25 764.57 25Q754.21 25 746.89 32.32'
      'Q739.57 39.64 739.57 50V100H714.57V50Q714.57 29.29 729.21 14.64Q743.86 0 764.57 0'
      'Q785.28 0 799.92 14.64Q814.57 29.29 814.57 50V100Z',
    ),
  ],
];
final _leftEye = _outline(
  'M269.5 -27C269.5 -23.42 268.08 -19.99 265.55 -17.45C263.01 -14.92 259.58 -13.5 256 -13.5'
  'C252.42 -13.5 248.99 -14.92 246.45 -17.45C243.92 -19.99 242.5 -23.42 242.5 -27'
  'C242.5 -30.58 243.92 -34.01 246.45 -36.55C248.99 -39.08 252.42 -40.5 256 -40.5'
  'C259.58 -40.5 263.01 -39.08 265.55 -36.55C268.08 -34.01 269.5 -30.58 269.5 -27Z',
);
final _rightEye = _outline(
  'M309.5 -27C309.5 -23.42 308.08 -19.99 305.55 -17.45C303.01 -14.92 299.58 -13.5 296 -13.5'
  'C292.42 -13.5 288.99 -14.92 286.45 -17.45C283.92 -19.99 282.5 -23.42 282.5 -27'
  'C282.5 -30.58 283.92 -34.01 286.45 -36.55C288.99 -39.08 292.42 -40.5 296 -40.5'
  'C299.58 -40.5 303.01 -39.08 305.55 -36.55C308.08 -34.01 309.5 -30.58 309.5 -27Z',
);
final _smile = _outline(
  'M279.09 -24.16Q281.03 -29.49 285.68 -32.74Q290.32 -36 296 -36Q301.68 -36 306.32 -32.74'
  'Q310.97 -29.49 312.91 -24.16Q313.25 -23.22 313.21 -22.23Q313.17 -21.23 312.75 -20.33'
  'Q312.33 -19.43 311.59 -18.76Q310.86 -18.09 309.93 -17.75Q308.99 -17.41 308 -17.45'
  'Q307 -17.49 306.1 -17.91Q305.2 -18.34 304.53 -19.07Q303.86 -19.8 303.52 -20.74'
  'Q302.65 -23.11 300.59 -24.55Q298.52 -26 296 -26Q293.48 -26 291.41 -24.55'
  'Q289.35 -23.11 288.48 -20.74Q288.14 -19.8 287.47 -19.07Q286.8 -18.34 285.9 -17.91'
  'Q285 -17.49 284 -17.45Q283.01 -17.41 282.07 -17.75Q281.14 -18.09 280.41 -18.76'
  'Q279.67 -19.43 279.25 -20.33Q278.83 -21.23 278.79 -22.23Q278.75 -23.22 279.09 -24.16Z',
);
