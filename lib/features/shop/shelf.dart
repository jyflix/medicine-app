import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../../core/state/store.dart';

/// What stands on the shelves and in which order. Everything the shopping screens sort,
/// filter or add up is worked out here.

/// From this many percent off, a price is worth calling an offer. Nearly everything in a
/// pharmacy is a little below the printed price.
const kOfferPercent = 15;

enum ShelfFilter {
  inStock('In stock'),
  noRx('No prescription'),
  onOffer('On offer');

  const ShelfFilter(this.label);
  final String label;

  bool fits(Product p) => switch (this) {
    inStock => p.inStock,
    noRx => !p.needsRx,
    onOffer => p.offPercent >= kOfferPercent,
  };
}

enum ShelfSort {
  popular('Most bought'),
  cheapest('Lowest price'),
  saving('Biggest saving'),
  name('A to Z');

  const ShelfSort(this.label);
  final String label;

  int compare(Product a, Product b) => switch (this) {
    popular => b.sold.compareTo(a.sold),
    cheapest => a.price.compareTo(b.price),
    saving => b.offPercent.compareTo(a.offPercent),
    name => 0,
  };
}

/// The products that pass every filter in [only]. In the order they came, or sorted by [by]
/// with what is out of stock at the end.
List<Product> arrange(Iterable<Product> all, {Set<ShelfFilter> only = const {}, ShelfSort? by}) {
  final left = [...all.where((p) => only.every((f) => f.fits(p)))];
  if (by == null) return left;
  return left..sort((a, b) {
    if (a.inStock != b.inStock) return a.inStock ? -1 : 1;
    final order = by.compare(a, b);
    if (order != 0) return order;
    final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return name != 0 ? name : a.id.compareTo(b.id);
  });
}

/// The products of one category.
final inCategoryProvider = Provider.family<List<Product>, String>(
  (ref, id) => [...ref.watch(productsProvider).where((p) => p.categoryId == id)],
);

// ── Searching ───────────────────────────────────────────────────────────────

final foundProvider = Provider.autoDispose.family<List<Product>, String>(
  (ref, query) => searchProducts(ref.watch(productsProvider), query),
);

/// Categories with a name that has every word of the search: "first aid", "vita".
final shelvesFoundProvider = Provider.autoDispose.family<List<Category>, String>((ref, query) {
  final words = query.toLowerCase().split(' ').where((w) => w.length > 2);
  if (words.isEmpty) return const [];
  return [
    for (final c in ref.watch(categoriesProvider))
      if (words.every((w) => c.name.toLowerCase().split(' ').any((own) => own.startsWith(w))))
        if (ref.watch(inCategoryProvider(c.id)).isNotEmpty) c,
  ];
});

// ── Recommending ────────────────────────────────────────────────────────────

// Prescription medicines may not be advertised to the public, so they are left out of every
// row that recommends something. They are found by searching, on their shelves and under
// "Buy again".

/// The strongest price cuts among what is in stock.
final goodPricesProvider = Provider<List<Product>>(
  (ref) =>
      arrange(ref.watch(productsProvider), only: ShelfFilter.values.toSet(), by: ShelfSort.saving),
);

/// What the shop puts forward itself, then what sells best.
final popularProvider = Provider<List<Product>>((ref) {
  final all = arrange(
    ref.watch(productsProvider),
    only: const {ShelfFilter.inStock, ShelfFilter.noRx},
    by: ShelfSort.popular,
  );
  return [...all.where((p) => p.featured), ...all.where((p) => !p.featured)];
});

/// Something this person had delivered before.
typedef Bought = ({Product product, int times, DateTime last});

/// What this person buys, most often first.
final buyAgainProvider = Provider<List<Bought>>((ref) {
  final times = <String, int>{};
  final last = <String, DateTime>{};
  for (final order in ref.watch(ordersProvider)) {
    if (order.status != OrderStatus.delivered) continue;
    for (final line in order.lines) {
      times.update(line.productId, (n) => n + 1, ifAbsent: () => 1);
      last.putIfAbsent(line.productId, () => order.createdAt);
    }
  }
  return [
    for (final id in times.keys)
      if (ref.row(Col.products, id) case final p? when p.active)
        (product: p, times: times[id]!, last: last[id]!),
  ]..sort((a, b) => a.times != b.times ? b.times - a.times : b.last.compareTo(a.last));
});

/// Whether a delivered order had [productId] in it. Only then may it be reviewed.
final hadDeliveredProvider = Provider.family<bool, String>(
  (ref, id) => ref
      .watch(ordersProvider)
      .any((o) => o.status == OrderStatus.delivered && o.lines.any((l) => l.productId == id)),
);

