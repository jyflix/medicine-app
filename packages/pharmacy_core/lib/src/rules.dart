// Small facts that follow from the records: what can be sold, who can cancel, when the shop is
// open, how long a trip takes. They are kept beside the data, so that the app and the server always
// agree on them.

import 'dart:math';

import 'enums.dart';
import 'geo.dart';
import 'models/care.dart';
import 'models/catalog.dart';
import 'models/orders.dart';
import 'models/people.dart';
import 'models/shop.dart';
import 'models/talk.dart';
import 'money.dart';
import 'paths.dart';
import 'pricing.dart';

/// The day of [t], without the time.
DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// Medicines are sellable through the last day of their [expiry] date.
bool _isPast(DateTime expiry, DateTime now) => dayOf(now).isAfter(dayOf(expiry));

/// Until when the packs of a batch can be sold.
extension StockBatchRules on StockBatch {
  bool expiredOn(DateTime now) => _isPast(expiry, now);

  /// Whether its units can be sold on [now]: neither recalled nor out of date.
  bool sellsOn(DateTime now) => recalled == null && !expiredOn(now);

  /// Whether its units can be sold on [now], but not for longer than [days].
  bool expiresWithin(DateTime now, int days) =>
      sellsOn(now) && expiry.isBefore(now.add(Duration(days: days)));
}

/// What became of the packs that went into an order.
extension BatchUseRules on BatchUse {
  bool expiredOn(DateTime now) => _isPast(expiry, now);

  /// How many of them did not come back.
  int get out => qty - back;
}

/// How long after its time a dose can still be marked.
const markDosesFor = Duration(days: 100);

/// How long after a sale over the counter it can still be undone.
const undoSaleFor = Duration(hours: 24);

/// How many orders a rider can carry at once.
const maxJobs = 3;

/// How long a customer has to say whether something else will do.
const offerOpenFor = Duration(minutes: 10);

/// The most that can be over when somebody pays in cash at the door.
const maxChange = Money(200000);

/// Why [due] cannot be paid in cash with [given]. Null when it can.
String? cashProblem(Money given, Money due) {
  if (given < due) return '$given does not cover $due. Choose a larger amount.';
  if (given - due <= maxChange) return null;
  return '$given is far more than $due. Choose an amount up to ${due + maxChange}.';
}

/// What changes hands when a rider called [name] hands in the [cash] they collected and is paid
/// the [pay] they earned in one go. Paid in cash, that is only the difference.
String settleWords(
  String name, {
  required Money cash,
  required Money pay,
  PayMethod by = PayMethod.cash,
}) {
  if (cash.isZero && pay.isZero) return 'You and $name are even.';
  if (by == PayMethod.upi && pay.isPositive) {
    final hands = cash.isPositive ? '$name gives you $cash, and you' : 'You';
    return '$hands send $name $pay by UPI.';
  }
  final gap = cash - pay;
  if (gap.isZero) return '$name keeps the $cash. Then you are even.';
  return gap.isPositive ? '$name gives you $gap.' : 'You give $name ${-gap}.';
}

/// What people usually hand over for [due] when they do not have it exactly: the next sums that
/// notes add up to. None for a sum that the largest of these notes make exactly, such as ₹500 or
/// ₹1,000.
List<Money> notesFor(Money due) {
  final (small, middle, big) = Money.symbol == '₹' ? (10000, 20000, 50000) : (1000, 2000, 5000);
  int upTo(int note) => (due.minor / note).ceil() * note;
  final sums = {upTo(small), if (due.minor < big) upTo(middle), upTo(big)}..remove(due.minor);
  return [
    for (final s in [...sums]..sort()) Money(s),
  ];
}

final _forChildren = RegExp(r'\b(?:child|children|baby|babies|infants?)\b', caseSensitive: false);

/// What to say when [who] is too young for [p]. Null when that is not so, or nobody knows it. Only
/// the year of birth is known, so in doubt they are as old as they will be this year.
String? ageWarning(Product p, Patient who, DateTime now) {
  final from = p.fromYears, born = who.birthYear;
  if (from == null || born == null || now.year - born >= from) return null;
  final years = now.year - born;
  final age = years < 1 ? 'not a year old yet' : '$years';
  return '${p.name} is for people from $from years. ${who.name.split(' ').first} is $age. '
      'Ask the pharmacist first.';
}

/// Most different products in one order. Each is looked at next to all the others, so a list of
/// thousands would keep everybody else waiting.
const maxProducts = 50;

/// What to say when there are more than [maxProducts].
const tooManyProducts =
    'You can order up to $maxProducts different products at once. '
    'Put the rest in a second order.';

/// Why a banner or a message to everybody may not lead to [target], which is written like
/// `product:<id>` or as the path of a page. Null when it may. What only a doctor chooses is not
/// advertised, neither alone nor as a shelf with nothing else on it.
String? whyNotAdvertised(String target, Iterable<Product> products) {
  final shown = products.where(
    (p) =>
        target == 'product:${p.id}' ||
        target == 'category:${p.categoryId}' ||
        target == Paths.product(p.id) ||
        target == Paths.category(p.categoryId),
  );
  return shown.isEmpty || shown.any((p) => p.mayPromote)
      ? null
      : 'Prescription medicines may not be advertised. Choose something else.';
}

