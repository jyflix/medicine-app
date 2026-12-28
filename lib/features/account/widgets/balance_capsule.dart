import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// What the customer has with the pharmacy, as one capsule: money in one half, points in
/// the other. The halves click shut when the page opens and part under a finger.
class BalanceCapsule extends StatefulWidget {
  const BalanceCapsule({
    super.key,
    required this.money,
    required this.points,
    required this.onMoney,
    required this.onPoints,
  });

  final Money money;
  final int points;
  final VoidCallback onMoney;
  final VoidCallback onPoints;

  @override
  State<BalanceCapsule> createState() => _BalanceCapsuleState();
}

class _BalanceCapsuleState extends State<BalanceCapsule> {
  bool _held = false;

  void _hold(bool held) {
    if (_held != held) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Listener(
      onPointerDown: (_) => _hold(true),
      onPointerUp: (_) => _hold(false),
      onPointerCancel: (_) => _hold(false),
      child: Springy(
        from: 4,
        target: _held ? 1 : 0,
        spring: Motion.bouncy,
        builder: (context, open, child) => CustomPaint(
          painter: _HalvesPainter(a: pal.primary, b: pal.accent, open: open, seam: _share / 100),
          child: child,
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final size = _figureSize(context, box.maxWidth);
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: _share,
                    child: _Half(
                      label: 'Wallet, ${widget.money}',
                      title: 'Wallet',
                      ink: pal.onPrimary,
                      inset: _moneyInset,
                      onTap: widget.onMoney,
                      figure: RollingMoney(
                        value: widget.money,
                        style: numberStyle(size, color: pal.onPrimary),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 100 - _share,
                    child: _Half(
                      label: count(widget.points, 'point'),
                      title: 'Points',
                      ink: pal.onAccent,
                      inset: _pointsInset,
                      onTap: widget.onPoints,
                      figure: RollingNumber(
                        value: widget.points,
                        style: numberStyle(size, color: pal.onAccent),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// The largest size at which both figures fit. One that is bigger than the other would
  /// look like it counts for more.
  double _figureSize(BuildContext context, double width) {
    double fit(String figure, int share, EdgeInsets inset) {
      final text = TextPainter(
        text: TextSpan(text: figure, style: numberStyle(_largest)),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final wide = text.width;
      text.dispose();
      return (width * share / 100 - inset.horizontal) / wide;
    }

    return _largest *
        [
          1.0,
          fit('${widget.money}', _share, _moneyInset),
          fit('${widget.points}', 100 - _share, _pointsInset),
        ].reduce(math.min);
  }

  static const _largest = 34.0;
  static const _moneyInset = EdgeInsets.fromLTRB(34, 20, 14, 22);
  static const _pointsInset = EdgeInsets.fromLTRB(20, 20, 26, 22);

  /// How much of the width belongs to the money, in percent.
  static const _share = 57;
}

class _Half extends StatelessWidget {
  const _Half({
    required this.label,
    required this.title,
    required this.ink,
    required this.inset,
    required this.onTap,
    required this.figure,
  });

  final String label;
  final String title;
  final Color ink;
  final EdgeInsets inset;
  final VoidCallback onTap;
  final Widget figure;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: label,
    depth: 0.96,
    child: Padding(
      padding: inset,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            maxLines: 1,
            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
            style: context.text.labelLarge!.copyWith(color: ink),
          ),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: figure),
        ],
      ),
    ),
  );
}

/// Paints the two halves. They are shut when [open] is 0, a small gap apart at 1, and further apart
/// above that, which is where they come from when the page opens.
class _HalvesPainter extends CustomPainter {
  const _HalvesPainter({required this.a, required this.b, required this.open, required this.seam});

  final Color a, b;
  final double open;

  /// Where the halves meet, as a share of the width.
  final double seam;

  @override
  void paint(Canvas canvas, Size size) {
    final cap = Radius.circular(math.min(size.height / 2, 60));
    final gap = math.max<double>(0, open) * 3.5;
    final lip = Radius.circular(math.min(gap * 1.6, 9));
    final x = size.width * seam;
    // Closed halves overlap by a hair, so no light shows through the seam.
    final joined = gap < 0.05 ? 0.3 : 0.0;
    _half(
      canvas,
      RRect.fromLTRBAndCorners(
        -math.max(0.0, gap - 3.5),
        0,
        x - gap + joined,
        size.height,
        topLeft: cap,
        bottomLeft: cap,
        topRight: lip,
        bottomRight: lip,
      ),
      a,
      from: cap.x * 0.8,
      to: 14,
    );
    _half(
      canvas,
      RRect.fromLTRBAndCorners(
        x + gap,
        0,
        size.width + math.max(0.0, gap - 3.5),
        size.height,
        topRight: cap,
        bottomRight: cap,
        topLeft: lip,
        bottomLeft: lip,
      ),
      b,
      from: 14,
      to: cap.x * 0.8,
    );
  }

  /// A soft underside and a bright line on top make it read as a solid object.
  void _half(Canvas canvas, RRect shape, Color color, {required double from, required double to}) {
    final box = shape.outerRect, r = box.height / 2;
    final under = Path()
      ..addRect(box)
      ..addRRect(
        RRect.fromRectAndRadius(box.inflate(r).translate(0, -r * 1.2), Radius.circular(r * 2)),
      )
      ..fillType = PathFillType.evenOdd;
    canvas
      ..drawRRect(shape, Paint()..color = color)
      ..save()
      ..clipRRect(shape)
      ..drawPath(under, Paint()..color = Colors.black.withValues(alpha: 0.09))
      ..drawLine(
        Offset(box.left + from, box.top + 11),
        Offset(box.right - to, box.top + 11),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.4)
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_HalvesPainter old) =>
      a != old.a || b != old.b || open != old.open || seam != old.seam;
}
