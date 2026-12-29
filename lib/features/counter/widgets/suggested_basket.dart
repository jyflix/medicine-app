import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/pickers.dart';
import '../../staff/cautions.dart';
import 'directions_sheet.dart';
import 'folding_group.dart';
import 'rx_medicines.dart';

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
      title: 'Add items',
      confirm: 'Add to basket',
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
        SectionTitle(
          'Suggested basket',
          action: basket.isEmpty ? null : 'Add',
          icon: Icons.add_rounded,
          onAction: () => _pick(context).ignore(),
        ),
        Unfold(
          child: cautions.isEmpty
              ? null
              : Padding(
                  key: const ValueKey('cautions'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: CautionList(cautions: cautions),
                ),
        ),
        const SizedBox(height: Gap.m),
        basket.isEmpty
            ? _Empty(onAdd: () => _pick(context).ignore())
            : FoldingGroup(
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
                ],
              ),
      ],
    );
  }
}

/// Nothing is suggested yet. The customer can order what is in there with one tap.
class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Row(
      children: [
        const Spot(SpotKind.basket, size: 64),
        const SizedBox(width: 14),
        Expanded(child: Text('Ready to order in one tap', style: context.text.bodyMedium)),
        const SizedBox(width: Gap.m),
        CapsuleButton(
          label: 'Add',
          icon: Icons.add_rounded,
          small: true,
          expand: false,
          tone: ButtonTone.soft,
          celebrate: false,
          onPressed: onAdd,
        ),
      ],
    ),
  );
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Gap.l),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        MedicineFace(
          art: MedicineArt.product(product, size: 50, onWell: true),
          name: product.name,
          pack: product.pack,
          marks: [
            if (left <= 0)
              const Tag('Out of stock', tone: Tone.bad)
            else if (left < qty)
              Tag('Only $left left', tone: Tone.warn),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text('${product.price * qty}', style: numberStyle(18, color: context.pal.ink)),
            ),
            const SizedBox(width: Gap.m),
            QuantityStepper(
              small: true,
              name: product.name,
              value: qty,
              max: product.roomBeside(others),
              onChanged: onChanged,
              onFull: () => Toast.show(context, product.limitBeside(others)),
            ),
          ],
        ),
        DirectionsLine(product.name, how, onChanged: onTold),
      ],
    ),
  );
}
