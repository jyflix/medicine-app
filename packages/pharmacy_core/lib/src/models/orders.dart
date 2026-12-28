// Orders and everything that is on them, prescriptions, and the ledger with the money and points of
// people.

import '../enums.dart';
import '../geo.dart';
import '../json.dart';
import '../money.dart';
import 'catalog.dart';
import 'people.dart';

/// How many units of a batch went into an order line, for the bill and for restocking.
final class BatchUse {
  const BatchUse({
    required this.batchNo,
    required this.expiry,
    required this.qty,
    this.back = 0,
    this.cost,
    this.recalled = false,
  });

  factory BatchUse.fromJson(Json j) => BatchUse(
    batchNo: j.str('batchNo'),
    expiry: j.date('expiry'),
    qty: j.integer('qty'),
    back: j.integer('back', or: 0),
    cost: j.moneyOrNull('cost'),
    recalled: j.flag('recalled', or: false),
  );

  final String batchNo;
  final DateTime expiry;
  final int qty;

  /// How many of them the customer brought back, and the shop put on the shelf again.
  final int back;

  /// What the shop had paid for each of them, as [StockBatch.cost] says it.
  final Money? cost;

  /// Whether the batch was recalled after its units went into the order. It says so here too,
  /// because customers and riders do not have the shelves on their phones.
  final bool recalled;

  Json toJson() => {
    'batchNo': batchNo,
    'expiry': expiry.millisecondsSinceEpoch,
    'qty': qty,
    if (back != 0) 'back': back,
    if (cost != null) 'cost': cost!.minor,
    if (recalled) 'recalled': true,
  };

  BatchUse copyWith({
    String? batchNo,
    DateTime? expiry,
    int? qty,
    int? back,
    Money? Function()? cost,
    bool? recalled,
  }) => BatchUse(
    batchNo: batchNo ?? this.batchNo,
    expiry: expiry ?? this.expiry,
    qty: qty ?? this.qty,
    back: back ?? this.back,
    cost: cost == null ? this.cost : cost(),
    recalled: recalled ?? this.recalled,
  );
}

/// Somebody who was handed packs of a batch, at the door or over the counter.
final class BatchBuyer {
  const BatchBuyer({
    required this.orderId,
    required this.number,
    required this.name,
    required this.phone,
    required this.qty,
    required this.at,
    required this.told,
  });

  factory BatchBuyer.fromJson(Json j) => BatchBuyer(
    orderId: j.str('orderId'),
    number: j.str('number'),
    name: j.str('name'),
    phone: j.str('phone'),
    qty: j.integer('qty'),
    at: j.date('at'),
    told: j.pick('told', Told.values),
  );

  final String orderId;

  /// The number of the order or bill, such as P-1042.
  final String number;
  final String name;

  /// Empty when nobody asked for it at the counter.
  final String phone;

  /// How many packs of the batch they got.
  final int qty;

  /// When they got them.
  final DateTime at;

  /// Always [Told.no] while the batch is not recalled.
  final Told told;

  Json toJson() => {
    'orderId': orderId,
    'number': number,
    'name': name,
    'phone': phone,
    'qty': qty,
    'at': at.millisecondsSinceEpoch,
    'told': told.name,
  };
}

/// A product as it was when ordered. Later catalogue edits do not change it.
final class OrderLine implements Scheduled {
  const OrderLine({
    required this.productId,
    required this.name,
    this.maker = '',
    required this.pack,
    required this.form,
    required this.colorA,
    required this.colorB,
    required this.qty,
    required this.price,
    required this.mrp,
    bool needsRx = false,
    Schedule? schedule,
    this.cold = false,
    this.gstPercent = 5,
    this.packed = false,
    this.batches = const [],
  }) : schedule = schedule ?? (needsRx ? Schedule.h : Schedule.none);

  factory OrderLine.fromJson(Json j) => OrderLine(
    productId: j.str('productId'),
    name: j.str('name'),
    maker: j.str('maker', or: ''),
    pack: j.str('pack'),
    form: j.pick('form', DosageForm.values),
    colorA: j.integer('colorA'),
    colorB: j.integer('colorB'),
    qty: j.integer('qty'),
    price: j.money('price'),
    mrp: j.money('mrp'),
    needsRx: j.flag('needsRx', or: false),
    schedule: j.pickOrNull('schedule', Schedule.values),
    cold: j.flag('cold', or: false),
    gstPercent: j.integer('gstPercent', or: 5),
    packed: j.flag('packed', or: false),
    batches: j.list('batches', BatchUse.fromJson),
  );

  /// Empty for a rider who may not see what is in the bag.
  final String productId;
  @override
  final String name;

  /// Empty when the order does not say.
  final String maker;
  final String pack;
  final DosageForm form;
  final int colorA;
  final int colorB;
  final int qty;

  /// What one pack costs, with GST.
  final Money price;

  /// The price that is printed on a pack.
  final Money mrp;
  @override
  final Schedule schedule;
  bool get needsRx => schedule.needsRx;

  /// Belongs in the fridge.
  final bool cold;
  final int gstPercent;

  /// Ticked off by the shopkeeper while packing.
  final bool packed;

  /// Which packs were taken off the shelf for it.
  final List<BatchUse> batches;

