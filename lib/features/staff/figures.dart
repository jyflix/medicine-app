import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:pharmacy_core/pharmacy_core.dart';

import '../common/sales.dart';

// The figures of the admin's overview, worked out from the orders and kept away from the screens.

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

/// How an order kept its promise. With [OrderSale] this is what every number on the overview
/// follows from, and [figureNotes] says the same in plain words.
extension OrderFigures on Order {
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
    this.earned = Money.zero,
    this.priced = 0,
    this.finished = 0,
  });

  factory Tally.of(Order order, DateTime now) {
    final late = order.lateBy(now), goods = earnedOn([order]);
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
      earned: goods.sales - goods.cost,
      priced: goods.known,
      finished: goods.orders,
    );
  }

  static const none = Tally();
  static const newcomer = Tally(newcomers: 1);

  final Money sales;
  final int orders;
  final int cancelled;

  /// Deliveries whose promised time was kept or missed by now, and how many of them were [kept].
  final int promises, kept;

  /// All stars given to the pharmacy, in [ratings] ratings.
  final int stars, ratings;
  final int newcomers;

  /// What the goods of [priced] orders brought in above their buying prices, both without GST. The
  /// others of the [finished] ones hold something that nobody wrote the buying price of.
  final Money earned;
  final int priced, finished;

  /// Null when not a single buying price is known.
  Money? get profit => priced == 0 ? null : earned;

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
    earned: earned + other.earned,
    priced: priced + other.priced,
    finished: finished + other.finished,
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

/// Everything the overview shows about sales in one [period], or on one day that is over.
@immutable
final class Figures {
  const Figures._({
    required this.period,
    required this.now,
    required this.day,
    required this.total,
    required this.before,
    required this.trail,
    required this.slices,
    required this.current,
    required this.running,
    required this.runningBefore,
    required this.steps,
    required this.orders,
  });

  /// The figures of a [period] that ends [now]. With a [day] they are about that one instead, all of
  /// it, beside the whole of the same weekday a week before.
  factory Figures.of({
    required Period period,
    required DateTime now,
    DateTime? day,
    required Iterable<Order> orders,
    Iterable<AppUser> people = const [],
  }) {
    assert(day == null || period == Period.today, 'A day that is over stands for itself.');
    final last = day ?? now, days = period.days, today = _dayNumber(last);

    /// Up to which minute the days are compared with each other.
    final until = day == null ? _minuteOf(now) : 24 * 60;

    /// Below zero for what came after a [day] that is over. Nothing comes after now, so there it is
    /// only a clock that runs a little ahead.
    int daysAgo(DateTime at) {
      final ago = today - _dayNumber(at);
      return day == null ? math.max(0, ago) : ago;
    }

    final byDay = List.filled(period.trail + days, Tally.none);

    /// The same days, each only up to the time of day it is now.
    final byNow = [...byDay];
    bool counts(int ago) => ago >= 0 && ago < byDay.length;
    void add(DateTime at, Tally tally) {
      final ago = daysAgo(at);
      if (!counts(ago)) return;
      byDay[ago] += tally;
      // Everything of today has happened, even when a clock runs a little ahead.
      if (ago == 0 || _minuteOf(at) <= until) byNow[ago] += tally;
    }

    DateTime? first;
    final recent = <Order>[];
    for (final order in orders) {
      final at = order.createdAt, ago = daysAgo(at);
      if (first == null || at.isBefore(first)) first = at;
      if (!counts(ago)) continue;
      add(order.createdAt, Tally.of(order, now));
      if (ago < days) recent.add(order);
    }
    for (final user in people) {
      if (user.role == Role.customer) add(user.createdAt, Tally.newcomer);
    }

    /// The period as it was [ago] days ago at this time of day.
    Tally ending(int ago) => byDay.skip(ago + 1).take(days - 1).fold(byNow[ago], (a, b) => a + b);
    bool covered(int ago) =>
        covers(first, DateTime(last.year, last.month, last.day - ago - days + 1));

    final before = covered(period.back) ? ending(period.back) : null;
    final List<Slice> slices;
    final List<Money> then;
    final int reached;
    if (period == Period.today) {
      final hours = _dayHours(orders, day == null ? now.hour : null, daysAgo);
      final sameDay = [
        for (final o in orders)
          if (daysAgo(o.createdAt) == period.back && _minuteOf(o.createdAt) <= until) o,
      ];
      reached = (day == null ? now.hour : hours.last) - hours.first + 1;
      slices = _byHour(recent, hours, last);
      then = [for (final s in _byHour(sameDay, hours, last).take(reached)) s.app + s.counter];
    } else {
      final ofDay = List.generate(days, (_) => <Order>[]);
      for (final o in recent) {
        ofDay[daysAgo(o.createdAt)].add(o);
      }
      reached = days;
      slices = [
        for (var ago = days - 1; ago >= 0; ago--)
          _slice(DateTime(now.year, now.month, now.day - ago), ofDay[ago]),
      ];
      then = [
        for (var ago = period.back + days - 1; ago > period.back; ago--) byDay[ago].sales,
        byNow[period.back].sales,
      ];
    }
    return Figures._(
      period: period,
      now: now,
      day: day,
      total: ending(0),
      before: before,
      trail: [
        for (var ago = period.trail; ago >= 0; ago--)
          if (ago == 0 || covered(ago)) ending(ago),
      ],
      slices: slices,
      current: day == null ? reached - 1 : null,
      running: _addUp(slices.take(reached).map((s) => s.app + s.counter)),
      runningBefore: before == null ? null : _addUp(then),
      steps: _steps(recent),
      orders: recent,
    );
  }

