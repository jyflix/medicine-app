import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import 'quiet.dart';

/// Finished orders that are too old to be on phones: those that were `found`, and the day that the
/// search has `reached` on its way back.
typedef OlderOrders = ({List<Order> found, DateTime reached});

/// A phone has the finished orders of the last [Engine.daysOnPhones] days. The pharmacy has
/// the rest, and hands them out by the month.
final olderOrdersProvider = NotifierProvider<OlderOrdersBook, OlderOrders>(OlderOrdersBook.new);

/// Fetches older orders from the pharmacy whenever somebody asks for more. It starts again when the
/// app moves to another backend.
final class OlderOrdersBook extends Notifier<OlderOrders> {
  @override
  OlderOrders build() {
    ref.watch(backendProvider);
    final now = ref.read(clockProvider)();
    return (found: const [], reached: DateTime(now.year, now.month, now.day - Engine.daysOnPhones));
  }

  /// Fetches the next month back in which anything was finished. Throws when the pharmacy
  /// cannot be reached; what was found before stays.
  Future<void> more() async {
    final api = ref.read(apiProvider), opened = ref.read(openedProvider);
    while (opened != null && state.reached.isAfter(opened)) {
      final to = state.reached, from = DateTime(to.year, to.month, to.day - 30);
      final month = await api.pastOrders(from: from, to: to);
      if (!ref.mounted) return;
      final known = {for (final o in state.found) o.id};
      state = (
        found: [...state.found, ...month.where((o) => !known.contains(o.id))],
        reached: from,
      );
      if (month.isNotEmpty) return;
    }
  }
}

/// When the pharmacy got its first account. No order can be older than that.
final openedProvider = Provider<DateTime?>((ref) {
  DateTime? first;
  for (final u in ref.rows(Col.users)) {
    if (first == null || u.createdAt.isBefore(first)) first = u.createdAt;
  }
  return first;
});

/// Whether the pharmacy may have orders that were not asked for yet.
final hasOlderOrdersProvider = Provider<bool>((ref) {
  final opened = ref.watch(openedProvider);
  return opened != null && ref.watch(olderOrdersProvider).reached.isAfter(opened);
});

/// Every order this phone knows of, newest first.
final everyOrderProvider = Provider<List<Order>>((ref) {
  final own = ref.watch(quietOrdersProvider), older = ref.watch(olderOrdersProvider).found;
  if (older.isEmpty) return own;
  // One that was changed lately is on the phone again, and that is the one to go by.
  final ids = {for (final o in own) o.id};
  return [...own, ...older.where((o) => !ids.contains(o.id))]
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
});

/// One order, wherever it was found.
final anyOrderProvider = Provider.autoDispose.family<Order?, String>(
  (ref, id) =>
      ref.row(Col.orders, id) ??
      ref.watch(olderOrdersProvider).found.where((o) => o.id == id).firstOrNull,
);
