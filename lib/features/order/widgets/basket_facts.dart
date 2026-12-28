// What the basket and the checkout both have to know, worked out from the same live data so that
// they never disagree.

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../../common/shelf.dart' as shelf;

// ── What cannot be delivered as it stands ───────────────────────────────────

/// What can be wrong with a line of the basket.
enum TroubleKind {
  /// None on the shelf.
  gone,

  /// Fewer on the shelf than asked for.
  few,

  /// More than one order may take.
  tooMany,

  /// Enough today, but it expires before the chosen delivery time.
  expires,
}

/// Why a line cannot be delivered as it stands, and how many could be.
typedef Trouble = ({TroubleKind kind, int left});

/// What is wrong with [line] in this [basket], or null when it can be delivered as it is. [slot] is
/// the chosen delivery time, null for as soon as possible.
Trouble? troubleWith(CartLine line, List<CartLine> basket, DateTime now, DeliverySlot? slot) {
  final (:product, :qty) = line;
  final left = product.stockOn(now);
  if (left == 0) return (kind: TroubleKind.gone, left: 0);
  if (left < qty) return (kind: TroubleKind.few, left: left);
  final room = product.roomBeside(basket);
  if (room < qty) return (kind: TroubleKind.tooMany, left: room);
  if (slot != null && product.stockOn(slot.end) < qty) {
    return (kind: TroubleKind.expires, left: product.stockOn(slot.end));
  }
  return null;
}

/// What to tell the customer about [trouble].
String troubleWords(
  Product product,
  Trouble trouble,
  List<CartLine> basket,
  DeliverySlot? slot,
  DateTime now,
) => switch (trouble.kind) {
  TroubleKind.gone => 'Out of stock',
  TroubleKind.few => 'Only ${trouble.left} left',
  TroubleKind.tooMany => product.limitBeside(basket),
  TroubleKind.expires => 'Expires before ${midSentence(dayLabel(slot?.end ?? now, now))}',
};

/// Everything in the basket that needs attention, by product id.
final troubleProvider = Provider<Map<String, Trouble>>((ref) {
  final lines = ref.watch(cartViewProvider).lines;
  final slot = ref.watch(cartProvider.select((c) => c.slot));
  final now = ref.watch(clockProvider)();
  return {for (final line in lines) line.product.id: ?troubleWith(line, lines, now, slot)};
});

/// Ways to put the basket right.
extension BasketFixes on CartNotifier {
  /// Makes one line deliverable: fewer of it, none of it, or an earlier delivery.
  void fix(String productId, Trouble trouble) => trouble.kind == TroubleKind.expires
      ? change((c) => c.copyWith(slot: () => null))
      : change((c) {
          final items = {...c.items};
          trouble.left == 0 ? items.remove(productId) : items[productId] = trouble.left;
          return c.copyWith(items: items);
        });

  /// The same as [fix] for every line in trouble, by product id.
  void fixAll(Map<String, Trouble> all) => all.forEach(fix);

  /// Puts a line back where it was before it was taken out.
  void putBack(String productId, Map<String, int> before) => change((c) {
    return c.copyWith(
      items: {
        for (final MapEntry(key: id, value: qty) in before.entries)
          if (id == productId || c.items.containsKey(id)) id: c.items[id] ?? qty,
        ...c.items,
      },
    );
  });
}

// ── Prescription ────────────────────────────────────────────────────────────

/// Prescriptions an order can use today, newest first.
final usableRxProvider = Provider<List<Prescription>>((ref) {
  final now = ref.watch(clockProvider)();
  return [...ref.watch(prescriptionsProvider).where((rx) => rx.usableOn(now))];
});

/// Prescriptions that were good for one order and went with it, the latest first. They stay in
/// sight, or somebody who looks for one would only wonder where it is.
final usedRxProvider = Provider<List<Prescription>>((ref) {
  final now = ref.watch(clockProvider)();
  return [
    ...ref.watch(prescriptionsProvider).where((rx) => rx.usedOn != null && !rx.expiredOn(now)),
  ];
});

/// What has to be on a prescription, by product id.
final needingRxProvider = Provider<Map<String, String>>(
  (ref) => {
    for (final l in ref.watch(cartViewProvider).lines)
      if (l.product.needsRx) l.product.id: l.product.name,
  },
);

