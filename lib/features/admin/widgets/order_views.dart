import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/state/reads.dart';
import '../../common/sales.dart';
import '../../staff/figures.dart';
import '../../staff/older_orders.dart';

/// Which orders the list shows.
enum OrderView {
  all('All'),
  open('Open'),
  late('Late'),
  cancelled('Cancelled'),
  refunded('Refunded'),
  counter('Counter');

  const OrderView(this.label);

  final String label;

  bool shows(Order o, DateTime now) => switch (this) {
    all => true,
    open => o.status.isOpen,
    late => o.lateBy(now),
    cancelled => o.status.isFailed,
    // What was paid for a cancelled order always goes back, so that is not news here.
    refunded => !o.status.isFailed && o.refunded.isPositive,
    counter => o.isCounter,
  };

  /// What an order adds to the total of its day. For everything together that is what was
  /// sold, the same as on the overview. A selection adds up what its orders show.
  Money amount(Order o) => switch (this) {
    all => o.sale,
    refunded => o.refunded,
    counter => o.sale,
    open || late || cancelled => o.bill.total,
  };
}

/// The view that is open. The overview picks one before it goes to the list.
final orderViewProvider = NotifierProvider<OrderViewChoice, OrderView>(OrderViewChoice.new);

/// Remembers the chosen [OrderView] until the app is closed.
final class OrderViewChoice extends Notifier<OrderView> {
  @override
  OrderView build() => OrderView.all;

  void show(OrderView view) => state = view;
}

/// How many open orders there are, and how many of them are past their promised time.
typedef OpenCounts = ({int open, int late});

/// The [OpenCounts] at a time, which is given to the minute.
final openCountsProvider = Provider.autoDispose.family<OpenCounts, DateTime>((ref, now) {
  final open = ref.watch(openOrdersProvider);
  return (open: open.length, late: open.where((o) => o.lateBy(now)).length);
});

/// Orders that match what was typed: a number, a name, a phone number or a product.
bool matchesOrder(Order o, String typed) {
  final words = typed.trim().toLowerCase();
  if (words.isEmpty) return true;
  final digits = words.replaceAll(RegExp(r'\D'), '');
  return o.number.toLowerCase().contains(words) ||
      o.customer.name.toLowerCase().contains(words) ||
      (o.rider?.name.toLowerCase().contains(words) ?? false) ||
      o.lines.any((l) => l.name.toLowerCase().contains(words)) ||
      // Two or three digits would match half of all phone numbers.
      digits.length > 3 && o.customer.phone.replaceAll(RegExp(r'\D'), '').contains(digits);
}

/// The orders of one day, newest first, and what they add up to.
typedef OrderDay = ({DateTime day, List<Order> orders, Money total});

/// [orders] by day. They have to come newest first.
List<OrderDay> byDay(Iterable<Order> orders, OrderView view) {
  final days = <DateTime, List<Order>>{};
  for (final o in orders) {
    (days[dayOf(o.createdAt)] ??= []).add(o);
  }
  return [
    for (final MapEntry(key: day, value: orders) in days.entries)
      (day: day, orders: orders, total: Money.sum(orders.map(view.amount))),
  ];
}

/// The list for a view and the words somebody typed. The time is given to the minute.
final orderDaysProvider = Provider.autoDispose
    .family<List<OrderDay>, (OrderView, String, DateTime)>((ref, key) {
      final (view, typed, now) = key;
      return byDay(
        ref.watch(everyOrderProvider).where((o) => view.shows(o, now) && matchesOrder(o, typed)),
        view,
      );
    });
