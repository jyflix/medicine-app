import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/state/reads.dart';
import '../common/every_minute.dart';
import '../staff/quiet.dart';

// The counts of the cash drawer, and how they read in words and as a table.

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

/// "Last counted yesterday, it fitted", "Counted today, ₹20 short".
String lastCountWords(DayClose? last, DateTime now) {
  if (last == null) return 'The cash in it, against what was sold';
  final how = last.difference.isZero ? 'it fitted' : last.verdict;
  return switch (dayLabel(last.day, now)) {
    'Today' => 'Counted today, $how',
    'Yesterday' => 'Last counted yesterday, $how',
    final day => 'Last counted on $day, $how',
  };
}

/// A row for each count, oldest first, for whoever does the books.
List<List<Object?>> drawerTable(Iterable<DayClose> closes) => [
  const [
    'Date',
    'Before the first sale',
    'Cash sales',
    'From riders',
    'Paid to riders',
    'Given back',
    'Should be in it',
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
