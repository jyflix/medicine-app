import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart' show PayMethodWords;
import '../common/order_words.dart' show rideShare;
import 'figures.dart';
import 'order_steps.dart' show customerOf;
import 'refunds.dart';
import 'words.dart';

// How far an order is and how it ended, for the admin and for support. The counter has its own
// pages for that.

/// How far an open order has come and whether it will be there in time.
class ProgressPanel extends ConsumerWidget {
  const ProgressPanel(this.order, {super.key, required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final late = order.lateBy(now), words = asLine(whereabouts(order));
    final shop = ref.watch(shopProvider.select((s) => s.at));
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Swap(
            alignment: AlignmentDirectional.centerStart,
            child: Text(words, key: ValueKey(words), style: context.text.titleLarge),
          ),
          const SizedBox(height: 2),
          Text(_promise, style: context.text.bodyMedium!.copyWith(color: context.pal.muted)),
          const SizedBox(height: Gap.m),
          _Tags([
            if (late)
              Tag(
                '${spanLabel(now.difference(order.slot!.end))} late',
                tone: Tone.bad,
                icon: Icons.schedule_rounded,
              ),
            _paid(order),
          ]),
          const SizedBox(height: Gap.l),
          OrderTrack(status: order.status, ride: rideShare(order, shop)),
        ],
      ),
    );
  }

  String get _promise {
    final far = '${distanceLabel(order.distanceKm)} away', slot = order.slot;
    if (slot == null) return asLine(far);
    return order.isScheduled
        ? 'Wanted ${midSentence(slotLabel(slot, now))}, $far'
        : 'Promised by ${clockLabel(slot.end)}, $far';
  }
}

/// How an order ended, what became of the money and what the customer thought of it.
class EndPanel extends StatelessWidget {
  const EndPanel(this.order, {super.key, required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, good = !order.status.isFailed;
    final at = order.timeOf(order.status) ?? order.updatedAt;
    final (icon, title) = switch (order.status) {
      OrderStatus.delivered when order.isCounter => (
        Icons.storefront_rounded,
        'Sold at the counter',
      ),
      // Somebody who picked a time was not waiting since they ordered.
      OrderStatus.delivered when order.isScheduled => (Icons.check_rounded, 'Delivered'),
      OrderStatus.delivered => (
        Icons.check_rounded,
        'Delivered in ${spanLabel(at.difference(order.createdAt))}',
      ),
      OrderStatus.returned => (Icons.keyboard_return_rounded, 'Brought back'),
      _ when order.isCounter => (Icons.undo_rounded, 'Sale undone'),
      _ => (Icons.close_rounded, 'Cancelled'),
    };
    final late = switch ((order.reachedDoorAt, order.slot?.end)) {
      (final reached?, final promised?) when good => reached.difference(promised),
      _ => null,
    };
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconWell(
                icon,
                color: good ? pal.goodSoft : pal.badSoft,
                ink: good ? pal.good : pal.bad,
                size: 52,
              ),
              const SizedBox(width: Gap.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.titleLarge),
                    Text(
                      dayTimeLabel(at, now),
                      style: context.text.bodyMedium!.copyWith(color: pal.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (good) ...[
            const SizedBox(height: Gap.m),
            _Tags([
              if (late != null)
                late > Duration.zero
                    ? Tag('${spanLabel(late)} late', tone: Tone.bad, icon: Icons.schedule_rounded)
                    : const Tag('On time', tone: Tone.good, icon: Icons.schedule_rounded),
              _paid(order),
            ]),
          ],
          if (order.cancelReason.isNotEmpty) ...[
            const SizedBox(height: Gap.m),
            Text(order.cancelReason),
          ],
          if (order.refunds.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Gap.m),
              child: Divider(),
            ),
            RefundList(order, now: now),
          ],
          if (order.rating case final rating?) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Gap.m),
              child: Divider(),
            ),
            _stars(context, 'The pharmacy', rating.shopStars),
            if (order.rider case final rider?) ...[
              const SizedBox(height: Gap.xs),
              _stars(context, rider.name, rating.riderStars),
            ],
            if (rating.comment.isNotEmpty) ...[
              const SizedBox(height: Gap.s),
              Text(
                '${customerOf(order)}: ${rating.comment}',
                style: context.text.bodyMedium!.copyWith(color: pal.muted),
              ),
            ],
          ],
        ],
      ),
    );
  }

  static Widget _stars(BuildContext context, String who, int stars) => MergeSemantics(
    child: Row(
      children: [
        Expanded(child: Text(who)),
        const SizedBox(width: Gap.m),
        StarRating(value: stars.toDouble(), size: 20),
      ],
    ),
  );
}

/// Whether the money is in, and how it came or will come.
Tag _paid(Order order) => switch (order.payStatus) {
  PayStatus.paid => Tag(
    'Paid by ${order.payMethod.phrase}',
    tone: Tone.good,
    icon: order.payMethod.icon,
  ),
  PayStatus.due => Tag(
    '${order.bill.payable} by ${order.payMethod.phrase} at the door',
    tone: Tone.warn,
    icon: order.payMethod.icon,
  ),
  PayStatus.refunded => Tag('Refunded', icon: order.payMethod.icon),
};

class _Tags extends StatelessWidget {
  const _Tags(this.tags);

  final List<Tag> tags;

  @override
  Widget build(BuildContext context) => Wrap(spacing: Gap.s, runSpacing: Gap.xs, children: tags);
}
