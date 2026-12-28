import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/state/reads.dart';
import '../../staff/coupon_words.dart';

// What the coupon pages read out of the records: which coupons run, how often they are used and
// how many banners lead to them.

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

/// "4 running", "2 running, 1 to come", "None running".
String couponFact(Iterable<Coupon> all, DateTime now) {
  final live = all.where((c) => c.liveOn(now)).length;
  final coming = all.where((c) => c.active && c.stageOn(now) == CouponStage.scheduled).length;
  return [
    if (all.isEmpty) 'None yet' else live == 0 ? 'None running' : '$live running',
    if (coming > 0) '$coming to come',
  ].join(', ');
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

/// "Used 214 times, 12 this week".
String usedWords(int used, int lately) => used == 0
    ? 'Not used yet'
    : 'Used ${timesWord(used)}${lately > 0 ? ', $lately this week' : ''}';

/// Banners that lead to this coupon and are switched on.
int bannersFor(Coupon c, Iterable<Promo> promos) => promos
    .where((p) => p.active && p.target.toLowerCase() == 'coupon:${c.code}'.toLowerCase())
    .length;

/// "1 banner leads here".
String bannerWords(int n) => '${count(n, 'banner')} ${n == 1 ? 'leads' : 'lead'} here';
