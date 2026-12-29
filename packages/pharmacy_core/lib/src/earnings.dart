// What the shop earns on goods. Buying prices are kept without GST, the way they stand on the
// wholesaler's bill, so the tax comes off the selling prices first.

import 'enums.dart';
import 'models/orders.dart';
import 'money.dart';
import 'pricing.dart';
import 'rules.dart';

/// What a pack sold for [price] leaves when it was bought for [cost]. Negative when it was bought
/// for more.
Money leftOf(Money price, {required Money cost, required int gstPercent}) =>
    price - gstInside([(total: price, percent: gstPercent)]) - cost;

/// "Profit ₹6.20 per pack, 22%", or "Loss ₹1.20 per pack" when it was bought for more. The share is
/// of the selling price without GST.
String leftWords(Money price, {required Money cost, required int gstPercent}) {
  final left = leftOf(price, cost: cost, gstPercent: gstPercent);
  if (left.isNegative) return 'Loss ${-left} per pack';
  if (left.isZero) return 'No profit';
  return 'Profit $left per pack, ${(100 * left.minor / (left + cost).minor).round()}%';
}

/// What goods brought in and what the shop had paid for them, both without GST. This is about
/// `known` of all the `orders`. The others hold something nobody wrote the buying price of.
typedef Earned = ({Money sales, Money cost, int known, int orders});

/// The sums for all of [orders] that were handed over, after discounts and refunds. Packs that came
/// back count as sold unless they are on the shelf again.
Earned earnedOn(Iterable<Order> orders) {
  var sales = Money.zero, cost = Money.zero, known = 0, all = 0;
  for (final o in orders) {
    if (o.status != OrderStatus.delivered) continue;
    all++;
    final paid = _costOf(o);
    if (paid == null) continue;
    known++;
    cost += paid;
    final goods = o.bill.subtotal - o.bill.couponOff - o.bill.pointsOff;
    if (!goods.isPositive) continue;
    // A refund takes its share of the tax with it.
    final kept = (goods - Money.min(o.refunded, goods)).minor / goods.minor;
    sales += (goods - o.bill.gstIncluded) * kept;
  }
  return (sales: sales, cost: cost, known: known, orders: all);
}

/// Null when it is not known for every pack.
Money? _costOf(Order o) {
  var sum = Money.zero;
  for (final l in o.lines) {
    var packs = 0;
    for (final b in l.batches) {
      packs += b.qty;
      if (b.out == 0) continue;
      if (b.cost == null) return null;
      sum += b.cost! * b.out;
    }
    if (packs < l.qty) return null;
  }
  return sum;
}
