import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/one_line.dart';
import 'care_row.dart';
import 'letters.dart';

/// A medicine as it goes into a basket: its name and what it costs in the first line, below that
/// how to take it, and at last the pack with a stepper beside it.
class PackRow extends StatelessWidget {
  const PackRow({
    super.key,
    required this.product,
    required this.pack,
    this.price,
    this.directions = '',
    this.stepper,
    required this.onTap,
  });

  final Product product;

  /// "Strip of 15 tablets", or why there is none.
  final String pack;

  /// For all of it. Null when it cannot be ordered.
  final Money? price;

  /// As the doctor wrote them. Empty when nothing is written there.
  final String directions;
  final Widget? stepper;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, large = context.largeLetters;
    final picture = MedicineArt.product(product, size: 52);
    final facts = OneLine(pack, style: context.text.bodySmall!, least: 0.84);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: Gap.m,
          children: [
            Expanded(child: OneLine(product.name, style: context.text.titleMedium!)),
            if (price case final price?)
              Text(
                '$price',
                style: numberStyle(15, weight: FontWeight.w600, color: pal.ink),
              ),
          ],
        ),
        if (directions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: InParts(directions, style: context.text.bodySmall!.copyWith(color: pal.ink)),
          ),
        if (large) ...[
          facts,
          if (stepper case final stepper?) Align(alignment: Alignment.centerLeft, child: stepper),
        ] else
          Row(
            spacing: Gap.m,
            children: [
              Expanded(child: facts),
              ?stepper,
            ],
          ),
      ],
    );
    return Pressable(
      onTap: onTap,
      depth: 0.985,
      child: Padding(
        // The stepper is easier to hit than it looks, and brings some room below it.
        padding: EdgeInsets.fromLTRB(
          CareRow.side,
          14,
          CareRow.side,
          stepper == null || large ? 14 : 8,
        ),
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gap.s,
                children: [
                  Align(alignment: Alignment.centerLeft, child: picture),
                  words,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  picture,
                  Expanded(child: words),
                ],
              ),
      ),
    );
  }
}