/// The prescription that was chosen, and why it is no good for what is in the basket, if it is
/// not.
final chosenRxProvider = Provider<({Prescription rx, String? problem})?>((ref) {
  final id = ref.watch(cartProvider.select((c) => c.prescriptionId));
  final rx = ref.watch(usableRxProvider).where((rx) => rx.id == id).firstOrNull;
  if (rx == null) return null;
  final now = ref.watch(clockProvider)(), find = ref.watch(findProductProvider);
  return (rx: rx, problem: rx.whyNotFor(ref.watch(needingRxProvider), find, now: now));
});

/// The prescription that goes with this order: the one that was chosen, or else an approved
/// one that lists these very medicines. Null when there is none, or none is needed.
final basketRxProvider = Provider<Prescription?>((ref) {
  final needed = ref.watch(needingRxProvider).keys;
  if (needed.isEmpty) return null;
  final chosen = ref.watch(chosenRxProvider), find = ref.watch(findProductProvider);
  if (chosen != null && chosen.problem == null) return chosen.rx;
  return ref.watch(usableRxProvider).where((rx) => rx.listsAll(needed, find)).firstOrNull;
});

/// How well a prescription fits what is in the basket.
extension RxForBasket on Prescription {
  /// Whether the pharmacist has found all of [productIds] on it.
  bool listsAll(Iterable<String> productIds, FindProduct find) =>
      status == RxStatus.approved && productIds.every((id) => lists(id, find));

  /// How things stand with it for an order of [productIds], in two words.
  String stateFor(Iterable<String> productIds, FindProduct find) => usedOn != null
      ? 'Used on $usedOn'
      : status != RxStatus.approved || listsAll(productIds, find)
      ? status.label
      : 'Will be checked';
}

/// What a pharmacist would point out, for everyone this account orders for.
final basketNotesProvider = Provider<List<SafetyNote>>((ref) {
  final lines = ref.watch(cartViewProvider.select((v) => v.lines));
  final patients = ref.watch(meProvider.select((me) => me?.patients ?? const []));
  return safetyNotes(
    [for (final l in lines) l.product],
    patients: patients,
    catalogue: ref.watch(productsProvider),
  );
});

// ── Coupons and points ──────────────────────────────────────────────────────

/// What a coupon would do for this basket, or why it cannot be used.
typedef CouponOffer = ({Coupon coupon, Money saves, String? problem});

/// Every coupon there is, the one that saves the most first.
final couponOffersProvider = Provider<List<CouponOffer>>((ref) {
  final view = ref.watch(cartViewProvider);
  final cart = ref.watch(cartProvider);
  final shop = ref.watch(shopProvider);
  final now = ref.watch(clockProvider)();
  final orders = ref.watch(ordersProvider);
  Quote priced(Coupon? coupon) {
    final history = couponHistory(orders, coupon);
    return quote(
      shop: shop,
      items: view.lines,
      now: now,
      slot: cart.slot?.kind ?? SlotKind.express,
      coupon: coupon,
      couponUses: history.uses,
      firstOrder: history.firstOrder,
      points: cart.usePoints ? view.points : 0,
    );
  }

  final without = priced(null).bill.total;
  final offers = [
    for (final coupon in ref.rows(Col.coupons))
      if (priced(coupon) case Quote(:final bill, :final couponProblem))
        (coupon: coupon, saves: without - bill.total, problem: couponProblem),
  ];
  // Then the ones a few more items away, nearest first, and last those that will not work.
  int rank(CouponOffer o) => o.problem == null
      ? o.saves.minor
      : o.coupon.minOrder > view.bill.subtotal
      ? -o.coupon.minOrder.minor
      : -1 << 40;
  return offers..sort((a, b) => rank(b).compareTo(rank(a)));
});

/// The coupon worth using on this basket. Null when none would save anything.
final bestCouponProvider = Provider<CouponOffer?>(
  (ref) => ref
      .watch(couponOffersProvider)
      .where((o) => o.problem == null && o.saves.isPositive)
      .firstOrNull,
);

/// Points that could be used on this basket right now.
int pointsToUse(CartView view) => math.min(view.points, view.quote.maxPoints);

// ── An empty basket ─────────────────────────────────────────────────────────

/// What this person has ordered most often and could order again now.
final buyAgainProvider = Provider<List<Product>>((ref) {
  final now = ref.watch(clockProvider)();
  return [
    for (final (:product, times: _, last: _) in ref.watch(shelf.buyAgainProvider))
      if (product.stockOn(now) > 0) product,
  ];
});
