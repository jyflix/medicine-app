import 'enums.dart';
import 'models/catalog.dart';
import 'models/orders.dart';
import 'models/shop.dart';
import 'money.dart';

typedef PricedItem = ({Product product, int qty});

/// At most this much of the basket can be paid with points.
const maxPointsPercent = 20;
const maxPointsShare = maxPointsPercent / 100;

/// A worked-out bill plus the hints the cart shows around it.
final class Quote {
  const Quote({
    required this.bill,
    required this.toFreeDelivery,
    required this.pointsEarned,
    required this.maxPoints,
    this.couponProblem,
  });

  final Bill bill;

  /// How much more to add for free delivery. Zero once reached.
  final Money toFreeDelivery;

  /// Points the customer gets when this is delivered.
  final int pointsEarned;

  /// Most points that could be used on this basket.
  final int maxPoints;

  /// Why the chosen coupon does not apply, in words for the customer.
  final String? couponProblem;
}

/// Why [coupon] cannot be used, or null when it can.
String? couponProblem(
  Coupon coupon, {
  required Money subtotal,
  required DateTime now,
  required int timesUsed,
  required bool firstOrder,

  /// The basket already ships free, so a free delivery code would be used up for nothing.
  bool shipsFree = false,
}) {
  if (!coupon.active || now.isBefore(coupon.startsAt)) return 'This code is not active.';
  if (!now.isBefore(coupon.endsAt)) return 'This code has expired.';
  if (coupon.firstOrderOnly && !firstOrder) return 'This code is for your first order only.';
  if (coupon.perUser > 0 && timesUsed >= coupon.perUser) return 'You have already used this code.';
  if (subtotal < coupon.minOrder) {
    return 'Add ${coupon.minOrder - subtotal} more to use this code.';
  }
  if (coupon.kind == CouponKind.freeDelivery && shipsFree) {
    return 'Delivery is already free. Keep this code for another order.';
  }
  return null;
}

/// What a customer's own [orders] mean for [coupon]. Cancelled ones do not count, and neither
/// do uses of an earlier coupon that had the same code.
({int uses, bool firstOrder}) couponHistory(Iterable<Order> orders, Coupon? coupon) {
  final kept = orders.where((o) => !o.status.isFailed);
  final uses = coupon == null
      ? const <Order>[]
      : kept.where(
          (o) => o.bill.couponCode == coupon.code && !o.createdAt.isBefore(coupon.startsAt),
        );
  return (uses: uses.length, firstOrder: kept.isEmpty);
}

/// Whole paise, half rounded up. Going through a fraction would lose some of the halves.
Money percentOf(Money amount, int percent) => Money((amount.minor * percent + 50) ~/ 100);

/// What [coupon] takes off goods worth [subtotal]: never more than they cost.
Money couponDiscount(Coupon coupon, Money subtotal) {
  var off = switch (coupon.kind) {
    CouponKind.percent => percentOf(subtotal, coupon.value),
    CouponKind.flat => Money(coupon.value),
    CouponKind.freeDelivery => Money.zero,
  };
  if (coupon.kind == CouponKind.percent) off = Money.min(off, coupon.maxOff ?? off);
  return off.clamp(Money.zero, subtotal);
}

/// Points for buying [goods], given for each full 100.
int pointsFor(Money goods, ShopSettings shop) => goods.minor ~/ 10000 * shop.pointsPer100;

/// Works out what a basket costs.
///
/// The cart uses it for live totals and the engine uses it again when the order is
/// placed, from its own prices, so what the customer sees is what they are charged.
Quote quote({
  required ShopSettings shop,
  required List<PricedItem> items,
  required DateTime now,
  SlotKind slot = SlotKind.express,
  Coupon? coupon,
  int couponUses = 0,
  bool firstOrder = false,

  /// Points to redeem. More than allowed is trimmed, not refused.
  int points = 0,

  /// Wallet balance to spend. Zero when the customer is not using it.
  Money wallet = Money.zero,
  Money tip = Money.zero,
}) {
  final empty = items.isEmpty;
  final mrpTotal = Money.sum(items.map((i) => i.product.mrp * i.qty));
  final subtotal = Money.sum(items.map((i) => i.product.price * i.qty));

  final problem = coupon == null
      ? null
      : couponProblem(
          coupon,
          subtotal: subtotal,
          now: now,
          timesUsed: couponUses,
          firstOrder: firstOrder,
          shipsFree: subtotal >= shop.freeDeliveryAbove || shop.deliveryFee.isZero,
        );
  final applied = problem == null ? coupon : null;
  final couponOff = applied == null ? Money.zero : couponDiscount(applied, subtotal);
  final afterCoupon = subtotal - couponOff;

  final worth = shop.pointValue.minor;
  final maxPoints = worth <= 0 ? 0 : afterCoupon.minor * maxPointsPercent ~/ (100 * worth);
  final pointsUsed = points.clamp(0, maxPoints);
  final pointsOff = shop.pointValue * pointsUsed;

  final shipsFree =
      empty ||
      shop.deliveryFee.isZero ||
      afterCoupon >= shop.freeDeliveryAbove ||
      applied?.kind == CouponKind.freeDelivery;
  final deliveryFee = shipsFree ? Money.zero : shop.deliveryFee;
  final expressFee = empty || slot != SlotKind.express ? Money.zero : shop.expressFee;
  final handlingFee = empty ? Money.zero : shop.handlingFee;
  final forRider = empty ? Money.zero : Money.max(tip, Money.zero);
  final goods = afterCoupon - pointsOff;
  final total = goods + deliveryFee + expressFee + handlingFee + forRider;
  final walletUsed = Money.min(wallet, total).clamp(Money.zero, total);

  return Quote(
    couponProblem: problem,
    toFreeDelivery: shipsFree ? Money.zero : shop.freeDeliveryAbove - afterCoupon,
    pointsEarned: pointsFor(goods, shop),
    maxPoints: maxPoints,
    bill: Bill(
      mrpTotal: mrpTotal,
      subtotal: subtotal,
      couponCode: applied?.code,
      couponPercent: applied?.kind == CouponKind.percent ? applied!.value : 0,
      couponOff: couponOff,
      pointsUsed: pointsUsed,
      pointsOff: pointsOff,
      deliveryFee: deliveryFee,
      expressFee: expressFee,
      handlingFee: handlingFee,
      tip: forRider,
      total: total,
      walletUsed: walletUsed,
      gstIncluded: gstInside([
        for (final i in items) (total: i.product.price * i.qty, percent: i.product.gstPercent),
      ], off: couponOff + pointsOff),
    ),
  );
}

/// GST contained in tax-inclusive [lines] after a discount spread across them.
Money gstInside(Iterable<({Money total, int percent})> lines, {Money off = Money.zero}) {
  final gross = lines.fold(0, (t, l) => t + l.total.minor);
  if (gross <= 0) return Money.zero;
  final paid = (gross - off.minor).clamp(0, gross).toDouble();
  final gst = lines.fold(
    0.0,
    (t, l) => t + paid * l.total.minor * l.percent / (gross * (100.0 + l.percent)),
  );
  return Money(gst.round());
}
