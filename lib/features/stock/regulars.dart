import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import '../staff/cautions.dart';
import '../staff/people_views.dart' show matchesPerson;
import '../staff/quiet.dart';
import 'bill.dart';

/// Customers with an account who come to the counter: finding them by a few letters, and what
/// they come for. Kept away from the screens, so that it can be checked on its own.

/// Everybody a sale can be for.
final regularsProvider = Provider<List<AppUser>>(
  (ref) => [
    for (final u in ref.watch(quietPeopleProvider))
      if (u.role == Role.customer && u.isActive) u,
  ],
);

/// When each of them last bought something, as far back as this phone knows.
final lastHereProvider = Provider<Map<String, DateTime>>((ref) {
  final last = <String, DateTime>{};
  // Newest first, so whoever is there already was here later.
  for (final o in ref.watch(quietOrdersProvider)) {
    if (o.hasAccount && !o.status.isFailed) last.putIfAbsent(o.customer.id, () => o.createdAt);
  }
  return last;
});

/// Those in [people] who may be meant by what was [typed]: a name or a number that begins with
/// it comes first, then whoever was here last. Nobody before the second letter, and no more than
/// fit on the screen.
List<AppUser> findRegulars(
  Iterable<AppUser> people,
  String typed, {
  Map<String, DateTime> lastHere = const {},
  int most = 4,
}) {
  final words = typed.trim().toLowerCase();
  if (words.length < 2) return const [];
  final digits = phoneKey(words);
  bool begins(AppUser u) =>
      u.name.toLowerCase().split(' ').any((part) => part.startsWith(words)) ||
      digits.isNotEmpty && phoneKey(u.phone).startsWith(digits);
  int since(AppUser u) => lastHere[u.id]?.millisecondsSinceEpoch ?? 0;
  final found = [...people.where((u) => matchesPerson(u, words))]
    ..sort((a, b) {
      if (begins(a) != begins(b)) return begins(a) ? -1 : 1;
      final later = since(b) - since(a);
      return later != 0 ? later : a.name.compareTo(b.name);
    });
  return [...found.take(most)];
}

/// The person whose bill is at the counter. Null for a walk-in customer, and when the account
/// was closed in the meantime.
final billCustomerProvider = Provider<AppUser?>((ref) {
  final id = ref.watch(counterBillProvider.select((b) => b.customerId));
  return id.isEmpty ? null : ref.watch(regularsProvider).where((u) => u.id == id).firstOrNull;
});

/// What to look at twice before the bill is paid: an allergy in the family of a regular, or for
/// anybody the same ingredient in two products.
final billCautionsProvider = Provider<List<Caution>>(
  (ref) => cautionsFor(
    ref.watch(billViewProvider.select((v) => v.lines)).map((l) => l.product),
    family: ref.watch(billCustomerProvider)?.patients ?? const [],
    catalogue: ref.watch(productsProvider),
    place: 'on this bill',
  ),
);

/// What they come back for, as far as it is on the shelf.
final usualProvider = Provider<List<Product>>((ref) {
  final id = ref.watch(counterBillProvider.select((b) => b.customerId));
  if (id.isEmpty) return const [];
  final now = ref.watch(clockProvider)();
  return [
    for (final productId in usualOf(ref.watch(quietOrdersProvider), id))
      if (ref.row(Col.products, productId) case final p? when p.active && p.stockOn(now) > 0) p,
  ];
});
