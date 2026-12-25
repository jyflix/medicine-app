import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../admin/widgets/figures.dart' show OrderFigures;
import '../admin/widgets/older_orders.dart';
import '../counter/orders.dart' show answerWithin, findOrders, riderWithin;
import 'tickets.dart';

/// Which orders somebody will probably write about next, and why.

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

/// Tickets that are not solved, by the order they are about.
final askedAboutProvider = Provider<Map<String, ChatThread>>(
  (ref) => {
    for (final t in ref.watch(deskProvider))
      if (t.status != TicketStatus.resolved) ?t.orderId: t,
  },
);

/// The orders page, from what needs a look down to what is long over.
typedef OrderDesk = ({
  List<({Order order, List<Trouble> troubles})> trouble,
  List<Order> open,

  /// Finished orders, newest first.
  List<Order> done,
});

/// The key is the time, to the minute.
final orderDeskProvider = Provider.autoDispose.family<OrderDesk, DateTime>((ref, now) {
  final asked = ref.watch(askedAboutProvider);
  final trouble = <({Order order, List<Trouble> troubles})>[];
  final open = <Order>[], done = <Order>[];
  for (final o in ref.watch(everyOrderProvider)) {
    // Sales over the counter are settled there.
    if (o.isCounter) continue;
    final troubles = troubleWith(o, now: now, asked: asked[o.id]);
    if (troubles.isNotEmpty) {
      trouble.add((order: o, troubles: troubles));
    } else {
      (o.status.isOpen ? open : done).add(o);
    }
  }
  int weight(List<Trouble> t) => t.first.tone.index;
  trouble.sort((a, b) {
    final worse = weight(b.troubles) - weight(a.troubles);
    return worse != 0 ? worse : a.order.createdAt.compareTo(b.order.createdAt);
  });
  return (trouble: trouble, open: open, done: done);
});

/// Orders that match what was typed, those that are not over yet first.
final foundOrdersProvider = Provider.autoDispose.family<List<Order>, String>((ref, typed) {
  final all = findOrders(ref.watch(everyOrderProvider), typed);
  return [...all.where((o) => o.status.isOpen), ...all.where((o) => !o.status.isOpen)];
});
