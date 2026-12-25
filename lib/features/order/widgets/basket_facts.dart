import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';

/// What the basket and the checkout both have to know, worked out from the same live data
/// so that they never disagree.

// ── What cannot be delivered as it stands ───────────────────────────────────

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

extension BasketFixes on CartNotifier {
  /// Makes one line deliverable: fewer of it, none of it, or an earlier delivery.
  void fix(String productId, Trouble trouble) => trouble.kind == TroubleKind.expires
      ? change((c) => c.copyWith(slot: () => null))
      : change((c) {
          final items = {...c.items};
          trouble.left == 0 ? items.remove(productId) : items[productId] = trouble.left;
          return c.copyWith(items: items);
        });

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

/// The prescription that goes with this order: the one that was chosen, or else an approved
/// one that lists these very medicines. Null when there is none, or none is needed.
final basketRxProvider = Provider<Prescription?>((ref) {
  final view = ref.watch(cartViewProvider);
  if (!view.needsRx) return null;
  final usable = ref.watch(usableRxProvider);
  final chosen = ref.watch(cartProvider.select((c) => c.prescriptionId));
  final needed = {
    for (final l in view.lines)
      if (l.product.needsRx) l.product.id,
  };
  return usable.where((rx) => rx.id == chosen).firstOrNull ??
      usable.where((rx) => listsAll(rx, needed)).firstOrNull;
});

/// Whether the pharmacist has found all of [productIds] on [rx].
bool listsAll(Prescription rx, Set<String> productIds) =>
    rx.status == RxStatus.approved &&
    {for (final i in rx.suggested) i.productId}.containsAll(productIds);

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
  final times = <String, int>{};
  for (final order in ref.watch(ordersProvider)) {
    if (order.status != OrderStatus.delivered) continue;
    for (final line in order.lines) {
      times.update(line.productId, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final often = [
    for (final p in ref.watch(productsProvider))
      if (times.containsKey(p.id) && p.stockOn(now) > 0) p,
  ];
  return often..sort((a, b) => times[b.id]!.compareTo(times[a.id]!));
});
