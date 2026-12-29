import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart' show OrderStatusLook;
import '../../core/state/reads.dart';
import '../common/sales.dart';
import '../staff/past_orders.dart';
import '../staff/report_link.dart';
import '../staff/sales_figures.dart';

// The figures of a report, worked out from the orders and kept away from the screens. Orders that
// are too old to be on phones come from the pharmacy's records.

/// How the shop did in that time, worked out once and kept until something is sold.
final reportProvider = Provider.autoDispose.family<AsyncValue<Report>, ReportTime>((ref, time) {
  final now = ref.watch(clockProvider)(), live = ref.watch(salesProvider);
  final products = ref.rows(Col.products), categories = ref.rows(Col.categories);
  Report of(List<Order> past) {
    final orders = withPast(live, past);
    return switch (time) {
      (:final day?, days: _, month: _) => Report.day(
        day,
        now,
        orders: orders,
        products: products,
        categories: categories,
      ),
      (:final month?, day: _, days: _) => Report.month(
        month,
        now,
        orders: orders,
        products: products,
        categories: categories,
      ),
      _ => Report.over(time.days!, now, orders: orders, products: products, categories: categories),
    };
  }

  // The last days are always on the phone.
  final days = _recordsFor(time);
  return days == null ? AsyncData(of(const [])) : ref.watch(pastOrdersProvider(days)).whenData(of);
});

/// Asks for the records behind a report again after they could not be had.
void askAgain(WidgetRef ref, ReportTime time) {
  if (_recordsFor(time) case final days?) askForPastOrders(ref, days);
}

/// The days that a report is about and those it compares them with.
Days? _recordsFor(ReportTime time) => switch (time) {
  (:final day?, days: _, month: _) => daysAround(day),
  (:final month?, day: _, days: _) => (
    from: DateTime(month.year, month.month - 1),
    to: DateTime(month.year, month.month + 1),
  ),
  _ => null,
};

/// One step along the sales chart. `before` is null when the time before had no such day.
typedef SalesDay = ({DateTime day, Money sales, Money? before});

/// What it takes to bring orders to the door, and what customers pay for that.
typedef DeliveryCost = ({
  Money fromCustomers,

  /// Without tips, which were never the shop's.
  Money toRiders,
  int trips,

  /// Trips without a delivery fee.
  int free,
});

/// How the prices on the packs become the sales: `off` and `refunds` are taken away, `fees` and
/// `rounded` are added.
typedef AddingUp = ({
  Money goods,

  /// Coupons and points.
  Money off,

  /// For delivery and packing.
  Money fees,
  Money rounded,
  Money refunds,

  /// What riders were given on top. It is no part of the sales.
  Money tips,
});

/// The figures of one day or more beside those of as many days before them.
final class Report {
  Report._({
    required this.from,
    required this.to,
    required this.month,
    required this.runs,
    required DateTime earlier,
    required DateTime until,
    required bool Function(DateTime first) compares,
    required DateTime Function(DateTime first) comparesFrom,
    required Iterable<Order> orders,
    required this._products,
    required this._categories,
  }) : bills = [...placedBetween(orders, from, daysAfter(to, 1))],
       _earlier = earlier {
    DateTime? first;
    for (final o in orders) {
      if (first == null || o.createdAt.isBefore(first)) first = o.createdAt;
    }
    if (first != null && compares(first)) {
      _before = [...placedBetween(orders, earlier, until)];
    } else if (first != null) {
      this.comparesFrom = comparesFrom(first);
    }
  }

  /// The last [days], today included, beside as many before them.
  factory Report.over(
    int days,
    DateTime now, {
    required Iterable<Order> orders,
    required Iterable<Product> products,
    required Iterable<Category> categories,
  }) {
    final today = dayOf(now), from = daysAfter(today, 1 - days), earlier = daysAfter(from, -days);
    return Report._(
      from: from,
      to: today,
      month: null,
      runs: true,
      earlier: earlier,
      // Today is not over, so the last of the days before counts up to the same time.
      until: DateTime(now.year, now.month, now.day - days, now.hour, now.minute, now.second),
      compares: (first) => covers(first, earlier),
      comparesFrom: (first) => daysAfter(dayOf(first), 2 * days),
      orders: orders,
      products: products,
      categories: categories,
    );
  }

