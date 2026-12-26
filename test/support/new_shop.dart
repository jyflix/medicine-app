import 'package:pharmacy_core/pharmacy_core.dart';

/// Turns the demo into a pharmacy the way a new server hands it over: names on the shelves,
/// nothing on them, nobody but one admin, and a shop that is nowhere yet.
void newShop(Db db) {
  final admin = db.all(Col.users).firstWhere((u) => u.role == Role.admin);
  for (final col in Col.values) {
    if (col == Col.categories) continue;
    for (final row in db.all(col).toList()) {
      db.remove(col, row.id);
    }
  }
  db
    ..put(Col.users, admin.copyWith(name: 'Admin'))
    ..put(
      Col.settings,
      ShopSettings(
        id: 'shop',
        name: 'Corner Pharmacy',
        phone: '+91 5550100900',
        addressLine: '',
        at: const GeoPoint(0, 0),
        open: false,
        deliveryFee: Money.of(30),
        freeDeliveryAbove: Money.of(500),
        riderBase: Money.of(25),
        riderPerKm: Money.of(8),
        updatedAt: DateTime(2026, 6, 18, 9),
      ),
    );
}

/// The first medicine on its shelves, as somebody types it in.
Json firstMedicine(String categoryId) => Product(
  id: '',
  name: 'Vitamin C 500',
  salt: 'Ascorbic acid',
  strength: '500 mg',
  maker: 'Himsagar',
  categoryId: categoryId,
  form: DosageForm.tablet,
  pack: 'Strip of 15 tablets',
  mrp: Money.of(50),
  price: Money.of(45),
  batches: [StockBatch(batchNo: 'B1', qty: 40, expiry: DateTime(2027, 6, 30))],
  createdAt: DateTime(2026, 6, 18),
).toJson();