/// Whether the signed-in person has saved [productId].
final isSavedProvider = Provider.family<bool, String>(
  (ref, id) => ref.watch(meProvider)?.favourites.contains(id) ?? false,
);

/// What this person saved and the shop still sells, newest first.
final savedProvider = Provider<List<Product>>(
  (ref) => [
    for (final id in ref.watch(meProvider)?.favourites ?? const <String>[])
      if (ref.row(Col.products, id) case final p? when p.active) p,
  ],
);

// ── The same medicine for less ──────────────────────────────────────────────

/// How many tablets, millilitres or pieces are in a pack: "Strip of 15 tablets" is 15.
/// Null when the words do not say.
double? unitsIn(Product p) {
  final number = RegExp(r'\d+(?:\.\d+)?').firstMatch(p.pack)?[0];
  return number == null ? null : double.parse(number);
}

/// What one tablet costs next to one of [other], as a share: 0.75 is a quarter less. Packs of
/// different sizes are compared by what is in them, never by the price on the box.
double priceBeside(Product p, Product other) {
  final mine = unitsIn(p), theirs = unitsIn(other);
  final size = mine == null || theirs == null || mine == 0 || theirs == 0 ? 1 : mine / theirs;
  return p.price.minor / size / math.max(1, other.price.minor);
}

/// The same medicine from other makers for less money, cheapest first.
final cheaperTwinsProvider = Provider.family<List<Product>, String>((ref, id) {
  final product = ref.row(Col.products, id);
  if (product == null) return const [];
  return [
    for (final p in ref.watch(productsProvider))
      if (p.isSubstituteFor(product) && p.inStock && priceBeside(p, product) < 0.99) p,
  ]..sort((a, b) => priceBeside(a, product).compareTo(priceBeside(b, product)));
});

// ── About one product ───────────────────────────────────────────────────────

/// What others may read about a product, newest first. Your own review comes before them.
final reviewsProvider = Provider.family<List<Review>, String>((ref, id) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  int rank(Review r) => me != null && r.userId == me ? 0 : 1;
  return [...ref.rows(Col.reviews).where((r) => r.productId == id && !r.hidden)]
    ..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : b.createdAt.compareTo(a.createdAt));
});

/// What a pharmacist would point out if this went into the basket as it is now.
final safetyOfProvider = Provider.autoDispose.family<List<SafetyNote>, String>((ref, id) {
  final product = ref.row(Col.products, id);
  if (product == null) return const [];
  final basket = ref.watch(cartViewProvider.select((v) => v.lines));
  return [
    ...safetyNotes(
      [
        product,
        for (final line in basket)
          if (line.product.id != id) line.product,
      ],
      patients: ref.watch(meProvider)?.patients ?? const [],
    ).where((note) => note.productIds.contains(id)),
  ];
});

/// The approved prescription a pharmacist found this medicine on, whoever makes it.
final onPrescriptionProvider = Provider.autoDispose.family<Prescription?, String>((ref, id) {
  final product = ref.row(Col.products, id);
  if (product == null) return null;
  final now = ref.watch(clockProvider)();
  bool lists(CartItem item) {
    if (item.productId == id) return true;
    final other = ref.row(Col.products, item.productId);
    return other != null && other.isSameMedicine(product);
  }

  return ref
      .watch(prescriptionsProvider)
      .where((rx) => rx.status == RxStatus.approved && rx.usableOn(now) && rx.suggested.any(lists))
      .firstOrNull;
});

/// How many of a product are in the basket, and how many it could hold as it is now.
final holdProvider = Provider.autoDispose.family<({int now, int most}), String>((ref, id) {
  ref.watch(cartProvider);
  final cart = ref.read(cartProvider.notifier);
  final product = ref.row(Col.products, id);
  return (now: cart.qtyOf(id), most: product == null ? 0 : cart.mostOf(product));
});

// ── The basket at a glance ──────────────────────────────────────────────────

/// What the basket bar says. [goods] is what the products cost after a coupon. Delivery is
/// left out, or adding something for ₹20 would make the number jump by ₹65.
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

const Glance emptyGlance = (
  units: 0,
  goods: Money.zero,
  toFree: Money.zero,
  level: 0,
  front: null,
  back: null,
);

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
});

