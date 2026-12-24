import 'dart:math';

import 'package:pillion_core/pillion_core.dart';

/// A small shop with one person in each role, on a clock the test controls.
final class World {
  World({DateTime? at, bool testMoney = false}) : time = at ?? DateTime(2026, 6, 15, 11) {
    engine = Engine(
      db: db,
      clock: () => time,
      random: Random(7),
      passwords: const Passwords(rounds: 1),
      testMoney: testMoney,
    );
    db.put(
      Col.settings,
      ShopSettings(
        id: 'shop',
        name: 'Test Pharmacy',
        phone: '9000000000',
        addressLine: '1 Main Road',
        at: const GeoPoint(12.97, 77.64),
        deliveryFee: Money.of(30),
        freeDeliveryAbove: Money.of(500),
        riderBase: Money.of(25),
        riderPerKm: Money.of(8),
        referralReward: Money.of(50),
        updatedAt: time,
      ),
    );
    db.put(Col.categories, const Category(id: 'cat', name: 'Everyday'));
    addProduct('para', price: 40, mrp: 50, stock: 20);
    addProduct('amox', price: 120, mrp: 150, stock: 10, needsRx: true);
    addUser('cust', Role.customer, '9000000001');
    addUser('other', Role.customer, '9000000002');
    addUser('shop1', Role.shopkeeper, '9000000003');
    addUser('ride1', Role.rider, '9000000004');
    addUser('ride2', Role.rider, '9000000005');
    addUser('boss', Role.admin, '9000000006');
    addUser('help', Role.support, '9000000007');
    db.put(
      Col.addresses,
      const Address(
        id: 'home',
        userId: 'cust',
        label: 'Home',
        recipient: 'Cust',
        phone: '9000000001',
        line1: '12 Lake View',
        line2: 'Indiranagar',
        city: 'Bengaluru',
        pincode: '560038',
        at: GeoPoint(12.98, 77.645),
        isDefault: true,
      ),
    );
  }

  DateTime time;
  final Db db = Db();
  late final Engine engine;

  void addProduct(
    String id, {
    required num price,
    required num mrp,
    required int stock,
    bool needsRx = false,
    DateTime? expiry,
  }) => db.put(
    Col.products,
    Product(
      id: id,
      name: id,
      salt: id,
      maker: 'Test Labs',
      categoryId: 'cat',
      form: DosageForm.tablet,
      pack: 'Strip of 10 tablets',
      mrp: Money.of(mrp),
      price: Money.of(price),
      needsRx: needsRx,
      batches: [StockBatch(batchNo: 'B1', expiry: expiry ?? DateTime(2027, 6, 30), qty: stock)],
      lowAt: 3,
      createdAt: time,
    ),
  );

  void addUser(String id, Role role, String phone, {UserStatus status = UserStatus.active}) {
    db.put(
      Col.users,
      AppUser(
        id: id,
        role: role,
        name: 'Person $id',
        phone: phone,
        status: status,
        rider: role == Role.rider
            ? const RiderInfo(vehicle: VehicleType.scooter, online: true)
            : null,
        createdAt: time,
      ),
    );
    engine.vault[id] = const Passwords(rounds: 1).hash('secret1');
  }

  /// Typed access as one user, the way a signed-in device has it.
  Rpc as(String userId) => _As(this, userId);

  DeliverySlot get express =>
      DeliverySlot(kind: SlotKind.express, start: time, end: time.add(const Duration(minutes: 40)));

  OrderDraft draft(
    Map<String, int> items, {
    PayMethod pay = PayMethod.cash,
    String? coupon,
    int points = 0,
    bool useWallet = false,
    Money tip = Money.zero,
    String? rx,
    DeliverySlot? slot,
    Money? expected,
    String address = 'home',
  }) => OrderDraft(
    items: [for (final e in items.entries) CartItem(productId: e.key, qty: e.value)],
    addressId: address,
    slot: slot ?? express,
    payMethod: pay,
    couponCode: coupon,
    points: points,
    useWallet: useWallet,
    tip: tip,
    prescriptionId: rx,
    expectedTotal: expected,
  );

  Order order(String id) => db.get(Col.orders, id);
  Product product(String id) => db.get(Col.products, id);
  AppUser user(String id) => db.get(Col.users, id);
  Money wallet(String id) => Money(balanceOf(db, id, LedgerKind.wallet));
  int points(String id) => balanceOf(db, id, LedgerKind.points);
}

final class _As implements Rpc {
  _As(this.world, this.userId);
  final World world;
  final String userId;

  @override
  Future<Object?> call(String method, [Json args = const {}]) async =>
      world.engine.run(userId, method, args);
}
