import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/state/reads.dart';
import '../common/sales.dart';

// What was sold and what runs out, worked out from the live records and kept away from the
// screens.

// ── Sales ───────────────────────────────────────────────────────────────────

/// What was sold in some stretch of time.
final class Sales {
  const Sales(this.total, this.orders);

  factory Sales.of(Iterable<Order> orders) {
    var total = Money.zero, n = 0;
    for (final o in orders.where((o) => o.isSale)) {
      total += o.sale;
      n++;
    }
    return Sales(total, n);
  }

  final Money total;
  final int orders;

  /// The average basket.
  Money get basket => orders == 0 ? Money.zero : Money((total.minor / orders).round());
}

/// All orders, for figures and charts. It only changes when the sales do: a rider on the move
/// changes an order every few seconds, and that is no reason to count everything again.
final salesProvider = Provider<List<Order>>((ref) {
  ref.watch(
    ordersProvider.select(
      (all) => Object.hashAll([
        for (final o in all) Object.hash(o.id, o.isSale, o.sale.minor, o.payMethod),
      ]),
    ),
  );
  return ref.read(ordersProvider);
});

/// Those of [orders] that were placed from [from] on and before [to].
Iterable<Order> placedBetween(Iterable<Order> orders, DateTime from, DateTime to) =>
    orders.where((o) => !o.createdAt.isBefore(from) && o.createdAt.isBefore(to));

/// The day [n] days after [day], or before it when [n] is below zero. It counts on the calendar, so
/// it is right when the clocks change.
DateTime daysAfter(DateTime day, int n) => DateTime(day.year, day.month, day.day + n);

/// "Thursday". The app's words name the days to come, so this looks from a few days before.
String weekdayOf(DateTime day) => dayLabel(day, daysAfter(day, -3));

/// How much better or worse each figure is than [before], as a share of it. There is nothing
/// to say after a handful of orders: "900% more" than a single one is only noise.
({double? total, double? orders, double? basket}) changes(Sales before, Sales now) {
  double? share(num then, num now) => before.orders < 5 || then <= 0 ? null : (now - then) / then;
  return (
    total: share(before.total.minor, now.total.minor),
    orders: share(before.orders, now.orders),
    basket: share(before.basket.minor, now.basket.minor),
  );
}

/// Today beside the same weekday last week. That day only counts up to the same time, or
/// every morning would look like a bad day.
({Sales today, Sales before}) todayAgainstLastWeek(Iterable<Order> orders, DateTime now) {
  final today = dayOf(now);
  final then = DateTime(now.year, now.month, now.day - 7, now.hour, now.minute, now.second);
  return (
    today: Sales.of(placedBetween(orders, today, daysAfter(today, 1))),
    before: Sales.of(placedBetween(orders, daysAfter(today, -7), then)),
  );
}

/// Sales of each of the [days] days from [first] on.
List<Money> dailySales(Iterable<Order> orders, DateTime first, int days) {
  final totals = List.filled(days, 0);
  final start = DateTime.utc(first.year, first.month, first.day);
  for (final o in orders.where((o) => o.isSale)) {
    final t = o.createdAt;
    // In UTC every day has 24 hours, also the ones when the clocks change.
    final i = DateTime.utc(t.year, t.month, t.day).difference(start).inDays;
    if (i >= 0 && i < days) totals[i] += o.sale.minor;
  }
  return [for (final t in totals) Money(t)];
}

/// One hour of a day: what came in through the app and what over the counter.
typedef HourSales = ({int hour, Money app, Money counter});

/// The hours of [day], leaving out the quiet ones before and after business.
List<HourSales> hourlySales(Iterable<Order> orders, DateTime day) {
  final app = List.filled(24, 0), counter = List.filled(24, 0);
  var first = 9, last = 20;
  for (final o in placedBetween(orders, day, daysAfter(day, 1)).where((o) => o.isSale)) {
    final h = o.createdAt.hour;
    (o.isCounter ? counter : app)[h] += o.sale.minor;
    first = math.min(first, h);
    last = math.max(last, h);
  }
  return [
    for (var h = first; h <= last; h++) (hour: h, app: Money(app[h]), counter: Money(counter[h])),
  ];
}

