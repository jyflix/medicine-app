import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../../common/coupon_offers.dart';
import 'basket_facts.dart';
import 'coupon_sheet.dart';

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

/// Puts the best coupon on the basket, and another one when that saves more. Whoever chooses one
/// or takes one off has decided for themselves, and nothing goes on by itself any more.
class BestCoupon extends ConsumerStatefulWidget {
  const BestCoupon({super.key, this.after = Duration.zero, required this.child});

  /// How long the page stays as it is first, so that people see what it takes off.
  final Duration after;
  final Widget child;

  @override
  ConsumerState<BestCoupon> createState() => _BestCouponState();
}

class _BestCouponState extends ConsumerState<BestCoupon> {
  late Timer _wait;

  @override
  void initState() {
    super.initState();
    _wait = Timer(widget.after, _putOn);
  }

  @override
  void dispose() {
    _wait.cancel();
    super.dispose();
  }

  void _putOn() {
    final Cart(:ownCoupon, :couponCode, :isEmpty) = ref.read(cartProvider);
    if (ownCoupon || isEmpty) return;
    final best = ref.read(bestCouponProvider)?.coupon.code;
    if (best == couponCode) return;
    ref
        .read(cartProvider.notifier)
        .change((c) => c.copyWith(couponCode: () => best, ownCoupon: false));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(bestCouponProvider.select((best) => best?.coupon.code), (_, _) {
      // Not right here: the basket is still being worked out when this is heard.
      if (!_wait.isActive) _wait = Timer(Duration.zero, _putOn);
    });
    return widget.child;
  }
}

class _CouponRow extends ConsumerWidget {
  const _CouponRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.watch(cartProvider.select((c) => c.couponCode));
    final (:problem, :known) = ref.watch(
      cartViewProvider.select((v) => (problem: v.quote.couponProblem, known: v.coupon != null)),
    );
    final best = ref.watch(bestCouponProvider);
    void open() => showCoupons(context).ignore();
    final Widget row;
    if (code != null) {
      final good = known && problem == null;
      // What the order costs less in the end. The amount that comes off the goods can be more:
      // whoever falls below the limit for free delivery with it pays for that.
      final saves = ref
          .watch(couponOffersProvider)
          .where((o) => o.coupon.code == code.toUpperCase())
          .firstOrNull
          ?.saves;
      row = PanelRow(
        key: ValueKey('$code $good'),
        icon: good ? Icons.check_rounded : Icons.local_offer_rounded,
        title: good ? '$code applied' : '$code is waiting',
        subtitle: !known
            ? 'This code is not running any more.'
            : problem ??
                  (saves != null && saves.isPositive
                      ? 'You save $saves'
                      : 'It changes nothing this time'),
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
        trailing: context.roomy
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
