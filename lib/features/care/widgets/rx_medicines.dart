import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import 'care_row.dart';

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

/// The medicines of a prescription, each with what the pharmacist said about it. What is in the
/// basket can be changed right here.
class RxMedicineRows extends StatelessWidget {
  const RxMedicineRows(this.medicines, {super.key, required this.canOrder, required this.wrap});

  final RxMedicines medicines;
  final bool canOrder;

  /// Puts something around a row by its place, for the moment when they come in.
  final Widget Function(int index, Widget row) wrap;

  @override
  Widget build(BuildContext context) {
    final RxMedicines(:found, :sought, :missing) = medicines;
    final longest = CareRow.longestWord([
      for (final i in found) i.product.name,
      for (final (p, _) in sought) p.name,
      for (final p in missing) p.name,
    ]);
    final rows = [
      for (final i in found)
        _Found(i, enabled: canOrder, alike: longest, key: ValueKey(i.product.id)),
      for (final (p, order) in sought)
        _Other(p, 'Not checked yet, for $order', alike: longest, key: ValueKey(p.id)),
      for (final p in missing)
        _Other(p, 'Not on this prescription', pale: true, alike: longest, key: ValueKey(p.id)),
    ];
    return PanelGroup(children: [for (final (n, row) in rows.indexed) wrap(n, row)]);
  }
}

class _Found extends ConsumerWidget {
  const _Found(this.item, {super.key, required this.enabled, required this.alike});

  final PricedItem item;
  final bool enabled;
  final String alike;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = item.product, cart = ref.read(cartProvider.notifier);
    final qty = ref.watch(cartProvider.select((c) => c.items[p.id] ?? 0));
    return CareRow(
      picture: MedicineArt.product(p, size: 48),
      alike: alike,
      title: p.name,
      subtitle: p.schedule.counterOnly
          ? 'Only handed over in the shop'
          : '${item.qty} × ${p.pack}\n${p.price} each',
      onTap: () => context.push<void>(Paths.product(p.id)).ignore(),
      room: 104,
      control: !enabled || qty == 0
          ? null
          : QuantityStepper(
              small: true,
              name: p.name,
              value: qty,
              max: cart.mostOf(p),
              onChanged: (qty) => cart.setQty(p, qty),
              onFull: () => Toast.show(context, cart.whyNoMore(p), tone: Tone.warn),
            ),
    );
  }
}

/// A medicine that nobody has found on the paper, or that is not there.
class _Other extends StatelessWidget {
  const _Other(this.product, this.words, {super.key, this.pale = false, required this.alike});

  final Product product;
  final String words, alike;
  final bool pale;

  @override
  Widget build(BuildContext context) => CareRow(
    picture: Opacity(opacity: pale ? 0.45 : 1, child: MedicineArt.product(product, size: 48)),
    alike: alike,
    title: product.name,
    subtitle: words,
    onTap: () => context.push<void>(Paths.product(product.id)).ignore(),
  );
}
