import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/state/reads.dart';
import '../common/removals.dart';
import '../common/sales.dart';
import 'clearing.dart';
import 'sales_figures.dart' show daysAfter, expirySoonDays, salesProvider;

// What stands on the shelves, how fast it goes and how much of it to buy. Kept away from the
// screens, so that every sum can be checked on its own.

// ── What is there ───────────────────────────────────────────────────────────

/// Everything the shop keeps, also what customers do not see, by name. A batch that was cleared
/// away is gone from here at once, also while that can still be undone.
final shelvesProvider = Provider<List<Product>>((ref) {
  final leaving = ref.watch(clearingProvider);
  return [for (final p in ref.rows(Col.products)) withoutLeaving(p, leaving)]
    ..sort((a, b) => _byName(a, b));
});

/// One product the way [shelvesProvider] has it. Null once it is gone.
final onShelfProvider = Provider.autoDispose.family<Product?, String>((ref, id) {
  final p = ref.row(Col.products, id);
  return p == null ? null : withoutLeaving(p, ref.watch(clearingProvider));
});

int _byName(Product a, Product b) {
  final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return name != 0 ? name : a.id.compareTo(b.id);
}

/// What the shelf of a product says: which batches stand on it, which one goes next, and how full
/// it looks.
extension ShelfFacts on Product {
  /// Batches in the order they are sold: whatever expires first goes first. One that was
  /// recalled is not sold at all.
  List<StockBatch> get inSellingOrder =>
      [...batches.where((b) => b.qty > 0 && b.recalled == null)]
        ..sort((a, b) => a.expiry.compareTo(b.expiry));

  /// Batches that were called back, the latest first. Also those of which nothing is left: who
  /// bought them still has to hear of it.
  List<StockBatch> get calledBack =>
      [...batches.where((b) => b.recalled != null)]
        ..sort((a, b) => b.recalled!.at.compareTo(a.recalled!.at));

  /// Batches that are out of date but still stand there, the oldest first.
  List<StockBatch> expiredOn(DateTime now) => [...inSellingOrder.where((b) => b.expiredOn(now))];

  /// The batch the next customer gets.
  StockBatch? nextOut(DateTime now) => inSellingOrder.where((b) => !b.expiredOn(now)).firstOrNull;

  /// How full the shelf looks, from 0 to 1. A shelf counts as full with four times the
  /// amount at which the shop wants to be warned.
  double fullnessOn(DateTime now) => (stockOn(now) / (math.max(lowAt, 1) * 4)).clamp(0.0, 1.0);
}

// ── Filters and order ───────────────────────────────────────────────────────

/// Which products the stock list shows.
enum StockFilter {
  all('All'),
  low('Low'),
  out('Out'),
  expiring('Expiring in $expirySoonDays days'),
  expired('Expired'),
  recalled('Recalled'),
  hidden('Hidden');

  const StockFilter(this.label);
  final String label;

  /// "Low" also has what is sold out, like the badge of the tab: all of it has to be bought.
  bool fits(Product p, DateTime now) => switch (this) {
    all => true,
    low => p.active && p.isLowOn(now),
    out => p.active && p.stockOn(now) == 0,
    expiring => p.active && p.inSellingOrder.any((b) => b.expiresWithin(now, expirySoonDays)),
    expired => p.inSellingOrder.any((b) => b.expiredOn(now)),
    recalled => p.calledBack.isNotEmpty,
    hidden => !p.active,
  };

  /// The order that fits until somebody chooses another one.
  StockSort get sort => switch (this) {
    all || recalled || hidden => StockSort.name,
    low || out => StockSort.emptiest,
    expiring || expired => StockSort.expiry,
  };
}

/// In which order the stock list shows them.
enum StockSort {
  name('A to Z'),
  emptiest('Emptiest first'),
  fastest('Sells fastest'),
  expiry('Expires first');

  const StockSort(this.label);
  final String label;
}

/// What the stock list shows. Another screen can open the list on what it talks about:
/// `ref.read(stockViewProvider.notifier).show(StockFilter.low)`.
typedef StockView = ({StockFilter filter, StockSort sort});

/// What the stock list shows, and in which order.
final stockViewProvider = NotifierProvider<StockViewChoice, StockView>(StockViewChoice.new);

