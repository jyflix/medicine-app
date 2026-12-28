import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

// The small pictures on the tools of the admin. They show what is going on: the coupons that
// run, the banners customers see, and the sign on the door of the shop.

/// The coupons that run, as a small fan of tickets. Only the one in front can be read.
class TicketGlance extends StatelessWidget {
  const TicketGlance(this.running, {super.key});

  final List<Coupon> running;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return _Fan([
      for (final (i, coupon) in running.take(3).indexed)
        CustomPaint(
          painter: _TicketPainter(
            paper: _behind(pal, pal.accent, i),
            stub: _behind(pal, pal.primary, i),
            edge: pal.surface,
          ),
          child: SizedBox(
            width: 54,
            height: 32,
            child: i > 0
                ? null
                : Padding(
                    padding: const EdgeInsets.only(left: 3, right: _TicketPainter.stubWidth),
                    child: Center(
                      child: Text(
                        switch (coupon.kind) {
                          CouponKind.percent => '${coupon.value}%',
                          CouponKind.flat => Money(coupon.value).compact,
                          CouponKind.freeDelivery => 'Free',
                        },
                        textScaler: TextScaler.noScaling,
                        maxLines: 1,
                        style: numberStyle(12.5, color: pal.onAccent),
                      ),
                    ),
                  ),
          ),
        ),
    ]);
  }
}

/// Banners in their own colours, the first one in front.
class BannerGlance extends StatelessWidget {
  const BannerGlance(this.shown, {super.key});

  final List<Promo> shown;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return _Fan([
      for (final (i, promo) in shown.take(3).indexed)
        DecoratedBox(
          decoration: BoxDecoration(
            color: _behind(pal, Color(promo.colorA), i),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: pal.surface, width: 1.5),
          ),
          child: SizedBox(
            width: 53,
            height: 34,
            child: Align(
              alignment: const Alignment(-0.55, 0.5),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: _behind(pal, Color(promo.colorB), i),
                  shape: const StadiumBorder(),
                ),
                child: const SizedBox(width: 20, height: 8),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// What lies further back is paler.
Color _behind(Pal pal, Color color, int place) => Color.lerp(color, pal.surface, 0.3 * place)!;

/// A few small things, one behind the other, spread like a hand of cards.
class _Fan extends StatelessWidget {
  const _Fan(this.items);

  final List<Widget> items;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 74,
    height: 40,
    child: Stack(
      alignment: Alignment.centerRight,
      children: [
        // The first one last, so that it lies on top.
        for (var i = items.length - 1; i >= 0; i--)
          Transform.translate(
            offset: Offset(-8.0 * i, 0),
            child: Transform.rotate(
              angle: 0.05 - 0.11 * i,
              alignment: Alignment.bottomRight,
              child: items[i],
            ),
          ),
      ],
    ),
  );
}

/// A ticket with its stub, and a bite out of both edges where they meet.
class _TicketPainter extends CustomPainter {
  const _TicketPainter({required this.paper, required this.stub, required this.edge});

  final Color paper, stub, edge;

  static const double stubWidth = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final tear = size.width - stubWidth;
    final shape = Path.combine(
      PathOperation.difference,
      Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(9))),
      Path()
        ..addOval(Rect.fromCircle(center: Offset(tear, 0), radius: 3.4))
        ..addOval(Rect.fromCircle(center: Offset(tear, size.height), radius: 3.4)),
    );
    canvas
      ..drawPath(
        shape,
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      )
      ..save()
      ..clipPath(shape)
      ..drawRect(Offset.zero & size, Paint()..color = paper)
      ..drawRect(Rect.fromLTRB(tear, 0, size.width, size.height), Paint()..color = stub)
      ..restore();
  }

  @override
  bool shouldRepaint(_TicketPainter old) =>
      paper != old.paper || stub != old.stub || edge != old.edge;
}

/// The sign on the shop's door. It is turned around when the shop opens or closes.
class DoorSign extends StatelessWidget {
  const DoorSign({super.key, required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 64,
    height: 42,
    child: Springy(
      target: open ? 0 : 1,
      spring: Motion.bouncy,
      builder: (context, turn, _) {
        final back = math.cos(turn * math.pi) < 0;
        return CustomPaint(
          painter: _StringPainter(context.pal.muted),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.006)
                // Seen from behind, the other side is the right way round again.
                ..rotateY(turn * math.pi + (back ? math.pi : 0)),
              child: _Side(open: !back),
            ),
          ),
        );
      },
    ),
  );
}

class _Side extends StatelessWidget {
  const _Side({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: open ? pal.good : pal.muted,
        borderRadius: BorderRadius.circular(9),
      ),
      child: SizedBox(
        width: 60,
        height: 27,
        child: Center(
          child: Text(
            open ? 'Open' : 'Closed',
            textScaler: TextScaler.noScaling,
            style: context.text.labelMedium!.copyWith(color: pal.surface),
          ),
        ),
      ),
    );
  }
}

/// The string the sign hangs from, and its nail.
class _StringPainter extends CustomPainter {
  const _StringPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final nail = Offset(size.width / 2, 3), line = Paint()..color = color;
    canvas
      ..drawPath(
        Path()
          ..moveTo(14, 17)
          ..lineTo(nail.dx, nail.dy)
          ..lineTo(size.width - 14, 17),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawCircle(nail, 2.6, line);
  }

  @override
  bool shouldRepaint(_StringPainter old) => color != old.color;
}
