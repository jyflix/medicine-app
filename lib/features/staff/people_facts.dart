import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/state/reads.dart';
import '../common/sales.dart';
import 'figures.dart';
import 'quiet.dart';

// What the orders say about a person, for the pages on which the admin and support look somebody
// up.

/// What the orders of the last [Engine.daysOnPhones] days say about somebody, as a customer or as
/// the rider who brought them. `orders` are newest first.
typedef PersonFacts = ({
  List<Order> orders,

  /// Bought, or delivered.
  int done,
  Money spent,

  /// Orders with a promised time that was kept or missed by now, and how many of them were kept.
  int promises,
  int kept,
});

/// What follows from [PersonFacts].
extension PersonFactsReads on PersonFacts {
  /// How many of the promised times were kept, as a share from 0 to 1. Null when there were none.
  double? get onTime => promises == 0 ? null : kept / promises;
}

/// Adds up what a customer bought, or what a rider delivered.
PersonFacts factsOf(AppUser person, Iterable<Order> all, DateTime now) {
  final delivers = person.role == Role.rider;
  final own = [
    for (final o in all)
      if ((delivers ? o.rider?.id : o.customer.id) == person.id) o,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  var done = 0, spent = Money.zero, promises = 0, kept = 0;
  for (final o in own) {
    if (delivers ? o.status == OrderStatus.delivered : o.isSale) done++;
    spent += o.sale;
    final tally = Tally.of(o, now);
    promises += tally.promises;
    kept += tally.kept;
  }
  return (orders: own, done: done, spent: spent, promises: promises, kept: kept);
}

/// The key is somebody's id and the time, to the minute.
final personFactsProvider = Provider.autoDispose.family<PersonFacts?, (String, DateTime)>((
  ref,
  key,
) {
  final (id, now) = key;
  final person = ref.row(Col.users, id);
  return person == null ? null : factsOf(person, ref.watch(quietOrdersProvider), now);
});

/// The latest order of each customer on this phone.
final lastOrdersProvider = Provider<Map<String, Order>>((ref) {
  final last = <String, Order>{};
  for (final o in ref.watch(quietOrdersProvider)) {
    if (o.customer.id.isNotEmpty) last.putIfAbsent(o.customer.id, () => o);
  }
  return last;
});

/// What there is to know about somebody at a glance: "Last order yesterday", "2 orders".
String glanceOf(
  AppUser person, {
  required DateTime now,
  required Order? last,
  required Iterable<Order> jobs,
}) => switch (person.role) {
  _ when person.status == UserStatus.pending => 'Applied ${_roughly(person.createdAt, now)}',
  Role.customer =>
    last == null ? 'No recent orders' : 'Last order ${_roughly(last.createdAt, now)}',
  Role.rider when jobs.isNotEmpty => count(jobs.length, 'order'),
  Role.rider => person.rider?.online ?? false ? 'Free' : 'Off duty',
  final role => role.label,
};

/// "27 min ago", but "yesterday" without the time of day.
String _roughly(DateTime at, DateTime now) =>
    midSentence(dayOf(at) == dayOf(now) ? agoLabel(at, now) : dayLabel(at, now));

/// "Joined 12 Mar 2025", or "Applied 12 Mar 2025" for somebody who waits for approval.
String sinceOf(AppUser person) =>
    '${person.status == UserStatus.pending ? 'Applied' : 'Joined'} '
    '${fullDateLabel(person.createdAt)}';
