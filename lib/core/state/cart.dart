import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import 'reads.dart';
import 'store.dart';

/// The basket and the choices made at checkout. Kept on this phone, per account.
@immutable
final class Cart {
  const Cart({
    this.items = const {},
    this.couponCode,
    this.usePoints = false,
    this.useWallet = false,
    this.tip = Money.zero,
    this.addressId,
    this.slot,
    this.payMethod = PayMethod.cash,
    this.prescriptionId,
    this.note = '',
  });

  factory Cart.fromJson(Json j) => Cart(
    items: j.intMap('items'),
    couponCode: j.strOrNull('couponCode'),
    usePoints: j.flag('usePoints', or: false),
    useWallet: j.flag('useWallet', or: false),
    addressId: j.strOrNull('addressId'),
    payMethod: j.pick('payMethod', PayMethod.values, or: PayMethod.cash),
    prescriptionId: j.strOrNull('prescriptionId'),
    note: j.str('note', or: ''),
  );

  /// Units by product id, in the order they were added.
  final Map<String, int> items;
  final String? couponCode;
  final bool usePoints;
  final bool useWallet;
  final Money tip;

  /// Null means the default address.
  final String? addressId;

  /// Null means as soon as possible.
  final DeliverySlot? slot;
  final PayMethod payMethod;
  final String? prescriptionId;
  final String note;

  int get units => items.values.fold(0, (t, q) => t + q);
  bool get isEmpty => items.isEmpty;

