import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/state/reads.dart';
import '../../core/state/store.dart';
import 'shelves.dart';

/// The list of what to buy from the wholesaler: what the shelves ask for, and what the
/// shopkeeper made of it.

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

final buyChangesProvider = NotifierProvider<BuyChanges, Map<String, BuyChange>>(BuyChanges.new);

/// Remembers what was changed by hand, so that a list can be made in between two customers.
final class BuyChanges extends Notifier<Map<String, BuyChange>> {
  String? _key;

  @override
  Map<String, BuyChange> build() {
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    _key = me == null ? null : 'order-list:$me';
    final saved = _key == null ? null : ref.watch(storeProvider).read(_key!);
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
    if (_key case final key?) {
      final json = {
        for (final MapEntry(key: id, value: c) in changes.entries)
          id: {'qty': c.qty, 'stock': c.stock},
      };
      ref.read(storeProvider).write(key, changes.isEmpty ? null : jsonEncode(json));
    }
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
}

/// The list as it stands. What was changed by hand counts until the packs have come in.
List<BuyLine> buyList(
  List<Product> products,
  Map<String, int> sold,
  Map<String, BuyChange> changes,
  DateTime now,
) {
  final wanted = toBuy(products, sold, now), ids = {for (final p in wanted) p.id};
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

/// A change is over once the shelf has grown by about what was to be bought.
BuyChange? _standing(BuyChange? change, int stock) =>
    change != null && change.qty > 0 && stock - change.stock >= (change.qty / 2).ceil()
    ? null
    : change;

final buyListProvider = Provider<List<BuyLine>>(
  (ref) => buyList(
    ref.watch(shelvesProvider),
    ref.watch(unitsSoldProvider),
    ref.watch(buyChangesProvider),
    ref.watch(clockProvider)(),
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