  Json toJson() => {
    'productId': productId,
    'name': name,
    if (maker.isNotEmpty) 'maker': maker,
    'pack': pack,
    'form': form.name,
    'colorA': colorA,
    'colorB': colorB,
    'qty': qty,
    'price': price.minor,
    'mrp': mrp.minor,
    'needsRx': needsRx,
    if (schedule.namesDoctor) 'schedule': schedule.name,
    if (cold) 'cold': true,
    'gstPercent': gstPercent,
    'packed': packed,
    'batches': [for (final e in batches) e.toJson()],
  };

  OrderLine copyWith({
    String? productId,
    String? name,
    String? maker,
    String? pack,
    DosageForm? form,
    int? colorA,
    int? colorB,
    int? qty,
    Money? price,
    Money? mrp,
    bool? needsRx,
    Schedule? schedule,
    bool? cold,
    int? gstPercent,
    bool? packed,
    List<BatchUse>? batches,
  }) => OrderLine(
    productId: productId ?? this.productId,
    name: name ?? this.name,
    maker: maker ?? this.maker,
    pack: pack ?? this.pack,
    form: form ?? this.form,
    colorA: colorA ?? this.colorA,
    colorB: colorB ?? this.colorB,
    qty: qty ?? this.qty,
    price: price ?? this.price,
    mrp: mrp ?? this.mrp,
    needsRx: needsRx ?? this.needsRx,
    schedule: schedule ?? (needsRx == null || needsRx == this.needsRx ? this.schedule : null),
    cold: cold ?? this.cold,
    gstPercent: gstPercent ?? this.gstPercent,
    packed: packed ?? this.packed,
    batches: batches ?? this.batches,
  );
}

/// The money side of an order. See `quote()` for how it is worked out.
final class Bill {
  const Bill({
    required this.mrpTotal,
    required this.subtotal,
    this.couponId,
    this.couponCode,
    this.couponPercent = 0,
    this.couponOff = Money.zero,
    this.pointsUsed = 0,
    this.pointsOff = Money.zero,
    this.deliveryFee = Money.zero,
    this.deliveryOff = Money.zero,
    this.expressFee = Money.zero,
    this.handlingFee = Money.zero,
    this.tip = Money.zero,
    this.roundOff = Money.zero,
    required this.total,
    this.walletUsed = Money.zero,
    this.gstIncluded = Money.zero,
  });

  factory Bill.fromJson(Json j) => Bill(
    mrpTotal: j.money('mrpTotal'),
    subtotal: j.money('subtotal'),
    couponId: j.strOrNull('couponId'),
    couponCode: j.strOrNull('couponCode'),
    couponPercent: j.integer('couponPercent', or: 0),
    couponOff: j.money('couponOff', or: Money.zero),
    pointsUsed: j.integer('pointsUsed', or: 0),
    pointsOff: j.money('pointsOff', or: Money.zero),
    deliveryFee: j.money('deliveryFee', or: Money.zero),
    deliveryOff: j.money('deliveryOff', or: Money.zero),
    expressFee: j.money('expressFee', or: Money.zero),
    handlingFee: j.money('handlingFee', or: Money.zero),
    tip: j.money('tip', or: Money.zero),
    roundOff: j.money('roundOff', or: Money.zero),
    total: j.money('total'),
    walletUsed: j.money('walletUsed', or: Money.zero),
    gstIncluded: j.money('gstIncluded', or: Money.zero),
  );

  /// Sum of printed prices.
  final Money mrpTotal;

  /// Sum of shop prices.
  final Money subtotal;

  /// The coupon on it, null without one. The id tells coupons apart that had the same code one
  /// after the other.
  final String? couponId;
  final String? couponCode;

  /// The percentage [couponOff] was worked out from. 0 for any other kind of coupon.
  final int couponPercent;

  /// What the coupon takes off [subtotal]. A code for free delivery takes off [deliveryOff]
  /// instead.
  final Money couponOff;

  /// How many points paid for a part of it. They were worth [pointsOff].
  final int pointsUsed;
  final Money pointsOff;

  /// Zero when delivery is free.
  final Money deliveryFee;

  /// What delivery would have cost without a code that makes it free. It is not in [deliveryFee].
  final Money deliveryOff;

  /// For an order that is wanted as soon as possible.
  final Money expressFee;

  /// A flat fee on every order that is delivered.
  final Money handlingFee;

  /// For the rider, who gets all of it with the delivery.
  final Money tip;

  /// What makes [total] a whole amount: up to half a unit more or less.
  final Money roundOff;

  /// What the order costs: [subtotal] without [couponOff] and [pointsOff], and with the fees, [tip]
  /// and [roundOff] on top.
  final Money total;

  /// Part of [total] paid from the customer's wallet.
  final Money walletUsed;

  /// GST already inside the prices, shown on the invoice.
  final Money gstIncluded;

