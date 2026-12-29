import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../rides.dart';
import 'job_facts.dart';
import 'trip_summary.dart';

// Finished trips in a list, and the words for a day of them.

/// "Today", "Yesterday" or "Mon 15 Jun".
String workdayLabel(DateTime day, DateTime now) {
  final name = dayLabel(day, now), date = dateLabel(day, now);
  return name == date ? '${weekdayShort(day.weekday)} $date' : name;
}

/// One finished trip in a list, where it went rather than who it was for.
class TripRow extends StatelessWidget {
  const TripRow(this.order, {super.key, this.onTap});

  final Order order;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, back = order.status == OrderStatus.returned;
    final stars = order.rating?.riderStars, room = context.roomy;
    final row = PanelRow(
      leading: !room
          ? null
          : IconWell(
              back ? Icons.undo_rounded : Icons.home_rounded,
              color: back ? pal.warnSoft : null,
              ink: back ? pal.warn : null,
            ),
      title: order.areaName,
      subtitle: [
        if (!room) '${order.earned}',
        clockLabel(order.endedAt),
        back ? 'returned' : distanceLabel(order.distanceKm),
        if (!room && stars != null) count(stars, 'star'),
      ].join(', '),
      onTap: onTap,
      trailing: !room
          ? const SizedBox()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${order.earned}', style: numberStyle(17, color: pal.ink)),
                if (stars != null) Stars(stars),
              ],
            ),
    );
    // Some parts of town have names that would break apart with the largest letters.
    return MediaQuery.withClampedTextScaling(maxScaleFactor: 1.75, child: row);
  }
}

/// "4 ★", with words for a screen reader.
class Stars extends StatelessWidget {
  const Stars(this.stars, {super.key});

  final int stars;

  @override
  Widget build(BuildContext context) => Semantics(
    label: count(stars, 'star'),
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$stars', style: context.text.labelMedium!.copyWith(color: context.pal.muted)),
        const SizedBox(width: 2),
        Icon(Icons.star_rounded, size: 16, color: context.pal.warn),
      ],
    ),
  );
}

/// Everything there is to know about a finished trip.
Future<void> showTrip(BuildContext context, Order order, DateTime now) => showAppSheet<void>(
  context,
  title: dayLabel(order.endedAt, now),
  builder: (context) => TripSummary(order),
);
