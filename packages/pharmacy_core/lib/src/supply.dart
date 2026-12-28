// What the wholesaler brings: checks before it goes on the shelf, and what is still on its way.

import 'fault.dart';
import 'models/catalog.dart';
import 'models/supply.dart';
import 'money.dart';
import 'rules.dart';
import 'text.dart';

/// The number on a batch the way the shop keeps it: "kvp 9457" is KVP 9457. Null when it is too
/// long to be one.
String? batchNoOf(String typed) => tidy(typed, max: 40, code: true)?.toUpperCase();

/// More than any pack costs: one crore rupees, which is ten million.
const maxCost = Money(1000000000);

/// Why nobody can have paid [cost] for a pack. Null when they can, or when it is not known.
AppFault? costFault(Money? cost) => cost != null && (cost.isNegative || cost > maxCost)
    ? const AppFault('bad-input', 'Check what a pack cost.')
    : null;

/// Why [arrived] cannot go on [shelf], the batches that are there of its product. Null when it can.
AppFault? batchFault(List<StockBatch> shelf, StockBatch arrived, DateTime now) {
  final no = batchNoOf(arrived.batchNo);
  if (no == null) return const AppFault('bad-input', 'That batch number is too long.');
  if (no.isEmpty) return const AppFault('bad-input', 'Enter the batch number.');
  if (arrived.qty < 1 || arrived.qty > 100000) {
    return const AppFault('bad-input', 'Enter how many units arrived.');
  }
  if (costFault(arrived.cost) case final fault?) return fault;
  if (arrived.expiredOn(now)) return const AppFault('expired', 'This batch has already expired.');
  // A slip such as 2062 for 2026 would keep an expired medicine on sale for decades.
  if (arrived.expiry.year > now.year + 15) {
    return const AppFault('bad-input', 'Check the expiry date. It is more than 15 years away.');
  }
  final row = shelf.where((b) => b.batchNo.toUpperCase() == no).firstOrNull;
  if (row == null) {
    if (shelf.length < 100) return null;
    return const AppFault(
      'too-many',
      'This product already has 100 batches. Take an old one off the shelf first.',
    );
  }
  if (row.recalled != null) {
    return AppFault('recalled', 'Batch $no is recalled, so it cannot go on the shelf.');
  }
  if (dayOf(row.expiry) == dayOf(arrived.expiry)) return null;
  return AppFault('bad-input', 'Batch $no is already on the shelf with a different expiry.');
}

/// Packs that a wholesaler has yet to bring, by product id. Take them off what there is to buy.
Map<String, int> onTheWay(Iterable<Purchase> purchases) {
  final packs = <String, int>{};
  for (final p in purchases) {
    if (p.hasArrived) continue;
    for (final l in p.lines) {
      packs.update(l.productId, (n) => n + l.qty, ifAbsent: () => l.qty);
    }
  }
  return packs;
}
