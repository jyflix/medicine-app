// What stands on the shelves and in which order. Everything the shopping screens sort, filter or
// add up is worked out here.

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/cart.dart';
import '../../core/state/reads.dart';

/// From this many percent off, a price is worth calling an offer. Nearly everything in a
/// pharmacy is a little below the printed price.
const kOfferPercent = 15;

/// What the products on a page can be narrowed down to.
enum ShelfFilter {
  inStock('In stock'),
  noRx('No prescription'),
  onOffer('On offer'),
  forChild('For children');

  const ShelfFilter(this.label);
  final String label;

  bool fits(Product p) => switch (this) {
    inStock => p.inStock,
    noRx => !p.needsRx,
    onOffer => p.offPercent >= kOfferPercent,
    forChild => p.forChildren,
  };

  /// Whether it tells some of [all] from others. A filter that every product or none of them
  /// passes is no choice at all.
  bool parts(Iterable<Product> all) => all.any(fits) && !all.every(fits);
}

/// The orders products can stand in. Where two are equal, [arrange] puts them by name.
enum ShelfSort {
  popular('Popular'),
  cheapest('Price: low to high'),
  saving('Biggest discount'),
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

/// Names that more than one product goes by, because several makers make the same thing. There the
/// maker belongs to the name.
final namesakesProvider = Provider<Set<String>>((ref) {
  final once = <String>{};
  return {
    for (final p in ref.watch(productsProvider))
      if (!once.add(p.name)) p.name,
  };
});

// ── Searching ───────────────────────────────────────────────────────────────

/// The products that fit what was typed, the best match first.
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
// row that recommends something. They are found by searching, on their shelves, and under
// "Buy again" for as long as a prescription is good for them.

/// The shelves for the front page: the eight with the most that anybody may buy, in the shop's
/// own order.
final frontShelvesProvider = Provider<List<Category>>((ref) {
  final free = <String, int>{};
  for (final p in ref.watch(productsProvider).where(ShelfFilter.noRx.fits)) {
    free.update(p.categoryId, (n) => n + 1, ifAbsent: () => 1);
  }
  final all = ref.watch(categoriesProvider);
  // Where they are equal, the shop's order decides here too.
  final best = [for (final (i, c) in all.indexed) (at: i, size: free[c.id] ?? 0)]
    ..sort((a, b) => a.size != b.size ? b.size - a.size : a.at - b.at);
  final front = {for (final shelf in best.take(8)) shelf.at};
  return [
    for (final (i, c) in all.indexed)
      if (front.contains(i)) c,
  ];
});

/// The strongest price cuts among what is in stock.
final goodPricesProvider = Provider<List<Product>>(
  (ref) => arrange(
    ref.watch(productsProvider),
    only: const {ShelfFilter.inStock, ShelfFilter.noRx, ShelfFilter.onOffer},
    by: ShelfSort.saving,
  ),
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

/// What this person buys, most often first, as far as the shop may bring it up by itself.
final buyAgainProvider = Provider<List<Bought>>((ref) {
  final orders = ref.watch(ordersProvider), papers = ref.watch(prescriptionsProvider);
  final find = ref.watch(findProductProvider), now = ref.watch(clockProvider)();
  final times = <String, int>{};
  final last = <String, DateTime>{};
  for (final order in orders) {
    if (order.status != OrderStatus.delivered) continue;
    for (final line in order.lines) {
      times.update(line.productId, (n) => n + 1, ifAbsent: () => 1);
      last.putIfAbsent(line.productId, () => order.createdAt);
    }
  }
  return [
    for (final id in times.keys)
      if (ref.row(Col.products, id) case final p?
          when p.active && mayOfferAgain(p, papers: papers, orders: orders, find: find, now: now))
        (product: p, times: times[id]!, last: last[id]!),
  ]..sort((a, b) => a.times != b.times ? b.times - a.times : b.last.compareTo(a.last));
});

/// Whether a delivered order had the product with this id in it. Only then may it be reviewed.
final hadDeliveredProvider = Provider.family<bool, String>(
  (ref, id) => ref
      .watch(ordersProvider)
      .any((o) => o.status == OrderStatus.delivered && o.lines.any((l) => l.productId == id)),
);

/// Whether the signed-in person has saved the product with this id.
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

/// How many tablets, millilitres or pieces are in a pack: "Strip of 15 tablets" is 15, and
/// "2 strips of 10 tablets" is 20. Null when the words do not say.
double? unitsIn(Product p) {
  final m = RegExp(
    r'(?:(\d+) +[a-z]+ +of +)?(\d+(?:\.\d+)?)',
    caseSensitive: false,
  ).firstMatch(p.pack);
  return m == null ? null : double.parse(m[1] ?? '1') * double.parse(m[2]!);
}

/// What one tablet costs next to one of [other], as a share: 0.75 is a quarter less. Packs of
/// different sizes are compared by what is in them, never by the price on the box.
double priceBeside(Product p, Product other) {
  final mine = unitsIn(p), theirs = unitsIn(other);
  final size = mine == null || theirs == null || mine == 0 || theirs == 0 ? 1 : mine / theirs;
  return p.price.minor / size / math.max(1, other.price.minor);
}

/// The same medicine from other makers for less money, cheapest first. When the product
/// itself is out of stock any of them helps, so then they are all here.
final twinsProvider = Provider.family<List<Product>, String>((ref, id) {
  final product = ref.row(Col.products, id);
  if (product == null) return const [];
  return [
    for (final p in ref.watch(productsProvider))
      if (p.isSubstituteFor(product) && p.inStock)
        if (!product.inStock || priceBeside(p, product) < 0.99) p,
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
  final basket = [for (final l in ref.watch(cartViewProvider.select((v) => v.lines))) l.product];
  // With the same medicine from another maker in the basket, this would be taken instead of
  // it and not on top. Only once both are in there is it worth a word.
  final isIn = basket.any((p) => p.id == id);
  return [
    ...safetyNotes(
      [product, ...basket.where((p) => p.id != id && (isIn || !p.isSameMedicine(product)))],
      patients: ref.watch(meProvider)?.patients ?? const [],
      catalogue: ref.watch(productsProvider),
    ).where((note) => note.productIds.contains(id)),
  ];
});

/// The latest prescription with this medicine that was good for one order and went with that.
final usedUpProvider = Provider.autoDispose.family<Prescription?, String>((ref, id) {
  final now = ref.watch(clockProvider)(), find = ref.watch(findProductProvider);
  return ref
      .watch(prescriptionsProvider)
      .where((rx) => rx.usedOn != null && !rx.expiredOn(now) && rx.lists(id, find))
      .firstOrNull;
});

/// The approved prescription a pharmacist found this medicine on, whoever makes it.
final onPrescriptionProvider = Provider.autoDispose.family<Prescription?, String>((ref, id) {
  final now = ref.watch(clockProvider)(), find = ref.watch(findProductProvider);
  return ref
      .watch(prescriptionsProvider)
      .where((rx) => rx.status == RxStatus.approved && rx.usableOn(now) && rx.lists(id, find))
      .firstOrNull;
});

/// How many of a product are in the basket, and how many it could hold as it is now.
final holdProvider = Provider.autoDispose.family<({int now, int most}), String>((ref, id) {
  ref.watch(cartProvider);
  final cart = ref.read(cartProvider.notifier);
  final product = ref.row(Col.products, id);
  return (now: cart.qtyOf(id), most: product == null ? 0 : cart.mostOf(product));
});