/// Coupons that are running, the ones this person can use first.
final offersProvider = Provider<List<Offer>>((ref) {
  final now = ref.watch(clockProvider)();
  final shop = ref.watch(shopProvider);
  final (:subtotal, :shipsFree) = ref.watch(
    cartViewProvider.select(
      (v) => (subtotal: v.bill.subtotal, shipsFree: !v.isEmpty && v.quote.toFreeDelivery.isZero),
    ),
  );
  final orders = ref.watch(ordersProvider);

  Offer look(Coupon c) {
    final history = couponHistory(orders, c);
    String? problem(Money goods, {bool free = false}) => couponProblem(
      c,
      subtotal: goods,
      now: now,
      timesUsed: history.uses,
      firstOrder: history.firstOrder,
      shipsFree: free,
    );
    return (
      coupon: c,
      // Asked as if the basket were full enough, so what is left can never be put right.
      never: problem(c.minOrder),
      short: Money.max(c.minOrder - subtotal, Money.zero),
      saves: subtotal.isZero || problem(subtotal, free: shipsFree) != null
          ? Money.zero
          : c.kind == CouponKind.freeDelivery
          ? shop.deliveryFee
          : couponDiscount(c, subtotal),
    );
  }

  int rank(Offer o) => o.never != null ? 1 << 40 : o.short.minor;
  return [for (final c in ref.rows(Col.coupons).where((c) => c.liveOn(now))) look(c)]..sort(
    (a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.coupon.code.compareTo(b.coupon.code),
  );
});

// ── Kept on this phone ──────────────────────────────────────────────────────

/// A few words kept on this phone for each account.
abstract base class _Kept extends Notifier<List<String>> {
  String get name;
  String? _key;

  @override
  List<String> build() {
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    _key = me == null ? null : '$name:$me';
    final saved = _key == null ? null : ref.watch(storeProvider).read(_key!);
    if (saved == null) return const [];
    try {
      return [for (final word in jsonDecode(saved) as List<Object?>) '$word'];
    } on FormatException {
      return const [];
    }
  }

  void _write(List<String> words) {
    if (_key case final key?) {
      ref.read(storeProvider).write(key, words.isEmpty ? null : jsonEncode(words));
    }
  }

  void _keep(List<String> words) {
    state = words;
    _write(words);
  }
}

/// The last eight searches that led somewhere, newest first.
final recentSearchesProvider = NotifierProvider<RecentSearches, List<String>>(RecentSearches.new);

final class RecentSearches extends _Kept {
  static const most = 8;

  @override
  String get name => 'searches';

  void add(String words) {
    final clean = words.trim();
    if (clean.length < 2) return;
    _keep([clean, ..._without(clean)].take(most).toList());
  }

  void remove(String words) => _keep(_without(words));
  void clear() => _keep(const []);

  List<String> _without(String words) => [
    ...state.where((w) => w.toLowerCase() != words.toLowerCase()),
  ];
}

/// Saved products that were out of stock when this phone last looked, by id.
final waitingProvider = NotifierProvider<WaitingList, List<String>>(WaitingList.new);

final class WaitingList extends _Kept {
  @override
  String get name => 'waiting';

  @override
  List<String> build() {
    final known = super.build();
    final saved = ref.watch(meProvider)?.favourites ?? const [];
    final next = [
      ...known.where(saved.contains),
      for (final id in saved)
        if (!known.contains(id))
          if (ref.row(Col.products, id) case final p? when !p.inStock) id,
    ];
    if (!listEquals(next, known)) _write(next);
    return next;
  }

  /// The person knows that it is back.
  void seen(String id) => _keep([...state.where((w) => w != id)]);
}

/// Saved products that can be bought again after they had run out.
final backInStockProvider = Provider<List<Product>>(
  (ref) => [
    for (final id in ref.watch(waitingProvider))
      if (ref.row(Col.products, id) case final p? when p.active && p.inStock) p,
  ],
);

// ── The order on its way ────────────────────────────────────────────────────

/// How much of the road to the door the rider has done, 0 to 1.
double rideShare(Order order) {
  final path = order.path, at = order.riderAt;
  if (at == null || path.length < 2) return 0;
  final flat = math.cos(at.lat * math.pi / 180);
  var nearest = double.infinity, done = 0.0, road = 0.0;
  for (var i = 1; i < path.length; i++) {
    final a = path[i - 1], b = path[i];
    final leg = a.kmTo(b);
    // The place on this leg that is closest to the rider. Streets are short enough to
    // forget that the earth is round.
    final dx = (b.lng - a.lng) * flat, dy = b.lat - a.lat;
    final long = dx * dx + dy * dy;
    final t = long == 0
        ? 0.0
        : (((at.lng - a.lng) * flat * dx + (at.lat - a.lat) * dy) / long).clamp(0.0, 1.0);
    final away = at.kmTo(a.lerp(b, t));
    if (away < nearest) (nearest, done) = (away, road + leg * t);
    road += leg;
  }
  return road == 0 ? 0 : done / road;
}
