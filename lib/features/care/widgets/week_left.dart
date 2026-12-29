import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/doses.dart';

/// For how long the medicine of a reminder still lasts: "2 days left" in the colour of a warning,
/// and a week of seven capsules with that many of them full.
class WeekLeft extends StatelessWidget {
  const WeekLeft(this.reminder, {super.key});

  final Reminder reminder;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, days = reminder.daysLeft ?? 0;
    final color = days < 2 ? pal.bad : pal.warn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(lastsWords(reminder), style: context.text.titleSmall!.copyWith(color: color)),
        // More than a week would be a full bar, which says nothing.
        if (days < 7)
          ExcludeSemantics(
            child: Springy(
              target: days.toDouble(),
              from: 0,
              builder: (context, full, _) => CustomPaint(
                size: const Size(112, 7),
                painter: _WeekPainter(full, color: color, empty: pal.line),
              ),
            ),
          ),
      ],
    );
  }
}

/// Seven small capsules in a row, the first [full] of them in [color].
class _WeekPainter extends CustomPainter {
  const _WeekPainter(this.full, {required this.color, required this.empty});

  final double full;
  final Color color, empty;

  static const _gap = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final wide = (size.width - 6 * _gap) / 7, round = Radius.circular(size.height / 2);
    for (var day = 0; day < 7; day++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(day * (wide + _gap), 0, wide, size.height), round),
        Paint()..color = Color.lerp(empty, color, (full - day).clamp(0, 1))!,
      );
    }
  }

  @override
  bool shouldRepaint(_WeekPainter old) =>
      full != old.full || color != old.color || empty != old.empty;
}
