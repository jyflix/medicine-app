import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/new_shop.dart';

/// Pictures of a pharmacy on its first day: what its owner sees before there is anything.

const _looks = [
  ('light', phone, false, 1.0),
  ('dark', phone, true, 1.0),
  ('tablet', Size(834, 1112), false, 1.0),
  ('large', Size(320, 640), false, 2.0),
];

const _door = GeoPoint(12.9352, 77.6245), _address = '12 Church Street, Bengaluru';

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
      await app.say('Confirm');
      await shot(tester, 'first_days_medicines_$look');
      app
        ..as(app.me.id, 'saveProduct', firstMedicine(app.all.all(Col.categories).first.id))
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

  testWidgets('the shutter goes up, and the first order comes in', (tester) async {
    final app = await startApp(tester, role: Role.admin, path: Paths.adminHome, prepare: newShop);
    app
      ..change((s) => s.copyWith(at: _door, addressLine: _address, licenceNo: 'KA-B1-10234'))
      ..change((s) => s.copyWith(opensAt: 0, closesAt: 24 * 60))
      ..as(app.me.id, 'saveProduct', firstMedicine(app.all.all(Col.categories).first.id))
      ..hire('Ravi Kumar', Role.shopkeeper, '5550100901')
      ..hire('Faizan Khan', Role.rider, '5550100902');
    await app.settle();
    await tester.ensureVisible(find.byType(ShopShutter));
    await app.settle(400);
    await tester.tapAt(tester.getCenter(find.byType(ShopShutter)) + const Offset(0, 50));
    await filmstrip(tester, 'first_days_shutter_film', const [
      80, 200, 340, 500, 700, 950, 1300, 1700, 2000, 2150, 2400, 2800, //
    ], columns: 6);
    app.as(app.me.id, 'counterSale', {
      'items': [CartItem(productId: app.all.all(Col.products).single.id, qty: 2).toJson()],
      'method': 'cash',
      'customerName': '',
      'customerPhone': '',
      'rxChecked': false,
      'doctorName': '',
    });
    await filmstrip(tester, 'first_days_order_film', const [
      40, 120, 200, 300, 420, 600, 900, 1050, 1200, 1400, 1800, 2400, //
    ], columns: 6);
  });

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