  /// One [day], or what there is of today so far, beside the same weekday a week before.
  factory Report.day(
    DateTime day,
    DateTime now, {
    required Iterable<Order> orders,
    required Iterable<Product> products,
    required Iterable<Category> categories,
  }) {
    final earlier = daysAfter(day, -7), runs = !day.isBefore(dayOf(now));
    return Report._(
      from: day,
      to: day,
      month: null,
      runs: runs,
      earlier: earlier,
      // Today counts up to the time it is, and so does the day beside it.
      until: runs
          ? DateTime(now.year, now.month, now.day - 7, now.hour, now.minute, now.second)
          : daysAfter(earlier, 1),
      compares: (first) => covers(first, earlier),
      comparesFrom: (first) => daysAfter(dayOf(first), 8),
      orders: orders,
      products: products,
      categories: categories,
    );
  }

  /// A whole [month], or what there is of it so far, beside the one before.
  factory Report.month(
    DateTime month,
    DateTime now, {
    required Iterable<Order> orders,
    required Iterable<Product> products,
    required Iterable<Category> categories,
  }) {
    final today = dayOf(now), last = daysAfter(DateTime(month.year, month.month + 1), -1);
    final earlier = DateTime(month.year, month.month - 1), runs = !today.isAfter(last);
    final sameTime = DateTime(now.year, now.month - 1, now.day, now.hour, now.minute, now.second);
    // It may have opened after a holiday, so a few days without an order prove nothing.
    bool wasThere(DateTime first, DateTime month) => covers(first, daysAfter(month, 3));
    return Report._(
      from: month,
      to: runs ? today : last,
      month: month,
      runs: runs,
      earlier: earlier,
      // The month before may have fewer days than today is the number of.
      until: runs && sameTime.isBefore(month) ? sameTime : month,
      compares: (first) => wasThere(first, earlier),
      comparesFrom: (first) {
        final its = DateTime(first.year, first.month);
        return DateTime(its.year, its.month + (wasThere(first, its) ? 1 : 2));
      },
      orders: orders,
      products: products,
      categories: categories,
    );
  }

  /// First and last day.
  final DateTime from, to;

  /// Null when it is about a day or the last days.
  final DateTime? month;

  /// Whether the last day is today, and more may still come in.
  final bool runs;

  /// Every bill of these days, newest first, also those that came to nothing.
  final List<Order> bills;
  final Iterable<Product> _products;
  final Iterable<Category> _categories;
  final DateTime _earlier;
  List<Order>? _before;

  /// The day, or the first day of the month, from which on there will be something to compare
  /// with. Null when there is already, and when nothing was ever sold.
  DateTime? comparesFrom;

  /// Whether it is about a single day, and not about a month that has only just begun.
  bool get isDay => month == null && from == to;

  /// How many days it is about.
  late final int days =
      DateTime.utc(
        to.year,
        to.month,
        to.day,
      ).difference(DateTime.utc(from.year, from.month, from.day)).inDays +
      1;

  late final Sales sales = Sales.of(bills);

  /// The same for the time before. Null without anything fair to compare with.
  late final Sales? before = _before == null ? null : Sales.of(_before!);

  /// What the goods brought in and what they had cost, as far as somebody wrote that down.
  late final Earned earned = earnedOn(bills);

  /// Day by day.
  late final List<SalesDay> steps = () {
    final daily = dailySales(bills, from, days);
    // February has no 30th.
    final had = month == null ? days : DateTime(from.year, from.month, 0).day;
    final then = _before == null
        ? const <Money>[]
        : dailySales(_before!, _earlier, math.min(days, had));
    return [
      for (final (i, sold) in daily.indexed)
        (day: daysAfter(from, i), sales: sold, before: then.elementAtOrNull(i)),
    ];
  }();