/// Remembers the filter and the order for as long as the same person is signed in.
final class StockViewChoice extends Notifier<StockView> {
  @override
  StockView build() {
    // The next person on this phone starts with everything.
    ref.watch(sessionProvider.select((s) => s?.userId));
    return (filter: StockFilter.all, sort: StockFilter.all.sort);
  }

  /// Shows what fits [filter], in the order that suits it.
  void show(StockFilter filter) => state = (filter: filter, sort: filter.sort);

  void sortBy(StockSort sort) => state = (filter: state.filter, sort: sort);
}

/// [products], which come by name, the way [view] wants them. A search shows the best match
/// first, whatever the order was.
List<Product> arrangeStock(
  List<Product> products,
  StockView view, {
  required DateTime now,
  String query = '',
  Map<String, int> sold = const {},
}) {
  final found = query.trim().isEmpty ? products : searchProducts(products, query);
  final shown = [...found.where((p) => view.filter.fits(p, now))];
  if (query.trim().isNotEmpty || view.sort == StockSort.name) return shown;
  final never = DateTime(9999);
  DateTime ends(Product p) => p.inSellingOrder.firstOrNull?.expiry ?? never;
  return shown..sort((a, b) {
    final order = switch (view.sort) {
      StockSort.name => 0,
      StockSort.emptiest => a.stockOn(now).compareTo(b.stockOn(now)),
      StockSort.fastest => (sold[b.id] ?? 0).compareTo(sold[a.id] ?? 0),
      StockSort.expiry => ends(a).compareTo(ends(b)),
    };
    return order != 0 ? order : _byName(a, b);
  });
}

// ── How fast it goes ────────────────────────────────────────────────────────

/// How many days back the pace of a product is measured, today included.
const paceDays = 30;

DateTime _paceStart(DateTime now) => daysAfter(dayOf(now), 1 - paceDays);

/// Counted in UTC, where every day has 24 hours.
int _daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Units of every product sold in the last [paceDays] days, by product id.
Map<String, int> unitsSold(Iterable<Order> orders, DateTime now) {
  final from = _paceStart(now), sold = <String, int>{};
  for (final o in orders) {
    if (o.createdAt.isBefore(from) || !o.isSale) continue;
    for (final l in o.lines) {
      sold.update(l.productId, (n) => n + l.qty, ifAbsent: () => l.qty);
    }
  }
  return sold;
}

/// Units of one product sold on each of the last [paceDays] days, today last.
List<int> dailyUnits(Iterable<Order> orders, String productId, DateTime now) {
  final days = List.filled(paceDays, 0), from = _paceStart(now);
  for (final o in orders) {
    final day = _daysBetween(from, o.createdAt);
    if (day < 0 || day >= paceDays || !o.isSale) continue;
    for (final l in o.lines) {
      if (l.productId == productId) days[day] += l.qty;
    }
  }
  return days;
}

/// Units sold of everything, by product id.
final unitsSoldProvider = Provider<Map<String, int>>(
  (ref) => unitsSold(ref.watch(salesProvider), ref.watch(clockProvider)()),
);

/// How many of [p] go in a day, when [sold] went in the last [paceDays] days. Something that
/// came in last week is measured by that week, not by a month in which nobody could buy it.
double pacePerDay(Product p, int sold, DateTime now) =>
    sold / _daysBetween(p.createdAt, now).clamp(7, paceDays);

/// For how many days [stock] lasts at [perDay]. Null when nothing sells.
int? daysLeft(int stock, double perDay) => perDay <= 0 ? null : (stock / perDay).floor();

/// How long the shelf lasts, in words.
String paceWords(Product p, int sold, DateTime now) {
  final stock = p.stockOn(now);
  if (stock == 0) return 'Sold out';
  return switch (daysLeft(stock, pacePerDay(p, sold, now))) {
    null => 'None sold in the last $paceDays days',
    0 => 'Runs out today at this pace',
    final days when days < 60 => 'About ${count(days, 'day')} left at this pace',
    final days when days < 365 => 'About ${days ~/ 30} months left at this pace',
    _ => 'More than a year left at this pace',
  };
}

// ── What to buy ─────────────────────────────────────────────────────────────

/// A shelf that is empty within so many days belongs on the order list, even when it does
/// not count as low yet.
const runsOutDays = 7;