/// What of [o] can be rated: nobody rates what a doctor chose.
List<OrderLine> ratable(Order o, FindProduct find) => [
  for (final l in o.lines)
    if (!(find(l.productId) ?? l).schedule.needsRx) l,
];

/// What can be sold of a product, how much of it one order takes, and what can stand in for it.
extension ProductRules on Product {
  /// Units that can be sold on [now]. Expired and recalled batches never count.
  int stockOn(DateTime now) => batches.fold(0, (t, b) => b.sellsOn(now) ? t + b.qty : t);

  /// Whether it is time to order more: [lowAt] units or less are left.
  bool isLowOn(DateTime now) => stockOn(now) <= lowAt;

  /// The clock that [stock], [inStock] and [isLow] go by. These are for screens, and
  /// the app puts its own clock in here. The engine asks [stockOn] instead.
  static DateTime Function() clock = DateTime.now;

  /// Units that can be sold today, see [clock].
  int get stock => stockOn(clock());
  bool get inStock => stock > 0;
  bool get isLow => isLowOn(clock());

  /// Whether stars, a cut price or a banner may stand beside it. What only a doctor chooses is not
  /// advertised to the public.
  bool get mayPromote => !needsRx;

  /// Whole percent below the printed price.
  int get offPercent => mrp.minor <= price.minor ? 0 : (mrp.minor - price.minor) * 100 ~/ mrp.minor;

  /// Whether it is made for children or babies, going by what it is for.
  bool get forChildren => uses.any(_forChildren.hasMatch);

  /// The same medicine in the same strength and form, perhaps from another maker.
  bool isSameMedicine(Product other) =>
      salt.toLowerCase() == other.salt.toLowerCase() &&
      form == other.form &&
      strength.toLowerCase() == other.strength.toLowerCase();

  /// Whether it is another product with the same medicine, and on sale.
  bool isSubstituteFor(Product other) => id != other.id && active && isSameMedicine(other);

  /// How many of this fit in one order next to [items]. The limit counts for the medicine,
  /// whoever makes it, or two brands of the same tablet would get around it. None when it may
  /// not leave the shop with a rider at all.
  int roomBeside(Iterable<PricedItem> items) {
    if (schedule.counterOnly || _isFull(items)) return 0;
    final twins = _twins(items);
    final most = twins.fold(maxPerOrder, (m, i) => min(m, i.product.maxPerOrder));
    return max(0, most - twins.fold(0, (t, i) => t + i.qty));
  }

  /// The limit in words, for when no more of this fits next to [items].
  String limitBeside(Iterable<PricedItem> items) {
    if (schedule.counterOnly) {
      return '$name is only handed over in the shop, against the paper prescription. '
          'Leave it out here.';
    }
    if (_isFull(items)) return tooManyProducts;
    final twins = _twins(items);
    if (twins.isEmpty) return 'You can order up to $maxPerOrder of $name.';
    final most = twins.fold(maxPerOrder, (m, i) => min(m, i.product.maxPerOrder));
    final other = twins.first.product.name;
    return name == other
        ? 'You can order up to $most of $name, whoever makes it.'
        : '$name and $other are the same medicine. You can order up to $most of them together.';
  }

  bool _isFull(Iterable<PricedItem> items) =>
      items.where((i) => i.product.id != id).length >= maxProducts;

  List<PricedItem> _twins(Iterable<PricedItem> items) => [
    for (final i in items)
      if (i.product.id != id && i.product.isSameMedicine(this)) i,
  ];
}

/// Looks a product up. Null for one that is not here: the phones of customers only have what is on
/// sale.
typedef FindProduct = Product? Function(String id);

/// The first item of [o] that has to stay in the shop, by the list it is on today. It may have
/// been put there after somebody ordered it.
OrderLine? counterOnlyIn(Order o, FindProduct find) =>
    o.lines.where((l) => (find(l.productId) ?? l).schedule.counterOnly).firstOrNull;

/// What the register still needs before [items] may be handed over, in words. Null when it has
/// everything. Schedule H1 and X ask for more than the others.
String? missingForRegister(
  Iterable<Scheduled> items, {
  required String patient,
  required String doctor,
  required String doctorAddress,
}) {
  final item = items.where((i) => i.schedule.namesDoctor).firstOrNull;
  if (item == null) return null;
  final who = doctor.trim().isEmpty, where = doctorAddress.trim().isEmpty;
  final missing = [
    if (patient.trim().isEmpty) 'who it is for',
    if (who && where)
      "the doctor's name and address"
    else if (who)
      "the doctor's name"
    else if (where)
      "the doctor's address",
  ];
  return missing.isEmpty
      ? null
      : '${item.name} is on ${item.schedule.label}. Write down ${missing.join(', and ')}.';
}

/// When a coupon can be used, and what it says on its ticket.
extension CouponRules on Coupon {
  /// Whether it is switched on, has begun and is not over.
  bool liveOn(DateTime now) => active && !now.isBefore(startsAt) && now.isBefore(endsAt);

  /// "20% off up to ₹100", "₹50 off", "Free delivery".
  String get headline => switch (kind) {
    CouponKind.percent => maxOff == null ? '$value% off' : '$value% off up to $maxOff',
    CouponKind.flat => '${Money(value)} off',
    CouponKind.freeDelivery => 'Free delivery',
  };
}

