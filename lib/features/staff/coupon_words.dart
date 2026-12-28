import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';

// Coupons in words and in examples, so that whoever makes one sees what customers will get.

/// Where a coupon is in its life. Whether it is switched on is a different question.
enum CouponStage {
  running,

  /// It has not begun yet.
  scheduled,
  ended,
}

/// A coupon in words, for the pages of the admin.
extension CouponWords on Coupon {
  CouponStage stageOn(DateTime now) => now.isBefore(startsAt)
      ? CouponStage.scheduled
      : now.isBefore(endsAt)
      ? CouponStage.running
      : CouponStage.ended;

  /// The large words on a ticket: "20% off", "₹50 off", "Free delivery".
  String get worth => switch (kind) {
    CouponKind.percent => '$value% off',
    CouponKind.flat => '${Money(value)} off',
    CouponKind.freeDelivery => 'Free delivery',
  };

  /// The last day it works. A coupon that ends at midnight is good for the day before.
  DateTime get lastDay => endsAt.subtract(const Duration(minutes: 1));

  /// "Until Sunday", "From 3 Jul to 9 Jul", "Ended 6 Jun".
  String datesOn(DateTime now) => switch (stageOn(now)) {
    CouponStage.running => 'Until ${dayInside(lastDay, now)}',
    CouponStage.scheduled => 'From ${dayInside(startsAt, now)} to ${dayInside(lastDay, now)}',
    CouponStage.ended => 'Ended ${dayInside(lastDay, now)}',
  };
}

/// [dayLabel] for the middle of a sentence: "today", "Friday", "3 Mar".
String dayInside(DateTime t, DateTime now) => switch (dayLabel(t, now)) {
  final day && ('Today' || 'Tomorrow' || 'Yesterday') => day.toLowerCase(),
  final day => day,
};

/// "once", "twice", "3 times".
String timesWord(int n) => switch (n) {
  1 => 'once',
  2 => 'twice',
  _ => '$n times',
};

/// The small print of a ticket, made from its rules: "15% off orders of ₹299 or more, up to
/// ₹75. Use it twice."
String smallPrint(Coupon c) {
  final lead = switch (c.kind) {
    CouponKind.percent => '${c.value}% off',
    CouponKind.flat => 'On',
    CouponKind.freeDelivery => 'Free delivery on',
  };
  final least = c.minOrder.isPositive ? ' of ${c.minOrder} or more' : '';
  final what = c.firstOrderOnly
      ? 'your first order'
      : least.isEmpty
      ? 'any order'
      : 'orders';
  final cap = c.kind == CouponKind.percent && c.maxOff != null ? ', up to ${c.maxOff}' : '';
  final often = switch (c.perUser) {
    _ when c.firstOrderOnly => '',
    0 => ', as often as you like',
    1 => '',
    2 => '. Use it twice',
    final n => '. You can use it $n times',
  };
  return '$lead $what$least$cap$often.';
}

/// Who can use it, when and for what, in one plain sentence for the admin.
String whoCanUse(Coupon c, DateTime now) {
  final who = c.firstOrderOnly
      ? 'Customers who have never ordered before can use it once'
      : c.perUser == 0
      ? 'Every customer can use it as often as they like'
      : 'Every customer can use it ${timesWord(c.perUser)}';
  final basket = c.minOrder.isPositive ? 'on baskets of ${c.minOrder} or more' : 'on any basket';
  final from = dayInside(c.startsAt, now), to = dayInside(c.lastDay, now);
  final when = switch (c.stageOn(now)) {
    CouponStage.running => 'until $to',
    CouponStage.scheduled => from == to ? 'only $from' : 'from $from to $to',
    CouponStage.ended => 'but it ended $to',
  };
  return '$who, $basket, $when.';
}

/// What a coupon does to one basket.
typedef CouponExample = ({
  Money basket,

  /// How much less the customer pays in the end, delivery included.
  Money saves,

  /// What the customer then pays.
  Money pays,

  /// How much the basket is short of the minimum. Zero when the coupon counts.
  Money short,

  /// Delivery is free without the coupon, and that saves as much or more, so it stays for another
  /// order.
  bool idle,

  /// The basket falls below free delivery, so part of what comes off goes into the fee.
  bool losesFreeDelivery,
});

