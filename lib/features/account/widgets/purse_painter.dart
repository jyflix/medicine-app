// The picture of the purse on the wallet page: where its coins lie and how they fall, and the
// painter that draws it.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// How the coins lie and fall. Lengths in pixels, times in seconds.
abstract final class Coins {
  static const radius = 27.0;

  /// Room above the front for the coins that look out.
  static const headroom = 62.0;

  /// Where each one lies, from the middle outwards: sideways, how far it looks out, tilt.
  static const places = [
    (x: -6.0, out: 40.0, turn: -0.10),
    (x: 52.0, out: 31.0, turn: 0.24),
    (x: -62.0, out: 33.0, turn: -0.30),
    (x: 104.0, out: 38.0, turn: 0.12),
    (x: -114.0, out: 26.0, turn: 0.16),
    (x: 24.0, out: 47.0, turn: 0.34),
    (x: -36.0, out: 48.0, turn: -0.04),
  ];

  /// They wait behind the switch above the purse and fall from there. The switch is at
  /// least 48 high, and nothing may look out over the top of it.
  static const _from = 130.0;
  static const _ceiling = -Gap.xl - 24;

  /// Between one coin and the next, in seconds.
  static const _gap = 0.085;

  /// How fast they fall, in pixels per second squared.
  static const _pull = 3000.0;

  /// How long the fall takes.
  static final _down = math.sqrt(2 * _from / _pull);

  /// When coin number [i] is let go.
  static double startOf(int i) => i * _gap;

  /// How many of [dropped] have touched down after [t] seconds.
  static int landed(double t, int dropped) => [
    for (var i = 0; i < dropped; i++)
      if (t >= startOf(i) + _down) i,
  ].length;

  /// How far above its resting place a coin is, [t] seconds after it was let go. It
  /// bounces twice, each time lower.
  static double height(double t) {
    if (t <= 0) return _from;
    if (t < _down) return _from - _pull * t * t / 2;
    var left = t - _down, speed = _pull * _down * 0.36;
    for (var i = 0; i < 2; i++) {
      final flight = 2 * speed / _pull;
      if (left < flight) return speed * left - _pull * left * left / 2;
      left -= flight;
      speed *= 0.42;
    }
    return 0;
  }

  /// How far the front is pushed down by what has landed in it.
  static double sag(double t, int dropped) {
    var sum = 0.0;
    for (var i = 0; i < dropped; i++) {
      final since = t - startOf(i) - _down;
      if (since > 0) sum += 5 * math.exp(-since * 13) * math.sin(since * 34);
    }
    return sum;
  }
}

/// Paints the pocket, its stitches, what looks out of it and what is falling in.
class PursePainter extends CustomPainter {
  const PursePainter({
    required this.pal,
    required this.sign,
    required this.risen,
    required this.mode,
    required this.coins,
    required this.tablets,
    required this.before,
    required this.seconds,
    required this.dropped,
  });

  final Pal pal;
  final String sign;

  /// Coins come up out of the purse when the page opens, 0 to 1.
  final double risen;

  /// 0 shows money, 1 shows points.
  final double mode;
  final int coins;
  final int tablets;

  /// How many of them were there before the ones that are falling.
  final int before;

  /// Since the first coin was let go. Null when none is falling.
  final double? seconds;

  /// How many come in, with those that find no room on top.
  final int dropped;

  @override
  void paint(Canvas canvas, Size size) {
    const top = Coins.headroom;
    final t = seconds;
    final sag = t == null ? 0.0 : Coins.sag(t, dropped);

    // The far side of the purse, seen over the front.
    _inHalves(canvas, size, (color, _) {
      final dark = (pal.isDark ? pal.bg : Colors.black).withValues(alpha: pal.isDark ? 0.55 : 0.32);
      canvas.drawRRect(
        RRect.fromLTRBR(12, top - 18, size.width - 12, top + 60, const Radius.circular(26)),
        Paint()..color = Color.alphaBlend(dark, color),
      );
    });

    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(-40, Coins._ceiling, size.width + 40, size.height))
      ..translate(size.width / 2, top + sag * 0.6);
    if (mode < 0.99) {
      _pile(canvas, coins, risen * (1 - mode), money: true, t: mode < 0.5 ? t : null);
    }
    if (mode > 0.01) {
      _pile(canvas, tablets, risen * mode, money: false, t: mode > 0.5 ? t : null);
    }
    canvas.restore();

