// What is on a prescription, worked out for the pages that use it: the medicines for a basket, and
// the reminders that can start from it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'doses.dart';

/// What is known about the medicines on a prescription, of those the shop still sells.
@immutable
final class RxMedicines {
  const RxMedicines({this.found = const [], this.sought = const [], this.missing = const []});

  /// On the paper, each with the packs that belong in a basket.
  final List<PricedItem> found;

  /// Ordered on it since, with the number of the order. The pharmacist still has to look.
  final List<(Product, String)> sought;

  /// Ordered on it, and not there.
  final List<Product> missing;

  /// What can go home with a rider. Some of it is only handed over in the shop.
  List<PricedItem> get basket => [...found.where((i) => !i.product.schedule.counterOnly)];

  bool get isEmpty => found.isEmpty && sought.isEmpty && missing.isEmpty;
}

/// The medicines on the prescription with this id. None before it is approved.
final rxMedicinesProvider = Provider.autoDispose.family<RxMedicines, String>((ref, rxId) {
  final rx = ref.row(Col.prescriptions, rxId);
  if (rx == null || rx.status != RxStatus.approved) return const RxMedicines();
  final find = ref.watch(findProductProvider);
  Product? sold(String id) => switch (ref.row(Col.products, id)) {
    final p? when p.active => p,
    _ => null,
  };
  final orders = [
    ...ref.watch(ordersProvider).where((o) => o.prescriptionId == rxId && !o.status.isFailed),
  ];
  final found = <PricedItem>[
    for (final i in rx.suggested)
      if (sold(i.productId) case final p?) (product: p, qty: i.qty),
  ];
  for (final id in rx.covers) {
    final p = sold(id);
    if (p == null || found.any((i) => i.product.isSameMedicine(p))) continue;
    // As many as last time, when it was ordered on this one.
    final last = orders.expand((o) => o.lines).where((l) => l.productId == id).firstOrNull;
    found.add((product: p, qty: last?.qty ?? 1));
  }
  return RxMedicines(
    found: found,
    sought: [
      for (final o in orders)
        if (o.status == OrderStatus.placed)
          for (final line in uncovered(o, rx, find))
            if (!rx.misses(line.productId, find))
              if (sold(line.productId) case final p?) (p, o.number),
    ],
    missing: [for (final id in rx.lacks) ?sold(id)],
  );
});

/// What stands on a paper about one medicine: how much in the morning, at noon and at night, and
/// the same in words.
typedef OnPaper = ({Product product, List<double> amounts, String words});

/// What somebody has no reminder for yet: what is `written` on the paper can start with one tap,
/// the `others` are set up one by one.
typedef ToRemind = ({List<OnPaper> written, List<PricedItem> others});

/// What is on a prescription and still without a reminder of the person with the id `who`, which is
/// empty for the account holder.
final toRemindProvider = Provider.autoDispose.family<ToRemind, ({String rxId, String who})>((
  ref,
  key,
) {
  final rx = ref.row(Col.prescriptions, key.rxId), find = ref.watch(findProductProvider);
  if (rx == null) return (written: const [], others: const []);
  // A paper that has expired does not say what to take today.
  final now = ref.watch(clockProvider)(), isOver = rx.expiredOn(now);
  // Checking a paper begins a course, and so does every order on it. What was started since then,
  // or in the two days before, has had its turn: nobody is asked to begin once more because it is
  // finished, or paused.
  final since = [
    rx.reviewedAt ?? rx.createdAt,
    for (final o in ref.watch(ordersProvider))
      if (o.prescriptionId == rx.id && !o.status.isFailed) o.createdAt,
  ].reduce((a, b) => a.isAfter(b) ? a : b).subtract(const Duration(days: 2));
  final taken = [
    for (final r in ref.watch(remindersProvider))
      if (r.patientId == key.who)
        if (r.active && !r.isOverOn(now) || !r.createdAt.isBefore(since))
          if (r.productId case final id?) (id, find(id)),
  ];
  final written = <OnPaper>[], others = <PricedItem>[];
  for (final item in ref.watch(rxMedicinesProvider(key.rxId)).found) {
    final p = item.product, d = isOver ? null : rx.directionsFor(p.id, find);
    // From another maker it is the same medicine, and nobody should take it twice.
    bool isThis((String, Product?) other) =>
        other.$1 == p.id || p.strength.isNotEmpty && (other.$2?.isSameMedicine(p) ?? false);
    if (taken.any(isThis)) continue;
    taken.add((p.id, p));
    if (d == null) {
      others.add(item);
    } else if (d.hasTimes) {
      written.add((product: p, amounts: d.amounts, words: capital(d.words)));
    }
  }
  return (written: written, others: others);
});

/// How many reminders the prescription with this id can start, for the person it is for.
final toStartProvider = Provider.autoDispose.family<int, String>((ref, rxId) {
  final rx = ref.row(Col.prescriptions, rxId);
  if (rx == null) return 0;
  final who = whoIs(ref.watch(meProvider), rx.patientName) ?? '';
  return ref.watch(toRemindProvider((rxId: rxId, who: who))).written.length;
});

/// What can start now that the order with this id has arrived: the prescription, and how many
/// reminders that is. Only the latest order on a prescription asks, not every one before it.
final startsAfterProvider = Provider.autoDispose.family<(Prescription, int)?, String>((ref, id) {
  final order = ref.row(Col.orders, id);
  if (order?.status != OrderStatus.delivered) return null;
  final rx = ref.row(Col.prescriptions, order!.prescriptionId);
  if (rx == null) return null;
  final latest = ref
      .watch(ordersProvider)
      .firstWhere((o) => o.prescriptionId == rx.id && !o.status.isFailed);
  final open = latest.id == id ? ref.watch(toStartProvider(rx.id)) : 0;
  return open == 0 ? null : (rx, open);
});

/// "Start 3 reminders".
String startWords(int reminders) => 'Start ${count(reminders, 'reminder')}';

/// The page that turns what is written on a prescription into reminders.
String startRemindersPath(String rxId) => '${Paths.customerPrescription(rxId)}/reminders';

/// Opens the page that turns what is written on [rx] into reminders.
void openStart(BuildContext context, Prescription rx) =>
    context.push<void>(startRemindersPath(rx.id)).ignore();

/// [words] with a capital letter at the start.
String capital(String words) => words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);

/// Offers to start what is written on a prescription and has no reminder yet.
class StartRow extends StatelessWidget {
  const StartRow(this.rx, this.reminders, {super.key});

  final Prescription rx;
  final int reminders;

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.alarm_add_rounded,
    title: startWords(reminders),
    subtitle: 'As on the prescription for ${givenNameOf(rx.patientName)}.',
    onTap: () => openStart(context, rx),
  );
}
