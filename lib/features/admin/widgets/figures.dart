import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:pillion_core/pillion_core.dart';

/// How far back the overview looks. Each one ends now and has whole days before today.
enum Period {
  today('Today', 1),
  week('7 days', 7),
  month('30 days', 30);

  const Period(this.label, this.days);

  final String label;
  final int days;

  /// How many days lie between this time and the one it is compared with. A day is compared
  /// with the same weekday, because a Sunday is nothing like a Monday.
  int get back => this == today ? 7 : days;

  /// How many days the small lines go back.
  int get trail => this == month ? 30 : 7;
}

/// What one order counts for. Every number on the overview follows from these rules, and
/// [figureNotes] says the same in plain words.
extension OrderFigures on Order {
  /// Not when it was cancelled, brought back or undone, and not when all of the money went
  /// back: then nothing was bought.
  bool get isSale => !status.isFailed && payStatus != PayStatus.refunded;

  /// The bill with delivery and GST, less the tip, which is the rider's, and less refunds.
  Money get sale => isSale ? Money.max(bill.total - bill.tip - refunded, Money.zero) : Money.zero;

  /// When the rider stood at the door. Null for counter sales and until then.
  DateTime? get reachedDoorAt =>
      isCounter ? null : timeOf(OrderStatus.arrived) ?? timeOf(OrderStatus.delivered);

  /// Whether the promised time was missed: at the door after it, or not there yet by [now].
  bool lateBy(DateTime now) {
    final promised = slot?.end;
    if (isCounter || status.isFailed || promised == null) return false;
    return (reachedDoorAt ?? now).isAfter(promised);
  }
}

/// The figures of some orders and new customers, ready to be added up.
@immutable
final class Tally {
  const Tally({
    this.sales = Money.zero,
    this.orders = 0,
    this.cancelled = 0,
    this.promises = 0,
    this.kept = 0,
    this.stars = 0,
    this.ratings = 0,
    this.newcomers = 0,
  });

  factory Tally.of(Order order, DateTime now) {
    final late = order.lateBy(now);
    // An order on its way that still has time says nothing yet.
    final known = !order.status.isFailed && (order.reachedDoorAt != null || late);
    return Tally(
      sales: order.sale,
      orders: order.isSale ? 1 : 0,
      cancelled: order.status.isFailed ? 1 : 0,
      promises: known ? 1 : 0,
      kept: known && !late ? 1 : 0,
      stars: order.rating?.shopStars ?? 0,
      ratings: order.rating == null ? 0 : 1,
    );
  }

  static const none = Tally();
  static const newcomer = Tally(newcomers: 1);

  final Money sales;
  final int orders;
  final int cancelled;

  /// Deliveries that were kept or missed by now, and how many of them were [kept].
  final int promises, kept;

  /// All stars given to the pharmacy, in [ratings] ratings.
  final int stars, ratings;
  final int newcomers;

  /// What one order brings in. Null without any, because an average of nothing is not zero.
  Money? get basket => orders == 0 ? null : Money((sales.minor / orders).round());

  /// The share of deliveries at the door by the promised time.
  double? get onTime => promises == 0 ? null : kept / promises;
  double? get rating => ratings == 0 ? null : stars / ratings;

  Tally operator +(Tally other) => Tally(
    sales: sales + other.sales,
    orders: orders + other.orders,
    cancelled: cancelled + other.cancelled,
    promises: promises + other.promises,
    kept: kept + other.kept,
    stars: stars + other.stars,
    ratings: ratings + other.ratings,
    newcomers: newcomers + other.newcomers,
  );
}

/// How [now] compares with [before], as a share: 0.12 is 12% more. Null when there is nothing
/// to compare with, or no more than [little], because going from 1 to 2 is not news. Also when
/// it is many times as much: then the two amounts say more than any percentage.
double? changeOf(num? now, num? before, {num little = 0}) {
  if (now == null || before == null || before <= little) return null;
  final change = (now - before) / before;
  return change > 3 ? null : change;
}

