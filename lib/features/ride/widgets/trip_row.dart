import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../rides.dart';
import 'offer_card.dart';
import 'trip_summary.dart';

/// "Today", "Yesterday" or "Mon 15 Jun".
String workdayLabel(DateTime day, DateTime now) {
  final name = dayLabel(day, now), date = dateLabel(day, now);
  return name == date ? '${weekdayShort(day.weekday)} $date' : name;
}

/// "3 trips, 12 km, ₹20 tips": a day or a week in one line.
String workLabel(Iterable<Order> trips) {
  final tips = Money.sum(trips.map((o) => o.tipEarned));
  return [
    count(trips.length, 'trip'),
    distanceLabel(trips.fold(0, (km, o) => km + o.distanceKm)),
    if (tips.isPositive) '$tips tips',
  ].join(', ');
}

/// One finished trip in a list, where it went rather than who it was for.
class TripRow extends StatelessWidget {
  const TripRow(this.order, {super.key, this.onTap});

  final Order order;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, back = order.status == OrderStatus.returned;
    final stars = order.rating?.riderStars;
    return PanelRow(
      leading: IconWell(
        back ? Icons.undo_rounded : Icons.home_rounded,
        color: back ? pal.warnSoft : null,
        ink: back ? pal.warn : null,
      ),
      title: order.areaName,
      subtitle: [
        clockLabel(order.endedAt),
        distanceLabel(order.distanceKm),
        if (back) 'brought back',
      ].join(', '),
      onTap: onTap,
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('${order.earned}', style: numberStyle(17, color: pal.ink)),
          if (stars != null) Stars(stars),
        ],
      ),
    );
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
Future<void> showTrip(BuildContext context, Order order) => showAppSheet<void>(
  context,
  title: 'Trip ${order.number}',
  builder: (context) => TripSummary(order),
);
