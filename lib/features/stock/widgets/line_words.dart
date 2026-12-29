import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import 'product_name.dart';

/// How a product stands on a bill: its name over the whole width, below it what that costs, and
/// [end] on the right. The open bill and the paper that folds up both look like this.
class LineWords extends StatelessWidget {
  const LineWords(this.product, {super.key, required this.qty, required this.picture, this.end});

  final Product product;
  final int qty;

  /// The pack, [pictureSize] wide.
  final Widget picture;

  /// Where the count is changed.
  final Widget? end;

  static const pictureSize = 48.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // On the narrowest phones the name needs the place of the picture.
        if (MediaQuery.sizeOf(context).width >= 350) ...[picture, const SizedBox(width: 14)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProductName(product, maxLines: 2),
              const SizedBox(height: 2),
              ConstrainedBox(
                // As high as the count beside it, also where there is none.
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                RollingMoney(
                                  value: product.price * qty,
                                  style: numberStyle(18, color: pal.ink),
                                ),
                                if (product.needsRx) ...[
                                  const SizedBox(width: Gap.s),
                                  _RxSign(product.schedule),
                                ],
                              ],
                            ),
                          ),
                          Unfold(
                            alignment: Alignment.topLeft,
                            child: qty > 1
                                ? Text(
                                    '${product.price} each',
                                    key: const ValueKey('each'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodySmall,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                    if (end != null) ...[const SizedBox(width: Gap.m), end!],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// That it takes a prescription, or the list for which the register wants to know more.
class _RxSign extends StatelessWidget {
  const _RxSign(this.schedule);

  final Schedule schedule;

  @override
  Widget build(BuildContext context) => schedule.namesDoctor
      ? Semantics(
          label: schedule.label,
          excludeSemantics: true,
          child: Tag(schedule.name.toUpperCase(), tone: Tone.warn),
        )
      : const RxBadge();
}
