import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/sales_figures.dart';

/// Two halves of the business as the two halves of a capsule, each as long as what it
/// brings in.
class SplitCapsule extends StatelessWidget {
  const SplitCapsule({super.key, required this.left, required this.right});

  final ({String label, Sales sales}) left, right;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final all = left.sales.total + right.sales.total;
    final share = all.isZero ? 0.5 : left.sales.total.minor / all.minor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: TweenAnimationBuilder(
            tween: Tween(begin: 0.5, end: share),
            duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
            curve: Motion.out,
            builder: (context, share, _) => ClipRRect(
              borderRadius: BorderRadius.circular(100),
              child: SizedBox(
                height: 34,
                child: LayoutBuilder(
                  builder: (context, box) => Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: box.maxWidth * share, color: pal.primary),
                      Expanded(child: ColoredBox(color: pal.accent)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Gap.m),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _words(context, left, share, pal.primary)),
            const SizedBox(width: Gap.m),
            Expanded(child: _words(context, right, 1 - share, pal.accent)),
          ],
        ),
      ],
    );
  }

  Widget _words(
    BuildContext context,
    ({String label, Sales sales}) half,
    double share,
    Color color,
  ) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
              child: const SizedBox(width: 16, height: 9),
            ),
            const SizedBox(width: 8),
            Flexible(child: Text(half.label, style: context.text.bodySmall)),
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: RollingMoney(
            value: half.sales.total,
            style: numberStyle(20, color: context.pal.ink),
          ),
        ),
        Text(
          '${ChartFormat.percent(share)}, ${count(half.sales.orders, 'order')}',
          style: context.text.bodySmall,
        ),
      ],
    ),
  );
}

/// Parts of a whole under each other, for when the order matters more than the shape: how
/// people paid, the most used way on top.
class ShareBars extends StatelessWidget {
  const ShareBars(this.parts, {super.key});

  final List<({IconData icon, String label, Money amount})> parts;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final all = math.max(1, Money.sum(parts.map((p) => p.amount)).minor);
    return Column(
      spacing: 14,
      children: [
        for (final (:icon, :label, :amount) in parts)
          MergeSemantics(
            key: ValueKey(label),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 20, color: pal.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: label,
                          children: [
                            TextSpan(
                              text: '  ${ChartFormat.percent(amount.minor / all)}',
                              style: context.text.bodySmall,
                            ),
                          ],
                        ),
                        style: context.text.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 10),
                    RollingMoney(
                      value: amount,
                      style: numberStyle(15, color: pal.ink),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ExcludeSemantics(
                  child: TweenAnimationBuilder(
                    tween: Tween(begin: 0.0, end: amount.minor / all),
                    duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
                    curve: Motion.out,
                    builder: (context, share, _) => DecoratedBox(
                      decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.sunken),
                      child: SizedBox(
                        height: 12,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(
                            // A capsule cannot get shorter than it is high.
                            widthFactor: math.max(share, 0.04),
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: const StadiumBorder(),
                                color: pal.primary,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
