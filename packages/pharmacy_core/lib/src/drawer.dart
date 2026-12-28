import 'enums.dart';
import 'models/drawer.dart';
import 'models/orders.dart';
import 'models/shop.dart';
import 'money.dart';
import 'rules.dart';

/// The day that a count of the drawer belongs to. Before the shop opens it is the day before.
DateTime drawerDay(ShopSettings shop, DateTime now) {
  final today = dayOf(now);
  final isEarly = now.hour * 60 + now.minute < shop.opensAt;
  return isEarly ? DateTime(today.year, today.month, today.day - 1) : today;
}

/// What should be in the drawer at [now], as a count that has found exactly that. Put in what is
/// there with `copyWith(counted: …)`, and [DayClose.verdict] says whether it fits.
///
/// It goes on from the last count of an earlier day. When that is more than a month ago, nobody can
/// say what was in it, and it begins with the day itself. [opening] is for when somebody took money
/// to the bank after that count, or put some in.
///
/// Everything newer than that count is in it, whatever the clock of this phone says. [until] is for
/// looking back at an evening in the past.
DayClose drawerSince(
  Iterable<DayClose> closes, {
  required ShopSettings shop,
  required Iterable<Order> orders,
  required Iterable<LedgerEntry> ledger,
  required DateTime now,
  DateTime? until,
  Money? opening,
}) {
  final day = drawerDay(shop, now);
  final lastMonth = DateTime(day.year, day.month, day.day - 31);
  DayClose? last, before;
  for (final c in closes) {
    if (c.day == day) before = c;
    if (!c.day.isBefore(day) || c.day.isBefore(lastMonth)) continue;
    if (last == null || c.day.isAfter(last.day)) last = c;
  }
  final since = last?.at ?? day;
  bool counts(DateTime at) => at.isAfter(since) && !(until != null && at.isAfter(until));

  var sales = Money.zero, back = Money.zero, fromRiders = 0, toRiders = 0;
  for (final o in orders) {
    if (o.isCounter && o.payMethod == PayMethod.cash && counts(o.createdAt)) {
      sales += o.bill.payable;
    }
    if (o.tillCash case (:final at, :final amount)? when counts(at)) sales += amount;
    for (final r in o.refunds) {
      if (r.how == RefundWay.cash && counts(r.at)) back += r.amount;
    }
    // A cash sale that only has the sum, and no entry for how it went back, went back in cash.
    if (o.isCounter && o.refunds.isEmpty && o.payMethod == PayMethod.cash && counts(o.updatedAt)) {
      back += o.refunded;
    }
  }
  for (final e in ledger) {
    if (e.amount >= 0 || !counts(e.at)) continue;
    if (e.kind == LedgerKind.cash) fromRiders -= e.amount;
    // An entry that does not say how the shop paid was in cash.
    if (e.kind == LedgerKind.earning && e.paidBy != PayMethod.upi) toRiders -= e.amount;
  }
  final draft = DayClose(
    id: DayClose.idOf(day),
    day: day,
    since: since,
    opening: opening ?? before?.opening ?? last?.counted ?? Money.zero,
    sales: sales,
    fromRiders: Money(fromRiders),
    toRiders: Money(toRiders),
    back: back,
    counted: Money.zero,
    at: now,
  );
  return draft.copyWith(counted: draft.expected);
}
