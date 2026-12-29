import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart';
import '../../staff/large_text.dart';
import '../../staff/minute_builder.dart';
import '../../staff/order_facts.dart' show paymentWords;
import '../../staff/order_steps.dart';
import 'wait_ring.dart';

// What stands at the top of an order's page. It says where the order is, and changes with
// every step it takes.

/// Keeps the bag in view while the list scrolls underneath. It gets smaller there, but
/// every pack still visibly falls into it.
class BagHeader extends StatefulWidget {
  const BagHeader(this.bag, {super.key});

  /// Null while there is nothing to pack. On a page that opens with a bag it is there at once. One
  /// that comes later makes its own room, and gives that back when it is gone.
  final Widget? bag;

  @override
  State<BagHeader> createState() => _BagHeaderState();
}

class _BagHeaderState extends State<BagHeader> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
    vsync: this,
    duration: Motion.slow,
    reverseDuration: Motion.base,
    value: widget.bag == null ? 0 : 1,
  );
  late final _t = CurvedAnimation(
    parent: _run,
    curve: Motion.out,
    reverseCurve: Motion.out.flipped,
  );

  /// Stays while its room closes.
  late Widget? _bag = widget.bag;

  @override
  void didUpdateWidget(BagHeader old) {
    super.didUpdateWidget(old);
    _bag = widget.bag ?? _bag;
    if ((widget.bag == null) == (old.bag == null)) return;
    if (Motion.reduced(context)) {
      _run.value = widget.bag == null ? 0 : 1;
    } else {
      widget.bag == null ? _run.reverse() : _run.forward();
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final most = (MediaQuery.sizeOf(context).height * 0.26).clamp(136.0, 216.0);
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) => _run.isDismissed
          ? const SliverToBoxAdapter()
          : SliverPersistentHeader(
              pinned: true,
              delegate: _BagDelegate(
                most: most,
                least: math.min(most, 122),
                shown: _t.value,
                pal: context.pal,
                child: child!,
              ),
            ),
      child: _bag,
    );
  }
}

class _BagDelegate extends SliverPersistentHeaderDelegate {
  const _BagDelegate({
    required this.most,
    required this.least,
    required this.shown,
    required this.pal,
    required this.child,
  });

  final double most, least, shown;
  final Pal pal;
  final Widget child;

  @override
  double get maxExtent => most * shown;
  @override
  double get minExtent => least * shown;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final height = math.max(least, maxExtent - shrinkOffset);
    final low = shrinkOffset > most - least + 2;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: pal.bg,
        border: Border(
          bottom: BorderSide(color: pal.line.withValues(alpha: low ? 0.9 : 0)),
        ),
      ),
      // Packs fly in from outside, so it may only be cut off while it opens up.
      child: ClipRect(
        clipBehavior: shown < 1 ? Clip.hardEdge : Clip.none,
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: height,
          maxHeight: height,
          child: Opacity(
            opacity: shown.clamp(0, 1),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: kReadable),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_BagDelegate old) => true;
}

/// A new order: how long the customer has been waiting for a yes, what it comes to and how it is
/// paid.
class WaitingPanel extends StatelessWidget {
  const WaitingPanel(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, large = isLargeText(context);
    final amount = Text('${order.bill.total}', style: numberStyle(25, color: pal.onPrimary));
    return Panel(
      color: pal.primary,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          WaitRing(since: order.createdAt, size: 62, onDisc: true),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'New order',
                  style: context.text.titleLarge!.copyWith(color: pal.onPrimary),
                ),
                Text(
                  paymentWords(order),
                  style: context.text.bodySmall!.copyWith(
                    color: pal.onPrimary.withValues(alpha: 0.82),
                  ),
                ),
                if (large) amount,
              ],
            ),
          ),
          if (!large) ...[const SizedBox(width: Gap.m), amount],
        ],
      ),
    );
  }
}

/// The code the rider asks for, under a bag that is ready to go.
class PickupPanel extends StatelessWidget {
  const PickupPanel({super.key, required this.order, required this.open, this.used = false});

  final Order order;

