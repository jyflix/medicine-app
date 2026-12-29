import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import 'older_orders.dart' show openedProvider;
import 'sales_figures.dart';

// Orders of days that are over. A phone has the finished ones of the last [Engine.daysOnPhones]
// days, and the pharmacy's records have the rest.

/// Some days in a row: `from` is the first one, and `to` the one after the last.
typedef Days = ({DateTime from, DateTime to});

/// The days whose orders a single [day] is judged by: itself, the same weekday a week before, and one
/// more week, which shows that the pharmacy was there by then.
Days daysAround(DateTime day) => (from: daysAfter(day, -14), to: daysAfter(day, 1));

/// What phones no longer have of the orders of these [Days]. Empty, without asking anybody, when
/// all of them are on this phone.
final pastOrdersProvider = Provider.autoDispose.family<AsyncValue<List<Order>>, Days>(
  (ref, days) => _missing(days, ref.watch(clockProvider)()).isEmpty
      ? const AsyncData([])
      : ref.watch(_recordsProvider(days)),
);

/// Asks for them again after they could not be had.
void askForPastOrders(WidgetRef ref, Days days) => ref.invalidate(_recordsProvider(days));

/// The finished orders of these days, from the pharmacy's records.
final _recordsProvider = FutureProvider.autoDispose.family<List<Order>, Days>((ref, days) async {
  final api = ref.watch(apiProvider), now = ref.read(clockProvider)();
  final found = await Future.wait([
    for (final (:from, :to) in _missing(days, now)) api.pastOrders(from: from, to: to),
  ]);
  return [for (final orders in found) ...orders];
}, retry: (_, _) => null);

/// The first day whose finished orders are on phones.
DateTime _onPhones(DateTime now) => daysAfter(dayOf(now), 1 - Engine.daysOnPhones);

/// The parts of [days] that are too old to be on phones, none longer than the pharmacy hands out
/// at once.
List<Days> _missing(Days days, DateTime now) {
  final onPhones = _onPhones(now);
  // What was ordered on the last evening came to the door days later.
  final end = daysAfter(days.to, 7);
  return [
    for (
      var from = days.from;
      from.isBefore(end) && from.isBefore(onPhones);
      from = daysAfter(from, 31)
    )
      (from: from, to: daysAfter(from, 31).isBefore(end) ? daysAfter(from, 31) : end),
  ];
}

/// The orders of this phone and those of the [past] together, newest first. One that was changed
/// lately is on the phone again, and that is the one to go by.
List<Order> withPast(List<Order> live, List<Order> past) {
  if (past.isEmpty) return live;
  final known = {for (final o in live) o.id};
  return [...live, ...past.where((o) => !known.contains(o.id))]
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

/// The first day with something to look back on: the one of the first order or, as long as older
/// ones may be in the records, the one the pharmacy opened on. Null when nothing was ever ordered.
final firstDayProvider = Provider<DateTime?>((ref) {
  final opened = ref.watch(openedProvider), now = ref.watch(clockProvider)();
  final oldest = ref.watch(salesProvider.select((orders) => orders.lastOrNull?.createdAt));
  final first = opened != null && opened.isBefore(_onPhones(now)) ? opened : oldest;
  return first == null ? null : dayOf(first);
});
