import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

/// What the shop paid for a pack, and below it what the selling price leaves of it. Nobody has to
/// fill it in.
class CostField extends StatelessWidget {
  const CostField({
    super.key,
    required this.cost,
    required this.price,
    required this.gstPercent,
    required this.onChanged,
    this.onNext,
    this.focusNode,
    this.autofocus = false,
  });

  /// Null while nobody has typed it.
  final Money? cost;

  /// What a pack sells for, with the tax in it. Zero while a new product has no price yet.
  final Money price;
  final int gstPercent;
  final ValueChanged<Money?> onChanged;

  /// Where the keyboard leads from here. Without it the keyboard closes.
  final VoidCallback? onNext;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      MoneyField(
        // The longer words would lose their end in the largest letters.
        label: context.roomy ? 'Bought for, per pack' : 'Cost per pack',
        helper: "Without GST, as on the wholesaler's bill",
        value: cost,
        autofocus: autofocus,
        focusNode: focusNode,
        textInputAction: onNext == null ? TextInputAction.done : TextInputAction.next,
        onChanged: onChanged,
        onSubmitted: onNext == null ? null : (_) => onNext!(),
      ),
      Unfold(
        child: cost == null || price.isZero
            ? null
            : Padding(
                key: const ValueKey('left'),
                padding: const EdgeInsets.only(top: Gap.s),
                child: LeftLine(price: price, cost: cost!, gstPercent: gstPercent),
              ),
      ),
    ],
  );
}

/// "Leaves ₹22 a pack, 22%", in amber when it sells for less than it cost.
class LeftLine extends StatelessWidget {
  const LeftLine({super.key, required this.price, required this.cost, required this.gstPercent});

  final Money price;
  final Money cost;
  final int gstPercent;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final loses = leftOf(price, cost: cost, gstPercent: gstPercent).isNegative;
    return Row(
      children: [
        Icon(
          loses ? Icons.trending_down_rounded : Icons.trending_up_rounded,
          size: 20,
          color: loses ? pal.warn : pal.good,
        ),
        const SizedBox(width: Gap.s),
        Expanded(
          child: Text(
            leftWords(price, cost: cost, gstPercent: gstPercent),
            style: context.text.titleSmall!.copyWith(color: loses ? pal.warn : pal.ink),
          ),
        ),
      ],
    );
  }
}
