import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/state/reads.dart';
import 'tickets.dart';

/// Who support helps, and what is going on with them.

/// Everybody who can ask for help: customers, riders and the people behind the counter, by
/// name. Support and admins do not write tickets.
final askersProvider = Provider<List<AppUser>>(
  (ref) => [
    for (final u in ref.rows(Col.users))
      if (u.role != Role.support && u.role != Role.admin && u.status != UserStatus.pending) u,
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
);

/// The tickets of each person that are not solved.
final unsolvedOfProvider = Provider<Map<String, List<ChatThread>>>((ref) {
  final by = <String, List<ChatThread>>{};
  for (final t in ref.watch(deskProvider)) {
    if (t.status != TicketStatus.resolved) (by[t.customerId] ??= []).add(t);
  }
  return by;
});

/// The open order of each customer, the newest one if there are more.
final openOrderOfProvider = Provider<Map<String, Order>>((ref) {
  final by = <String, Order>{};
  for (final o in ref.watch(openOrdersProvider)) {
    if (!o.isCounter) by.putIfAbsent(o.customer.id, () => o);
  }
  return by;
});
