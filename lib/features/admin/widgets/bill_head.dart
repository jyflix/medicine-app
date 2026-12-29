import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// The top of a bill with the name of the shop, its address and its numbers. What is not known
/// yet is a blank, so that everybody sees what is missing.
class BillHead extends StatelessWidget {
  const BillHead(this.shop, {super.key, this.color});

  final ShopSettings shop;

  /// Of the paper. Null is the one for a bill inside a card.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final lines = [
      (shop.addressLine, 'No address yet', 0.8),
      (phoneLabel(shop.phone), 'No phone number yet', 0.5),
      (shop.licenceNo.isEmpty ? '' : 'Licence ${shop.licenceNo}', 'No licence number yet', 0.6),
      if (shop.gstin.isNotEmpty) ('GSTIN ${shop.gstin}', '', 0.6),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(color: color ?? pal.sunken, borderRadius: Corner.medium),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(shop.name, style: context.text.titleMedium),
              for (final (words, missing, share) in lines)
                if (words.isEmpty)
                  Semantics(
                    label: missing,
                    child: FractionallySizedBox(
                      widthFactor: share,
                      child: Container(
                        height: 10,
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        decoration: ShapeDecoration(color: pal.track, shape: const StadiumBorder()),
                      ),
                    ),
                  )
                else
                  Text(words, style: context.text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