/// One medicine in a list of best sellers.
typedef Seller = ({OrderLine line, int units, Money total});

/// What sold best, by value.
List<Seller> bestSellers(Iterable<Order> orders) {
  final sold = <String, Seller>{};
  for (final o in orders.where((o) => o.isSale)) {
    for (final l in o.lines) {
      final old = sold[l.productId];
      sold[l.productId] = (
        // The latest name and pack, since a product can be renamed.
        line: old?.line ?? l,
        units: (old?.units ?? 0) + l.qty,
        total: (old?.total ?? Money.zero) + l.total,
      );
    }
  }
  return sold.values.toList()..sort((a, b) => b.total.compareTo(a.total));
}

/// Sales of goods by category, largest first. What is no longer in the catalogue is [other].
List<({String name, Money total})> salesByCategory(
  Iterable<Order> orders, {
  required Iterable<Product> products,
  required Iterable<Category> categories,
  String other = 'No longer sold',
}) {
  final names = {for (final c in categories) c.id: c.name};
  final shelf = {for (final p in products) p.id: names[p.categoryId]};
  final totals = <String, Money>{};
  for (final s in bestSellers(orders)) {
    final name = shelf[s.line.productId] ?? other;
    totals[name] = (totals[name] ?? Money.zero) + s.total;
  }
  return [for (final e in totals.entries) (name: e.key, total: e.value)]
    ..sort((a, b) => b.total.compareTo(a.total));
}

/// How people paid. An order that is still to be paid counts under what the customer chose.
/// Money from the wallet counts as wallet, also when it paid only a part.
Map<PayMethod, Money> salesByPayment(Iterable<Order> orders) {
  final totals = <PayMethod, Money>{};
  void add(PayMethod method, Money amount) {
    if (amount.isPositive) totals[method] = (totals[method] ?? Money.zero) + amount;
  }

  for (final o in orders.where((o) => o.isSale)) {
    final wallet = Money.min(o.bill.walletUsed, o.sale);
    add(PayMethod.wallet, wallet);
    add(o.payMethod, o.sale - wallet);
  }
  return totals;
}

/// One rate of GST and what was collected at it.
typedef GstTotal = ({int percent, Money taxable, Money tax});

/// The GST inside the prices of [orders], rate by rate.
List<GstTotal> gstTotals(Iterable<Order> orders) {
  final rates = <int, GstTotal>{};
  for (final o in orders.where((o) => o.isSale)) {
    for (final row in gstByRate(o)) {
      final old = rates[row.percent];
      rates[row.percent] = (
        percent: row.percent,
        taxable: (old?.taxable ?? Money.zero) + row.taxable,
        tax: (old?.tax ?? Money.zero) + row.cgst + row.sgst,
      );
    }
  }
  return rates.values.toList()..sort((a, b) => a.percent.compareTo(b.percent));
}

/// How many orders came in per hour, Monday first.
List<List<int>> busyHours(Iterable<Order> orders) {
  final week = [for (var d = 0; d < 7; d++) List.filled(24, 0)];
  for (final o in orders.where((o) => o.isSale)) {
    week[o.createdAt.weekday - 1][o.createdAt.hour]++;
  }
  return week;
}

// ── Stock ───────────────────────────────────────────────────────────────────

/// Expiry dates closer than this ask for attention.
const expirySoonDays = 60;

/// Products on sale that are low or gone, the emptiest first.
List<Product> runningLow(Iterable<Product> products, DateTime now) =>
    products.where((p) => p.active && p.stockOn(now) <= p.lowAt).toList()..sort((a, b) {
      final left = a.stockOn(now).compareTo(b.stockOn(now));
      return left != 0 ? left : a.name.compareTo(b.name);
    });

/// Batches on the shelf that expire soon, the first to go on top.
List<({Product product, StockBatch batch})> expiringSoon(
  Iterable<Product> products,
  DateTime now, {
  int days = expirySoonDays,
}) => [
  for (final p in products.where((p) => p.active))
    for (final b in p.batches)
      if (b.qty > 0 && b.recalled == null && b.expiresWithin(now, days)) (product: p, batch: b),
]..sort((a, b) => a.batch.expiry.compareTo(b.batch.expiry));
