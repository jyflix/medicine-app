import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'day_figures.dart';
import 'job_facts.dart';
import 'trip_map.dart';
import 'trip_stops.dart';

/// A finished trip: the way, what it paid and how it went. Who lives there is nobody's business
/// any more, so it stops at the neighbourhood.
class TripSummary extends ConsumerWidget {
  const TripSummary(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, back = order.status == OrderStatus.returned;
    final collected = order.timeOf(OrderStatus.pickedUp), ended = order.endedAt;
    final tip = order.tipEarned, stars = order.rating?.riderStars;
    final paidInCash = !back && order.payMethod == PayMethod.cash && order.bill.payable.isPositive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(borderRadius: Corner.large, child: TripMap(order, height: 180)),
        const SizedBox(height: Gap.l),
        Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('${order.earned}', style: numberStyle(44, color: pal.ink)),
              ),
            ),
            if (stars != null) ...[
              const SizedBox(width: Gap.m),
              StarRating(value: stars.toDouble(), size: 24),
            ],
          ],
        ),
        if (back)
          const Align(
            alignment: Alignment.centerLeft,
            child: Tag('Returned', icon: Icons.undo_rounded, tone: Tone.warn),
          )
        else if (tip.isPositive)
          Text(
            '${order.riderPay} + $tip tip',
            style: context.text.bodyLarge!.copyWith(color: pal.muted),
          ),
        const SizedBox(height: Gap.xl),
        TripStops(
          from: (
            place: ref.watch(shopProvider).name,
            more: collected == null ? 'Picked up' : 'Picked up, ${clockLabel(collected)}',
          ),
          to: (
            place: order.areaName,
            more: '${back ? 'Not delivered' : 'Delivered'}, ${clockLabel(ended)}',
          ),
        ),
        if (order.cancelReason.isNotEmpty) ...[
          const SizedBox(height: Gap.l),
          JobFact(Icons.info_rounded, order.cancelReason),
        ],
        const SizedBox(height: Gap.xl),
        FigureCells([
          (value: distanceLabel(order.distanceKm), name: 'Distance'),
          if (collected != null) (value: spanLabel(ended.difference(collected)), name: 'Time'),
          paidInCash
              ? (value: '${order.bill.payable}', name: 'Cash')
              : (value: '${order.units}', name: order.units == 1 ? 'Item' : 'Items'),
        ]),
        const SizedBox(height: Gap.s),
      ],
    );
  }
}
