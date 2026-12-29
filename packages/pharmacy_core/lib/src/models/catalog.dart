// What the shop sells and how it puts that forward: products with their stock, categories, coupons,
// banners and reviews.

import '../enums.dart';
import '../json.dart';
import '../money.dart';

/// A shelf in the shop, such as "Pain & fever".
final class Category implements Entity {
  const Category({
    required this.id,
    required this.name,
    this.art = 'tablet',
    this.tint = 0xFFDDF3E8,
    this.sort = 0,
  });

  factory Category.fromJson(Json j) => Category(
    id: j.str('id'),
    name: j.str('name'),
    art: j.str('art', or: 'tablet'),
    tint: j.integer('tint', or: 0xFFDDF3E8),
    sort: j.integer('sort', or: 0),
  );

  @override
  final String id;
  final String name;

  /// Key of the artwork drawn for this category.
  final String art;

  /// ARGB colour behind the artwork.
  final int tint;

  /// Place among the categories, lowest first.
  final int sort;

  @override
  Json toJson() => {'id': id, 'name': name, 'art': art, 'tint': tint, 'sort': sort};

  Category copyWith({String? id, String? name, String? art, int? tint, int? sort}) => Category(
    id: id ?? this.id,
    name: name ?? this.name,
    art: art ?? this.art,
    tint: tint ?? this.tint,
    sort: sort ?? this.sort,
  );
}

/// One batch of stock. Medicines are sold first-expiring first.
final class StockBatch {
  const StockBatch({
    required this.batchNo,
    required this.expiry,
    required this.qty,
    this.cost,
    this.recalled,
  });

  factory StockBatch.fromJson(Json j) => StockBatch(
    batchNo: j.str('batchNo'),
    expiry: j.date('expiry'),
    qty: j.integer('qty'),
    cost: j.moneyOrNull('cost'),
    recalled: j.objOrNull('recalled', Recall.fromJson),
  );

  /// As printed on the pack, in capitals.
  final String batchNo;

  /// The last day on which it can be sold.
  final DateTime expiry;

  /// How many packs are on the shelf.
  final int qty;

  /// What the shop paid for a pack, without GST. Null when nobody wrote it down. Only the shop and
  /// its admins see it.
  final Money? cost;

  /// Set while the batch is recalled. Its units are then not for sale, and stay in the shop.
  final Recall? recalled;

  Json toJson() => {
    'batchNo': batchNo,
    'expiry': expiry.millisecondsSinceEpoch,
    'qty': qty,
    if (cost != null) 'cost': cost!.minor,
    if (recalled != null) 'recalled': recalled!.toJson(),
  };

  StockBatch copyWith({
    String? batchNo,
    DateTime? expiry,
    int? qty,
    Money? Function()? cost,
    Recall? Function()? recalled,
  }) => StockBatch(
    batchNo: batchNo ?? this.batchNo,
    expiry: expiry ?? this.expiry,
    qty: qty ?? this.qty,
    cost: cost == null ? this.cost : cost(),
    recalled: recalled == null ? this.recalled : recalled(),
  );
}

/// Why and since when nobody may use a batch any more.
final class Recall {
  const Recall({required this.reason, required this.at, this.told = const []});

  factory Recall.fromJson(Json j) =>
      Recall(reason: j.str('reason'), at: j.date('at'), told: j.strings('told'));

  /// What the shop typed, and what everybody who got packs of the batch reads.
  final String reason;
  final DateTime at;

  /// Ids of the orders whose customers the shop has spoken to.
  final List<String> told;

  Json toJson() => {
    'reason': reason,
    'at': at.millisecondsSinceEpoch,
    if (told.isNotEmpty) 'told': told,
  };

  Recall copyWith({String? reason, DateTime? at, List<String>? told}) =>
      Recall(reason: reason ?? this.reason, at: at ?? this.at, told: told ?? this.told);
}

/// Something the pharmacy hands over, with the list it is on.
abstract interface class Scheduled {
  String get name;
  Schedule get schedule;
}

