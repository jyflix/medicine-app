import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../rides.dart';
import 'offer_card.dart';
import 'route_sketch.dart';

/// A finished trip: what it paid and how it went. Who lives there is nobody's business any
/// more, so it stops at the neighbourhood.
class TripSummary extends StatelessWidget {
  const TripSummary(this.order, {super.key, required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, back = order.status == OrderStatus.returned;
    final collected = order.timeOf(OrderStatus.pickedUp), ended = order.endedAt;
    final stars = order.rating?.riderStars;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('${order.earned}', style: numberStyle(52, color: pal.ink)),
        ),
        Text(
          back
              ? 'For the trip, although it came back'
              : order.tipEarned.isPositive
              ? '${order.riderPay} for the trip, ${order.tipEarned} tip'
              : 'For the trip',
          style: context.text.bodyLarge!.copyWith(color: pal.muted),
        ),
        const SizedBox(height: Gap.l),
        RouteSketch(km: order.distanceKm, area: order.areaName),
        const SizedBox(height: Gap.l),
        Wrap(
          spacing: Gap.l,
          runSpacing: Gap.s,
          children: [
            JobFact(Icons.shopping_bag_rounded, count(order.units, 'item')),
            if (collected != null)
              JobFact(Icons.timer_rounded, spanLabel(ended.difference(collected))),
            if (!back && order.payMethod == PayMethod.cash && order.bill.payable.isPositive)
              JobFact(Icons.payments_rounded, '${order.bill.payable} in cash'),
          ],
        ),
        const SizedBox(height: Gap.l),
        PanelGroup(
          children: [
            if (collected != null)
              PanelRow(
                icon: Icons.storefront_rounded,
                title: 'Collected',
                value: clockLabel(collected),
              ),
            PanelRow(
              icon: back ? Icons.undo_rounded : Icons.check_rounded,
              title: back ? 'Brought back' : 'Delivered',
              subtitle: order.cancelReason.isEmpty ? null : order.cancelReason,
              value: clockLabel(ended),
            ),
          ],
        ),
        if (!back) ...[
          const SizedBox(height: Gap.l),
          if (stars == null)
            Text(
              'The customer has not rated this trip.',
              style: context.text.bodyMedium!.copyWith(color: pal.muted),
            )
          else
            Row(
              children: [
                StarRating(value: stars.toDouble(), size: 28),
                const SizedBox(width: Gap.m),
                Expanded(child: Text('From the customer', style: context.text.bodyMedium)),
              ],
            ),
        ],
      ],
    );
  }
}
