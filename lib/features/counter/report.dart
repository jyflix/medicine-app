import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/state/reads.dart';
import '../common/sales.dart';
import '../staff/sales_figures.dart';

/// How the shop did over a number of days, worked out once and kept until something is sold.
final reportProvider = Provider.autoDispose.family<Report, int>(
  (ref, days) => Report.over(
    days,
    ref.watch(clockProvider)(),
    orders: ref.watch(salesProvider),
    products: ref.rows(Col.products),
    categories: ref.rows(Col.categories),
  ),
);

/// One step along the sales chart: a day, or a week in a long report.
typedef SalesStep = ({DateTime first, DateTime last, Money sales, Money? before});

/// The figures of the last days, today included, beside those of the same number of days
/// before.
final class Report {
  const Report._({
    required this.from,
    required this.to,
    required this.orders,
    required this.sales,
    required this.before,
    required this.steps,
    required this.categories,
    required this.sellers,
    required this.payments,
    required this.app,
    required this.counter,
    required this.gst,
    required this.hours,
  });

  factory Report.over(
    int days,
    DateTime now, {
    required Iterable<Order> orders,
    required Iterable<Product> products,
    required Iterable<Category> categories,
  }) {
    final today = dayOf(now), from = daysAfter(today, 1 - days);
    final mine = [
      ...placedBetween(orders, from, daysAfter(today, 1)).where((o) => !o.status.isFailed),
    ];
    // Phones do not go back far enough to look at the 90 days before these.
    final compares = days <= 30;
    // Today is not over, so the last of the days before counts up to the same time.
    final then = DateTime(now.year, now.month, now.day - days, now.hour, now.minute, now.second);
    final earlier = [if (compares) ...placedBetween(orders, daysAfter(from, -days), then)];
    final daily = dailySales(mine, from, days);
    final dailyBefore = dailySales(earlier, daysAfter(from, -days), days);
    final counter = Sales.of(mine.where((o) => o.isCounter));
    return Report._(
      from: from,
      to: today,
      orders: mine,
      sales: Sales.of(mine),
      before: compares ? Sales.of(earlier) : null,
      steps: days <= 31
          ? [
              for (var i = 0; i < days; i++)
                (
                  first: daysAfter(from, i),
                  last: daysAfter(from, i),
                  sales: daily[i],
                  before: compares ? dailyBefore[i] : null,
                ),
            ]
          : _weeks(from, daily),
      categories: salesByCategory(mine, products: products, categories: categories),
      sellers: bestSellers(mine),
      payments: salesByPayment(mine),
      app: Sales.of(mine.where((o) => !o.isCounter)),
      counter: counter,
      gst: gstTotals(mine),
      hours: busyHours(mine),
    );
  }

  /// First and last day.
  final DateTime from, to;

  /// Every bill that stands, newest first. All of the money may have gone back since.
  final List<Order> orders;
  final Sales sales;

  /// The same number of days before these. Null when phones do not go back that far.
  final Sales? before;
  final List<SalesStep> steps;
  final List<({String name, Money total})> categories;
  final List<Seller> sellers;
  final Map<PayMethod, Money> payments;
  final Sales app, counter;
  final List<GstTotal> gst;

  /// Orders for each hour of each weekday, Monday first.
  final List<List<int>> hours;

  /// Ninety days one by one are only noise, so each step is the average day of a week. They
  /// are counted back from today, and the first one may be shorter.
  static List<SalesStep> _weeks(DateTime from, List<Money> daily) {
    final short = daily.length % 7;
    final starts = [if (short > 0) 0, for (var i = short; i < daily.length; i += 7) i];
    return [
      for (final (n, start) in starts.indexed)
        if (n + 1 < starts.length ? starts[n + 1] : daily.length case final end)
          (
            first: daysAfter(from, start),
            last: daysAfter(from, end - 1),
            sales: Money((Money.sum(daily.sublist(start, end)).minor / (end - start)).round()),
            before: null,
          ),
    ];
  }

  // ── Tables for a spreadsheet ──────────────────────────────────────────────

  /// Goes into the name of a file: "2026-05-20 to 2026-06-18".
  String get span => '${_date(from)} to ${_date(to)}';

  static String _date(DateTime t) => t.toIso8601String().substring(0, 10);

  /// A row for each day, oldest first.
  List<List<Object?>> get dayTable {
    final app = <String, Sales>{}, counter = <String, Sales>{};
    for (final o in orders.where((o) => o.isSale)) {
      final book = o.isCounter ? counter : app, day = _date(o.createdAt);
      final so = book[day] ?? const Sales(Money.zero, 0);
      book[day] = Sales(so.total + o.sale, so.orders + 1);
    }
    const none = Sales(Money.zero, 0);
    return [
      const ['Date', 'Day', 'Orders', 'App', 'Counter', 'Total'],
      for (var day = from; !day.isAfter(to); day = daysAfter(day, 1))
        if ((app[_date(day)] ?? none, counter[_date(day)] ?? none) case (final a, final c))
          [
            _date(day),
            weekdayShort(day.weekday),
            a.orders + c.orders,
            a.total,
            c.total,
            a.total + c.total,
          ],
    ];
  }

  /// A row for each medicine, best seller first.
  List<List<Object?>> get medicineTable => [
    const ['Medicine', 'Pack', 'Sold', 'Sales'],
    for (final (:line, :units, :total) in sellers) [line.name, line.pack, units, total],
  ];

  /// A row for each rate, the way the tax return asks for it.
  List<List<Object?>> get gstTable => [
    const ['GST rate %', 'Taxable value', 'GST'],
    for (final (:percent, :taxable, :tax) in gst) [percent, taxable, tax],
  ];

  /// A row for each bill, oldest first. Names stay in the app. The columns with sales and GST
  /// add up to those of the other tables, so a bill that was paid back has nothing in them.
  List<List<Object?>> get billTable => [
    const ['Date', 'Bill', 'Sold', 'Items', 'Total', 'Tip', 'Refunded', 'Sales', 'GST', 'Paid by'],
    for (final o in orders.reversed)
      [
        o.createdAt,
        o.number,
        if (o.isCounter) 'Counter' else 'App',
        o.units,
        o.bill.total,
        o.bill.tip,
        o.refunded,
        o.sale,
        if (o.isSale) o.bill.gstIncluded else Money.zero,
        o.payMethod.label,
      ],
  ];
}
