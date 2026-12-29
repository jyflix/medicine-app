import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../staff/figures.dart' show OrderFigures;
import '../staff/older_orders.dart';
import '../staff/order_steps.dart' show findOrders;
import 'tickets.dart';

// Which orders somebody will probably write about next, and why.

/// Something about an order that needs a look.
typedef Trouble = ({String words, IconData icon, Tone tone});

/// What is wrong with [order] right now, the worst first. [asked] is a ticket about it that
/// is not solved.
List<Trouble> troubleWith(Order order, {required DateTime now, ChatThread? asked}) {
  Duration since(OrderStatus status) => now.difference(order.timeOf(status) ?? order.createdAt);
  return [
    if (order.status.isOpen && order.lateBy(now))
      (
        words: '${spanLabel(now.difference(order.slot!.end))} late',
        icon: Icons.schedule_rounded,
        tone: Tone.bad,
      ),
    if (order.status == OrderStatus.placed && !order.needsRx && !order.isScheduled)
      if (since(OrderStatus.placed) > answerWithin)
        (
          words: 'Not accepted for ${spanLabel(since(OrderStatus.placed))}',
          icon: Icons.storefront_rounded,
          tone: Tone.warn,
        ),
    if (order.status == OrderStatus.packed && order.rider == null && !order.isScheduled)
      if (since(OrderStatus.packed) > riderWithin)
        (
          words: 'No rider for ${spanLabel(since(OrderStatus.packed))}',
          icon: Icons.two_wheeler_rounded,
          tone: Tone.warn,
        ),
    if (asked != null) (words: asked.subject, icon: Icons.forum_rounded, tone: Tone.plain),
  ];
}

/// An order, and what is wrong with it.
typedef OrderCase = ({Order order, List<Trouble> troubles});

/// Which orders the page shows.
enum OrderFilter {
  open('Open'),
  late('Late'),
  delivered('Delivered'),
  cancelled('Cancelled');

  const OrderFilter(this.label);

  final String label;
}

/// The orders page, sorted out for its filters.
typedef OrderDesk = ({
  /// What needs a look, the worst first. It may be over, with a ticket that is not solved.
  List<OrderCase> trouble,

  /// The other open ones.
  List<OrderCase> open,

  /// Those of both that are late.
  List<OrderCase> late,

  /// Finished ones, newest first. Cancelled are also those that came back.
  List<OrderCase> delivered,
  List<OrderCase> cancelled,
});

/// Every order in its place on the [OrderDesk]. The key is the time, to the minute.
final orderDeskProvider = Provider.autoDispose.family<OrderDesk, DateTime>((ref, now) {
  final asked = ref.watch(askedAboutProvider);
  final trouble = <OrderCase>[], open = <OrderCase>[];
  final delivered = <OrderCase>[], cancelled = <OrderCase>[];
  for (final o in ref.watch(everyOrderProvider)) {
    final one = (order: o, troubles: troubleWith(o, now: now, asked: asked[o.id]));
    if (one.troubles.isNotEmpty) trouble.add(one);
    if (o.status.isFailed) {
      cancelled.add(one);
    } else if (!o.status.isOpen) {
      delivered.add(one);
    } else if (one.troubles.isEmpty) {
      open.add(one);
    }
  }
  int weight(List<Trouble> t) => t.first.tone.index;
  trouble.sort((a, b) {
    final worse = weight(b.troubles) - weight(a.troubles);
    return worse != 0 ? worse : a.order.createdAt.compareTo(b.order.createdAt);
  });
  return (
    trouble: trouble,
    open: open,
    late: [...trouble.where((one) => one.order.status.isOpen && one.order.lateBy(now))],
    delivered: delivered,
    cancelled: cancelled,
  );
});

/// Orders that match what was typed, those that are not over yet first.
final foundOrdersProvider = Provider.autoDispose.family<List<Order>, String>((ref, typed) {
  final all = findOrders(ref.watch(everyOrderProvider), typed);
  return [...all.where((o) => o.status.isOpen), ...all.where((o) => !o.status.isOpen)];
});