  late final categories = salesByCategory(bills, products: _products, categories: _categories);
  late final List<Seller> sellers = bestSellers(bills);
  late final Map<PayMethod, Money> payments = salesByPayment(bills);
  late final Sales app = Sales.of(bills.where((o) => !o.isCounter));
  late final Sales counter = Sales.of(bills.where((o) => o.isCounter));
  late final List<GstTotal> gst = gstTotals(bills);

  late final AddingUp adding = () {
    final sold = [...bills.where((o) => o.isSale)];
    Money all(Money Function(Bill bill) of) => Money.sum(sold.map((o) => of(o.bill)));
    final goods = all((b) => b.subtotal), off = all((b) => b.couponOff + b.pointsOff);
    final fees = all((b) => b.deliveryFee + b.expressFee + b.handlingFee);
    final tips = all((b) => b.tip), billed = all((b) => b.total) - tips;
    return (
      goods: goods,
      off: off,
      fees: fees,
      rounded: billed - (goods - off + fees),
      refunds: billed - sales.total,
      tips: tips,
    );
  }();

  /// Hour by hour, for a single day.
  late final List<HourSales> byHour = hourlySales(bills, from);

  /// Orders for each hour of each weekday, Monday first.
  late final List<List<int>> hours = busyHours(bills);

  /// Null as long as nothing was brought to anybody.
  late final DeliveryCost? delivery = () {
    // Riders are paid for a trip also when nobody was at home.
    final trips = [
      ...bills.where((o) => o.timeOf(OrderStatus.pickedUp) != null && o.status.isDone),
    ];
    if (trips.isEmpty) return null;
    Money fee(Order o) => o.bill.deliveryFee + o.bill.expressFee;
    return (
      fromCustomers: Money.sum([
        for (final o in trips)
          if (o.isSale) fee(o) + o.bill.handlingFee,
      ]),
      toRiders: Money.sum(trips.map((o) => o.riderPay)),
      trips: trips.length,
      free: trips.where((o) => fee(o).isZero).length,
    );
  }();

  // ── Tables for a spreadsheet ──────────────────────────────────────────────

  /// Goes into the name of a file: "2026-05-20 to 2026-06-18", "2026-06-10" for a day, or "2026-05"
  /// for a month that is over.
  String get span => isDay
      ? _date(from)
      : month != null && !runs
      ? _date(from).substring(0, 7)
      : '${_date(from)} to ${_date(to)}';

  static String _date(DateTime t) => t.toIso8601String().substring(0, 10);

  /// A row for each day, oldest first.
  List<List<Object?>> get dayTable {
    final app = <String, Sales>{}, counter = <String, Sales>{};
    for (final o in bills.where((o) => o.isSale)) {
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

  /// A row for each bill, oldest first and with every number, so that nobody has to look for
  /// one: a bill that came to nothing is there with nothing in it. Names stay in the app. The
  /// columns with sales and GST add up to those of the other tables.
  List<List<Object?>> get billTable => [
    const [
      'Date',
      'Bill',
      'Sold',
      'Status',
      'Items',
      'Total',
      'Tip',
      'Refunded',
      'Sales',
      'GST',
      'Paid by',
      'From wallet',
    ],
    for (final o in bills.reversed)
      [
        o.createdAt,
        o.number,
        o.channel.label,
        if (o.payStatus == PayStatus.refunded && !o.status.isFailed)
          PayStatus.refunded.label
        else
          o.status.labelFor(o, staff: true),
        ...o.status.isFailed
            ? [0, for (var i = 0; i < 5; i++) Money.zero, '', Money.zero]
            : [
                o.units,
                o.bill.total,
                o.bill.tip,
                o.refunded,
                o.sale,
                if (o.isSale) o.bill.gstIncluded else Money.zero,
                o.payMethod.label,
                o.bill.walletUsed,
              ],
      ],
  ];
}