/// One bar of the sales chart: an hour of today, or a day.
typedef Slice = ({DateTime start, Money app, Money counter});

/// One step on the way of an order from the app.
typedef OrderStep = ({
  OrderStatus status,

  /// Orders that got at least this far, and those that are here right now.
  int reached,
  int here,

  /// What it usually takes to get here from the step before.
  Duration? usual,
});

/// How well a product sold. [line] is one of its sales, for the name and the picture.
typedef Seller = ({OrderLine line, int units, Money sales});

/// Everything the overview shows about sales in one [period].
@immutable
final class Figures {
  const Figures._({
    required this.period,
    required this.now,
    required this.total,
    required this.before,
    required this.trail,
    required this.slices,
    required this.current,
    required this.running,
    required this.runningBefore,
    required this.steps,
    required this.sellers,
    required this.firstHour,
    required this.busy,
  });

  factory Figures.of({
    required Period period,
    required DateTime now,
    required Iterable<Order> orders,
    Iterable<AppUser> people = const [],
  }) {
    final days = period.days;
    final byDay = List.filled(period.trail + days, Tally.none);

    /// The same days, each only up to the time of day it is now.
    final byNow = [...byDay];
    void add(DateTime at, Tally tally) {
      final ago = _daysAgo(at, now);
      if (ago >= byDay.length) return;
      byDay[ago] += tally;
      // Everything of today has happened, even when a clock runs a little ahead.
      if (ago == 0 || _minuteOf(at) <= _minuteOf(now)) byNow[ago] += tally;
    }

    var oldest = 0;
    final recent = <Order>[];
    for (final order in orders) {
      final ago = _daysAgo(order.createdAt, now);
      oldest = math.max(oldest, ago);
      add(order.createdAt, Tally.of(order, now));
      if (ago < days) recent.add(order);
    }
    for (final user in people) {
      if (user.role == Role.customer) add(user.createdAt, Tally.newcomer);
    }

    /// The period as it was [ago] days ago at this time of day.
    Tally ending(int ago) => byDay.skip(ago + 1).take(days - 1).fold(byNow[ago], (a, b) => a + b);
    // A comparison with days before the first order would only show that the shop is new.
    bool covers(int ago) => oldest >= ago + days;

    final before = covers(period.back) ? ending(period.back) : null;
    final hours = _dayHours(orders, now);
    final weeks = period == Period.month ? 4 : 1;
    final start = DateTime(now.year, now.month, now.day - weeks * 7, now.hour, now.minute);
    final late = [...orders.where((o) => o.createdAt.isAfter(start))];
    final busyHours = _atLeastEight(late.map((o) => o.createdAt.hour).followedBy([now.hour]));
    final slices = period == Period.today
        ? _byHour(recent, hours, now)
        : [
            for (var ago = days - 1; ago >= 0; ago--)
              _slice(
                DateTime(now.year, now.month, now.day - ago),
                recent.where((o) => _daysAgo(o.createdAt, now) == ago),
              ),
          ];
    final reached = period == Period.today ? now.hour - hours.first + 1 : days;
    return Figures._(
      period: period,
      now: now,
      total: ending(0),
      before: before,
      trail: [
        for (var ago = period.trail; ago >= 0; ago--)
          if (ago == 0 || covers(ago)) ending(ago),
      ],
      slices: slices,
      current: reached - 1,
      running: _addUp(slices.take(reached).map((s) => s.app + s.counter)),
      runningBefore: before == null
          ? null
          : _addUp(
              period == Period.today
                  ? _byHour(
                      orders.where(
                        (o) =>
                            _daysAgo(o.createdAt, now) == period.back &&
                            _minuteOf(o.createdAt) <= _minuteOf(now),
                      ),
                      hours,
                      now,
                    ).take(reached).map((s) => s.app + s.counter)
                  : [
                      for (var ago = period.back + days - 1; ago > period.back; ago--)
                        byDay[ago].sales,
                      byNow[period.back].sales,
                    ],
            ),
      steps: _steps(recent),
      sellers: _sellers(recent),
      firstHour: busyHours.first,
      busy: _busy(late, busyHours),
    );
  }