    final pocket = Path()
      ..moveTo(0, top + 14)
      ..quadraticBezierTo(0, top, 16, top + 1)
      ..quadraticBezierTo(size.width / 2, top + 20, size.width - 16, top + 1)
      ..quadraticBezierTo(size.width, top, size.width, top + 14)
      ..lineTo(size.width, size.height - Corner.sheet)
      ..quadraticBezierTo(size.width, size.height, size.width - Corner.sheet, size.height)
      ..lineTo(Corner.sheet, size.height)
      ..quadraticBezierTo(0, size.height, 0, size.height - Corner.sheet)
      ..close();
    canvas
      ..save()
      ..translate(0, sag);
    _inHalves(canvas, size, (color, ink) {
      canvas.drawPath(pocket, Paint()..color = color);
      _stitches(canvas, size, top, ink);
    });
    canvas.restore();
  }

  /// Turning from money to points, the second colour comes in from the right behind a seam,
  /// the way the capsules of this app are made. A blend of the two would be mud.
  void _inHalves(Canvas canvas, Size size, void Function(Color color, Color ink) draw) {
    final seam = size.width * (1 - mode);
    for (final (from, to, color, ink) in [
      (0.0, seam, pal.primary, pal.onPrimary),
      (seam, size.width, pal.accent, pal.onAccent),
    ]) {
      if (to - from < 0.5) continue;
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(from, -40, to, size.height + 40), doAntiAlias: false);
      draw(color, ink);
      canvas.restore();
    }
  }

  /// Little capsules along the opening.
  void _stitches(Canvas canvas, Size size, double top, Color ink) {
    final seam = Path()
      ..moveTo(20, top + 13)
      ..quadraticBezierTo(size.width / 2, top + 31, size.width - 20, top + 13);
    final thread = Paint()
      ..color = ink.withValues(alpha: 0.34)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    for (final line in seam.computeMetrics()) {
      final stitches = (line.length / 15).floor();
      final step = line.length / stitches;
      for (var i = 0; i < stitches; i++) {
        final from = line.getTangentForOffset(step * (i + 0.24))!.position;
        final to = line.getTangentForOffset(step * (i + 0.76))!.position;
        canvas.drawLine(from, to, thread);
      }
    }
  }

  void _pile(Canvas canvas, int count, double up, {required bool money, required double? t}) {
    final resting = t == null ? count : math.min(before, count);
    // The last ones lie at the back.
    for (var i = count - 1; i >= 0; i--) {
      final place = Coins.places[i];
      final air = i < resting ? 0.0 : Coins.height(t! - Coins.startOf(i - resting));
      if (air == Coins._from) continue;
      _piece(
        canvas,
        Offset(place.x, Coins.radius - place.out * up + (1 - up) * 14 - air),
        turn: place.turn + air * 0.004,
        spin: air > 20 ? air * 0.03 : 0,
        money: money,
      );
    }
    if (t == null) return;
    // What finds no room on top goes all the way in.
    for (var i = count - resting; i < dropped; i++) {
      final since = t - Coins.startOf(i);
      final air = Coins._from - Coins._pull * since * since / 2;
      if (since <= 0 || air < -50) continue;
      _piece(
        canvas,
        Offset(Coins.places[i % 7].x * 0.8, Coins.radius - 20 - air),
        turn: air * 0.006,
        spin: air * 0.03,
        money: money,
      );
    }
  }

  void _piece(
    Canvas canvas,
    Offset at, {
    required double turn,
    required double spin,
    required bool money,
  }) {
    const r = Coins.radius;
    final (face, ink) = money ? (pal.accent, pal.onAccent) : (pal.primary, pal.onPrimary);
    // Seen from the side a coin is a thin line. It never quite gets there.
    final width = 0.22 + 0.78 * math.cos(spin).abs();
    Color shade(double dark) => Color.lerp(face, Colors.black, dark)!;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(turn)
      ..scale(width, 1)
      ..drawCircle(const Offset(2.4, 2), r, Paint()..color = shade(0.30))
      ..drawCircle(Offset.zero, r, Paint()..color = face)
      ..drawCircle(
        Offset.zero,
        r - 5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = shade(0.20),
      );
    if (money) {
      final letter = TextPainter(
        text: TextSpan(
          text: sign,
          style: numberStyle(23, color: ink.withValues(alpha: 0.82)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      letter
        ..paint(canvas, Offset(-letter.width / 2, -letter.height / 2))
        ..dispose();
    } else {
      // The line a tablet breaks along.
      canvas.drawLine(
        const Offset(-r + 9, 0),
        const Offset(r - 9, 0),
        Paint()
          ..color = ink.withValues(alpha: 0.7)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PursePainter old) =>
      pal != old.pal ||
      sign != old.sign ||
      risen != old.risen ||
      mode != old.mode ||
      coins != old.coins ||
      tablets != old.tablets ||
      before != old.before ||
      seconds != old.seconds ||
      dropped != old.dropped;
}
