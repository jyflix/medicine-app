import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../common/on_paper.dart';
import 'care_row.dart';
import 'pack_row.dart';

/// The medicines of a prescription, each with what the doctor and the pharmacist said about it.
/// What is in the basket can be changed right here.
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
    final rows = [
      for (final i in found)
        _Found(
          i,
          how: directions[i.product.id]?.words ?? '',
          canOrder: canOrder,
          key: ValueKey(i.product.id),
        ),
      for (final (p, order) in sought) _Other(p, 'Under review for $order', key: ValueKey(p.id)),
      for (final p in missing)
        _Other(p, 'Not on this prescription', pale: true, key: ValueKey(p.id)),
    ];
    return PanelGroup(children: [for (final (n, row) in rows.indexed) wrap(n, row)]);
  }
}

class _Found extends ConsumerWidget {
  const _Found(this.item, {super.key, required this.how, required this.canOrder});

  final PricedItem item;

  /// When to take it, as it stands on the paper. Empty when nothing is written there.
  final String how;
  final bool canOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = item.product, cart = ref.read(cartProvider.notifier);
    final qty = ref.watch(cartProvider.select((c) => c.items[p.id] ?? 0));
    final onlyThere = p.schedule.counterOnly, inBasket = canOrder && qty > 0;
    return PackRow(
      product: p,
      // The stepper says how many.
      pack: onlyThere
          ? 'Only at the shop'
          : inBasket
          ? p.pack
          : packWords(item.qty, p.pack),
      price: canOrder && !onlyThere ? p.price * (inBasket ? qty : item.qty) : null,
      directions: capital(how),
      onTap: () => context.push<void>(Paths.product(p.id)).ignore(),
      stepper: !inBasket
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
  const _Other(this.product, this.words, {super.key, this.pale = false});

  final Product product;
  final String words;
  final bool pale;

  @override
  Widget build(BuildContext context) => CareRow(
    picture: Opacity(opacity: pale ? 0.45 : 1, child: MedicineArt.product(product, size: 52)),
    title: product.name,
    under: [Text(words, style: context.text.bodySmall)],
    onTap: () => context.push<void>(Paths.product(product.id)).ignore(),
  );
}