/// Something the shop sells, with its stock.
///
/// The shop and its admins see all of it. Customers get a copy without what is the shop's own
/// business, such as costs and the exact stock, see `viewOf`.
final class Product implements Entity, Scheduled {
  /// Leave [schedule] out when all you know is whether it needs a prescription.
  const Product({
    required this.id,
    required this.name,
    this.alsoKnownAs = const [],
    required this.salt,
    required this.maker,
    required this.categoryId,
    required this.form,
    this.strength = '',
    required this.pack,
    required this.mrp,
    required this.price,
    bool needsRx = false,
    Schedule? schedule,
    this.cold = false,
    this.fromYears,
    this.batches = const [],
    this.lowAt = 10,
    this.maxPerOrder = 10,
    this.gstPercent = 5,
    this.about = '',
    this.uses = const [],
    this.howToUse = '',
    this.sideEffects = const [],
    this.warnings = const [],
    this.storage = 'Store below 30°C, away from light and moisture.',
    this.colorA = 0xFF087F5B,
    this.colorB = 0xFFFFD76A,
    this.photo,
    this.barcode,
    this.rating = 0,
    this.ratingCount = 0,
    this.sold = 0,
    this.featured = false,
    this.active = true,
    this.lastCost,
    this.lastCostBatch = '',
    required this.createdAt,
  }) : schedule = schedule ?? (needsRx ? Schedule.h : Schedule.none);

  factory Product.fromJson(Json j) => Product(
    id: j.str('id'),
    name: j.str('name'),
    alsoKnownAs: j.strings('alsoKnownAs'),
    salt: j.str('salt'),
    maker: j.str('maker'),
    categoryId: j.str('categoryId'),
    form: j.pick('form', DosageForm.values),
    strength: j.str('strength', or: ''),
    pack: j.str('pack'),
    mrp: j.money('mrp'),
    price: j.money('price'),
    needsRx: j.flag('needsRx', or: false),
    schedule: j.pickOrNull('schedule', Schedule.values),
    cold: j.flag('cold', or: false),
    fromYears: j.integerOrNull('fromYears'),
    batches: j.list('batches', StockBatch.fromJson),
    lowAt: j.integer('lowAt', or: 10),
    maxPerOrder: j.integer('maxPerOrder', or: 10),
    gstPercent: j.integer('gstPercent', or: 5),
    about: j.str('about', or: ''),
    uses: j.strings('uses'),
    howToUse: j.str('howToUse', or: ''),
    sideEffects: j.strings('sideEffects'),
    warnings: j.strings('warnings'),
    storage: j.str('storage', or: 'Store below 30°C, away from light and moisture.'),
    colorA: j.integer('colorA', or: 0xFF087F5B),
    colorB: j.integer('colorB', or: 0xFFFFD76A),
    photo: j.strOrNull('photo'),
    barcode: j.strOrNull('barcode'),
    rating: j.number('rating', or: 0),
    ratingCount: j.integer('ratingCount', or: 0),
    sold: j.integer('sold', or: 0),
    featured: j.flag('featured', or: false),
    active: j.flag('active', or: true),
    lastCost: j.moneyOrNull('lastCost'),
    lastCostBatch: j.str('lastCostBatch', or: ''),
    createdAt: j.date('createdAt'),
  );

  @override
  final String id;

  /// Name on the shelf label, such as "Paracetamol 650".
  @override
  final String name;

  /// Other names people ask for it by, such as a brand that it replaces.
  final List<String> alsoKnownAs;

  /// Active ingredients, such as "Montelukast and levocetirizine". Products with the same ones in
  /// the same form and strength are substitutes.
  final String salt;
  final String maker;
  final String categoryId;
  final DosageForm form;

  /// "650 mg", "100 ml".
  final String strength;

  /// "Strip of 15 tablets".
  final String pack;

  /// Printed maximum price.
  final Money mrp;

  /// What the shop charges.
  final Money price;

  @override
  final Schedule schedule;

  /// Whether a pharmacist has to see a prescription before anybody gets it.
  bool get needsRx => schedule.needsRx;

  /// Belongs in the fridge. One that comes back from a trip should not be sold again, see
  /// `notForShelf`.
  final bool cold;

  /// The youngest somebody should be to use it without asking anybody, in years. Null when there
  /// is no such age, and for medicines on prescription, where the doctor decides.
  final int? fromYears;

  /// The packs on the shelf, also those that are recalled or out of date. `stockOn` counts what can
  /// be sold.
  final List<StockBatch> batches;

  /// Warn the shopkeeper at or below this many units.
  final int lowAt;

  /// Most packs in one order from the app. The same medicine by another maker counts too.
  final int maxPerOrder;

  /// The rate of GST, which [price] includes.
  final int gstPercent;
  final String about;

