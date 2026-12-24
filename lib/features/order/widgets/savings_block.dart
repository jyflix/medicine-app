import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import 'basket_facts.dart';
import 'coupon_sheet.dart';
import 'layout.dart';

/// Ways to pay less: a coupon and points.
class SavingsBlock extends ConsumerWidget {
  const SavingsBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(cartViewProvider);
    final usePoints = ref.watch(cartProvider.select((c) => c.usePoints));
    final points = pointsToUse(view);
    final worth = ref.watch(shopProvider.select((s) => s.pointValue)) * points;
    return PanelGroup(
      children: [
        const _CouponRow(),
        if (points > 0)
          SwitchRow(
            icon: Icons.stars_rounded,
            title: 'Use ${count(points, 'point')}',
            subtitle: points < view.points
                ? '$worth off. You have ${view.points} points.'
                : '$worth off this order',
            value: usePoints,
            onChanged: (on) =>
                ref.read(cartProvider.notifier).change((c) => c.copyWith(usePoints: on)),
          ),
      ],
    );
  }
}

class _CouponRow extends ConsumerWidget {
  const _CouponRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.watch(cartProvider.select((c) => c.couponCode));
    final (:problem, :saves, :known) = ref.watch(
      cartViewProvider.select(
        (v) => (problem: v.quote.couponProblem, saves: v.bill.couponOff, known: v.coupon != null),
      ),
    );
    final best = ref.watch(bestCouponProvider);
    void open() => showCoupons(context).ignore();
    final Widget row;
    if (code != null) {
      final good = known && problem == null;
      row = PanelRow(
        key: ValueKey('$code $good'),
        icon: good ? Icons.check_rounded : Icons.local_offer_rounded,
        title: good ? '$code applied' : '$code is waiting',
        subtitle: !known
            ? 'This code is not running any more.'
            : problem ?? (saves.isPositive ? 'You save $saves' : 'Delivery is free'),
        onTap: open,
        trailing: RoundButton(
          icon: Icons.close_rounded,
          label: 'Remove coupon',
          onTap: () =>
              ref.read(cartProvider.notifier).change((c) => c.copyWith(couponCode: () => null)),
        ),
      );
    } else if (best != null) {
      row = PanelRow(
        key: ValueKey(best.coupon.id),
        icon: Icons.local_offer_rounded,
        title: 'Save ${best.saves}',
        subtitle: 'With ${best.coupon.code}',
        onTap: open,
        // Beside very large words there is no room for it. Then the sheet has it.
        trailing: isRoomy(context)
            ? CapsuleButton(
                label: 'Apply',
                tone: ButtonTone.soft,
                small: true,
                expand: false,
                onPressed: () => applyCoupon(ref, best.coupon),
              )
            : null,
      );
    } else {
      row = PanelRow(
        key: const ValueKey('none'),
        icon: Icons.local_offer_rounded,
        title: 'Coupons',
        subtitle: 'See what is on offer',
        onTap: open,
      );
    }
    return Swap(child: row);
  }
}