  Json toJson() => {
    'mrpTotal': mrpTotal.minor,
    'subtotal': subtotal.minor,
    if (couponId != null) 'couponId': couponId,
    if (couponCode != null) 'couponCode': couponCode,
    if (couponPercent != 0) 'couponPercent': couponPercent,
    'couponOff': couponOff.minor,
    'pointsUsed': pointsUsed,
    'pointsOff': pointsOff.minor,
    'deliveryFee': deliveryFee.minor,
    if (!deliveryOff.isZero) 'deliveryOff': deliveryOff.minor,
    'expressFee': expressFee.minor,
    'handlingFee': handlingFee.minor,
    'tip': tip.minor,
    if (!roundOff.isZero) 'roundOff': roundOff.minor,
    'total': total.minor,
    'walletUsed': walletUsed.minor,
    'gstIncluded': gstIncluded.minor,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(couponCode: () => null)`.
  Bill copyWith({
    Money? mrpTotal,
    Money? subtotal,
    String? Function()? couponId,
    String? Function()? couponCode,
    int? couponPercent,
    Money? couponOff,
    int? pointsUsed,
    Money? pointsOff,
    Money? deliveryFee,
    Money? deliveryOff,
    Money? expressFee,
    Money? handlingFee,
    Money? tip,
    Money? roundOff,
    Money? total,
    Money? walletUsed,
    Money? gstIncluded,
  }) => Bill(
    mrpTotal: mrpTotal ?? this.mrpTotal,
    subtotal: subtotal ?? this.subtotal,
    couponId: couponId == null ? this.couponId : couponId(),
    couponCode: couponCode == null ? this.couponCode : couponCode(),
    couponPercent: couponPercent ?? this.couponPercent,
    couponOff: couponOff ?? this.couponOff,
    pointsUsed: pointsUsed ?? this.pointsUsed,
    pointsOff: pointsOff ?? this.pointsOff,
    deliveryFee: deliveryFee ?? this.deliveryFee,
    deliveryOff: deliveryOff ?? this.deliveryOff,
    expressFee: expressFee ?? this.expressFee,
    handlingFee: handlingFee ?? this.handlingFee,
    tip: tip ?? this.tip,
    roundOff: roundOff ?? this.roundOff,
    total: total ?? this.total,
    walletUsed: walletUsed ?? this.walletUsed,
    gstIncluded: gstIncluded ?? this.gstIncluded,
  );
}

/// The time in which an order should arrive. That of an express order goes from the moment it was
/// placed to the first estimate of its arrival.
final class DeliverySlot {
  const DeliverySlot({required this.kind, required this.start, required this.end});

  factory DeliverySlot.fromJson(Json j) => DeliverySlot(
    kind: j.pick('kind', SlotKind.values),
    start: j.date('start'),
    end: j.date('end'),
  );

  final SlotKind kind;
  final DateTime start;
  final DateTime end;

  Json toJson() => {
    'kind': kind.name,
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
  };

  DeliverySlot copyWith({SlotKind? kind, DateTime? start, DateTime? end}) =>
      DeliverySlot(kind: kind ?? this.kind, start: start ?? this.start, end: end ?? this.end);
}

/// One step in the life of an order: the status it got, and when.
final class OrderEvent {
  const OrderEvent({required this.status, required this.at, this.note = '', this.byUserId = ''});

  factory OrderEvent.fromJson(Json j) => OrderEvent(
    status: j.pick('status', OrderStatus.values),
    at: j.date('at'),
    note: j.str('note', or: ''),
    byUserId: j.str('byUserId', or: ''),
  );

  final OrderStatus status;
  final DateTime at;

  /// Why it was cancelled or could not be delivered. Empty for all other steps.
  final String note;

  /// Who did it. Empty when you may not see it.
  final String byUserId;

  Json toJson() => {
    'status': status.name,
    'at': at.millisecondsSinceEpoch,
    'note': note,
    'byUserId': byUserId,
  };

  OrderEvent copyWith({OrderStatus? status, DateTime? at, String? note, String? byUserId}) =>
      OrderEvent(
        status: status ?? this.status,
        at: at ?? this.at,
        note: note ?? this.note,
        byUserId: byUserId ?? this.byUserId,
      );
}

/// A person as the other side of an order sees them.
final class Contact {
  const Contact({
    required this.id,
    required this.name,
    required this.phone,
    this.detail = '',
    this.rating = 0,
  });

  factory Contact.fromJson(Json j) => Contact(
    id: j.str('id'),
    name: j.str('name'),
    phone: j.str('phone'),
    detail: j.str('detail', or: ''),
    rating: j.number('rating', or: 0),
  );

  /// Id of the account. Empty without one, and when you may not see it.
  final String id;
  final String name;

  /// Empty when there is none, and when you may not see it.
  final String phone;

  /// Vehicle and plate for riders, empty otherwise.
  final String detail;

  /// Average stars of a rider. 0 before the first ones, and for customers.
  final double rating;

  Json toJson() => {'id': id, 'name': name, 'phone': phone, 'detail': detail, 'rating': rating};

  Contact copyWith({String? id, String? name, String? phone, String? detail, double? rating}) =>
      Contact(
        id: id ?? this.id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        detail: detail ?? this.detail,
        rating: rating ?? this.rating,
      );
}

/// What a customer thought of a delivery. An order can be rated once.
final class OrderRating {
  const OrderRating({
    required this.shopStars,
    required this.riderStars,
    this.comment = '',
    required this.at,
  });

  factory OrderRating.fromJson(Json j) => OrderRating(
    shopStars: j.integer('shopStars'),
    riderStars: j.integer('riderStars'),
    comment: j.str('comment', or: ''),
    at: j.date('at'),
  );

  /// From 1 to 5, like [riderStars].
  final int shopStars;
  final int riderStars;
  final String comment;
  final DateTime at;

  Json toJson() => {
    'shopStars': shopStars,
    'riderStars': riderStars,
    'comment': comment,
    'at': at.millisecondsSinceEpoch,
  };

  OrderRating copyWith({int? shopStars, int? riderStars, String? comment, DateTime? at}) =>
      OrderRating(
        shopStars: shopStars ?? this.shopStars,
        riderStars: riderStars ?? this.riderStars,
        comment: comment ?? this.comment,
        at: at ?? this.at,
      );
}

/// Money, points or both that went back for an order, and how.
final class Refund {
  const Refund({
    required this.at,
    required this.amount,
    this.points = 0,
    required this.how,
    this.reason = '',
    this.byUserId = '',
    this.byName = '',
    this.items = const [],
    this.restocked = false,
  });

  factory Refund.fromJson(Json j) => Refund(
    at: j.date('at'),
    amount: j.money('amount'),
    points: j.integer('points', or: 0),
    how: j.pick('how', RefundWay.values),
    reason: j.str('reason', or: ''),
    byUserId: j.str('byUserId', or: ''),
    byName: j.str('byName', or: ''),
    items: j.list('items', CartItem.fromJson),
    restocked: j.flag('restocked', or: false),
  );

  final DateTime at;
  final Money amount;

  /// Points that went back with it, because the order had used them.
  final int points;
  final RefundWay how;

  /// Empty when nobody wrote it down.
  final String reason;

  /// Who gave it back. Empty when you may not see it.
  final String byUserId;
  final String byName;

  /// The packs it was for. Empty when it was not about single items.
  final List<CartItem> items;

  /// Whether [items] went back on the shelf.
  final bool restocked;

  Json toJson() => {
    'at': at.millisecondsSinceEpoch,
    'amount': amount.minor,
    if (points != 0) 'points': points,
    'how': how.name,
    if (reason.isNotEmpty) 'reason': reason,
    if (byUserId.isNotEmpty) 'byUserId': byUserId,
    if (byName.isNotEmpty) 'byName': byName,
    if (items.isNotEmpty) 'items': [for (final e in items) e.toJson()],
    if (restocked) 'restocked': true,
  };

  Refund copyWith({
    DateTime? at,
    Money? amount,
    int? points,
    RefundWay? how,
    String? reason,
    String? byUserId,
    String? byName,
    List<CartItem>? items,
    bool? restocked,
  }) => Refund(
    at: at ?? this.at,
    amount: amount ?? this.amount,
    points: points ?? this.points,
    how: how ?? this.how,
    reason: reason ?? this.reason,
    byUserId: byUserId ?? this.byUserId,
    byName: byName ?? this.byName,
    items: items ?? this.items,
    restocked: restocked ?? this.restocked,
  );
}

/// Something else that the shop can send in place of an item it does not have. The customer says
/// yes or no.
final class ItemOffer {
  const ItemOffer({
    required this.productId,
    required this.insteadId,
    required this.qty,
    required this.price,
    required this.until,
  });

  factory ItemOffer.fromJson(Json j) => ItemOffer(
    productId: j.str('productId'),
    insteadId: j.str('insteadId'),
    qty: j.integer('qty'),
    price: j.money('price'),
    until: j.date('until'),
  );

  /// The item on the order that is missing.
  final String productId;

  /// The product that would come in its place, [qty] packs of it.
  final String insteadId;
  final int qty;

  /// For one pack. It holds, whatever happens to prices in the meantime.
  final Money price;

  /// Without an answer by then the item is left out.
  final DateTime until;

  Json toJson() => {
    'productId': productId,
    'insteadId': insteadId,
    'qty': qty,
    'price': price.minor,
    'until': until.millisecondsSinceEpoch,
  };
}

/// An order, from placing it to long after it was delivered. A sale over the counter is one too,
/// and starts out as delivered. `viewOf` decides what each role sees of it.
final class Order implements Entity {
  const Order({
    required this.id,
    required this.number,
    this.channel = OrderChannel.app,
    required this.customer,
    required this.lines,
    required this.bill,
    required this.payMethod,
    this.payStatus = PayStatus.due,
    this.payWith,
    this.tillCash,
    this.address,
    this.slot,
    this.status = OrderStatus.placed,
    this.events = const [],
    this.prescriptionId,
    this.patientName = '',
    this.doctorName = '',
    this.doctorAddress = '',
    this.checkedBy = '',
    this.rider,
    this.pickupCode,
    this.deliveryCode,
    this.declinedBy = const [],
    this.riderHereAt,
    this.riderAt,
    this.riderHeading = 0,
    this.stopsBefore = 0,
    this.path = const [],
    this.distanceKm = 0,
    this.riderPay = Money.zero,
    this.customerNote = '',
    this.shopNote = '',
    this.offer,
    this.cancelReason = '',
    this.comingBack = false,
    this.backAt,
    this.refunded = Money.zero,
    this.refunds = const [],
    this.rating,
    this.eta,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Order.fromJson(Json j) => Order(
    id: j.str('id'),
    number: j.str('number'),
    channel: j.pick('channel', OrderChannel.values, or: OrderChannel.app),
    customer: j.obj('customer', Contact.fromJson),
    lines: j.list('lines', OrderLine.fromJson),
    bill: j.obj('bill', Bill.fromJson),
    payMethod: j.pick('payMethod', PayMethod.values),
    payStatus: j.pick('payStatus', PayStatus.values, or: PayStatus.due),
    payWith: j.moneyOrNull('payWith'),
    tillCash: j.objOrNull('tillCash', (c) => (at: c.date('at'), amount: c.money('amount'))),
    address: j.objOrNull('address', Address.fromJson),
    slot: j.objOrNull('slot', DeliverySlot.fromJson),
    status: j.pick('status', OrderStatus.values, or: OrderStatus.placed),
    events: j.list('events', OrderEvent.fromJson),
    prescriptionId: j.strOrNull('prescriptionId'),
    patientName: j.str('patientName', or: ''),
    doctorName: j.str('doctorName', or: ''),
    doctorAddress: j.str('doctorAddress', or: ''),
    checkedBy: j.str('checkedBy', or: ''),
    rider: j.objOrNull('rider', Contact.fromJson),
    pickupCode: j.strOrNull('pickupCode'),
    deliveryCode: j.strOrNull('deliveryCode'),
    declinedBy: j.strings('declinedBy'),
    riderHereAt: j.dateOrNull('riderHereAt'),
    riderAt: j.objOrNull('riderAt', GeoPoint.fromJson),
    riderHeading: j.number('riderHeading', or: 0),
    stopsBefore: j.integer('stopsBefore', or: 0),
    path: j.list('path', GeoPoint.fromJson),
    distanceKm: j.number('distanceKm', or: 0),
    riderPay: j.money('riderPay', or: Money.zero),
    customerNote: j.str('customerNote', or: ''),
    shopNote: j.str('shopNote', or: ''),
    offer: j.objOrNull('offer', ItemOffer.fromJson),
    cancelReason: j.str('cancelReason', or: ''),
    comingBack: j.flag('comingBack', or: false),
    backAt: j.dateOrNull('backAt'),
    refunded: j.money('refunded', or: Money.zero),
    refunds: _refundsOf(j),
    rating: j.objOrNull('rating', OrderRating.fromJson),
    eta: j.dateOrNull('eta'),
    createdAt: j.date('createdAt'),
    updatedAt: j.date('updatedAt'),
  );

  /// Some stored orders only have the sum. It counts as one refund on the day they last changed.
  static List<Refund> _refundsOf(Json j) {
    final known = j.list('refunds', Refund.fromJson), sum = j.money('refunded', or: Money.zero);
    if (known.isNotEmpty || sum.isZero) return known;
    final paid = j.pick('payMethod', PayMethod.values);
    final isCounter = j.str('channel', or: '') == OrderChannel.counter.name;
    return [
      Refund(
        at: j.date('updatedAt'),
        amount: sum,
        how: isCounter ? RefundWay.of(paid) : RefundWay.wallet,
      ),
    ];
  }

  @override
  final String id;

  /// Short number people read out, such as "P-1042".
  final String number;
  final OrderChannel channel;

  /// Who gets it. For a delivery the name and the number are those on the address, which can be
  /// different from those of the account.
  final Contact customer;
  final List<OrderLine> lines;
  final Bill bill;

  /// How it was paid. While something is due, how the customer wants to pay.
  final PayMethod payMethod;
  final PayStatus payStatus;

  /// What the customer said they will hand over in cash. Null when they did not say.
  final Money? payWith;

  /// Cash that the customer brought to the shop for a delivery. It is in the drawer and not with a
  /// rider.
  final ({DateTime at, Money amount})? tillCash;

  /// Null for counter sales.
  final Address? address;

  /// Null for counter sales.
  final DeliverySlot? slot;
  final OrderStatus status;

  /// The steps it went through, oldest first.
  final List<OrderEvent> events;

  /// The prescription for what needs one. Null for counter sales and orders by phone, where the
  /// shop saw the paper itself.
  final String? prescriptionId;

  /// Who the prescription medicines are for, who prescribed them ([doctorName]) and which
  /// pharmacist saw the paper ([checkedBy]). The prescription register is made from these, and has
  /// to outlive both the prescription and the account.
  ///
  /// They are written down when the medicines are handed over, or at once for a counter sale and an
  /// order by phone. In all other cases they are empty.
  final String patientName;
  final String doctorName;

  /// Always there when a medicine on Schedule H1 or X was handed over.
  final String doctorAddress;
  final String checkedBy;

  /// Null until a rider has the job. The customer sees the phone number for as long as the order is
  /// open.
  final Contact? rider;

  /// Shown to the shopkeeper; the rider asks for it when collecting. Null when you may not see it.
  final String? pickupCode;

  /// Shown to the customer; the rider asks for it at the door. Null when you may not see it.
  final String? deliveryCode;

  /// Ids of the riders who said no to this job.
  final List<String> declinedBy;

  /// Since when the rider has been at the counter to collect it. Null before, and again as soon
  /// as they have it.
  final DateTime? riderHereAt;

  /// Where the rider is, from collecting the order until handing it over.
  final GeoPoint? riderAt;

  /// Where the rider is heading, in degrees, 0 = north.
  final double riderHeading;

  /// How many doors the rider goes to before this one, while the order is on its way.
  final int stopsBefore;

  /// Road path from the shop to the customer. Empty means draw a direct line.
  final List<GeoPoint> path;

  /// Road from the shop to the customer. 0 for counter sales.
  final double distanceKm;

  /// What the rider earns for this job, before tip.
  final Money riderPay;

  /// What the customer wrote to the shop and the rider.
  final String customerNote;

  /// What the shop wrote to the customer.
  final String shopNote;

  /// What the shop has asked the customer, as long as nobody has answered.
  final ItemOffer? offer;

  /// Why it was cancelled or could not be delivered.
  final String cancelReason;

  /// It could not be delivered and the rider still has the bag. Its packs are on no shelf until
  /// the shop has unpacked it.
  final bool comingBack;

  /// When the shop unpacked a bag that came back.
  final DateTime? backAt;

  /// Money given back out of the bill as it stands: the sum of [refunds]. Taking an item off
  /// lowers the bill itself, so that is not in here.
  final Money refunded;

  /// Every time something went back, newest last.
  final List<Refund> refunds;

  /// Null until the customer has rated it.
  final OrderRating? rating;

  /// When it should be at the door. It begins as the end of [slot], starts over when the shop
  /// accepts an express order, and follows the rider on the road. Null for counter sales.
  final DateTime? eta;
  final DateTime createdAt;

  /// When something was last done with it. The rider on the road does not count.
  final DateTime updatedAt;

  @override
  Json toJson() => {
    'id': id,
    'number': number,
    'channel': channel.name,
    'customer': customer.toJson(),
    'lines': [for (final e in lines) e.toJson()],
    'bill': bill.toJson(),
    'payMethod': payMethod.name,
    'payStatus': payStatus.name,
    if (payWith != null) 'payWith': payWith!.minor,
    if (tillCash case (:final at, :final amount)?)
      'tillCash': {'at': at.millisecondsSinceEpoch, 'amount': amount.minor},
    if (address != null) 'address': address!.toJson(),
    if (slot != null) 'slot': slot!.toJson(),
    'status': status.name,
    'events': [for (final e in events) e.toJson()],
    if (prescriptionId != null) 'prescriptionId': prescriptionId,
    if (patientName.isNotEmpty) 'patientName': patientName,
    if (doctorName.isNotEmpty) 'doctorName': doctorName,
    if (doctorAddress.isNotEmpty) 'doctorAddress': doctorAddress,
    if (checkedBy.isNotEmpty) 'checkedBy': checkedBy,
    if (rider != null) 'rider': rider!.toJson(),
    if (pickupCode != null) 'pickupCode': pickupCode,
    if (deliveryCode != null) 'deliveryCode': deliveryCode,
    'declinedBy': declinedBy,
    if (riderHereAt != null) 'riderHereAt': riderHereAt!.millisecondsSinceEpoch,
    if (riderAt != null) 'riderAt': riderAt!.toJson(),
    'riderHeading': riderHeading,
    if (stopsBefore > 0) 'stopsBefore': stopsBefore,
    'path': [for (final e in path) e.toJson()],
    'distanceKm': distanceKm,
    'riderPay': riderPay.minor,
    'customerNote': customerNote,
    'shopNote': shopNote,
    if (offer != null) 'offer': offer!.toJson(),
    'cancelReason': cancelReason,
    if (comingBack) 'comingBack': true,
    if (backAt != null) 'backAt': backAt!.millisecondsSinceEpoch,
    'refunded': refunded.minor,
    if (refunds.isNotEmpty) 'refunds': [for (final e in refunds) e.toJson()],
    if (rating != null) 'rating': rating!.toJson(),
    if (eta != null) 'eta': eta!.millisecondsSinceEpoch,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(address: () => null)`.
  Order copyWith({
    String? id,
    String? number,
    OrderChannel? channel,
    Contact? customer,
    List<OrderLine>? lines,
    Bill? bill,
    PayMethod? payMethod,
    PayStatus? payStatus,
    Money? Function()? payWith,
    ({DateTime at, Money amount})? Function()? tillCash,
    Address? Function()? address,
    DeliverySlot? Function()? slot,
    OrderStatus? status,
    List<OrderEvent>? events,
    String? Function()? prescriptionId,
    String? patientName,
    String? doctorName,
    String? doctorAddress,
    String? checkedBy,
    Contact? Function()? rider,
    String? Function()? pickupCode,
    String? Function()? deliveryCode,
    List<String>? declinedBy,
    DateTime? Function()? riderHereAt,
    GeoPoint? Function()? riderAt,
    double? riderHeading,
    int? stopsBefore,
    List<GeoPoint>? path,
    double? distanceKm,
    Money? riderPay,
    String? customerNote,
    String? shopNote,
    ItemOffer? Function()? offer,
    String? cancelReason,
    bool? comingBack,
    DateTime? Function()? backAt,
    Money? refunded,
    List<Refund>? refunds,
    OrderRating? Function()? rating,
    DateTime? Function()? eta,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Order(
    id: id ?? this.id,
    number: number ?? this.number,
    channel: channel ?? this.channel,
    customer: customer ?? this.customer,
    lines: lines ?? this.lines,
    bill: bill ?? this.bill,
    payMethod: payMethod ?? this.payMethod,
    payStatus: payStatus ?? this.payStatus,
    payWith: payWith == null ? this.payWith : payWith(),
    tillCash: tillCash == null ? this.tillCash : tillCash(),
    address: address == null ? this.address : address(),
    slot: slot == null ? this.slot : slot(),
    status: status ?? this.status,
    events: events ?? this.events,
    prescriptionId: prescriptionId == null ? this.prescriptionId : prescriptionId(),
    patientName: patientName ?? this.patientName,
    doctorName: doctorName ?? this.doctorName,
    doctorAddress: doctorAddress ?? this.doctorAddress,
    checkedBy: checkedBy ?? this.checkedBy,
    rider: rider == null ? this.rider : rider(),
    pickupCode: pickupCode == null ? this.pickupCode : pickupCode(),
    deliveryCode: deliveryCode == null ? this.deliveryCode : deliveryCode(),
    declinedBy: declinedBy ?? this.declinedBy,
    riderHereAt: riderHereAt == null ? this.riderHereAt : riderHereAt(),
    riderAt: riderAt == null ? this.riderAt : riderAt(),
    riderHeading: riderHeading ?? this.riderHeading,
    stopsBefore: stopsBefore ?? this.stopsBefore,
    path: path ?? this.path,
    distanceKm: distanceKm ?? this.distanceKm,
    riderPay: riderPay ?? this.riderPay,
    customerNote: customerNote ?? this.customerNote,
    shopNote: shopNote ?? this.shopNote,
    offer: offer == null ? this.offer : offer(),
    cancelReason: cancelReason ?? this.cancelReason,
    comingBack: comingBack ?? this.comingBack,
    backAt: backAt == null ? this.backAt : backAt(),
    refunded: refunded ?? this.refunded,
    refunds: refunds ?? this.refunds,
    rating: rating == null ? this.rating : rating(),
    eta: eta == null ? this.eta : eta(),
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// How a doctor wants one medicine taken, copied from the paper by the pharmacist.
final class Directions {
  const Directions({
    this.morning = 0,
    this.noon = 0,
    this.night = 0,
    this.meal = MealTiming.any,
    this.days,
    this.note = '',
  });

  factory Directions.fromJson(Json j) => Directions(
    morning: j.number('morning', or: 0),
    noon: j.number('noon', or: 0),
    night: j.number('night', or: 0),
    meal: j.pick('meal', MealTiming.values, or: MealTiming.any),
    days: j.integerOrNull('days'),
    note: j.str('note', or: ''),
  );

  /// How much at each time: nothing, a half, 1 or 2.
  final double morning;
  final double noon;
  final double night;
  final MealTiming meal;

  /// For how many days. Null when there is no last day.
  final int? days;

  /// What does not fit into the numbers, such as "2 puffs when needed".
  final String note;

  Json toJson() => {
    if (morning > 0) 'morning': morning,
    if (noon > 0) 'noon': noon,
    if (night > 0) 'night': night,
    if (meal != MealTiming.any) 'meal': meal.name,
    if (days != null) 'days': days,
    if (note.isNotEmpty) 'note': note,
  };

  Directions copyWith({
    double? morning,
    double? noon,
    double? night,
    MealTiming? meal,
    int? Function()? days,
    String? note,
  }) => Directions(
    morning: morning ?? this.morning,
    noon: noon ?? this.noon,
    night: night ?? this.night,
    meal: meal ?? this.meal,
    days: days == null ? this.days : days(),
    note: note ?? this.note,
  );
}

/// A prescription that a customer sent as photos. A pharmacist reads it and writes down what it is
/// good for. Besides the customer only shopkeepers see it.
final class Prescription implements Entity {
  const Prescription({
    required this.id,
    required this.userId,
    required this.customerName,
    this.customerPhone = '',
    required this.patientName,
    this.doctorName = '',
    this.doctorAddress = '',
    required this.photos,
    this.note = '',
    this.status = RxStatus.pending,
    this.reviewNote = '',
    this.reviewedBy,
    this.reviewedAt,
    this.validUntil,
    this.suggested = const [],
    this.covers = const [],
    this.lacks = const [],
    this.onceOnly = false,
    this.usedOn,
    this.directions = const {},
    required this.createdAt,
  });

  factory Prescription.fromJson(Json j) => Prescription(
    id: j.str('id'),
    userId: j.str('userId'),
    customerName: j.str('customerName'),
    customerPhone: j.str('customerPhone', or: ''),
    patientName: j.str('patientName'),
    doctorName: j.str('doctorName', or: ''),
    doctorAddress: j.str('doctorAddress', or: ''),
    photos: j.strings('photos'),
    note: j.str('note', or: ''),
    status: j.pick('status', RxStatus.values, or: RxStatus.pending),
    reviewNote: j.str('reviewNote', or: ''),
    reviewedBy: j.strOrNull('reviewedBy'),
    reviewedAt: j.dateOrNull('reviewedAt'),
    validUntil: j.dateOrNull('validUntil'),
    suggested: j.list('suggested', CartItem.fromJson),
    covers: j.strings('covers'),
    lacks: j.strings('lacks'),
    onceOnly: j.flag('onceOnly', or: false),
    usedOn: j.strOrNull('usedOn'),
    directions: j.objOrNull('directions', _directionsIn) ?? const {},
    createdAt: j.date('createdAt'),
  );

  static Map<String, Directions> _directionsIn(Json j) => {
    for (final id in j.keys) id: Directions.fromJson(asJson(j[id])),
  };

  @override
  final String id;
  final String userId;

  /// Name and number of the account. They change along with the profile.
  final String customerName;
  final String customerPhone;

  /// Who the medicines are for.
  final String patientName;

  /// As the customer typed it or the pharmacist read it. Can be empty.
  final String doctorName;

  /// Where the doctor works, as the pharmacist read it off the paper.
  final String doctorAddress;

  /// Blob references, or `sample:<n>` for the built-in demo prescriptions.
  final List<String> photos;

  /// What the customer wrote to the pharmacist.
  final String note;
  final RxStatus status;

  /// What the pharmacist wrote to the customer. Says why when it was turned down.
  final String reviewNote;

  /// Name of the pharmacist who checked it last. Null before that, like [reviewedAt].
  final String? reviewedBy;
  final DateTime? reviewedAt;

  /// The last day on which somebody can order with it. Null unless it is approved.
  final DateTime? validUntil;

  /// Cart the pharmacist prepared from this prescription.
  final List<CartItem> suggested;

  /// Ids of the products that a pharmacist found on it. Ask `lists`, which also knows the same
  /// medicine by another maker.
  final List<String> covers;

  /// Ids of the products that somebody ordered on it and that are not there. Ask `misses` about
  /// these.
  final List<String> lacks;

  /// Whether it is good for one order only.
  final bool onceOnly;

  /// The number of the order that uses it up, if it is [onceOnly]. Null while it is free.
  final String? usedOn;

  /// How to take what is on it, by product id, as far as the pharmacist copied that.
  final Map<String, Directions> directions;
  final DateTime createdAt;

  @override
  Json toJson() => {
    'id': id,
    'userId': userId,
    'customerName': customerName,
    'customerPhone': customerPhone,
    'patientName': patientName,
    'doctorName': doctorName,
    if (doctorAddress.isNotEmpty) 'doctorAddress': doctorAddress,
    'photos': photos,
    'note': note,
    'status': status.name,
    'reviewNote': reviewNote,
    if (reviewedBy != null) 'reviewedBy': reviewedBy,
    if (reviewedAt != null) 'reviewedAt': reviewedAt!.millisecondsSinceEpoch,
    if (validUntil != null) 'validUntil': validUntil!.millisecondsSinceEpoch,
    'suggested': [for (final e in suggested) e.toJson()],
    if (covers.isNotEmpty) 'covers': covers,
    if (lacks.isNotEmpty) 'lacks': lacks,
    if (onceOnly) 'onceOnly': onceOnly,
    if (usedOn != null) 'usedOn': usedOn,
    if (directions.isNotEmpty)
      'directions': {for (final e in directions.entries) e.key: e.value.toJson()},
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(reviewedBy: () => null)`.
  Prescription copyWith({
    String? id,
    String? userId,
    String? customerName,
    String? customerPhone,
    String? patientName,
    String? doctorName,
    String? doctorAddress,
    List<String>? photos,
    String? note,
    RxStatus? status,
    String? reviewNote,
    String? Function()? reviewedBy,
    DateTime? Function()? reviewedAt,
    DateTime? Function()? validUntil,
    List<CartItem>? suggested,
    List<String>? covers,
    List<String>? lacks,
    bool? onceOnly,
    String? Function()? usedOn,
    Map<String, Directions>? directions,
    DateTime? createdAt,
  }) => Prescription(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    customerName: customerName ?? this.customerName,
    customerPhone: customerPhone ?? this.customerPhone,
    patientName: patientName ?? this.patientName,
    doctorName: doctorName ?? this.doctorName,
    doctorAddress: doctorAddress ?? this.doctorAddress,
    photos: photos ?? this.photos,
    note: note ?? this.note,
    status: status ?? this.status,
    reviewNote: reviewNote ?? this.reviewNote,
    reviewedBy: reviewedBy == null ? this.reviewedBy : reviewedBy(),
    reviewedAt: reviewedAt == null ? this.reviewedAt : reviewedAt(),
    validUntil: validUntil == null ? this.validUntil : validUntil(),
    suggested: suggested ?? this.suggested,
    covers: covers ?? this.covers,
    lacks: lacks ?? this.lacks,
    onceOnly: onceOnly ?? this.onceOnly,
    usedOn: usedOn == null ? this.usedOn : usedOn(),
    directions: directions ?? this.directions,
    createdAt: createdAt ?? this.createdAt,
  );
}

/// Some packs of a product: in a basket, a refill plan or a refund.
final class CartItem {
  const CartItem({required this.productId, required this.qty});

  factory CartItem.fromJson(Json j) =>
      CartItem(productId: j.str('productId'), qty: j.integer('qty'));

  final String productId;
  final int qty;

  Json toJson() => {'productId': productId, 'qty': qty};

  CartItem copyWith({String? productId, int? qty}) =>
      CartItem(productId: productId ?? this.productId, qty: qty ?? this.qty);
}

/// One line in an account. Balances are always the sum of entries, never stored.
final class LedgerEntry implements Entity {
  const LedgerEntry({
    required this.id,
    required this.userId,
    required this.kind,
    required this.amount,
    required this.title,
    this.orderId,
    this.paidBy,
    required this.at,
  });

  factory LedgerEntry.fromJson(Json j) => LedgerEntry(
    id: j.str('id'),
    userId: j.str('userId'),
    kind: j.pick('kind', LedgerKind.values),
    amount: j.integer('amount'),
    title: j.str('title'),
    orderId: j.strOrNull('orderId'),
    paidBy: j.pickOrNull('paidBy', PayMethod.values),
    at: j.date('at'),
  );

  @override
  final String id;
  final String userId;
  final LedgerKind kind;

  /// Minor units, or points for [LedgerKind.points]. Negative takes away.
  final int amount;

  /// What it was for, such as "Refund for P-1042". People read this.
  final String title;

  /// The order it is about, if there is one.
  final String? orderId;

  /// How a rider got the money they had earned: in cash, out of the drawer, or by UPI. Null for all
  /// other entries, and when nobody wrote it down.
  final PayMethod? paidBy;
  final DateTime at;

  @override
  Json toJson() => {
    'id': id,
    'userId': userId,
    'kind': kind.name,
    'amount': amount,
    'title': title,
    if (orderId != null) 'orderId': orderId,
    if (paidBy != null) 'paidBy': paidBy!.name,
    'at': at.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(orderId: () => null)`.
  LedgerEntry copyWith({
    String? id,
    String? userId,
    LedgerKind? kind,
    int? amount,
    String? title,
    String? Function()? orderId,
    PayMethod? Function()? paidBy,
    DateTime? at,
  }) => LedgerEntry(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    kind: kind ?? this.kind,
    amount: amount ?? this.amount,
    title: title ?? this.title,
    orderId: orderId == null ? this.orderId : orderId(),
    paidBy: paidBy == null ? this.paidBy : paidBy(),
    at: at ?? this.at,
  );
}