  /// What it is for, such as "Fever". The search looks here too.
  final List<String> uses;
  final String howToUse;
  final List<String> sideEffects;
  final List<String> warnings;
  final String storage;

  /// Pack colours, ARGB.
  final int colorA;
  final int colorB;

  /// Blob reference of a photo taken by the shopkeeper.
  final String? photo;

  /// Null when nobody has scanned it. No two products have the same.
  final String? barcode;

  /// Average stars from 1 to 5, without hidden reviews. 0 when there are none.
  final double rating;

  /// How many reviews [rating] is made of.
  final int ratingCount;

  /// How many packs were sold, without those that went back on the shelf. Customers see it rounded
  /// down.
  final int sold;

  /// Whether the shop puts it before the others. Never for a medicine on prescription.
  final bool featured;

  /// Whether it is on sale. Customers do not see a product that is not.
  final bool active;

  /// What a pack cost when some came in the last time, without GST. It is still known when the
  /// shelf is empty.
  final Money? lastCost;

  /// The batch that [lastCost] was written down for.
  final String lastCostBatch;
  final DateTime createdAt;

  @override
  Json toJson() => {
    'id': id,
    'name': name,
    if (alsoKnownAs.isNotEmpty) 'alsoKnownAs': alsoKnownAs,
    'salt': salt,
    'maker': maker,
    'categoryId': categoryId,
    'form': form.name,
    'strength': strength,
    'pack': pack,
    'mrp': mrp.minor,
    'price': price.minor,
    'needsRx': needsRx,
    // Schedule H and none follow from the line above, so only the other two have to be named.
    if (schedule.namesDoctor) 'schedule': schedule.name,
    if (cold) 'cold': true,
    if (fromYears != null) 'fromYears': fromYears,
    'batches': [for (final e in batches) e.toJson()],
    'lowAt': lowAt,
    'maxPerOrder': maxPerOrder,
    'gstPercent': gstPercent,
    'about': about,
    'uses': uses,
    'howToUse': howToUse,
    'sideEffects': sideEffects,
    'warnings': warnings,
    'storage': storage,
    'colorA': colorA,
    'colorB': colorB,
    if (photo != null) 'photo': photo,
    if (barcode != null) 'barcode': barcode,
    'rating': rating,
    'ratingCount': ratingCount,
    'sold': sold,
    'featured': featured,
    'active': active,
    if (lastCost != null) 'lastCost': lastCost!.minor,
    if (lastCostBatch.isNotEmpty) 'lastCostBatch': lastCostBatch,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(photo: () => null)`.
  Product copyWith({
    String? id,
    String? name,
    List<String>? alsoKnownAs,
    String? salt,
    String? maker,
    String? categoryId,
    DosageForm? form,
    String? strength,
    String? pack,
    Money? mrp,
    Money? price,
    bool? needsRx,
    Schedule? schedule,
    bool? cold,
    int? Function()? fromYears,
    List<StockBatch>? batches,
    int? lowAt,
    int? maxPerOrder,
    int? gstPercent,
    String? about,
    List<String>? uses,
    String? howToUse,
    List<String>? sideEffects,
    List<String>? warnings,
    String? storage,
    int? colorA,
    int? colorB,
    String? Function()? photo,
    String? Function()? barcode,
    double? rating,
    int? ratingCount,
    int? sold,
    bool? featured,
    bool? active,
    Money? Function()? lastCost,
    String? lastCostBatch,
    DateTime? createdAt,
  }) => Product(
    id: id ?? this.id,
    name: name ?? this.name,
    alsoKnownAs: alsoKnownAs ?? this.alsoKnownAs,
    salt: salt ?? this.salt,
    maker: maker ?? this.maker,
    categoryId: categoryId ?? this.categoryId,
    form: form ?? this.form,
    strength: strength ?? this.strength,
    pack: pack ?? this.pack,
    mrp: mrp ?? this.mrp,
    price: price ?? this.price,
    needsRx: needsRx ?? this.needsRx,
    schedule: schedule ?? (needsRx == null || needsRx == this.needsRx ? this.schedule : null),
    cold: cold ?? this.cold,
    fromYears: fromYears == null ? this.fromYears : fromYears(),
    batches: batches ?? this.batches,
    lowAt: lowAt ?? this.lowAt,
    maxPerOrder: maxPerOrder ?? this.maxPerOrder,
    gstPercent: gstPercent ?? this.gstPercent,
    about: about ?? this.about,
    uses: uses ?? this.uses,
    howToUse: howToUse ?? this.howToUse,
    sideEffects: sideEffects ?? this.sideEffects,
    warnings: warnings ?? this.warnings,
    storage: storage ?? this.storage,
    colorA: colorA ?? this.colorA,
    colorB: colorB ?? this.colorB,
    photo: photo == null ? this.photo : photo(),
    barcode: barcode == null ? this.barcode : barcode(),
    rating: rating ?? this.rating,
    ratingCount: ratingCount ?? this.ratingCount,
    sold: sold ?? this.sold,
    featured: featured ?? this.featured,
    active: active ?? this.active,
    lastCost: lastCost == null ? this.lastCost : lastCost(),
    lastCostBatch: lastCostBatch ?? this.lastCostBatch,
    createdAt: createdAt ?? this.createdAt,
  );
}

/// A code that takes something off a bill. `couponProblem` says why one cannot be used.
final class Coupon implements Entity {
  const Coupon({
    required this.id,
    required this.code,
    required this.title,
    this.details = '',
    required this.kind,
    this.value = 0,
    this.maxOff,
    this.minOrder = Money.zero,
    required this.startsAt,
    required this.endsAt,
    this.perUser = 1,
    this.firstOrderOnly = false,
    this.active = true,
    this.used = 0,
  });

  factory Coupon.fromJson(Json j) => Coupon(
    id: j.str('id'),
    code: j.str('code'),
    title: j.str('title'),
    details: j.str('details', or: ''),
    kind: j.pick('kind', CouponKind.values),
    value: j.integer('value', or: 0),
    maxOff: j.moneyOrNull('maxOff'),
    minOrder: j.money('minOrder', or: Money.zero),
    startsAt: j.date('startsAt'),
    endsAt: j.date('endsAt'),
    perUser: j.integer('perUser', or: 1),
    firstOrderOnly: j.flag('firstOrderOnly', or: false),
    active: j.flag('active', or: true),
    used: j.integer('used', or: 0),
  );

  @override
  final String id;

  /// What the customer types. Always upper case.
  final String code;
  final String title;
  final String details;
  final CouponKind kind;

  /// Percent for [CouponKind.percent]; minor units for [CouponKind.flat].
  final int value;

  /// Cap on a percent discount. Null when there is none.
  final Money? maxOff;

  /// What the goods have to cost, before any discount.
  final Money minOrder;
  final DateTime startsAt;

  /// The moment at which it is over.
  final DateTime endsAt;

  /// Times one customer may use it. 0 means no limit.
  final int perUser;

  /// Whether it is only for a first order, going by the account and the phone number.
  final bool firstOrderOnly;

  /// Whether it is switched on. Customers only hear of coupons that are.
  final bool active;

  /// How many orders have it, without those that were cancelled or came back. Only the shop and its
  /// admins see it.
  final int used;

  @override
  Json toJson() => {
    'id': id,
    'code': code,
    'title': title,
    'details': details,
    'kind': kind.name,
    'value': value,
    if (maxOff != null) 'maxOff': maxOff!.minor,
    'minOrder': minOrder.minor,
    'startsAt': startsAt.millisecondsSinceEpoch,
    'endsAt': endsAt.millisecondsSinceEpoch,
    'perUser': perUser,
    'firstOrderOnly': firstOrderOnly,
    'active': active,
    'used': used,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(maxOff: () => null)`.
  Coupon copyWith({
    String? id,
    String? code,
    String? title,
    String? details,
    CouponKind? kind,
    int? value,
    Money? Function()? maxOff,
    Money? minOrder,
    DateTime? startsAt,
    DateTime? endsAt,
    int? perUser,
    bool? firstOrderOnly,
    bool? active,
    int? used,
  }) => Coupon(
    id: id ?? this.id,
    code: code ?? this.code,
    title: title ?? this.title,
    details: details ?? this.details,
    kind: kind ?? this.kind,
    value: value ?? this.value,
    maxOff: maxOff == null ? this.maxOff : maxOff(),
    minOrder: minOrder ?? this.minOrder,
    startsAt: startsAt ?? this.startsAt,
    endsAt: endsAt ?? this.endsAt,
    perUser: perUser ?? this.perUser,
    firstOrderOnly: firstOrderOnly ?? this.firstOrderOnly,
    active: active ?? this.active,
    used: used ?? this.used,
  );
}

/// A card in the customer's home carousel.
final class Promo implements Entity {
  const Promo({
    required this.id,
    required this.title,
    required this.body,
    this.cta = 'Shop now',
    this.target = '',
    this.art = 'scooter',
    this.colorA = 0xFF087F5B,
    this.colorB = 0xFFFFD76A,
    this.sort = 0,
    this.active = true,
  });