/// The name left on the bills of someone who deleted their account.
const formerCustomer = 'Former customer';

/// What a bill calls somebody who bought over the counter and gave no name.
const walkInCustomer = 'Walk-in customer';

/// "Asha" for "Asha Rao", whichever kind of space is between them.
String givenNameOf(String name) => name.trim().split(RegExp(r'\s+')).first;

/// "Asha R.", for places other customers can read.
String publicName(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.length < 2 || name == formerCustomer) return name.trim();
  return '${parts.first} ${_firstLetter(parts.last).toUpperCase()}.';
}

/// Whole characters only: half an emoji cannot be drawn.
String _firstLetter(String word) => String.fromCharCode(word.runes.first);

/// What to call somebody, and where their account stands.
extension AppUserRules on AppUser {
  String get firstName => givenNameOf(name);

  bool get isActive => status == UserStatus.active;

  /// Whether making this account active approves somebody who has never worked here, instead of
  /// letting them back in.
  bool get needsApproval => status == UserStatus.pending || turnedDown;
}

/// The relation of the account holder, when they are on their own list of people.
const selfRelation = 'Self';

/// Who a person on somebody's list is.
extension PatientRules on Patient {
  String get firstName => givenNameOf(name);

  /// Whether it is the account holder.
  bool get isSelf => relation.toLowerCase() == selfRelation.toLowerCase();
}

/// An address in words.
extension AddressRules on Address {
  String get oneLine =>
      [line1, line2, landmark, city, pincode].where((p) => p.trim().isNotEmpty).join(', ');

  /// Area only, for riders who have not taken the job yet.
  String get areaOnly => [line2, city].where((p) => p.trim().isNotEmpty).join(', ');
}

/// What an item comes to, and whether it was recalled.
extension OrderLineRules on OrderLine {
  Money get total => price * qty;

  /// The same packs at the printed price.
  Money get mrpValue => mrp * qty;

  /// Whether it has packs that are recalled and have not come back.
  bool get hasRecalled => batches.any((b) => b.recalled && b.out > 0);
}

/// Sums that follow from a bill.
extension BillRules on Bill {
  /// What is still to be paid after the wallet.
  Money get payable => total - walletUsed;

  /// Everything saved: against printed prices, with points, and with a coupon, which can also be
  /// one for free delivery.
  Money get saved => (mrpTotal - subtotal) + couponOff + pointsOff + deliveryOff;
}

/// Which status can follow which. The engine refuses anything else, with two exceptions: the shop
/// can open a packed bag again, and it can undo a sale over the counter.
const Map<OrderStatus, Set<OrderStatus>> nextStatuses = {
  OrderStatus.placed: {OrderStatus.accepted, OrderStatus.cancelled},
  OrderStatus.accepted: {OrderStatus.packed, OrderStatus.cancelled},
  OrderStatus.packed: {OrderStatus.pickedUp, OrderStatus.cancelled},
  OrderStatus.pickedUp: {OrderStatus.arrived, OrderStatus.returned},
  OrderStatus.arrived: {OrderStatus.delivered, OrderStatus.returned},
  OrderStatus.delivered: {},
  OrderStatus.cancelled: {},
  OrderStatus.returned: {},
};

/// How long a customer should wait for an answer. After this the shop is reminded.
const answerWithin = Duration(minutes: 5);

/// How long a packed bag may wait before the shop is asked to choose a rider itself.
const riderWithin = Duration(minutes: 10);

/// Packing for a later slot starts this long before the slot does.
const packAhead = Duration(hours: 1);

/// What follows from where an order stands: who can do what with it, which money is still open, and
/// where the rider is.
extension OrderRules on Order {
  bool get isCounter => channel == OrderChannel.counter;
  bool get byPhone => channel == OrderChannel.phone;
  bool get needsRx => lines.any((l) => l.needsRx);

  /// The names of what has to be on its prescription, by product id. Nothing once somebody put
  /// their name to it: whoever sells over the counter or takes an order by phone has seen the
  /// paper.
  Map<String, String> get onRx => {
    if (checkedBy.isEmpty && !byPhone)
      for (final l in lines)
        if (l.needsRx) l.productId: l.name,
  };

  /// How many packs are in the bag.
  int get units => lines.fold(0, (t, l) => t + l.qty);

  /// How many items are ticked off, whatever the number of packs.
  int get packedCount => lines.where((l) => l.packed).length;
  bool get allPacked => lines.every((l) => l.packed);

  /// Whether it is for a time that the customer chose, not as soon as possible.
  bool get isScheduled => slot?.kind == SlotKind.scheduled;
  bool get hasRecalled => lines.any((l) => l.hasRecalled);
  OrderLine? lineOf(String productId) => lines.where((l) => l.productId == productId).firstOrNull;

  /// What this order has of one batch, whose number is in capitals.
  Iterable<BatchUse> packsOf(String productId, String batchNo) => lines
      .where((l) => l.productId == productId)
      .expand((l) => l.batches)
      .where((b) => b.batchNo.toUpperCase() == batchNo);

  /// Customers may cancel until the bag is sealed.
  bool get customerCanCancel => status == OrderStatus.placed || status == OrderStatus.accepted;

