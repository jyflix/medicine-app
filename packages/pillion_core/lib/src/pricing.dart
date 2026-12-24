import 'enums.dart';
import 'models/catalog.dart';
import 'models/orders.dart';
import 'models/shop.dart';
import 'money.dart';

typedef PricedItem = ({Product product, int qty});

/// At most this share of the basket can be paid with points.
const maxPointsShare = 0.2;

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
}) {
  if (!coupon.active || now.isBefore(coupon.startsAt)) return 'This code is not active.';
  if (!now.isBefore(coupon.endsAt)) return 'This code has expired.';
  if (coupon.firstOrderOnly && !firstOrder) return 'This code is for your first order only.';
  if (coupon.perUser > 0 && timesUsed >= coupon.perUser) return 'You have already used this code.';
  if (subtotal < coupon.minOrder) {
    return 'Add ${coupon.minOrder - subtotal} more to use this code.';
  }
  return null;
}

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
  final mrpTotal = Money.sum(items.map((i) => i.product.mrp * i.qty));
  final subtotal = Money.sum(items.map((i) => i.product.price * i.qty));

  String? problem;
  var couponOff = Money.zero;
  var freeByCoupon = false;
  if (coupon != null) {
    problem = couponProblem(
      coupon,
      subtotal: subtotal,
      now: now,
      timesUsed: couponUses,
      firstOrder: firstOrder,
    );
    if (problem == null) {
      switch (coupon.kind) {
        case CouponKind.percent:
          couponOff = subtotal * (coupon.value / 100);
          if (coupon.maxOff case final cap?) couponOff = Money.min(couponOff, cap);
        case CouponKind.flat:
          couponOff = Money.min(Money(coupon.value), subtotal);
        case CouponKind.freeDelivery:
          freeByCoupon = true;
      }
    }
  }
  final afterCoupon = subtotal - couponOff;

  final worth = shop.pointValue.minor;
  final maxPoints = worth <= 0 ? 0 : (afterCoupon.minor * maxPointsShare / worth).floor();
  final pointsUsed = points.clamp(0, maxPoints);
  final pointsOff = shop.pointValue * pointsUsed;

  final empty = items.isEmpty;
  final reached = afterCoupon >= shop.freeDeliveryAbove;
  final deliveryFee = empty || reached || freeByCoupon ? Money.zero : shop.deliveryFee;
  final expressFee = empty || slot != SlotKind.express ? Money.zero : shop.expressFee;
  final handlingFee = empty ? Money.zero : shop.handlingFee;
  final goods = afterCoupon - pointsOff;
  final total = goods + deliveryFee + expressFee + handlingFee + tip;
  final walletUsed = wallet.isPositive ? Money.min(wallet, total) : Money.zero;

  return Quote(
    couponProblem: problem,
    toFreeDelivery: empty || reached || freeByCoupon
        ? Money.zero
        : shop.freeDeliveryAbove - afterCoupon,
    pointsEarned: goods.minor ~/ 10000 * shop.pointsPer100,
    maxPoints: maxPoints,
    bill: Bill(
      mrpTotal: mrpTotal,
      subtotal: subtotal,
      couponCode: coupon != null && problem == null ? coupon.code : null,
      couponOff: couponOff,
      pointsUsed: pointsUsed,
      pointsOff: pointsOff,
      deliveryFee: deliveryFee,
      expressFee: expressFee,
      handlingFee: handlingFee,
      tip: tip,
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
  final share = (1 - off.minor / gross).clamp(0.0, 1.0);
  final gst = lines.fold(0.0, (t, l) => t + l.total.minor * share * l.percent / (100 + l.percent));
  return Money(gst.round());
}