  final Period period;
  final DateTime now;
  final Tally total;

  /// The same stretch of time one [Period.back] earlier, up to the same time of day. Null
  /// when the pharmacy was not taking orders yet when it began.
  final Tally? before;

  /// [before], when it had enough orders for a percentage to mean something.
  Tally? get basis => (before?.orders ?? 0) < 5 ? null : before;

  /// How [total] stood at this time of day on each day before, oldest first. The first one
  /// is [before] once there is enough history, and the last is [total].
  final List<Tally> trail;

  /// Sales hour by hour for today, otherwise day by day. [current] is the one we are in.
  final List<Slice> slices;
  final int current;

  /// Sales added up slice by slice until now, and the same for [before].
  final List<Money> running;
  final List<Money>? runningBefore;
  final List<OrderStep> steps;

  /// Best first.
  final List<Seller> sellers;

  /// The hour that the lists in [busy] begin with.
  final int firstHour;

  /// How many orders came in, by weekday from Monday and then by hour. The last seven days,
  /// or four whole weeks for a month, so that no weekday counts more often than another.
  final List<List<int>> busy;
}

/// Whole days between [t] and [now] on the calendar. A day can have 23 or 25 hours.
int _daysAgo(DateTime t, DateTime now) => math.max(
  0,
  DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays,
);

int _minuteOf(DateTime t) => t.hour * 60 + t.minute;

typedef _Hours = ({int first, int last});

/// From the first of [hours] to the last, but never so few that a bar looks like a block.
_Hours _atLeastEight(Iterable<int> hours) {
  var first = hours.reduce(math.min), last = hours.reduce(math.max);
  while (last - first < 7) {
    if (last < 23) last++;
    if (first > 0 && last - first < 7) first--;
  }
  return (first: first, last: last);
}

/// The hours of today's chart: those in which nearly all orders came in lately. The one that
/// came in at three at night two weeks ago would only make the rest smaller. Everything of
/// today, and of the day it is compared with, always fits in.
_Hours _dayHours(Iterable<Order> orders, DateTime now) {
  final hours = [now.hour], lately = <int>[];
  for (final o in orders) {
    final ago = _daysAgo(o.createdAt, now);
    if (ago == 0 || ago == Period.today.back) hours.add(o.createdAt.hour);
    if (ago <= 28) lately.add(o.createdAt.hour);
  }
  lately.sort();
  final few = lately.length ~/ 50;
  return _atLeastEight([...hours, ...lately.skip(few).take(lately.length - 2 * few)]);
}

Slice _slice(DateTime start, Iterable<Order> orders) {
  var app = Money.zero, counter = Money.zero;
  for (final o in orders) {
    o.isCounter ? counter += o.sale : app += o.sale;
  }
  return (start: start, app: app, counter: counter);
}

List<Slice> _byHour(Iterable<Order> ofOneDay, _Hours hours, DateTime now) => [
  for (var h = hours.first; h <= hours.last; h++)
    _slice(DateTime(now.year, now.month, now.day, h), ofOneDay.where((o) => o.createdAt.hour == h)),
];

List<Money> _addUp(Iterable<Money> amounts) {
  var sum = Money.zero;
  return [for (final amount in amounts) sum += amount];
}

/// The steps shown to the admin. Standing at the door is still being on the way.
const _way = [
  OrderStatus.placed,
  OrderStatus.accepted,
  OrderStatus.packed,
  OrderStatus.pickedUp,
  OrderStatus.delivered,
];