  final Period period;
  final DateTime now;

  /// The day these figures are about when it is over. Null for a period that ends now.
  final DateTime? day;
  final Tally total;

  /// The same stretch of time one [Period.back] earlier, up to the same time of day. Null
  /// when the pharmacy was not taking orders yet when it began.
  final Tally? before;

  /// [before], when it had enough orders for a percentage to mean something.
  Tally? get basis => (before?.orders ?? 0) < 5 ? null : before;

  /// How [total] stood at this time of day on each day before, oldest first. The first one
  /// is [before] once there is enough history, and the last is [total].
  final List<Tally> trail;

  /// Sales hour by hour for a single day, otherwise day by day. [current] is the one we are in, null
  /// on a day that is over.
  final List<Slice> slices;
  final int? current;

  /// Sales added up slice by slice until now, and the same for [before].
  final List<Money> running;
  final List<Money>? runningBefore;
  final List<OrderStep> steps;

  /// Every order of this time, also those that came to nothing.
  final List<Order> orders;
}

/// Counts the days of the calendar, whatever their length: one can have 23 or 25 hours.
int _dayNumber(DateTime t) =>
    DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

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

/// The hours of a day's chart: those in which nearly all orders came in lately. The one that
/// came in at three at night two weeks ago would only make the rest smaller. Everything of
/// the day, and of the one it is compared with, always fits in, and so does the hour it is [now].
_Hours _dayHours(Iterable<Order> orders, int? now, int Function(DateTime at) daysAgo) {
  final hours = [?now], lately = <int>[];
  for (final o in orders) {
    final ago = daysAgo(o.createdAt);
    if (ago == 0 || ago == Period.today.back) hours.add(o.createdAt.hour);
    if (ago >= 0 && ago <= 28) lately.add(o.createdAt.hour);
  }
  lately.sort();
  final few = lately.length ~/ 50;
  final usual = [...hours, ...lately.skip(few).take(lately.length - 2 * few)];
  return _atLeastEight(usual.isEmpty ? const [12] : usual);
}

Slice _slice(DateTime start, Iterable<Order> orders) {
  var app = Money.zero, counter = Money.zero;
  for (final o in orders) {
    o.isCounter ? counter += o.sale : app += o.sale;
  }
  return (start: start, app: app, counter: counter);
}

List<Slice> _byHour(Iterable<Order> ofOneDay, _Hours hours, DateTime day) => [
  for (var h = hours.first; h <= hours.last; h++)
    _slice(DateTime(day.year, day.month, day.day, h), ofOneDay.where((o) => o.createdAt.hour == h)),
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

/// What the numbers mean, for the sheet behind the (i) on the overview. Change it together
/// with the rules above.
const figureNotes = <({String name, String note})>[
  (
    name: 'Sales',
    note:
        'App and counter sales with delivery fees and GST, after refunds. Tips go to the rider '
        'and are not counted.',
  ),
  (
    name: 'Orders',
    note:
        'Counted on the day they were placed. Cancelled, returned and fully refunded orders are '
        'left out.',
  ),
  (name: 'Average order', note: 'Sales divided by orders.'),
  (
    name: 'Profit',
    note:
        'Product sales without GST, minus the buying price. Orders with an unknown buying price '
        'are left out.',
  ),
  (
    name: 'On time',
    note: 'Deliveries at the door by the promised time. One that is still late counts as late.',
  ),
  (name: 'New customers', note: 'New customer accounts. Counter sales need no account.'),
  (name: 'Rating', note: 'Average stars that customers gave the pharmacy.'),
  (name: 'Cancelled', note: 'Cancelled and returned orders, and undone counter sales.'),
  (
    name: 'Comparison',
    note:
        'A day is compared with the same weekday a week before, today up to the current time. '
        '7 and 30 days are compared with the 7 and 30 days before.',
  ),
  (
    name: 'Order steps',
    note: 'App orders that reached each step, and the usual time from the step before.',
  ),
  (
    name: 'Map',
    note: 'Riders away from the pharmacy with their route. Rings are the doors of open orders.',
  ),
];