/// Works out what [coupon] does to a basket, with the same sums as the checkout. Whether it
/// runs today does not matter here.
CouponExample exampleOf(Coupon coupon, Money basket, ShopSettings shop) {
  final now = DateTime(2020);
  final trial = coupon.copyWith(
    active: true,
    startsAt: now.subtract(const Duration(days: 1)),
    endsAt: now.add(const Duration(days: 1)),
  );
  Quote work(Coupon? coupon) => quote(
    shop: shop,
    items: basketOf(basket, now),
    now: now,
    // Customers in a hurry pay a little more, with a coupon or without.
    slot: SlotKind.scheduled,
    coupon: coupon,
    firstOrder: true,
  );
  final before = work(null).bill, after = work(trial).bill;
  final short = trial.minOrder - basket;
  return (
    basket: basket,
    saves: before.total - after.total,
    pays: after.total,
    short: short.isPositive ? short : Money.zero,
    idle: !short.isPositive && after.couponId == null,
    losesFreeDelivery: before.deliveryFee.isZero && after.deliveryFee.isPositive,
  );
}

/// A basket worth [price], to try prices on.
List<PricedItem> basketOf(Money price, DateTime now) => [
  (
    product: Product(
      id: 'example',
      name: 'Example',
      salt: '',
      maker: '',
      categoryId: '',
      form: DosageForm.values.first,
      pack: '',
      mrp: price,
      price: price,
      createdAt: now,
    ),
    qty: 1,
  ),
];

/// Three baskets that show a coupon at work: one that is too small when there is a minimum,
/// a usual one and a large one.
List<Money> exampleBaskets(Coupon coupon) {
  final least = coupon.minOrder;
  if (!least.isPositive) return [Money.of(200), Money.of(500), Money.of(1000)];
  final usual = Money.max(Money.of(500), _tidy(least * 1.4));
  return [_tidy(least * 0.7), usual, usual * 2];
}

/// A round amount near [amount], such as nobody would find strange as an example.
Money _tidy(Money amount) {
  final step = switch (amount.major) {
    < 100 => 10,
    < 1000 => 50,
    < 5000 => 100,
    < 50000 => 1000,
    _ => 10000,
  };
  final steps = (amount.major / step).round();
  return Money.of((steps < 1 ? 1 : steps) * step);
}

/// Words that say nothing in a code.
const _filler = {
  'THE', 'AND', 'FOR', 'OFF', 'YOUR', 'YOU', 'OUR', 'WITH', 'FROM', 'OFFER', 'OFFERS', 'ORDER', //
  'ORDERS', 'COUPON', 'DEAL', 'DEALS', 'BIGGER', 'BIG', 'NEW', 'ALL', 'ANY', 'EVERY', 'GET',
};

/// A code made from the name of a coupon: "Welcome offer" with 20% off becomes WELCOME20.
/// Never one of [taken].
String suggestCode(Coupon c, {Set<String> taken = const {}}) {
  final words = [
    for (final word in c.title.toUpperCase().split(RegExp('[^A-Z]+')))
      if (word.length > 2 && !_filler.contains(word)) word,
  ];
  var name = words.isEmpty
      ? (c.kind == CouponKind.freeDelivery ? 'FREERIDE' : 'SAVE')
      : words.first.length < 5 && words.length > 1
      ? words[0] + words[1]
      : words.first;
  if (name.length > 11) name = name.substring(0, 11);
  final worth = switch (c.kind) {
    CouponKind.percent => c.value,
    CouponKind.flat => c.value ~/ 100,
    CouponKind.freeDelivery => 0,
  };
  final code = worth > 0 && worth < 100000 ? '$name$worth' : name;
  if (!taken.contains(code)) return code;
  // ONAM20 is taken, so ONAM20B, ONAM20C and so on.
  return [for (var letter = 66; letter < 91; letter++) '$code${String.fromCharCode(letter)}']
      .firstWhere((next) => !taken.contains(next), orElse: () => code);
}

final _codeShape = RegExp(r'^[A-Z0-9]{3,16}$');

/// What is wrong with a code somebody typed, or null when it is fine.
String? codeProblem(String code, {required Set<String> taken}) => switch (code) {
  '' => 'Type a code, such as SAVE50.',
  _ when !_codeShape.hasMatch(code) => 'Use 3 to 16 letters and numbers.',
  _ when taken.contains(code) => 'There is already a coupon called $code.',
  _ => null,
};
