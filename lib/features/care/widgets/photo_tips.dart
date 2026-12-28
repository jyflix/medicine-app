import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import 'letters.dart';

/// Three small pictures of what makes a photo of a prescription easy to read.
class PhotoTips extends StatelessWidget {
  const PhotoTips({super.key});

  static const _tips = [
    (_Tip.whole, 'The whole page'),
    (_Tip.light, 'Good light'),
    (_Tip.sharp, 'Flat and sharp'),
  ];

  @override
  Widget build(BuildContext context) {
    final large = context.largeLetters;
    final tips = [
      for (final (tip, words) in _tips)
        Flex(
          direction: large ? Axis.horizontal : Axis.vertical,
          mainAxisSize: large ? MainAxisSize.max : MainAxisSize.min,
          spacing: large ? 14 : 8,
          children: [
            ExcludeSemantics(
              child: CustomPaint(size: const Size(76, 64), painter: _TipPainter(tip, context.pal)),
            ),
            Flexible(
              child: Text(
                words,
                textAlign: large ? TextAlign.start : TextAlign.center,
                style: context.text.labelMedium!.copyWith(color: context.pal.muted),
              ),
            ),
          ],
        ),
    ];
    return Semantics(
      container: true,
      child: large
          ? Column(spacing: 10, children: tips)
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [for (final tip in tips) Expanded(child: tip)],
            ),
    );
  }
}

enum _Tip { whole, light, sharp }

/// The picture of one tip, drawn on a field of 76 by 64.
class _TipPainter extends CustomPainter {
  const _TipPainter(this.tip, this.pal);

  final _Tip tip;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 76);
    const page = Rect.fromLTWH(22, 9, 32, 44);
    final line = Paint()
      ..color = pal.primaryText
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.6;
    switch (tip) {
      case _Tip.whole:
        _page(canvas, page);
        // The corners of a viewfinder with a little room around the paper.
        final view = page.inflate(7);
        for (final (corner, x, y) in [
          (view.topLeft, 1, 1),
          (view.topRight, -1, 1),
          (view.bottomLeft, 1, -1),
          (view.bottomRight, -1, -1),
        ]) {
          canvas.drawPath(
            Path()
              ..moveTo(corner.dx + 9 * x, corner.dy)
              ..lineTo(corner.dx + 3 * x, corner.dy)
              ..quadraticBezierTo(corner.dx, corner.dy, corner.dx, corner.dy + 3.0 * y)
              ..lineTo(corner.dx, corner.dy + 9 * y),
            line,
          );
        }
      case _Tip.light:
        const sun = Offset(60, 14);
        canvas.drawPath(
          Path()
            ..moveTo(sun.dx - 4, sun.dy - 4)
            ..lineTo(page.left - 8, page.bottom - 8)
            ..lineTo(page.right, page.bottom + 6)
            ..lineTo(sun.dx + 4, sun.dy + 4)
            ..close(),
          Paint()..color = pal.accent.withValues(alpha: 0.35),
        );
        _page(canvas, page);
        canvas.drawCircle(sun, 7.5, Paint()..color = pal.accent);
        for (var i = 0; i < 8; i++) {
          final ray = Offset.fromDirection(math.pi / 4 * i + 0.2);
          canvas.drawLine(
            sun + ray * 10.5,
            sun + ray * 13,
            Paint()
              ..color = pal.accent
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 2.4,
          );
        }
      case _Tip.sharp:
        _page(canvas, page);
        // A lens over the writing, where it is easy to read.
        const lens = Offset(48, 38);
        canvas
          ..drawLine(
            lens + const Offset(8.5, 8.5),
            lens + const Offset(15, 15),
            line..strokeWidth = 4,
          )
          ..drawCircle(lens, 12, Paint()..color = pal.surface)
          ..drawCircle(lens, 12, line..strokeWidth = 2.6);
        final ink = Paint()
          ..color = pal.primaryText
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.8;
        canvas
          ..drawLine(lens + const Offset(-5.5, -3), lens + const Offset(5.5, -3), ink)
          ..drawLine(lens + const Offset(-5.5, 3), lens + const Offset(2, 3), ink);
    }
  }

  void _page(Canvas canvas, Rect page) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(page, const Radius.circular(5)),
      Paint()..color = pal.surface,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(page, const Radius.circular(5)),
      Paint()
        ..color = pal.primaryText.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    final ink = Paint()
      ..color = pal.primaryText.withValues(alpha: 0.45)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(page.left + 6, page.top + 6, 9, 4),
        const Radius.circular(2),
      ),
      Paint()..color = pal.primary,
    );
    for (final (i, share) in const [0.95, 0.7, 0.85, 0.5].indexed) {
      final y = page.top + 17 + i * 6.5;
      canvas.drawLine(
        Offset(page.left + 6.5, y),
        Offset(page.left + 6.5 + (page.width - 13) * share, y),
        ink,
      );
    }
  }

  @override
  bool shouldRepaint(_TipPainter old) => tip != old.tip || pal != old.pal;
}