  factory Promo.fromJson(Json j) => Promo(
    id: j.str('id'),
    title: j.str('title'),
    body: j.str('body'),
    cta: j.str('cta', or: 'Shop now'),
    target: j.str('target', or: ''),
    art: j.str('art', or: 'scooter'),
    colorA: j.integer('colorA', or: 0xFF087F5B),
    colorB: j.integer('colorB', or: 0xFFFFD76A),
    sort: j.integer('sort', or: 0),
    active: j.flag('active', or: true),
  );

  @override
  final String id;
  final String title;
  final String body;

  /// The words on the button.
  final String cta;

  /// Where tapping goes: `category:<id>`, `product:<id>`, `coupon:<code>` or `route:<path>`.
  final String target;

  /// Key of the artwork drawn on it.
  final String art;

  /// Background colours, ARGB.
  final int colorA;
  final int colorB;

  /// Place in the carousel, lowest first.
  final int sort;

  /// Whether it is up. Only admins see a banner that is not.
  final bool active;

  @override
  Json toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'cta': cta,
    'target': target,
    'art': art,
    'colorA': colorA,
    'colorB': colorB,
    'sort': sort,
    'active': active,
  };

  Promo copyWith({
    String? id,
    String? title,
    String? body,
    String? cta,
    String? target,
    String? art,
    int? colorA,
    int? colorB,
    int? sort,
    bool? active,
  }) => Promo(
    id: id ?? this.id,
    title: title ?? this.title,
    body: body ?? this.body,
    cta: cta ?? this.cta,
    target: target ?? this.target,
    art: art ?? this.art,
    colorA: colorA ?? this.colorA,
    colorB: colorB ?? this.colorB,
    sort: sort ?? this.sort,
    active: active ?? this.active,
  );
}

