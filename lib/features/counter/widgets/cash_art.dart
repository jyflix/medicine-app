import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money;

import '../../../core/kit.dart';

// Banknotes and coins for the trays of the cash drawer, painted in code.

/// A few notes of one kind lying on each other. The last one may still be falling: [layers] is
/// 2.4 while the third is on its way down.
class NoteArt extends CustomPainter {
  const NoteArt(this.worth, {required this.layers});

  /// What one of them is worth.
  final int worth;
  final double layers;

  /// More notes make a thicker pile, but not a hundred times as thick.
  static int layersFor(int many) => many <= 0
      ? 0
      : many < 4
      ? many
      : math.min(8, 2 + (math.log(many) / math.ln2).round());

  /// Paper and print, in the colours people know the notes by.
  static (Color, Color) _coloursOf(int worth) => switch (worth) {
    500 => (const Color(0xFFBFC5B9), const Color(0xFF434D43)),
    200 => (const Color(0xFFF7CB55), const Color(0xFF714600)),
    100 => (const Color(0xFFC3B3E3), const Color(0xFF43307A)),
    50 => (const Color(0xFF82D3E4), const Color(0xFF0A4E5E)),
    20 || 5 => (const Color(0xFFCFDF78), const Color(0xFF48560A)),
    _ => (const Color(0xFFD6AE8B), const Color(0xFF583014)),
  };

  static final _numbers = <(int, Color), TextPainter>{};

  /// The number on a note. There are only a few, and they are drawn over and over.
  TextPainter _number(Color color) => _numbers[(worth, color)] ??= TextPainter(
    text: TextSpan(
      text: Money.of(worth).format(),
      style: numberStyle(15, weight: FontWeight.w700, color: color),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final wide = math.min(size.width - 8, 82.0), high = wide * 0.46;
    // Where the lowest one lies. The pile grows towards the top.
    final place = Rect.fromCenter(
      center: Offset(size.width / 2, size.height - 6 - high / 2),
      width: wide,
      height: high,
    );
    const round = Radius.circular(5);
    final (paper, print) = _coloursOf(worth);
    // A pale one shows which notes belong here while there are none.
    if (layers < 1) {
      final number = _number(print);
      canvas
        ..saveLayer(null, Paint()..color = Colors.black.withValues(alpha: 0.5 * (1 - layers)))
        ..drawRRect(RRect.fromRectAndRadius(place, round), Paint()..color = paper);
      number.paint(canvas, place.center - number.size.center(Offset.zero));
      canvas.restore();
    }
    final top = layers.ceil();
    for (var i = 0; i < top; i++) {
      final here = (layers - i).clamp(0.0, 1.0), away = 1 - here;
      // Nobody lays them exactly on each other.
      final lean = math.sin(i * 2.4 + worth) * 0.045 + away * 0.3;
      final at = place.center + Offset(math.cos(i * 1.9) * 1.4, -i * 2.6 - away * away * 46);
      final sheet = Rect.fromCenter(center: Offset.zero, width: wide, height: high);
      final fade = math.min(1.0, here * 2.2);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(lean)
        ..drawRRect(
          RRect.fromRectAndRadius(sheet.shift(const Offset(0, 1.6)), round),
          Paint()..color = print.withValues(alpha: 0.28 * fade),
        )
        ..drawRRect(
          RRect.fromRectAndRadius(sheet, round),
          Paint()..color = Color.lerp(paper, print, i.isOdd ? 0.07 : 0)!.withValues(alpha: fade),
        );
      if (i >= top - 2) {
        final number = _number(print);
        final line = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = print.withValues(alpha: 0.35 * fade);
        canvas
          ..drawRRect(RRect.fromRectAndRadius(sheet.deflate(3.6), const Radius.circular(3)), line)
          ..drawCircle(Offset(-wide * 0.36, 0), high * 0.17, line)
          ..drawCircle(Offset(wide * 0.36, 0), high * 0.17, line);
        number.paint(canvas, -number.size.center(Offset.zero));
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(NoteArt old) => old.worth != worth || old.layers != layers;
}

/// A heap of coins in its tray. The last one may still be falling, as with [NoteArt].
class CoinArt extends CustomPainter {
  const CoinArt(this.layers, {required this.well});

  final double layers;
  final Color well;

  static int layersFor(Money sum) => !sum.isPositive
      ? 0
      : math.min(_places.length, 2 + (math.log(math.max(1, sum.major)) / math.ln2 * 1.1).round());

  /// Where each one comes to lie, from the middle of the tray: a heap from the bottom up.
  static const _places = [
    Offset(-20, 14),
    Offset(2, 15),
    Offset(22, 13),
    Offset(-9, 8),
    Offset(12, 8),
    Offset(-24, 5),
    Offset(25, 4),
    Offset(1, 3),
    Offset(-14, -1),
    Offset(14, -1),
    Offset(-3, -6),
    Offset(9, -9),
  ];

  static const _gold = Color(0xFFF0BE4A), _silver = Color(0xFFD5DAD8);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Corner.s)))
      ..drawPaint(Paint()..color = well);
    // Three pale ones show what belongs here while there are none.
    if (layers < 1) {
      canvas.saveLayer(null, Paint()..color = Colors.black.withValues(alpha: 0.4 * (1 - layers)));
      _coins(canvas, size, 3);
      canvas.restore();
    }
    _coins(canvas, size, layers);
    canvas.restore();
  }

  void _coins(Canvas canvas, Size size, double many) {
    final centre = size.center(Offset.zero);
    for (var i = 0; i < math.min(many.ceil(), _places.length); i++) {
      final away = 1 - (many - i).clamp(0.0, 1.0);
      final at = centre + _places[i] - Offset(0, away * away * 60);
      final radius = 9.0 + (i * 7 % 3), face = i % 3 == 1 ? _gold : _silver;
      final edge = Color.lerp(face, const Color(0xFF3B3220), 0.42)!;
      Rect round(double r, [double down = 0]) =>
          Rect.fromCenter(center: at + Offset(0, down), width: r * 2, height: r * 1.5);
      canvas
        ..drawOval(round(radius, 2.4), Paint()..color = edge)
        ..drawOval(round(radius), Paint()..color = face)
        ..drawOval(
          round(radius * 0.66),
          // The large ones are of two metals.
          i % 4 == 0
              ? (Paint()..color = _gold)
              : (Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.1
                  ..color = edge.withValues(alpha: 0.5)),
        );
    }
  }

  @override
  bool shouldRepaint(CoinArt old) => old.layers != layers || old.well != well;
}