  /// Waiting for a rider to say yes. Express orders are offered while the shop packs. An order
  /// for a later slot has to be packed first, or somebody could take tomorrow's tonight.
  bool get isOpenJob =>
      !isCounter &&
      rider == null &&
      (status == OrderStatus.packed || (status == OrderStatus.accepted && !isScheduled));

  /// Whether somebody's account stands behind it. Not when a walk-in customer bought it, and not
  /// after the account was deleted: that leaves its id on the bills, but no name and no number.
  bool get hasAccount => customer.id.isNotEmpty && customer.phone.isNotEmpty;

  /// What can still go back for it. Nothing for one that failed: that went back at once.
  Money get refundLeft => status == OrderStatus.delivered ? bill.total - refunded : Money.zero;

  /// The points that paid for part of it. They go back along with the last of the money.
  int get refundPoints =>
      status == OrderStatus.delivered && payStatus != PayStatus.refunded ? bill.pointsUsed : 0;

  /// How many packs of [line] have not gone back yet.
  int packsLeft(OrderLine line) => refunds
      .expand((r) => r.items)
      .where((i) => i.productId == line.productId)
      .fold(line.qty, (left, i) => left - i.qty);

  /// All packs that have not gone back yet.
  List<CartItem> get itemsLeft => [
    for (final l in lines)
      if (packsLeft(l) case final qty when qty > 0) CartItem(productId: l.productId, qty: qty),
  ];

  /// How somebody with the role [by] can give money back for it, the likeliest way first. Empty
  /// when nothing is left to give, or when that is for somebody else to do.
  List<RefundWay> refundWays(Role by) {
    final isTheirs = switch (by) {
      Role.admin => true,
      // Whoever has no account comes to the counter when something is wrong.
      Role.shopkeeper => isCounter || customer.id.isEmpty,
      Role.support => !isCounter,
      Role.customer || Role.rider => false,
    };
    final money = refundLeft.isPositive, asPaid = RefundWay.of(payMethod);
    if (!isTheirs || !money && refundPoints == 0) return const [];
    return {
      if (isCounter) asPaid,
      if (hasAccount && by != Role.shopkeeper) RefundWay.wallet,
      if (money) ...[if (asPaid != RefundWay.wallet) asPaid, RefundWay.cash, RefundWay.upi],
    }.toList();
  }

  /// With the rider, on the road or at the door.
  bool get isOut => status == OrderStatus.pickedUp || status == OrderStatus.arrived;

  /// How what was paid goes back when it is cancelled or cannot be delivered.
  RefundWay get backBy => hasAccount ? RefundWay.wallet : RefundWay.of(payMethod);

  /// "One stop before you", for a customer whose rider goes to another door first. Null when
  /// they come straight here.
  String? get stopsLabel => switch (stopsBefore) {
    _ when status != OrderStatus.pickedUp => null,
    0 => null,
    1 => 'One stop before you',
    final n => '$n stops before you',
  };

  /// Cash the rider must collect at the door. Nothing once the order is over.
  Money get cashToCollect =>
      status.isOpen && payMethod == PayMethod.cash && payStatus == PayStatus.due
      ? bill.payable
      : Money.zero;

  /// What the rider should have with them, because the customer pays with more than it costs.
  Money get changeToBring {
    final due = cashToCollect, note = payWith ?? due;
    return due.isPositive && note > due ? note - due : Money.zero;
  }

  /// [changeToBring] in words, for the rider before they leave. Null when they need none.
  String? get changeWords => changeToBring.isPositive
      ? 'Take $changeToBring change with you. They pay with $payWith.'
      : null;

  /// When it got [status]. Null when it never had it.
  DateTime? timeOf(OrderStatus status) {
    for (final e in events.reversed) {
      if (e.status == status) return e.at;
    }
    return null;
  }

  /// Whether it can get the status [next], see [nextStatuses]. A sale over the counter is over at
  /// once, but it can be taken back.
  bool canMoveTo(OrderStatus next) =>
      nextStatuses[status]!.contains(next) ||
      (isCounter && status == OrderStatus.delivered && next == OrderStatus.cancelled);

  /// Road from [at] to the door, in kilometres. Somebody beside the road from the shop joins it
  /// where it is nearest.
  double kmFrom(GeoPoint at) {
    final door = address?.at;
    if (door == null) return distanceKm;
    return path.length < 2 ? roadGuess(at, door) : pathKm(roadLeft(path, at));
  }

  /// When it should be at the door, as it looks at [now]: as planned, but no sooner than the
  /// rider can get there from where they are.
  DateTime? arrivesAt(DateTime now) {
    final planned = eta, at = riderAt;
    if (planned == null || at == null || status != OrderStatus.pickedUp) return planned;
    // Without the minute to park, or whoever is at the door would never be there.
    final soonest = now.add(rideTime(kmFrom(at)) - rideTime(0));
    return planned.isBefore(soonest) ? soonest : planned;
  }

  /// "Paracetamol 650, ORS sachet and 2 more".
  String get summary => shortList([for (final l in lines) l.name]);
}

/// The products in a bag that came back which nobody should buy after that: what belongs in the
/// fridge and rode through the heat, and what is out of date by now. The page that unpacks the
/// bag starts with these on "Throw away".
List<String> notForShelf(Order o, DateTime now) => [
  for (final l in o.lines)
    if (l.cold || l.batches.any((b) => b.expiredOn(now))) l.productId,
];