List<OrderStep> _steps(Iterable<Order> orders) {
  final app = [...orders.where((o) => !o.isCounter)];
  // A cancelled order got as far as the last step it took.
  int furthest(Order o) => [
    for (final e in o.events)
      if (!e.status.isFailed) e.status.index,
  ].fold(0, math.max);
  final far = [for (final o in app) furthest(o)];
  Duration? usual(OrderStatus from, OrderStatus to) {
    // An order for this evening may wait in the shop for hours, and that is fine.
    final took = [
      for (final o in app)
        if (!o.isScheduled)
          if ((o.timeOf(from), o.timeOf(to)) case (final a?, final b?)) b.difference(a),
    ]..sort();
    return took.isEmpty ? null : took[took.length ~/ 2];
  }

  return [
    for (final (i, step) in _way.indexed)
      (
        status: step,
        reached: far.where((f) => f >= step.index).length,
        here: app
            .where(
              (o) =>
                  o.status.isOpen &&
                  (o.status == step ||
                      step == OrderStatus.pickedUp && o.status == OrderStatus.arrived),
            )
            .length,
        usual: i == 0 ? null : usual(_way[i - 1], step),
      ),
  ];
}

List<Seller> _sellers(Iterable<Order> orders) {
  final sold = <String, Seller>{};
  for (final o in orders.where((o) => o.isSale)) {
    for (final line in o.lines) {
      final so = sold[line.productId];
      sold[line.productId] = (
        line: so?.line ?? line,
        units: (so?.units ?? 0) + line.qty,
        sales: (so?.sales ?? Money.zero) + line.total,
      );
    }
  }
  return sold.values.toList()..sort((a, b) {
    final by = b.sales.compareTo(a.sales);
    return by != 0 ? by : a.line.name.compareTo(b.line.name);
  });
}

List<List<int>> _busy(Iterable<Order> orders, _Hours hours) {
  final grid = [for (var day = 0; day < 7; day++) List.filled(hours.last - hours.first + 1, 0)];
  for (final o in orders) {
    grid[o.createdAt.weekday - 1][o.createdAt.hour - hours.first]++;
  }
  return grid;
}

/// What the numbers mean, for the sheet behind the (i) on the overview. Change it together
/// with the rules above.
const figureNotes = <({String name, String note})>[
  (
    name: 'Sales',
    note:
        'Everything sold through the app and over the counter, with delivery fees and GST. Tips '
        'are left out, they belong to the rider. Refunds are taken off. Money that customers '
        'put into their wallet counts once they buy something with it. Totals are rounded '
        'to whole amounts.',
  ),
  (
    name: 'When an order counts',
    note:
        'From the moment it comes in, on the day and in the hour it was placed. A later refund '
        'lowers that same day.',
  ),
  (
    name: 'Orders',
    note:
        'Orders and counter sales that stand. Cancelled ones, ones the rider brought back and '
        'ones refunded in full are left out.',
  ),
  (name: 'Average basket', note: 'Sales divided by the number of orders.'),
  (
    name: 'On time',
    note:
        'Deliveries that reached the door by the time the customer was promised. An order that '
        'is still on its way counts as late once that time has passed.',
  ),
  (
    name: 'New customers',
    note: 'Accounts that customers opened. People who buy at the counter need no account.',
  ),
  (
    name: 'Rating',
    note: 'The average of the stars that customers gave the pharmacy for these orders.',
  ),
  (
    name: 'Cancelled',
    note:
        'Orders cancelled by the customer or the pharmacy, orders the rider had to bring back, '
        'and counter sales that were undone.',
  ),
  (
    name: 'What it is compared with',
    note:
        'Today with the same weekday last week, up to this time of day. 7 and 30 days with as '
        'many days before them. The arrows only show when there is enough to compare with.',
  ),
  (
    name: 'Order steps',
    note:
        'How many orders from the app got at least as far as each step. The minutes are the '
        'usual time from the step before, without orders for a later slot.',
  ),
  (
    name: 'Best products',
    note: 'What was sold of each at the price on the shelf, before coupons and refunds.',
  ),
  (
    name: 'Busy hours',
    note: 'Every order that came in, cancelled ones too, because each one is work.',
  ),
];
