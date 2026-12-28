// What every coupon would do for the basket, worked out with the sums of the checkout. The offers
// page, the basket and the coupon sheet all read it here, so that they name the same amount.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/cart.dart';
import '../../core/state/reads.dart';

/// What a coupon would do for this basket, or why it cannot be used.
typedef CouponOffer = ({Coupon coupon, Money saves, String? problem});

/// Every coupon there is, the one that saves the most first.
final couponOffersProvider = Provider<List<CouponOffer>>((ref) {
  final view = ref.watch(cartViewProvider);
  final cart = ref.watch(cartProvider);
  final shop = ref.watch(shopProvider);
  final now = ref.watch(clockProvider)();
  final orders = ref.watch(ordersProvider);
  Quote priced(Coupon? coupon) {
    final history = couponHistory(orders, coupon);
    return quote(
      shop: shop,
      items: view.lines,
      now: now,
      slot: cart.slot?.kind ?? SlotKind.express,
      coupon: coupon,
      couponUses: history.uses,
      firstOrder: history.firstOrder,
      points: cart.usePoints ? view.points : 0,
    );
  }

  final without = priced(null).bill.total;
  final offers = [
    for (final coupon in ref.rows(Col.coupons))
      if (priced(coupon) case Quote(:final bill, :final couponProblem))
        (coupon: coupon, saves: without - bill.total, problem: couponProblem),
  ];
  // Then the ones a few more items away, nearest first, and last those that will not work.
  int rank(CouponOffer o) => o.problem == null
      ? o.saves.minor
      : o.coupon.minOrder > view.bill.subtotal
      ? -o.coupon.minOrder.minor
      : -1 << 40;
  return offers..sort((a, b) => rank(b).compareTo(rank(a)));
});

/// The coupon worth using on this basket. Null when none would save anything.
final bestCouponProvider = Provider<CouponOffer?>(
  (ref) => ref
      .watch(couponOffersProvider)
      .where((o) => o.problem == null && o.saves.isPositive)
      .firstOrNull,
);
