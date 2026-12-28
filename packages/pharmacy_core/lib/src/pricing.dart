// The money of an order: the bill, discounts, points, GST, and what goes back. All prices include
// GST.

import 'dart:math';

import 'enums.dart';
import 'models/catalog.dart';
import 'models/orders.dart';
import 'models/shop.dart';
import 'money.dart';
import 'rules.dart';

/// A product at its price of today, and how many packs of it.
typedef PricedItem = ({Product product, int qty});

/// The most that points can pay, in percent of the goods after a coupon.
const maxPointsPercent = 20;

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

/// Why [coupon] cannot be used, or null when it can. With the [shop] and its delivery fee it can
/// also tell when the code would be used up for nothing.
String? couponProblem(
  Coupon coupon, {
  required Money subtotal,
  required DateTime now,
  required int timesUsed,
  required bool firstOrder,
  ShopSettings? shop,
}) {
  if (!coupon.active || now.isBefore(coupon.startsAt)) return 'This code is not active.';
  if (!now.isBefore(coupon.endsAt)) return 'This code has expired.';
  if (coupon.firstOrderOnly && !firstOrder) return 'This code is for your first order only.';
  if (coupon.perUser > 0 && timesUsed >= coupon.perUser) return 'You have already used this code.';
  if (subtotal < coupon.minOrder) {
    return 'Add ${coupon.minOrder - subtotal} more to use this code.';
  }
  if (shop == null || !shop.deliveryFee.isZero && subtotal < shop.freeDeliveryAbove) return null;
  if (coupon.kind == CouponKind.freeDelivery) {
    return 'Delivery is already free. Keep this code for another order.';
  }
  // Whoever falls below the limit pays for delivery again. That must not eat up the discount.
  // Where bills are whole amounts, a few paise more than the fee change nothing.
  final left = subtotal - couponDiscount(coupon, subtotal), fee = shop.deliveryFee;
  Money asked(Money sum) => shop.wholeBills ? sum.round() : sum;
  return fee.isPositive && left < shop.freeDeliveryAbove && asked(left + fee) >= asked(subtotal)
      ? 'It would cost you free delivery. Keep this code for another order.'
      : null;
}

/// What a customer's own [orders] mean for [coupon]. Those that were cancelled or came back do not
/// count, nor does what they bought at the counter.
({int uses, bool firstOrder}) couponHistory(Iterable<Order> orders, Coupon? coupon) {
  final kept = orders.where((o) => !o.status.isFailed && !o.isCounter);
  return (
    uses: coupon == null ? 0 : kept.where((o) => o.bill.couponId == coupon.id).length,
    firstOrder: kept.isEmpty,
  );
}

/// So many [percent] of [amount], in whole paise. Halves go up, and going through a fraction would
/// lose some of them.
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

/// What a rider earns for a trip of [km], before any tip.
Money riderPayFor(ShopSettings shop, double km) {
  final pay = shop.riderBase + shop.riderPerKm * km;
  return shop.wholeBills ? pay.ceil() : pay;
}

/// What the [wallet] pays of [total]. Where bills are whole amounts it pays whole amounts as
/// well, so that whatever is left can be counted out at the door.
Money _fromWallet(ShopSettings shop, Money wallet, Money total) =>
    (shop.wholeBills ? wallet.floor() : wallet).clamp(Money.zero, total);

/// Works out what a basket costs.
///
/// The coupon comes off the goods first, and points pay for a part of what is left. Then come the
/// fees and the tip, and where bills are whole amounts the sum is rounded. The wallet pays last.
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
          shop: shop,
        );
  final applied = problem == null ? coupon : null;
  final couponOff = applied == null ? Money.zero : couponDiscount(applied, subtotal);
  final afterCoupon = subtotal - couponOff;

  final worth = shop.pointValue.minor;
  final maxPoints = worth <= 0 ? 0 : afterCoupon.minor * maxPointsPercent ~/ (100 * worth);
  final pointsUsed = points.clamp(0, maxPoints);
  final pointsOff = shop.pointValue * pointsUsed;

  final byCode = !empty && applied?.kind == CouponKind.freeDelivery;
  final shipsFree =
      empty || shop.deliveryFee.isZero || afterCoupon >= shop.freeDeliveryAbove || byCode;
  final deliveryFee = shipsFree ? Money.zero : shop.deliveryFee;
  final expressFee = empty || slot != SlotKind.express ? Money.zero : shop.expressFee;
  final handlingFee = empty ? Money.zero : shop.handlingFee;
  final forRider = empty ? Money.zero : Money.max(tip, Money.zero);
  final goods = afterCoupon - pointsOff;
  final sum = goods + deliveryFee + expressFee + handlingFee + forRider;
  final total = shop.wholeBills ? sum.round() : sum;

  return Quote(
    couponProblem: problem,
    toFreeDelivery: shipsFree ? Money.zero : shop.freeDeliveryAbove - afterCoupon,
    pointsEarned: pointsFor(goods, shop),
    maxPoints: maxPoints,
    bill: Bill(
      mrpTotal: mrpTotal,
      subtotal: subtotal,
      couponId: applied?.id,
      couponCode: applied?.code,
      couponPercent: applied?.kind == CouponKind.percent ? applied!.value : 0,
      couponOff: couponOff,
      pointsUsed: pointsUsed,
      pointsOff: pointsOff,
      deliveryFee: deliveryFee,
      deliveryOff: byCode ? shop.deliveryFee : Money.zero,
      expressFee: expressFee,
      handlingFee: handlingFee,
      tip: forRider,
      roundOff: total - sum,
      total: total,
      walletUsed: _fromWallet(shop, wallet, total),
      gstIncluded: gstInside([
        for (final i in items) (total: i.product.price * i.qty, percent: i.product.gstPercent),
      ], off: couponOff + pointsOff),
    ),
  );
}

