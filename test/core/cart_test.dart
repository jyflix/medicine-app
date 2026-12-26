import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

void main() {
  final now = DateTime(2026, 12, 24, 11);
  late LocalBackend backend;
  late MemoryStore store;
  late ProviderContainer box;

  ProviderContainer open() {
    final c = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        firstBackendProvider.overrideWithValue(backend),
        clockProvider.overrideWithValue(() => now),
      ],
    )..listen(cartViewProvider, (_, _) {});
    addTearDown(c.dispose);
    return c;
  }

  setUp(() async {
    final world = buildDemoWorld(now);
    backend = LocalBackend.inMemory(world.db, world.vault, clock: () => now);
    addTearDown(backend.dispose);
    await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    store = MemoryStore();
    box = open();
  });

  CartNotifier cart() => box.read(cartProvider.notifier);
  CartView view() => box.read(cartViewProvider);
  Product product(String id) => backend.db.get(Col.products, id);

  /// A product with at least [stock] on the shelf that anyone may buy.
  Product pick({int stock = 4, bool rx = false, Product? not}) => backend.db
      .all(Col.products)
      .where((p) => p.active && p.needsRx == rx && p.stockOn(now) >= stock)
      .firstWhere((p) => not == null || !p.isSameMedicine(not));

  test('adds up like the engine does', () async {
    final a = pick(), b = pick(not: a);
    cart()
      ..add(a, 2)
      ..add(b);
    expect(view().units, 3);
    expect(view().bill.subtotal, a.price * 2 + b.price);
    expect(box.read(cartProvider).items.keys, [a.id, b.id]);

    final order = await backend.placeOrder(
      OrderDraft(
        items: [
          CartItem(productId: a.id, qty: 2),
          CartItem(productId: b.id, qty: 1),
        ],
        addressId: view().address!.id,
        slot: DeliverySlot(
          kind: SlotKind.express,
          start: now,
          end: now.add(const Duration(hours: 1)),
        ),
        payMethod: PayMethod.cash,
        expectedTotal: view().bill.total,
      ),
    );
    expect(order.bill.toJson(), view().bill.toJson());
  });

  test('never holds more than one order may take', () {
    final p = pick(stock: 2);
    final most = p.stockOn(now) < p.maxPerOrder ? p.stockOn(now) : p.maxPerOrder;
    expect(cart().setQty(p, 999), most);
    expect(cart().add(p), most);
    expect(cart().setQty(p, 0), 0);
    expect(box.read(cartProvider).isEmpty, isTrue);
  });

  test('says why no more fits, also for the same medicine from another maker', () {
    final twins = [
      for (final p in backend.db.all(Col.products))
        if (p.salt == 'Paracetamol' && p.form == DosageForm.tablet) p,
    ];
    final [one, two, ...] = twins;
    expect(cart().setQty(one, 99), one.maxPerOrder);
    expect(cart().whyNoMore(one), 'You can order up to ${one.maxPerOrder} of ${one.name}.');
    expect((cart().mostOf(two), cart().add(two)), (0, 0));
    expect(
      cart().whyNoMore(two),
      'You can order up to ${one.maxPerOrder} of ${one.name}, whoever makes it.',
    );

    cart().setQty(one, one.maxPerOrder - 1);
    expect(cart().add(two), 1, reason: 'Together they fit');
    expect(cart().setQty(one, 99), one.maxPerOrder - 1);
  });

  test('holds up to fifty different products, and says so like the shop does', () {
    final different = <Product>[];
    for (final p in backend.db.all(Col.products)) {
      final fits = p.active && !p.schedule.counterOnly && p.stockOn(now) > 1 && p.maxPerOrder > 1;
      if (fits && !different.any(p.isSameMedicine)) different.add(p);
    }
    final [next, ...rest] = different.take(maxProducts + 1).toList();
    for (final p in rest) {
      expect(cart().add(p), 1);
    }
    expect((cart().mostOf(next), cart().add(next)), (0, 0));
    expect(cart().whyNoMore(next), tooManyProducts);
    expect(cart().add(rest.first), 2, reason: 'More of what is in it still fits');
    cart().setQty(rest.last, 0);
    expect(cart().add(next), 1);
  });

  test('survives a restart, per account', () async {
    final p = pick();
    cart()
      ..add(p, 2)
      ..change((c) => c.copyWith(note: 'Ring twice', tip: Money.of(20)));
    box = open();
    expect(box.read(cartProvider).items, {p.id: 2});
    expect(box.read(cartProvider).note, 'Ring twice');
    expect(box.read(cartProvider).tip, Money.zero, reason: 'a tip is a choice for today');

    await backend.signIn(demoLogins[Role.shopkeeper]!, demoPassword);
    await Future<void>.delayed(Duration.zero);
    expect(box.read(cartProvider).isEmpty, isTrue);
    await backend.signIn(demoLogins[Role.customer]!, demoPassword);
    await Future<void>.delayed(Duration.zero);
    expect(box.read(cartProvider).items, {p.id: 2});
  });

  test('says which lines the shelf cannot fill any more', () async {
    final p = pick();
    cart().setQty(p, 3);
    expect(view().short, isEmpty);
    final shop = backend.engine.db.all(Col.users).firstWhere((u) => u.role == Role.shopkeeper);
    for (final batch in product(p.id).batches) {
      backend.engine.run(shop.id, 'adjustStock', {
        'id': p.id,
        'batchNo': batch.batchNo,
        'qty': 0,
        'reason': 'Counted',
      });
    }
    await Future<void>.delayed(Duration.zero);
    expect(view().short, {p.id: 0});
  });

  test('a bad coupon says why and takes nothing off', () {
    cart().add(pick());
    final expired = backend.db.all(Col.coupons).firstWhere((c) => !c.liveOn(now));
    cart().change((c) => c.copyWith(couponCode: () => expired.code.toLowerCase()));
    expect(view().quote.couponProblem, isNotNull);
    expect(view().bill.couponOff, Money.zero);
    cart().change((c) => c.copyWith(couponCode: () => 'NOSUCHCODE'));
    expect(view().coupon, isNull);
  });

  test('knows who decided about the coupon, also after a restart', () async {
    cart().add(pick());
    bool own() => box.read(cartProvider).ownCoupon;
    expect(own(), isFalse);
    cart().change((c) => c.copyWith(couponCode: () => 'SAVE50', ownCoupon: false));
    expect(own(), isFalse, reason: 'it went on by itself');
    cart().change((c) => c.copyWith(note: 'The blue gate'));
    expect(own(), isFalse);
    cart().change((c) => c.copyWith(couponCode: () => null));
    expect(own(), isTrue, reason: 'taking it off is a choice too');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    box = open();
    expect((box.read(cartProvider).couponCode, own()), (null, true));
    cart().clear();
    expect(own(), isFalse, reason: 'the next basket starts anew');
  });

  test('wallet and points only when asked for', () {
    cart().add(pick(), 2);
    expect(view().bill.walletUsed, Money.zero);
    expect(view().bill.pointsUsed, 0);
    cart().change((c) => c.copyWith(useWallet: true, usePoints: true));
    expect(view().wallet.isPositive, isTrue);
    expect(view().bill.walletUsed, isNot(Money.zero));
    expect(view().bill.payable + view().bill.walletUsed, view().bill.total);
  });

  test('reordering reports what could not be added', () {
    final p = pick();
    final gone = backend.db.all(Col.products).firstWhere((p) => p.stockOn(now) == 0);
    final short = cart().addAll([
      CartItem(productId: p.id, qty: 1),
      CartItem(productId: gone.id, qty: 1),
      const CartItem(productId: 'no-such-thing', qty: 1),
    ]);
    expect(short, [gone.name, 'An item we no longer sell']);
    expect(box.read(cartProvider).items, {p.id: 1});
  });

  test('a prescription item is noticed', () {
    cart().add(pick(rx: true));
    expect(view().needsRx, isTrue);
  });
}
