import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import '../staff/clearing.dart' show BatchKey;

// Who got packs of a batch, and who of them knows that it was called back. Kept away from the
// screens, so that it can be checked on its own.

/// Why nobody may use a batch any more, or null.
final recallProvider = Provider.autoDispose.family<Recall?, BatchKey>(
  (ref, key) => ref
      .row(Col.products, key.productId)
      ?.batches
      .where((b) => b.batchNo == key.batchNo)
      .firstOrNull
      ?.recalled,
);

/// Everybody who was handed packs of a batch. Phones only carry the latest orders, so the shop's
/// records are asked, and asked again when more people were told.
final batchBuyersProvider = FutureProvider.autoDispose.family<List<Buyer>, BatchKey>((
  ref,
  key,
) async {
  ref.watch(recallProvider(key).select((r) => (r?.at, r?.told.join(' '))));
  return buyersOf(await ref.watch(apiProvider).whoGotBatch(key.productId, key.batchNo));
}, retry: (_, _) => null);

/// Somebody who was handed packs of a batch, once or several times.
@immutable
final class Buyer {
  const Buyer(this.times);

  /// Each time, the latest first.
  final List<BatchBuyer> times;

  String get id => times.last.orderId;
  String get name => times.first.name;
  String get phone => times.first.phone;
  int get packs => times.fold(0, (sum, t) => sum + t.qty);

  /// The orders after which the shop has ticked them off.
  List<String> tickedIn(Recall? recall) => [
    for (final t in times)
      if (recall?.told.contains(t.orderId) ?? false) t.orderId,
  ];

  /// What they know, from whichever of their orders they know it: one call is enough.
  Told toldBy(Recall? recall) => tickedIn(recall).isNotEmpty
      ? Told.yes
      : Told.values[times.fold(0, (most, t) => t.told.index > most ? t.told.index : most)];

  /// Whether the shop has any way to reach them.
  bool canHear(Recall? recall) => phone.isNotEmpty || toldBy(recall) != Told.no;
}

/// One entry for each person, however often they bought it. First come those who only hear of it
/// when the shop calls them, and last those who left no number.
List<Buyer> buyersOf(List<BatchBuyer> found) {
  final people = <String, List<BatchBuyer>>{};
  for (final time in found) {
    (people[time.phone.isEmpty ? time.orderId : time.phone] ??= []).add(time);
  }
  int place(Buyer b) => b.canHear(null) ? b.toldBy(null).index : Told.values.length;
  final buyers = [for (final times in people.values) Buyer(times)];
  return [for (var i = 0; i <= Told.values.length; i++) ...buyers.where((b) => place(b) == i)];
}
