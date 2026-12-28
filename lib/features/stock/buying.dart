import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/state/mine.dart';
import '../../core/state/reads.dart';
import '../staff/shelves.dart';

// The list of what to buy from the wholesaler: what the shelves ask for, and what the
// shopkeeper made of it.

/// One product on the order list.
typedef BuyLine = ({
  Product product,

  /// Packs to buy.
  int qty,

  /// What was suggested. Zero for something the shopkeeper added.
  int suggested,

  /// Units sold in the last thirty days.
  int sold,
});

/// What somebody decided about a product: how many packs, or none at all, and how many were on
/// the shelf at that moment.
typedef BuyChange = ({int qty, int stock});

/// What was changed by hand on the order list, by product id.
final buyChangesProvider = NotifierProvider<BuyChanges, Map<String, BuyChange>>(BuyChanges.new);

/// Remembers what was changed by hand, so that a list can be made in between two customers.
final class BuyChanges extends Notifier<Map<String, BuyChange>> {
  static const _key = 'order-list';

  @override
  Map<String, BuyChange> build() {
    final saved = ref.watch(myStoreProvider).read(_key);
    if (saved == null) return const {};
    try {
      final all = asJson(jsonDecode(saved));
      return {
        for (final id in all.keys)
          if (all.intMap(id) case {'qty': final qty, 'stock': final stock})
            id: (qty: qty, stock: stock),
      };
    } on FormatException {
      return const {};
    }
  }

  void _keep(Map<String, BuyChange> changes) {
    state = changes;
    final json = {
      for (final MapEntry(key: id, value: c) in changes.entries)
        id: {'qty': c.qty, 'stock': c.stock},
    };
    ref.read(myStoreProvider).write(_key, changes.isEmpty ? null : jsonEncode(json));
  }

  /// Buys [qty] packs of [product]. Zero takes it off the list.
  void setQty(Product product, int qty) => _keep({
    ...state,
    product.id: (qty: math.max(0, qty), stock: product.stockOn(ref.read(clockProvider)())),
  });

  /// Puts back what was there before, for "Undo".
  void restore(String productId, BuyChange? before) {
    final next = {...state}..remove(productId);
    _keep(before == null ? next : {...next, productId: before});
  }

  /// Back to the suggestions.
  void startAgain() => _keep(const {});

  /// Everything as it was [before], for "Undo".
  void restoreAll(Map<String, BuyChange> before) => _keep(before);
}

/// The list as it stands. What was changed by hand counts until the packs have come in, and what
/// is already [coming] is not suggested.
List<BuyLine> buyList(
  List<Product> products,
  Map<String, int> sold,
  Map<String, BuyChange> changes,
  DateTime now, {
  Map<String, int> coming = const {},
}) {
  final wanted = toBuy(products, sold, now, coming: coming), ids = {for (final p in wanted) p.id};
  final added = [
    for (final p in products)
      if (p.active && !ids.contains(p.id) && changes.containsKey(p.id)) p,
  ];
  return [
    for (final p in [...wanted, ...added])
      if ((
            sold: sold[p.id] ?? 0,
            suggested: ids.contains(p.id) ? packsToBuy(p, sold: sold[p.id] ?? 0, now: now) : 0,
          )
          case (:final sold, :final suggested))
        if (_standing(changes[p.id], p.stockOn(now))?.qty ?? suggested case final qty when qty > 0)
          (product: p, qty: qty, suggested: suggested, sold: sold),
  ];
}

/// The change, as long as it counts. It is over once the shelf has grown by at least half of what
/// was to be bought.
BuyChange? _standing(BuyChange? change, int stock) =>
    change != null && change.qty > 0 && stock - change.stock >= (change.qty / 2).ceil()
    ? null
    : change;

/// What to buy, worked out from the live shelves.
final buyListProvider = Provider<List<BuyLine>>(
  (ref) => buyList(
    ref.watch(shelvesProvider),
    ref.watch(unitsSoldProvider),
    ref.watch(buyChangesProvider),
    ref.watch(clockProvider)(),
    coming: ref.watch(onTheWayProvider),
  ),
);

/// The list as a message a wholesaler can work through.
String buyListText(List<BuyLine> lines, ShopSettings shop, DateTime now) => [
  'Order from ${shop.name}, ${fullDateLabel(now)}',
  '',
  for (final l in lines)
    '${l.qty} x ${l.product.name}, ${l.product.pack}'
        '${l.product.maker.isEmpty ? '' : ' (${l.product.maker})'}',
  '',
  '${count(lines.length, 'product')}, ${count(lines.fold(0, (sum, l) => sum + l.qty), 'pack')}',
  if (shop.phone.isNotEmpty) 'Questions? Call ${phoneLabel(shop.phone)}.',
].join('\n');

/// The same as rows of a table, with headings.
List<List<Object?>> buyListTable(List<BuyLine> lines) => [
  const ['Product', 'Pack', 'Maker', 'Barcode', 'Packs'],
  for (final l in lines)
    [l.product.name, l.product.pack, l.product.maker, l.product.barcode ?? '', l.qty],
];