/// "Paracetamol 650, ORS sachet and 2 more".
String shortList(List<String> names) => names.length <= 2
    ? names.join(' and ')
    : '${names[0]}, ${names[1]} and ${names.length - 2} more';

/// What a customer comes back for, the most frequent first: the ids of five products at most.
/// Ten sachets bought once say less than one strip a month.
List<String> usualOf(Iterable<Order> orders, String customerId) {
  final times = <String, int>{}, last = <String, DateTime>{};
  for (final o in orders) {
    if (o.customer.id != customerId || o.status != OrderStatus.delivered) continue;
    for (final l in o.lines) {
      times.update(l.productId, (n) => n + 1, ifAbsent: () => 1);
      final at = last[l.productId];
      if (at == null || o.createdAt.isAfter(at)) last[l.productId] = o.createdAt;
    }
  }
  final ids = times.keys.toList()
    ..sort((a, b) {
      final more = times[b]! - times[a]!;
      return more != 0 ? more : last[b]!.compareTo(last[a]!);
    });
  return ids.take(5).toList();
}

/// The bags in [jobs] that a rider has with them, in the order in which they go to the doors:
/// where they are now, and then the one they collected first.
List<Order> stopsOf(Iterable<Order> jobs) {
  int since(Order o) => o.status == OrderStatus.arrived
      ? 0
      : o.timeOf(OrderStatus.pickedUp)?.millisecondsSinceEpoch ?? 0;
  return [...jobs.where((o) => o.isOut)]..sort((a, b) => since(a).compareTo(since(b)));
}

/// What a prescription is good for.
extension PrescriptionRules on Prescription {
  /// Whether its last day has passed. Before somebody approves it there is none.
  bool expiredOn(DateTime now) => validUntil != null && dayOf(now).isAfter(validUntil!);

  /// Whether a new order can go on it. One that the pharmacist has not seen yet counts.
  bool usableOn(DateTime now) => status != RxStatus.rejected && usedOn == null && !expiredOn(now);

  /// Whether the pharmacist has filled a basket from it.
  bool get hasSuggestion => suggested.isNotEmpty;

  /// Whether a pharmacist found this product on it, or the same medicine by another maker.
  bool lists(String productId, FindProduct find) =>
      covers.any((id) => _isAsGood(id, productId, find));

  /// Whether a pharmacist looked for this product on it and it is not there.
  bool misses(String productId, FindProduct find) =>
      lacks.any((id) => _isAsGood(id, productId, find));

  /// This prescription after somebody has looked for medicines on it: [found] says by product id
  /// whether they are there. That replaces what was noted about the same medicine before.
  Prescription withFound(Map<String, bool> found, FindProduct find) {
    List<String> noted(List<String> before, {required bool isThere}) => [
      ...before.where((id) => !found.keys.any((other) => _isAsGood(id, other, find))),
      for (final MapEntry(key: id, value: isOn) in found.entries)
        if (isOn == isThere) id,
    ];
    return copyWith(covers: noted(covers, isThere: true), lacks: noted(lacks, isThere: false));
  }

  /// How to take the product [id], also when the pharmacist wrote that down for the same medicine
  /// by another maker.
  Directions? directionsFor(String id, FindProduct find) =>
      directions[id] ??
      directions.entries.where((e) => _isAsGood(e.key, id, find)).firstOrNull?.value;

  /// Whether what is known about one product holds for another. When its strength is not on
  /// record, nobody can tell.
  static bool _isAsGood(String id, String other, FindProduct find) {
    if (id == other) return true;
    final a = find(id), b = find(other);
    return a != null && b != null && a.strength.isNotEmpty && a.isSameMedicine(b);
  }

  /// Why it is no good for an order on [now], for the customer who chose it. [medicines] are the
  /// names of what has to be on it, by product id, and [order] is the number of the order once it
  /// has one. Null when nothing speaks against it. A pharmacist may still have to look for some of
  /// the medicines on it: those for which [lists] says no.
  String? whyNotFor(
    Map<String, String> medicines,
    FindProduct find, {
    required DateTime now,
    String? order,
  }) {
    if (status == RxStatus.rejected) {
      return 'That prescription was not accepted. Please add another.';
    }
    if (usedOn != null && usedOn != order) {
      return 'That prescription was good for one order, and you used it for $usedOn. '
          'Please add a new one.';
    }
    if (expiredOn(now)) return 'That prescription has expired. Please add a new one.';
    final missing = [
      for (final MapEntry(key: id, value: name) in medicines.entries)
        if (misses(id, find)) name,
    ];
    if (missing.isEmpty) return null;
    final (are, them) = missing.length == 1 ? ('is', 'it') : ('are', 'them');
    final advice = missing.length == medicines.length
        ? 'Please add another one.'
        : order == null
        ? 'Order $them separately, with another one.'
        : 'Add one with everything on it, or ask us to take $them off the order.';
    return '${shortList(missing)} $are not on that prescription. $advice';
  }
}