  /// The slot and tip are left out: both are a choice for today only.
  Json toJson() => {
    'items': items,
    if (couponCode != null) 'couponCode': couponCode,
    'usePoints': usePoints,
    'useWallet': useWallet,
    if (addressId != null) 'addressId': addressId,
    'payMethod': payMethod.name,
    if (prescriptionId != null) 'prescriptionId': prescriptionId,
    'note': note,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(slot: () => null)`.
  Cart copyWith({
    Map<String, int>? items,
    String? Function()? couponCode,
    bool? usePoints,
    bool? useWallet,
    Money? tip,
    String? Function()? addressId,
    DeliverySlot? Function()? slot,
    PayMethod? payMethod,
    String? Function()? prescriptionId,
    String? note,
  }) => Cart(
    items: items ?? this.items,
    couponCode: couponCode == null ? this.couponCode : couponCode(),
    usePoints: usePoints ?? this.usePoints,
    useWallet: useWallet ?? this.useWallet,
    tip: tip ?? this.tip,
    addressId: addressId == null ? this.addressId : addressId(),
    slot: slot == null ? this.slot : slot(),
    payMethod: payMethod ?? this.payMethod,
    prescriptionId: prescriptionId == null ? this.prescriptionId : prescriptionId(),
    note: note ?? this.note,
  );
}

final cartProvider = NotifierProvider<CartNotifier, Cart>(CartNotifier.new);

final class CartNotifier extends Notifier<Cart> {
  String? _key;

  @override
  Cart build() {
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    _key = me == null ? null : 'cart:$me';
    final saved = _key == null ? null : ref.watch(storeProvider).read(_key!);
    if (saved == null) return const Cart();
    try {
      return Cart.fromJson(asJson(jsonDecode(saved)));
    } on FormatException {
      return const Cart();
    }
  }

  void change(Cart Function(Cart now) edit) {
    state = edit(state);
    if (_key case final key?) {
      ref.read(storeProvider).write(key, state.isEmpty ? null : jsonEncode(state.toJson()));
    }
  }

  int qtyOf(String productId) => state.items[productId] ?? 0;

  /// Sets how many units are in the basket, within stock and the per-order limit.
  /// Returns what was actually set. When that is less, [whyNoMore] has the words for it.
  int setQty(Product product, int qty) {
    final allowed = qty.clamp(0, mostOf(product)).toInt();
    final items = {...state.items};
    allowed == 0 ? items.remove(product.id) : items[product.id] = allowed;
    change((c) => c.copyWith(items: items));
    return allowed;
  }

  int add(Product product, [int qty = 1]) => setQty(product, qtyOf(product.id) + qty);

  /// How many of [product] the basket could hold as it is now.
  int mostOf(Product product) => max(0, min(product.stock, product.roomBeside(_items)));

  /// What to tell somebody who wants more of [product] than [mostOf].
  String whyNoMore(Product product) => product.stock <= 0
      ? '${product.name} is out of stock.'
      : product.stock < product.roomBeside(_items)
      ? 'Only ${product.stock} of ${product.name} left.'
      : product.limitBeside(_items);

  List<CartLine> get _items {
    final db = ref.read(backendProvider).db;
    return [
      for (final MapEntry(key: id, value: qty) in state.items.entries)
        if (db.find(Col.products, id) case final p?) (product: p, qty: qty),
    ];
  }

  void remove(String productId) =>
      change((c) => c.copyWith(items: {...c.items}..remove(productId)));

  /// Adds everything from a past order, refill plan or pharmacist's suggestion.
  /// Returns the names of products that could not be added in full.
  List<String> addAll(Iterable<CartItem> wanted) {
    final db = ref.read(backendProvider).db;
    final short = <String>[];
    for (final item in wanted) {
      final product = db.find(Col.products, item.productId);
      if (product == null || !product.active) {
        short.add('An item we no longer sell');
      } else {
        final want = min(qtyOf(product.id) + item.qty, product.maxPerOrder);
        if (setQty(product, want) < want) short.add(product.name);
      }
    }
    return short;
  }

  void clear() => change((c) => Cart(addressId: c.addressId, payMethod: c.payMethod));
}

typedef CartLine = ({Product product, int qty});

/// The basket worked out against today's prices and stock.
@immutable
final class CartView {
  const CartView({
    required this.lines,
    required this.short,
    required this.quote,
    required this.coupon,
    required this.address,
    required this.points,
    required this.wallet,
  });

  final List<CartLine> lines;

  /// Lines asking for more than is on the shelf now, by product id, with what is left.
  final Map<String, int> short;
  final Quote quote;
  final Coupon? coupon;
  final Address? address;

  /// Points and wallet money the customer has, whether or not they are being used.
  final int points;
  final Money wallet;

  Bill get bill => quote.bill;
  bool get isEmpty => lines.isEmpty;
  bool get needsRx => lines.any((l) => l.product.needsRx);
  int get units => lines.fold(0, (t, l) => t + l.qty);
}

final cartViewProvider = Provider<CartView>((ref) {
  final cart = ref.watch(cartProvider);
  final shop = ref.watch(shopProvider);
  final now = ref.watch(clockProvider)();
  final lines = <CartLine>[];
  final short = <String, int>{};
  for (final MapEntry(key: id, value: qty) in cart.items.entries) {
    final product = ref.row(Col.products, id);
    if (product == null || !product.active) continue;
    lines.add((product: product, qty: qty));
    if (product.stockOn(now) < qty) short[id] = product.stockOn(now);
  }
  final code = cart.couponCode?.toUpperCase();
  final coupon = code == null
      ? null
      : ref.rows(Col.coupons).where((c) => c.code == code).firstOrNull;
  final past = ref.watch(ordersProvider).where((o) => !o.status.isFailed).toList();
  final addresses = ref.watch(addressesProvider);
  final points = ref.watch(balanceProvider(LedgerKind.points));
  final wallet = Money(max(0, ref.watch(balanceProvider(LedgerKind.wallet))));
  final payFromWallet = cart.useWallet || cart.payMethod == PayMethod.wallet;
  return CartView(
    lines: lines,
    short: short,
    coupon: coupon,
    address: addresses.where((a) => a.id == cart.addressId).firstOrNull ?? addresses.firstOrNull,
    points: points,
    wallet: wallet,
    quote: quote(
      shop: shop,
      items: lines,
      now: now,
      slot: cart.slot?.kind ?? SlotKind.express,
      coupon: coupon,
      couponUses: past.where((o) => o.bill.couponCode == code).length,
      firstOrder: past.isEmpty,
      points: cart.usePoints ? points : 0,
      wallet: payFromWallet ? wallet : Money.zero,
      tip: cart.tip,
    ),
  );
});
