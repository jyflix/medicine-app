import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// The orders that are on their way, the nearest one first. Takes no room when there is none.
class LiveOrders extends ConsumerWidget {
  const LiveOrders({super.key});

  static const _most = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = [...ref.watch(openOrdersProvider)]
      ..sort((a, b) {
        if (a.status != b.status) return b.status.index - a.status.index;
        return (a.eta ?? a.createdAt).compareTo(b.eta ?? b.createdAt);
      });
    final side = pageInset(MediaQuery.sizeOf(context).width);
    final more = open.length - _most;
    return Unfold(
      child: open.isEmpty
          ? null
          : Padding(
              key: const ValueKey('live'),
              padding: EdgeInsets.fromLTRB(side, Gap.l, side, 0),
              child: Column(
                spacing: Gap.m,
                children: [
                  for (final order in open.take(_most)) _Card(order, key: ValueKey(order.id)),
                  if (more > 0)
                    Pressable(
                      shape: const StadiumBorder(),
                      onTap: () => context.go(Paths.customerOrders),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 14),
                        child: Text(
                          '${count(more, 'more order')} on the way',
                          style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _Card extends ConsumerStatefulWidget {
  const _Card(this.order, {super.key});

  final Order order;

  @override
  ConsumerState<_Card> createState() => _CardState();
}

class _CardState extends ConsumerState<_Card> {
  /// Minutes pass even when nothing else happens.
  late final Timer _tick = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick; // Starts with the first look.
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order, pal = context.pal;
    final now = ref.watch(clockProvider)();
    final news = liveNews(order, now);
    final style = context.text.headlineSmall!;
    final minutes = news.minutes;
    return Panel(
      onTap: () => context.push<void>(Paths.customerOrder(order.id)).ignore(),
      label:
          '${news.title}${minutes == null ? '' : ', about $minutes min'}. ${news.line}. '
          'Order ${order.number}',
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Swap(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    key: ValueKey(news.title),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('${news.title}${minutes == null ? '' : ', about '}', style: style),
                          if (minutes != null)
                            RollingNumber(
                              value: minutes,
                              suffix: ' min',
                              style: style.copyWith(color: pal.primaryText),
                            ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(news.line, style: context.text.bodySmall),
                    ],
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: pal.muted),
            ],
          ),
          const SizedBox(height: 14),
          OrderTrack(status: order.status, ride: rideShare(order), compact: true),
        ],
      ),
    );
  }
}

/// What to say about an order that is on its way. [minutes] is left out when nobody knows,
/// or when it was planned for a later time.
({String title, int? minutes, String line}) liveNews(Order order, DateTime now) {
  final rider = switch (order.rider?.name.trim().split(' ').first) {
    null || '' => null,
    final name => name,
  };
  final late = order.eta == null || !order.eta!.isAfter(now);
  final left = late ? null : math.max(1, (order.eta!.difference(now).inSeconds / 60).ceil());
  final planned = order.isScheduled ? slotLabel(order.slot, now) : null;
  final soon = planned == null ? left : null;
  return switch (order.status) {
    OrderStatus.placed => (
      title: planned ?? 'Waiting for the pharmacy',
      minutes: null,
      line: order.needsRx
          ? 'The pharmacist checks your prescription first'
          : 'They look at it and start packing',
    ),
    OrderStatus.accepted => (
      title: planned ?? 'Being packed',
      minutes: soon,
      line: rider == null ? 'The pharmacy has said yes' : '$rider will collect it',
    ),
    OrderStatus.packed => (
      title: planned ?? 'Packed',
      minutes: soon,
      line: rider == null ? 'Waiting for a rider' : '$rider is coming to collect it',
    ),
    OrderStatus.pickedUp => (
      title: late ? 'Almost there' : 'On the way',
      minutes: left,
      line: rider == null ? 'Your bag has left the pharmacy' : '$rider has your bag',
    ),
    OrderStatus.arrived => (
      title: 'At your door',
      minutes: null,
      line: order.deliveryCode == null
          ? 'Your bag is here'
          : 'Your code for ${rider ?? 'the rider'} is ${order.deliveryCode}',
    ),
    _ => (title: order.status.label, minutes: null, line: order.summary),
  };
}

/// How much of the road to the door the rider has done, 0 to 1.
double rideShare(Order order) {
  final path = order.path, at = order.riderAt;
  if (at == null || path.length < 2) return 0;
  final flat = math.cos(at.lat * math.pi / 180);
  var nearest = double.infinity, done = 0.0, road = 0.0;
  for (var i = 1; i < path.length; i++) {
    final a = path[i - 1], b = path[i];
    final leg = a.kmTo(b);
    // The place on this leg that is closest to the rider. Streets are short enough to
    // forget that the earth is round.
    final dx = (b.lng - a.lng) * flat, dy = b.lat - a.lat;
    final long = dx * dx + dy * dy;
    final t = long == 0
        ? 0.0
        : (((at.lng - a.lng) * flat * dx + (at.lat - a.lat) * dy) / long).clamp(0.0, 1.0);
    final away = at.kmTo(a.lerp(b, t));
    if (away < nearest) (nearest, done) = (away, road + leg * t);
    road += leg;
  }
  return road == 0 ? 0 : done / road;
}