  /// Pops the code out of the blister. It stays open after that.
  final bool open;

  /// The rider has typed it, so it closes for good.
  final bool used;

  @override
  Widget build(BuildContext context) {
    final name = order.rider?.name ?? '';
    return CodeBlister(
      code: order.pickupCode!,
      caption: used
          ? '${firstNameOf(name, unknown: 'The rider')} picked up the order'
          : order.riderHereAt != null
          ? 'Code for ${firstNameOf(name, unknown: 'the rider')}'
          : 'Pickup code',
      startOpen: open,
      used: used,
    );
  }
}

/// An order on its way: where the rider is and when it will be there.
class RoadPanel extends ConsumerWidget {
  const RoadPanel(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final there = order.status == OrderStatus.arrived;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        Swap(
          alignment: Alignment.centerLeft,
          child: there
              ? Text('At the door', key: const ValueKey('there'), style: context.text.headlineSmall)
              : MinuteBuilder(
                  key: const ValueKey('riding'),
                  builder: (context, now) =>
                      Text(_arrival(order, now), style: context.text.headlineSmall),
                ),
        ),
        if (order.address case final address?)
          LiveMap(
            shop: ref.watch(shopProvider).at,
            home: address.at,
            path: order.path,
            rider: order.riderAt,
            heading: order.riderHeading,
            height: 210,
            interactive: false,
          ),
      ],
    );
  }

  static String _arrival(Order order, DateTime now) =>
      switch (order.arrivesAt(now)?.difference(now)) {
        null => 'On the way',
        final left when left.inSeconds < 45 => 'Arriving now',
        final left => 'Arriving in ${spanLabel(left + const Duration(seconds: 30))}',
      };
}

/// An order that is over: how it ended, and what the customer thought of it.
class OverPanel extends ConsumerWidget {
  const OverPanel(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, now = ref.watch(clockProvider)();
    final at = order.timeOf(order.status) ?? order.updatedAt;
    final when = dayTimeLabel(at, now), small = context.text.bodySmall!;
    final (icon, back, ink, title) = switch (order.status) {
      OrderStatus.delivered => (
        Icons.check_rounded,
        pal.goodSoft,
        pal.good,
        order.status.labelFor(order, staff: true),
      ),
      OrderStatus.returned => (Icons.keyboard_return_rounded, pal.badSoft, pal.bad, 'Returned'),
      _ when order.isCounter => (Icons.undo_rounded, pal.badSoft, pal.bad, 'Sale undone'),
      _ => (Icons.close_rounded, pal.badSoft, pal.bad, 'Cancelled'),
    };
    final large = isLargeText(context);
    final took = order.status == OrderStatus.delivered && !order.isScheduled && !order.isCounter
        ? Text(spanLabel(at.difference(order.createdAt)), style: numberStyle(19, color: pal.ink))
        : null;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                IconWell(icon, color: back, ink: ink, size: 52),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeWords(child: Text(title, style: context.text.titleLarge)),
                      LayoutBuilder(
                        builder: (context, box) =>
                            Text(tied(context, when, small, box.maxWidth), style: small),
                      ),
                      if (large) ?took,
                    ],
                  ),
                ),
                if (took != null && !large) ...[const SizedBox(width: Gap.m), took],
              ],
            ),
          ),
          if (order.cancelReason.isNotEmpty) ...[
            const SizedBox(height: Gap.m),
            Text(order.cancelReason),
          ],
          // For an order it stands below, with the steps it took.
          if (order.isCounter && order.refunded.isPositive) ...[
            const SizedBox(height: Gap.xs),
            Text(order.moneyBack, style: context.text.bodySmall),
          ],
          if (order.rating case final rating?) ...[
            const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
            Row(
              children: [
                Expanded(
                  child: Text('Rating', style: context.text.titleSmall),
                ),
                StarRating(value: rating.shopStars.toDouble(), size: 20),
              ],
            ),
            if (rating.comment.isNotEmpty) ...[const SizedBox(height: 6), Text(rating.comment)],
          ],
        ],
      ),
    );
  }
}