/// Whether the shop may bring up [p] by itself to somebody who had it before. What a doctor chose
/// needs one of their [papers] that is good for it today, or one that waits for the pharmacist
/// with one of their [orders] of it. A paper that was good for one order only does not count any
/// more once an order has used it.
bool mayOfferAgain(
  Product p, {
  required Iterable<Prescription> papers,
  required Iterable<Order> orders,
  required FindProduct find,
  required DateTime now,
}) {
  if (p.mayPromote) return true;
  if (p.schedule.counterOnly) return false;
  bool isWaiting(Prescription rx) =>
      rx.status == RxStatus.pending &&
      orders.any((o) => o.prescriptionId == rx.id && o.onRx.containsKey(p.id));
  return papers.any((rx) => rx.usableOn(now) && (rx.lists(p.id, find) || isWaiting(rx)));
}

/// What in [order] a pharmacist still has to find on its prescription [rx]. As long as there is
/// something, the shop cannot accept it.
List<OrderLine> uncovered(Order order, Prescription? rx, FindProduct find) {
  final open = {...order.onRx}..removeWhere((id, _) => rx?.lists(id, find) ?? false);
  return [...order.lines.where((l) => open.containsKey(l.productId))];
}

/// What has to happen with the prescription of an order before the shop can go on with it.
enum RxNeed {
  /// All is well, or nothing on the order needs a prescription.
  nothing,

  /// A pharmacist has to look at it: for the first time, or for what is new on the order.
  check,

  /// The customer has to choose another one.
  another,
}

/// What has to happen with [rx], the prescription of [order], before the shop can go on. [rx] is
/// null for an order without one.
RxNeed rxNeedOf(Order order, Prescription? rx, FindProduct find) {
  final medicines = order.onRx;
  if (medicines.isEmpty) return RxNeed.nothing;
  if (rx == null) return RxNeed.another;
  // The shop has said yes to an accepted order, so that one only needs the paper itself.
  if (order.status != OrderStatus.placed) {
    return rx.status == RxStatus.approved ? RxNeed.nothing : RxNeed.check;
  }
  // It has to be good on the day of the order, however long that waits.
  final problem = rx.whyNotFor(medicines, find, now: order.createdAt, order: order.number);
  if (problem != null) return RxNeed.another;
  return uncovered(order, rx, find).isEmpty ? RxNeed.nothing : RxNeed.check;
}

