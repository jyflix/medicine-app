import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import '../common/every_minute.dart';
import '../staff/quiet.dart';

// The counts of the cash drawer, and how they read as a table.

/// Every count of the cash in the drawer, the latest day first.
final dayClosesProvider = Provider.autoDispose<List<DayClose>>(
  (ref) => [...ref.rows(Col.dayCloses)]..sort((a, b) => b.day.compareTo(a.day)),
);

/// What should be in the drawer now. The argument is what was in it before the first sale, when
/// somebody says that it was not what the last count found.
final drawerDueProvider = Provider.autoDispose.family<DayClose, Money?>((ref, opening) {
  ref.watch(minuteProvider);
  return drawerSince(
    ref.watch(dayClosesProvider),
    shop: ref.watch(shopProvider),
    orders: ref.watch(quietOrdersProvider),
    ledger: ref.rows(Col.ledger),
    now: ref.watch(clockProvider)(),
    opening: opening,
  );
});

/// A row for each count, oldest first, for whoever does the books.
List<List<Object?>> drawerTable(Iterable<DayClose> closes) => [
  const [
    'Date',
    'Opening cash',
    'Cash sales',
    'From riders',
    'Paid to riders',
    'Refunds',
    'Expected',
    'Counted',
    'Difference',
    'Counted by',
    'Note',
  ],
  for (final c in [...closes]..sort((a, b) => a.day.compareTo(b.day)))
    [
      c.day.toIso8601String().substring(0, 10),
      c.opening,
      c.sales,
      c.fromRiders,
      c.toRiders,
      c.back,
      c.expected,
      c.counted,
      c.difference,
      c.byName,
      c.note,
    ],
];
