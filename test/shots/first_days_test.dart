import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

/// Pictures of a pharmacy on its first day: what its owner sees before there is anything.

const _looks = [
  ('light', phone, false, 1.0),
  ('dark', phone, true, 1.0),
  ('tablet', Size(834, 1112), false, 1.0),
  ('large', Size(320, 640), false, 2.0),
];

const _door = GeoPoint(12.9352, 77.6245), _address = '12 Church Street, Bengaluru';

/// As a new server hands it over: shelves with names on them, and one admin.
void newShop(Db db) {
  _spare = db.all(Col.products).firstWhere((p) => p.inStock);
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

/// The first medicine on its shelves.
late Product _spare;

extension on TestApp {
  void change(ShopSettings Function(ShopSettings s) to) =>
      as(me.id, 'saveSettings', to(all.shop).toJson());

  void hire(String name, Role role, String phone) => as(me.id, 'createStaff', {
    'name': name,
    'phone': phone,
    'role': role.name,
    'password': 'first-day-1',
  });

  Future<void> say(String words, {bool settled = true}) async {
    final target = find.text(words).last;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      Scrollable.ensureVisible(tester.element(target), alignment: 0.6).ignore();
      await settle(300);
    }
    await tester.tap(target);
    if (settled) await settle();
  }
}

void main() {
  for (final (look, size, dark, text) in _looks) {
    testWidgets('a new shop, $look', (tester) async {
      final app = await startApp(
        tester,
        role: Role.admin,
        path: Paths.adminHome,
        dark: dark,
        text: text,
        size: size,
        prepare: newShop,
      );
      await shot(tester, 'first_days_$look');
      app
        ..change((s) => s.copyWith(at: _door, addressLine: _address))
        ..change((s) => s.copyWith(licenceNo: 'KA-B1-10234'));
      await app.settle();
      await shot(tester, 'first_days_hours_$look');
      await app.say('Yes');
      await shot(tester, 'first_days_medicines_$look');
      app
        ..as(app.me.id, 'saveProduct', {..._spare.toJson(), 'id': ''})
        ..hire('Ravi Kumar', Role.shopkeeper, '5550100901');
      await app.settle();
      await shot(tester, 'first_days_rider_$look');
      app.hire('Faizan Khan', Role.rider, '5550100902');
      await app.settle();
      await shot(tester, 'first_days_open_$look');
      app.as(app.me.id, 'setShopOpen', {'open': true});
      await app.settle();
      await shot(tester, 'first_days_ready_$look');
    });
  }

  testWidgets('all steps of a new shop', (tester) async {
    final app = await startApp(
      tester,
      role: Role.admin,
      path: Paths.adminHome,
      size: const Size(390, 1250),
      prepare: newShop,
    );
    await shot(tester, 'first_days_whole');
    app.change((s) => s.copyWith(at: _door, addressLine: _address));
    await filmstrip(tester, 'first_days_place_film', const [
      60, 160, 260, 380, 500, 640, 820, 1100, 1500, 2200, //
    ], columns: 5);
  });
}