/// The order that a pharmacist compares [rx] with: the first that waits for it, and before all
/// others one with something to look for on it.
Order? orderWaitingOn(Prescription rx, Iterable<Order> orders, FindProduct find) {
  final waiting = [
    for (final o in orders)
      if (o.prescriptionId == rx.id && o.status == OrderStatus.placed) o,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  return waiting.where((o) => rxNeedOf(o, rx, find) == RxNeed.check).firstOrNull ??
      waiting.firstOrNull;
}

/// One dose of a reminder on a given day.
typedef Dose = ({Reminder reminder, DateTime dueAt, DoseLog? log});

/// When the doses of a reminder are due, and how long the units at home last.
extension ReminderRules on Reminder {
  /// Whether its last day has passed on [day].
  bool isOverOn(DateTime day) => endsOn != null && dayOf(day).isAfter(dayOf(endsOn!));

  /// Whether it has a dose on [day]. Never while it is paused.
  bool dueOnDay(DateTime day) {
    final d = dayOf(day);
    if (!active || d.isBefore(dayOf(startsOn)) || isOverOn(d)) return false;
    return weekdays.isEmpty || weekdays.contains(d.weekday);
  }

  /// All times on [day] at which a dose is due.
  List<DateTime> dosesOn(DateTime day) => [
    if (dueOnDay(day))
      for (final m in times) DateTime(day.year, day.month, day.day, m ~/ 60, m % 60),
  ];

  /// The doses of [day] that still wait for an answer. [logs] are the answers of that day.
  ///
  /// A dose may have been taken at a time that this reminder does not have, because somebody
  /// changed it since, or because the phone is in another time zone. Such a dose stands for the
  /// nearest one, or the phone would ask for it twice. That only goes for less than three hours,
  /// because some medicines are taken that often. Once the day [isOver] it goes for any time, or
  /// changing a reminder would look like having missed it all along.
  List<DateTime> openOn(DateTime day, Iterable<DoseLog> logs, {bool isOver = false}) {
    final due = dosesOn(day), answers = {for (final log in logs) log.dueAt: log.state};
    final open = [
      for (final at in due)
        // Nobody could have been reminded before the reminder was there.
        if (!answers.containsKey(at) && at.isAfter(createdAt.subtract(const Duration(hours: 1))))
          at,
    ];
    for (final time in [...answers.keys.where((at) => !due.contains(at))]..sort()) {
      int apart(DateTime at) => at.difference(time).inMinutes.abs();
      final near = open.where(
        (at) => isOver || answers[time] == DoseState.taken && apart(at) < 3 * 60,
      );
      if (near.isNotEmpty) open.remove(near.reduce((a, b) => apart(b) <= apart(a) ? b : a));
    }
    return open;
  }

  /// Whether it is time to buy more. Never when nobody counts the units.
  bool get needsRefill => stockLeft != null && stockLeft! <= refillAt;

  /// How many units a dose uses: 2 for "2 tablets", and also for "1½ tablets", so nobody runs
  /// out sooner than the count says. Medicines that are not counted out by the piece, such as
  /// syrups, count one unit a dose.
  int get unitsPerDose {
    const byThePiece = {DosageForm.tablet, DosageForm.capsule, DosageForm.sachet};
    if (!byThePiece.contains(form)) return 1;
    // "500 mg" is a strength, not a count, so the word after the number matters.
    final count = RegExp(
      r'^(\d{1,2})(\s*[¼½¾]|\s+\d/\d|[.,]\d+)?\s*(?:$|x\b|tab|cap|pill|sachet)',
      caseSensitive: false,
    ).firstMatch(dose.trim());
    if (count == null) return 1;
    return max(1, int.parse(count[1]!) + (count[2] == null ? 0 : 1));
  }

  /// How many days the units at home last. Null when nobody counts them.
  int? get daysLeft {
    final left = stockLeft;
    if (left == null || times.isEmpty) return null;
    final perWeek = unitsPerDose * times.length * (weekdays.isEmpty ? 7 : weekdays.length);
    return left * 7 ~/ perWeek;
  }
}

/// How much of a medicine the pharmacist can write down for one time of the day.
const doseAmounts = [0.0, 0.5, 1.0, 2.0];

/// When people take what is written for the morning, noon and night, in minutes after midnight.
const usualTimes = [8 * 60, 13 * 60, 21 * 60];

/// The words on a doctor's paper, and the same in full for whoever takes the medicine. They only
/// ever repeat the paper.
extension DirectionsRules on Directions {
  /// In the order of [usualTimes].
  List<double> get amounts => [morning, noon, night];

  /// Whether there is anything to be reminded of: some medicines are only taken when needed.
  bool get hasTimes => amounts.any((a) => a > 0);

  /// Whether it says nothing. A meal or a number of days means nothing by itself.
  bool get isEmpty => !hasTimes && note.isEmpty;

  /// "1-0-1, after food, 5 days".
  String get short => [
    if (hasTimes) amounts.map(_amount).join('-'),
    if (meal != MealTiming.any) meal.label.toLowerCase(),
    if (days case final n?) '$n ${n == 1 ? 'day' : 'days'}',
    if (note.isNotEmpty) note,
  ].join(', ');

  /// "1 in the morning and 1 at night, after food, for 5 days".
  String get words {
    const when = ['in the morning', 'at noon', 'at night'];
    final parts = [
      for (final (i, a) in amounts.indexed)
        if (a > 0) '${_amount(a)} ${when[i]}',
    ];
    final last = parts.isEmpty ? null : parts.removeLast();
    return [
      if (last != null) parts.isEmpty ? last : '${parts.join(', ')} and $last',
      if (meal != MealTiming.any) meal.label.toLowerCase(),
      if (days case final n?) 'for $n ${n == 1 ? 'day' : 'days'}' else if (hasTimes) 'every day',
      if (note.isNotEmpty) note,
    ].join(', ');
  }

  static String _amount(double a) => a == 0.5 ? '½' : '${a.round()}';
}

/// How many tablets, capsules or sachets a pack holds, read from words such as "Strip of 15
/// chewable tablets" or "2 strips of 10 tablets". Null for anything that is not counted out.
int? unitsInPack(Product p) {
  final m = RegExp(
    r'(?:(\d{1,3}) +[a-z]+ +of +)?(\d{1,3}(?:,?\d{3})?) +(?:[a-z]+ +)?(?:tablet|capsule|sachet)',
    caseSensitive: false,
  ).firstMatch(p.pack);
  return m == null ? null : int.parse(m[1] ?? '1') * int.parse(m[2]!.replaceAll(',', ''));
}

/// The topic of a ticket that the shop answers instead of support. Only a pharmacist can say
/// something about a medicine.
const pharmacistTopic = 'Medicine';

/// Who has to answer in a conversation, and what is unread.
extension ChatThreadRules on ChatThread {
  ChatMessage? get last => messages.isEmpty ? null : messages.last;

  /// Whether it is a ticket about something that somebody else wrote. It is for the admins alone:
  /// only they can hide a review or block a person, and it can be about anybody else of the team.
  bool get isReport => reportedId != null;

  /// Whether it is a ticket that the shop answers and not support.
  bool get isForPharmacist => kind == ThreadKind.support && topic == pharmacistTopic && !isReport;

  /// How many messages of others came after [userId] looked at it last.
  int unreadFor(String userId) {
    final seen = readAt[userId] ?? 0;
    return messages.where((m) => m.senderId != userId && m.at.millisecondsSinceEpoch > seen).length;
  }
}

/// The clock on the wall of the shop. A phone can be in another time zone, and the shop opens and
/// delivers by its own clock wherever somebody orders from.
final class _ShopClock {
  _ShopClock(ShopSettings shop, DateTime now)
    : _offset = shop.utcOffset == now.timeZoneOffset.inMinutes ? null : shop.utcOffset;

  /// In minutes ahead of UTC. Null when this device shows the same time and can go by its own.
  final int? _offset;

  /// What it shows at [moment].
  DateTime at(DateTime moment) =>
      _offset == null ? moment : moment.toUtc().add(Duration(minutes: _offset));

  /// The moment when it is [minutes] past the midnight in which [day] begins.
  DateTime when(DateTime day, int minutes) => _offset == null
      ? DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60)
      : DateTime.utc(day.year, day.month, day.day, 0, minutes - _offset).toLocal();
}

