// What the shopping pages say about the basket, and what the coupons would do for it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/coupon_offers.dart';

/// What the basket bar says. `goods` is what the products cost after a coupon. Delivery is left
/// out, or adding something for ₹20 would make the number jump by ₹65.
typedef Glance = ({
  int units,
  Money goods,

  /// What is missing for free delivery, in whole rupees.
  Money toFree,

  /// How far along that is, 0 to 1.
  double level,

  /// The packs touched last.
  Product? front,
  Product? back,
});

/// What there is to say about an empty basket.
const Glance emptyGlance = (
  units: 0,
  goods: Money.zero,
  toFree: Money.zero,
  level: 0,
  front: null,
  back: null,
);

/// The basket of the signed-in person as the basket bar shows it.
final glanceProvider = Provider<Glance>((ref) {
  final view = ref.watch(cartViewProvider);
  final shop = ref.watch(shopProvider);
  final touched = ref.watch(lastPacksProvider);
  final inside = {for (final l in view.lines) l.product.id: l.product};
  // The basket keeps the order in which things came in, so the last one is the newest.
  final packs = [
    for (final id in {...touched.where(inside.containsKey), ...inside.keys.toList().reversed})
      inside[id]!,
  ];
  final short = view.isEmpty ? shop.freeDeliveryAbove : view.quote.toFreeDelivery;
  return (
    units: view.units,
    goods: view.bill.subtotal - view.bill.couponOff,
    toFree: shop.deliveryFee.isZero ? Money.zero : Money((short.minor + 99) ~/ 100 * 100),
    level: shop.deliveryFee.isZero || short.isZero
        ? 1
        : (1 - short.ratioOf(shop.freeDeliveryAbove)).clamp(0, 1),
    front: packs.firstOrNull,
    back: packs.elementAtOrNull(1),
  );
});

/// Ids of the packs that went into the basket last, newest first.
final lastPacksProvider = NotifierProvider<LastPacks, List<String>>(LastPacks.new);

/// Remembers the four products that were touched last. The bar shows the first two of them that are
/// still in the basket.
final class LastPacks extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  void touch(String id) => state = [id, ...state.where((p) => p != id).take(3)];
}

// ── Coupons ─────────────────────────────────────────────────────────────────

/// A running coupon and what it means for this person and this basket.
typedef Offer = ({
  Coupon coupon,

  /// Why it can never apply, such as a welcome code after the first order.
  String? never,

  /// How much more the basket needs. Zero once it is enough.
  Money short,

  /// What it takes off now. Zero while it takes nothing off.
  Money saves,

  /// The basket is full enough, but it would save nothing, because delivery is free without it.
  bool idle,
});

/// Coupons that are running. Those this person can use now come first, and those they never
/// can come last.
final offersProvider = Provider<List<Offer>>((ref) {
  final now = ref.watch(clockProvider)();
  final subtotal = ref.watch(cartViewProvider.select((v) => v.bill.subtotal));
  final orders = ref.watch(ordersProvider);
  final offers = {for (final o in ref.watch(couponOffersProvider)) o.coupon.id: o};

  Offer look(Coupon c) {
    final history = couponHistory(orders, c), offer = offers[c.id];
    final short = Money.max(c.minOrder - subtotal, Money.zero);
    final saves = offer == null || offer.problem != null
        ? Money.zero
        : Money.max(offer.saves, Money.zero);
    return (
      coupon: c,
      // Asked as if the basket were full enough, so what is left can never be put right.
      never: couponProblem(
        c,
        subtotal: c.minOrder,
        now: now,
        timesUsed: history.uses,
        firstOrder: history.firstOrder,
      ),
      short: short,
      saves: saves,
      idle: subtotal.isPositive && short.isZero && saves.isZero,
    );
  }

  int rank(Offer o) => o.never != null
      ? 1 << 41
      : o.idle
      ? 1 << 40
      : o.short.minor;
  return [for (final c in ref.rows(Col.coupons).where((c) => c.liveOn(now))) look(c)]..sort(
    (a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.coupon.code.compareTo(b.coupon.code),
  );
});