/// What changing the items of an order does to its bill.
typedef Rebilled = ({
  Bill bill,

  /// Money that goes back to the customer.
  Money back,

  /// Points that go back to the customer.
  int points,
});

/// An item for an order: [qty] packs of [p], at [price] or else at what it costs today.
OrderLine newLine(Product p, int qty, {Money? price}) => OrderLine(
  productId: p.id,
  name: p.name,
  maker: p.maker,
  pack: p.pack,
  form: p.form,
  colorA: p.colorA,
  colorB: p.colorB,
  qty: qty,
  price: price ?? p.price,
  mrp: p.mrp,
  schedule: p.schedule,
  cold: p.cold,
  gstPercent: p.gstPercent,
);

/// What [order] becomes with [qty] packs of [instead] in place of [line], at [price] or else at
/// what they cost today. `more` is what it costs on top, and is negative when it costs less.
({Bill bill, Money back, int points, Money more}) offerPreview(
  Order order,
  OrderLine line,
  Product instead,
  int qty, {
  Money? price,
  required ShopSettings shop,
}) {
  final other = newLine(instead, qty, price: price);
  final (:bill, :back, :points) = billFor(order, [
    for (final l in order.lines) l.productId == line.productId ? other : l,
  ], shop: shop);
  return (bill: bill, back: back, points: points, more: bill.total - order.bill.total);
}

/// Why the shop cannot offer [qty] packs of [instead] in place of [line]. Null when it can.
String? offerProblem(
  Order order,
  OrderLine line,
  Product instead,
  int qty, {
  Money? price,
  required ShopSettings shop,
}) {
  if (!order.hasAccount) return '${order.customer.name} has no account to ask. Please call them.';
  if (line.needsRx) {
    return '${line.name} is on prescription, so another one is for the doctor to choose. Please '
        'call ${order.customer.name}.';
  }
  if (instead.needsRx) return '${instead.name} needs a prescription. Choose one that does not.';
  if (order.lineOf(instead.id) != null) {
    return '${instead.name} is on ${order.number} already. Choose another one.';
  }
  final more = offerPreview(order, line, instead, qty, price: price, shop: shop).more;
  if (order.payStatus != PayStatus.paid || !more.isPositive) return null;
  return '${order.number} is paid already, and this would cost $more more. Choose one that does '
      'not.';
}

/// What to call [p] next to [line]. Two makers often give it the same name.
String nameBeside(Product p, OrderLine line) =>
    p.name == line.name && p.maker.isNotEmpty ? '${p.name} by ${p.maker}' : p.name;

/// The bill of [order] without the item [productId].
Rebilled billWithout(Order order, String productId, {required ShopSettings shop}) =>
    billFor(order, [...order.lines.where((l) => l.productId != productId)], shop: shop);

/// The bill of [order] with [lines] in place of its own.
Rebilled billFor(Order order, List<OrderLine> lines, {required ShopSettings shop}) {
  final old = order.bill;
  final subtotal = Money.sum(lines.map((l) => l.total));
  // The discount the customer was promised stays, up to what is left to pay for. Only a
  // percentage is worked out again: 20% of a costly item that never came would
  // otherwise make the rest of the basket free.
  final couponOff = Money.min(
    old.couponOff,
    old.couponPercent > 0 ? percentOf(subtotal, old.couponPercent) : subtotal,
  );
  // Points with nothing left to pay for go back, each still worth what it was.
  final worth = old.pointsUsed == 0 ? 0 : old.pointsOff.minor ~/ old.pointsUsed;
  final pointsUsed = worth == 0 ? 0 : min(old.pointsUsed, (subtotal - couponOff).minor ~/ worth);
  final pointsOff = Money(worth * pointsUsed);
  final sum =
      subtotal -
      couponOff -
      pointsOff +
      old.deliveryFee +
      old.expressFee +
      old.handlingFee +
      old.tip;
  var total = shop.wholeBills ? sum.round() : sum;
  // Nobody pays more for less, also when the order is from before the shop rounded its bills.
  if (shop.wholeBills && subtotal <= old.subtotal) total = Money.min(total, old.total.floor());
  final walletUsed = _fromWallet(shop, old.walletUsed, total);
  return (
    bill: old.copyWith(
      mrpTotal: Money.sum(lines.map((l) => l.mrpValue)),
      subtotal: subtotal,
      couponOff: couponOff,
      pointsUsed: pointsUsed,
      pointsOff: pointsOff,
      roundOff: total - sum,
      total: total,
      walletUsed: walletUsed,
      gstIncluded: gstInside([
        for (final l in lines) (total: l.total, percent: l.gstPercent),
      ], off: couponOff + pointsOff),
    ),
    // Someone who has paid gets the difference; otherwise only the wallet part was taken.
    back: order.payStatus == PayStatus.paid ? old.total - total : old.walletUsed - walletUsed,
    points: old.pointsUsed - pointsUsed,
  );
}