/// The parts of [packsToBuy], so that the person who has to trust it can add them up.
typedef BuySum = ({
  /// What sells in [paceDays] days at the current pace.
  int sells,

  /// The low-stock level, kept as a reserve.
  int reserve,

  /// One more when nothing sells, because a shelf at its low-stock level counts as low.
  int spare,

  /// Packs on the shelf that somebody will buy before their date.
  int usable,
  int packs,
});

/// What was ordered from a wholesaler and has not come so far, the oldest first.
final awaitedProvider = Provider<List<Purchase>>((ref) {
  final gone = ref.watch(removedProvider);
  return [
    for (final p in ref.rows(Col.purchases))
      if (!p.hasArrived && !gone.contains(p.id)) p,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
});

/// Packs that are on their way to the shop, by product.
final onTheWayProvider = Provider<Map<String, int>>((ref) => onTheWay(ref.watch(awaitedProvider)));

/// How many packs of [p] to buy, so that they last another [paceDays] days at the pace they
/// sell now.
///
/// What sells in that time, plus the low-stock level as a reserve, minus what is on the shelf.
/// Packs that will pass their date before anybody buys them do not count as on the shelf. It
/// is always enough to be above the low-stock level again.
int packsToBuy(Product p, {required int sold, required DateTime now}) =>
    buySum(p, sold: sold, now: now).packs;

/// [packsToBuy] with everything it is made of.
BuySum buySum(Product p, {required int sold, required DateTime now}) {
  final perDay = pacePerDay(p, sold, now);
  var usable = 0.0;
  for (final batch in p.inSellingOrder) {
    if (batch.expiredOn(now)) continue;
    // It can still be sold on its last day.
    final days = _daysBetween(now, batch.expiry) + 1;
    final all = usable + batch.qty;
    usable = days >= paceDays ? all : math.max(usable, math.min(all, perDay * days));
  }
  final shelf = usable.floor(), sells = (perDay * paceDays).ceil(), spare = sells == 0 ? 1 : 0;
  return (
    sells: sells,
    reserve: p.lowAt,
    spare: spare,
    usable: shelf,
    packs: math.max(0, sells + p.lowAt + spare - shelf),
  );
}

/// How [packsToBuy] works, for the person who has to trust it.
const howMuchToBuy =
    'Enough for the next $paceDays days: what sold in the last $paceDays, plus your '
    'low-stock level, minus what is on the shelf.';

/// What has to be bought: low, sold out or empty within [runsOutDays] days, and not [coming]
/// already. What is needed first comes first.
List<Product> toBuy(
  Iterable<Product> products,
  Map<String, int> sold,
  DateTime now, {
  Map<String, int> coming = const {},
}) {
  int lasts(Product p) =>
      daysLeft(p.stockOn(now), pacePerDay(p, sold[p.id] ?? 0, now)) ??
      (p.stockOn(now) == 0 ? 0 : 1 << 30);
  return [
    for (final p in products)
      if (p.active && !coming.containsKey(p.id) && (p.isLowOn(now) || lasts(p) <= runsOutDays)) p,
  ]..sort((a, b) {
    final soonest = lasts(a).compareTo(lasts(b));
    return soonest != 0 ? soonest : _byName(a, b);
  });
}

// ── Counting ────────────────────────────────────────────────────────────────

/// Packs of a batch that are sold but still on the shelf, because nobody has put them into a
/// bag so far, and the orders they are for.
({int units, List<String> orders}) notPackedYet(
  Iterable<Order> open,
  String productId,
  String batchNo,
) {
  var units = 0;
  final orders = <String>[];
  for (final o in open) {
    if (o.status != OrderStatus.placed && o.status != OrderStatus.accepted) continue;
    final mine = [
      for (final l in o.lines)
        if (l.productId == productId && !l.packed)
          for (final b in l.batches)
            if (b.batchNo == batchNo) b.qty,
    ].fold(0, (sum, n) => sum + n);
    if (mine == 0) continue;
    units += mine;
    orders.add(o.number);
  }
  return (units: units, orders: orders);
}

// ── Finding by barcode ──────────────────────────────────────────────────────

/// Letters, digits and dashes in one piece with at least one digit, as scanners send them.
bool looksLikeBarcode(String typed) => RegExp(r'^(?=.*\d)[0-9A-Za-z-]{6,60}$').hasMatch(typed);

/// The product with exactly this barcode.
Product? byBarcode(Iterable<Product> products, String typed) {
  final code = typed.trim();
  return code.isEmpty ? null : products.where((p) => p.barcode == code).firstOrNull;
}