/// What a customer thinks of a product that they received. There is one for each customer and
/// product, and none for medicines on prescription.
final class Review implements Entity {
  const Review({
    required this.id,
    required this.productId,
    required this.userId,
    required this.userName,
    required this.stars,
    this.text = '',
    this.hidden = false,
    this.reportedBy = const [],
    required this.createdAt,
  });

  factory Review.fromJson(Json j) => Review(
    id: j.str('id'),
    productId: j.str('productId'),
    userId: j.str('userId'),
    userName: j.str('userName'),
    stars: j.integer('stars'),
    text: j.str('text', or: ''),
    hidden: j.flag('hidden', or: false),
    reportedBy: j.strings('reportedBy'),
    createdAt: j.date('createdAt'),
  );

  @override
  final String id;
  final String productId;

  /// Whose review it is. Empty for customers when it is not their own.
  final String userId;

  /// The full name. Other customers see "Asha R." instead.
  final String userName;

  /// From 1 to 5.
  final int stars;
  final String text;

  /// Whether only its author, the shop and its admins see it. An admin can hide a review, and the
  /// engine does so when the product comes to need a prescription.
  final bool hidden;

  /// Ids of the people who reported it, who do not see it any more. Empty for everybody but the
  /// admins.
  final List<String> reportedBy;

  /// When it was written the last time.
  final DateTime createdAt;

  @override
  Json toJson() => {
    'id': id,
    'productId': productId,
    'userId': userId,
    'userName': userName,
    'stars': stars,
    'text': text,
    'hidden': hidden,
    if (reportedBy.isNotEmpty) 'reportedBy': reportedBy,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  Review copyWith({
    String? id,
    String? productId,
    String? userId,
    String? userName,
    int? stars,
    String? text,
    bool? hidden,
    List<String>? reportedBy,
    DateTime? createdAt,
  }) => Review(
    id: id ?? this.id,
    productId: productId ?? this.productId,
    userId: userId ?? this.userId,
    userName: userName ?? this.userName,
    stars: stars ?? this.stars,
    text: text ?? this.text,
    hidden: hidden ?? this.hidden,
    reportedBy: reportedBy ?? this.reportedBy,
    createdAt: createdAt ?? this.createdAt,
  );
}
