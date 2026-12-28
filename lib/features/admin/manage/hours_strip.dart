import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/open_hours.dart';

export '../../common/open_hours.dart' show isAllDay;

// The opening hours of the shop, in words and as a strip across the day.

/// The minutes of a day. Opening hours are counted in minutes after midnight.
const _day = 24 * 60;

/// "8 am to 10 pm", "Day and night".
String hoursWords(ShopSettings shop) => isAllDay(shop)
    ? 'Day and night'
    : '${minuteLabel(shop.opensAt)} to ${minuteLabel(shop.closesAt)}';

/// How long that is, and what is special about it: "14 hours a day".
String hoursNote(ShopSettings shop) {
  final open = (shop.closesAt - shop.opensAt) % _day;
  final hours = open ~/ 60, half = open % 60;
  final long = half == 0 ? count(hours, 'hour') : spanLabel(Duration(minutes: open));
  return shop.closesAt < shop.opensAt
      ? 'Open $long, until ${minuteLabel(shop.closesAt)} the next day.'
      : 'Open $long a day.';
}

/// The day as a line from midnight to midnight, and the opening hours as a capsule on it.
class HoursStrip extends StatelessWidget {
  const HoursStrip({super.key, required this.shop, required this.now});

  final ShopSettings shop;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, small = context.text.labelSmall!.copyWith(color: pal.muted);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    // A shop that is open past midnight closes on the next day.
    final closes = shop.closesAt < shop.opensAt ? shop.closesAt + _day : shop.closesAt;
    return Semantics(
      label: 'Open ${hoursWords(shop)}',
      child: ExcludeSemantics(
        child: Column(
          children: [
            Springy(
              target: shop.opensAt.toDouble(),
              builder: (context, opens, _) => Springy(
                target: closes.toDouble(),
                builder: (context, closes, _) => CustomPaint(
                  size: const Size.fromHeight(38),
                  painter: _HoursPainter(
                    opens: opens / _day,
                    closes: closes / _day,
                    now: (now.hour * 60 + now.minute) / _day,
                    pal: pal,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final hour in context.roomy ? const [0, 6, 12, 18, 24] : const [0, 12, 24])
                  Text(minuteLabel(hour * 60), textScaler: scaler, style: small),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HoursPainter extends CustomPainter {
  const _HoursPainter({
    required this.opens,
    required this.closes,
    required this.now,
    required this.pal,
  });

  /// As parts of a day. [closes] is more than 1 when that is on the next day.
  final double opens, closes, now;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 5.0;
    final track = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    canvas
      ..drawRRect(track, Paint()..color = pal.sunken)
      ..save()
      ..clipRRect(track.deflate(inset));
    final w = size.width - 2 * inset, high = size.height - 2 * inset;
    // Past midnight it goes on at the beginning of the line.
    for (final shift in const [0, -1]) {
      final from = inset + (opens + shift) * w, to = inset + (closes + shift) * w;
      if (to <= inset || from >= size.width) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(from, inset, math.max(to, from + high), inset + high),
          Radius.circular(high / 2),
        ),
        Paint()..color = pal.primary,
      );
    }
    canvas.restore();
    final at = Offset(inset + now * w, size.height / 2);
    canvas
      ..drawLine(
        at.translate(0, -high / 2 + 4),
        at.translate(0, high / 2 - 4),
        Paint()
          ..color = pal.sunken
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round,
      )
      ..drawLine(
        at.translate(0, -high / 2 + 4),
        at.translate(0, high / 2 - 4),
        Paint()
          ..color = pal.accent
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_HoursPainter old) =>
      opens != old.opens || closes != old.closes || now != old.now || pal != old.pal;
}
