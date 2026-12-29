import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/state/reads.dart';
import '../../staff/coupon_words.dart' show CouponStage, CouponWords;

// What the coupon pages read out of the records: which coupons run, how often they were used lately
// and how many banners lead to them.

/// Coupons by where they are in their life. What ends or starts soonest comes first, and of
/// those that are over, the latest.
Map<CouponStage, List<Coupon>> couponsByStage(Iterable<Coupon> all, DateTime now) {
  final stages = {for (final stage in CouponStage.values) stage: <Coupon>[]};
  for (final c in all) {
    stages[c.stageOn(now)]!.add(c);
  }
  stages[CouponStage.running]!.sort((a, b) => a.endsAt.compareTo(b.endsAt));
  stages[CouponStage.scheduled]!.sort((a, b) => a.startsAt.compareTo(b.startsAt));
  stages[CouponStage.ended]!.sort((a, b) => b.endsAt.compareTo(a.endsAt));
  return stages;
}

/// How often each coupon was used in the last seven days, by its id. Cancelled orders do not
/// count.
final couponUsesProvider = Provider.autoDispose<Map<String, int>>((ref) {
  final now = ref.watch(clockProvider)();
  final since = DateTime(now.year, now.month, now.day - 6);
  final uses = <String, int>{};
  for (final o in ref.watch(ordersProvider)) {
    final id = o.bill.couponId;
    if (id == null || o.status.isFailed || o.createdAt.isBefore(since)) continue;
    uses.update(id, (n) => n + 1, ifAbsent: () => 1);
  }
  return uses;
});

/// Banners that lead to this coupon and are switched on.
int bannersFor(Coupon c, Iterable<Promo> promos) => promos
    .where((p) => p.active && p.target.toLowerCase() == 'coupon:${c.code}'.toLowerCase())
    .length;
