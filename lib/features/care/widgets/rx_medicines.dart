import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../common/on_paper.dart';
import 'care_row.dart';

/// The medicines of a prescription, each with what the pharmacist said about it. What is in the
/// basket can be changed right here.
class RxMedicineRows extends StatelessWidget {
  const RxMedicineRows(
    this.medicines, {
    super.key,
    required this.directions,
    required this.canOrder,
    required this.wrap,
  });

  final RxMedicines medicines;

  /// What the doctor wrote, by product.
  final Map<String, Directions> directions;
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
        _Found(
          i,
          how: directions[i.product.id]?.words ?? '',
          enabled: canOrder,
          alike: longest,
          key: ValueKey(i.product.id),
        ),
      for (final (p, order) in sought)
        _Other(p, 'Not checked yet, for $order', alike: longest, key: ValueKey(p.id)),
      for (final p in missing)
        _Other(p, 'Not on this prescription', pale: true, alike: longest, key: ValueKey(p.id)),
    ];
    return PanelGroup(children: [for (final (n, row) in rows.indexed) wrap(n, row)]);
  }
}

class _Found extends ConsumerWidget {
  const _Found(
    this.item, {
    super.key,
    required this.how,
    required this.enabled,
    required this.alike,
  });

  final PricedItem item;

  /// When to take it, as it stands on the paper. Empty when nothing is written there.
  final String how;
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
      subtitle: [
        if (how.isNotEmpty) capital(how),
        if (p.schedule.counterOnly)
          'Only handed over in the shop'
        else
          '${packWords(item.qty, p.pack)}, ${p.price} each',
      ].join('\n'),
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
