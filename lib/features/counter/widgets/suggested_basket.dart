import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/pickers.dart';
import '../../staff/cautions.dart';
import '../../staff/large_text.dart';
import 'directions_sheet.dart';
import 'folding_group.dart';

/// The medicines on a prescription, put together by the pharmacist so that the customer can
/// order them in one tap. Points out what is worth a second look.
class SuggestedBasket extends ConsumerWidget {
  const SuggestedBasket({
    super.key,
    required this.items,
    required this.onChanged,
    required this.howTo,
    required this.onTold,
    this.family = const [],
    this.patient = '',
  });

  final List<CartItem> items;
  final ValueChanged<List<CartItem>> onChanged;

  /// How a product is taken, and what to do when that was written down.
  final Directions? Function(String productId) howTo;
  final void Function(String productId, Directions how) onTold;

  /// Whose allergies count.
  final List<Patient> family;

  /// The name on the prescription.
  final String patient;

  Future<void> _pick(BuildContext context) async {
    final picked = await pickProducts(
      context,
      start: items,
      title: 'What is on the paper?',
      confirm: 'Put in the basket',
    );
    if (picked != null) onChanged(picked);
  }

  void _set(String productId, int qty) => onChanged([
    for (final i in items)
      if (i.productId != productId) i else if (qty > 0) CartItem(productId: productId, qty: qty),
  ]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final basket = <PricedItem>[
      for (final i in items)
        if (ref.row(Col.products, i.productId) case final product?) (product: product, qty: i.qty),
    ];
    final cautions = cautionsFor(
      [for (final i in basket) i.product],
      family: family,
      patient: patient,
      catalogue: ref.watch(productsProvider),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Unfold(
          child: cautions.isEmpty
              ? null
              : Padding(
                  key: const ValueKey('cautions'),
                  padding: const EdgeInsets.only(bottom: Gap.m),
                  child: CautionList(cautions: cautions),
                ),
        ),
        FoldingGroup(
          rows: [
            for (final (:product, :qty) in basket)
              _Suggested(
                product,
                qty,
                key: ValueKey(product.id),
                left: product.stockOn(now),
                others: [
                  for (final i in basket)
                    if (i.product.id != product.id) i,
                ],
                onChanged: (to) => _set(product.id, to),
                how: howTo(product.id),
                onTold: (how) => onTold(product.id, how),
              ),
            PanelRow(
              key: const ValueKey('add'),
              icon: Icons.add_rounded,
              title: basket.isEmpty ? 'Add the medicines' : 'Add another one',
              subtitle: basket.isEmpty ? 'The customer can then order them in one tap' : null,
              onTap: () => _pick(context).ignore(),
            ),
          ],
        ),
      ],
    );
  }
}

class _Suggested extends StatelessWidget {
  const _Suggested(
    this.product,
    this.qty, {
    super.key,
    required this.left,
    required this.others,
    required this.onChanged,
    required this.how,
    required this.onTold,
  });

  final Product product;
  final int qty, left;
  final List<PricedItem> others;
  final ValueChanged<int> onChanged;
  final Directions? how;
  final ValueChanged<Directions> onTold;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      PanelRow(
        leading: MedicineArt.product(product, size: 48),
        title: product.name,
        subtitle: [
          product.pack,
          if (left <= 0)
            'Out of stock'
          else if (left < qty)
            'Only $left left'
          else
            '${product.price * qty}',
        ].join('\n'),
        trailing: QuantityStepper(
          small: true,
          name: product.name,
          value: qty,
          max: product.roomBeside(others),
          onChanged: onChanged,
          onFull: () => Toast.show(context, product.limitBeside(others)),
        ),
      ),
      Padding(
        // Below the name, not below the picture.
        padding: EdgeInsets.fromLTRB(isLargeText(context) ? 18 : 80, 0, 18, 6),
        child: DirectionsLine(product.name, how, onChanged: onTold),
      ),
    ],
  );
}