/// What was paid for [packs] of [line], or for all of it: its share of the goods after coupon
/// and points. All lines of an order together come to exactly what its goods cost.
Money paidFor(Order o, OrderLine line, [int? packs]) {
  final at = o.lines.indexWhere((l) => l.productId == line.productId);
  if (at < 0) return Money.zero;
  final paid = Money(_settle(_afterDiscounts(o, [for (final l in o.lines) l.total.minor]))[at]);
  return packs == null ? paid : paid * (packs / line.qty);
}

/// What goes back for [items] of [o]: what was paid for them, in whole amounts where bills are
/// whole. Given back one by one, all packs come to exactly what the goods cost.
Money refundFor(Order o, Iterable<CartItem> items, {required ShopSettings shop}) {
  Money paid(int Function(OrderLine line) packs) {
    final sum = Money.sum([for (final l in o.lines) paidFor(o, l, packs(l))]);
    return shop.wholeBills ? sum.round() : sum;
  }

  int before(OrderLine l) => l.qty - o.packsLeft(l);
  int after(OrderLine l) => items
      .where((i) => i.productId == l.productId)
      .fold(before(l), (packs, i) => min(l.qty, packs + i.qty));
  return (paid(after) - paid(before)).clamp(Money.zero, o.refundLeft);
}

/// One line of the GST table. Central and state GST are half of the tax each.
typedef GstRow = ({int percent, Money taxable, Money cgst, Money sgst});

/// The GST that is already inside an order's prices, rate by rate, after its discounts.
///
/// The rows add up exactly: tax to `bill.gstIncluded`, tax and value together to what was
/// paid for the goods.
List<GstRow> gstByRate(Order order) {
  final gross = <int, int>{};
  for (final line in order.lines) {
    gross.update(line.gstPercent, (t) => t + line.total.minor, ifAbsent: () => line.total.minor);
  }
  final rates = gross.keys.toList()..sort();
  final paid = _afterDiscounts(order, [for (final r in rates) gross[r]!]);
  final values = _settle(paid);
  final taxes = _settle([
    for (final (i, r) in rates.indexed) paid[i] * r / (100 + r),
  ], order.bill.gstIncluded.minor);
  var before = 0;
  return [
    for (final (i, r) in rates.indexed)
      () {
        // Halves of the running total, so an odd paisa goes to each side in turn.
        final central = (before + taxes[i]) ~/ 2 - before ~/ 2;
        before += taxes[i];
        return (
          percent: r,
          taxable: Money(values[i] - taxes[i]),
          cgst: Money(central),
          sgst: Money(taxes[i] - central),
        );
      }(),
  ];
}

/// Spreads the coupon and the points of [order] by value over [parts], which make up the price
/// of all its goods.
List<double> _afterDiscounts(Order order, List<int> parts) {
  final all = parts.fold(0, (t, p) => t + p);
  if (all <= 0) return [for (final _ in parts) 0];
  final goods = (all - (order.bill.couponOff + order.bill.pointsOff).minor).clamp(0, all);
  return [for (final p in parts) p * goods / all];
}

/// Rounds [parts] to whole paise that add up to [sum], giving the odd ones to the parts that
/// lost most by rounding down.
List<int> _settle(List<double> parts, [int? sum]) {
  sum ??= parts.fold(0.0, (t, p) => t + p).round();
  final whole = [for (final p in parts) p.floor()];
  final byLoss = List.generate(parts.length, (i) => i)
    ..sort((a, b) => (parts[b] - whole[b]).compareTo(parts[a] - whole[a]));
  final left = sum - whole.fold(0, (t, v) => t + v);
  for (var i = 0; i < left; i++) {
    whole[byLoss[i % byLoss.length]]++;
  }
  return whole;
}

/// The GST inside the prices of [lines], once the discount [off] is spread across them.
Money gstInside(Iterable<({Money total, int percent})> lines, {Money off = Money.zero}) {
  final gross = lines.fold(0, (t, l) => t + l.total.minor);
  if (gross <= 0) return Money.zero;
  final paid = (gross - off.minor).clamp(0, gross).toDouble();
  final gst = lines.fold(
    0.0,
    (t, l) => t + paid * l.total.minor * l.percent / (gross * (100.0 + l.percent)),
  );
  // Halves go up, also those that a fraction only comes close to.
  return Money((gst + 1e-6).round());
}