/// When the shop is open and where it delivers. All hours go by the clock in the shop.
extension ShopSettingsRules on ShopSettings {
  /// What the clock in the shop shows at [now], for a phone in another time zone. Null when it
  /// is the same as here.
  DateTime? otherClock(DateTime now) {
    final clock = _ShopClock(this, now);
    return clock._offset == null ? null : clock.at(now);
  }

  /// What the clock here shows when the one in the shop shows [minutes], such as [closesAt]. Both
  /// are minutes after midnight.
  int timeHere(int minutes, DateTime now) => otherClock(now) == null
      ? minutes
      : (minutes - utcOffset! + now.timeZoneOffset.inMinutes) % (24 * 60);

  /// Open now: the shutter is up and the clock is inside opening hours.
  bool openOn(DateTime now) => open && withinHours(now);

  /// Whether the shutter is up. On a day off it is down by itself.
  bool shutterUpOn(DateTime now) => open && opensOnDay(shopDayOf(now));

  /// Whether the shop should be open by its hours and days off. The shutter does not count here.
  bool withinHours(DateTime now) {
    final there = _ShopClock(this, now).at(now), m = there.hour * 60 + there.minute;
    final inHours = opensAt <= closesAt
        ? m >= opensAt && m < closesAt
        : m >= opensAt || m < closesAt;
    return inHours && opensOnDay(shopDayOf(now));
  }

  /// Whether the shop opens on [day] at all.
  bool opensOnDay(DateTime day) {
    bool isIn(List<DateTime> days) => days.any((d) => dayOf(d) == dayOf(day));
    return isIn(openDates) || !closedWeekdays.contains(day.weekday) && !isIn(closedDates);
  }

  /// The day that [now] belongs to in the shop: hours that run past midnight are still those of
  /// the evening before.
  DateTime shopDayOf(DateTime now) {
    final there = _ShopClock(this, now).at(now);
    final isLate = closesAt < opensAt && there.hour * 60 + there.minute < closesAt;
    return DateTime(there.year, there.month, there.day - (isLate ? 1 : 0));
  }

  /// When the shop opens next by its hours and its days off. Null within its hours, when only the
  /// shopkeeper knows how long the shutter stays down.
  DateTime? nextOpening(DateTime now) {
    if (withinHours(now)) return null;
    final clock = _ShopClock(this, now), today = clock.at(now);
    for (var d = 0; d < _daysAhead; d++) {
      final opens = clock.when(DateTime(today.year, today.month, today.day + d), opensAt);
      if (opens.isAfter(now) && opensOnDay(clock.at(opens))) return opens;
    }
    return null;
  }

  /// Whether [to] is inside the delivery area, measured in a straight line.
  bool delivers(GeoPoint to) => at.kmTo(to) <= radiusKm;

  /// Whether the owner has said where the shop is. A new one starts in the sea off Africa.
  /// Nobody can order until it has moved from there.
  bool get onTheMap => at != const GeoPoint(0, 0);
}

/// Most days that can be marked as holidays at the same time.
const maxHolidays = 60;

/// How far ahead anybody looks for a day on which the shop is open.
const _daysAhead = 31;

/// Open orders that were promised for [day]. Whoever wants to close the shop on it talks to these
/// people first.
List<Order> promisedFor(DateTime day, Iterable<Order> orders) => [
  for (final o in orders)
    if (o.status.isOpen && o.isScheduled && dayOf(o.slot!.start) == dayOf(day)) o,
];

/// Two-hour delivery windows a customer can choose from over the next three days on which the
/// shop is open. The first window starts at least an hour from [now].
List<DeliverySlot> slotsFrom(ShopSettings shop, DateTime now, {int days = 3}) {
  const window = 120;
  final slots = <DeliverySlot>[];
  final clock = _ShopClock(shop, now), today = clock.at(now);
  // A shop open past midnight closes on the next day, so last night's hours still count.
  final overnight = shop.closesAt < shop.opensAt;
  final closesAt = overnight ? shop.closesAt + 24 * 60 : shop.closesAt;
  for (var d = overnight ? -1 : 0, open = 0; open < days && d < _daysAhead; d++) {
    final day = DateTime(today.year, today.month, today.day + d);
    if (!shop.opensOnDay(day)) continue;
    if (d >= 0) open++;
    for (var m = shop.opensAt; m + window <= closesAt; m += window) {
      final start = clock.when(day, m);
      if (start.isBefore(now.add(const Duration(hours: 1)))) continue;
      slots.add(
        DeliverySlot(
          kind: SlotKind.scheduled,
          start: start,
          end: start.add(const Duration(minutes: window)),
        ),
      );
    }
  }
  return slots;
}

/// About how many kilometres of road lie between two places when nobody has worked out the way:
/// roads run about a third longer than the straight line.
double roadGuess(GeoPoint from, GeoPoint to) => from.kmTo(to) * 1.35;

/// Minutes from the shop's yes to the customer's door for [km] of road.
int etaMinutes(double km) => 12 + (km * 3.5).ceil();

/// Time on the road for [km], with a minute to park. The packing is already done.
Duration rideTime(double km) => Duration(seconds: (km * 3.5 * 60).round() + 60);
