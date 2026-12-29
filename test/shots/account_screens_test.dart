import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Curves, Rect, Scrollable, Size;
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// A door just inside the edge of the delivery area.
const _edge = GeoPoint(12.9719 + 0.0712, 77.6412);

/// Moves a finger over the map for half a second while the film runs.
void _slide(WidgetTester tester, Offset from, Offset by) {
  const steps = 30;
  final finger = TestPointer(7);
  Duration time(int i) => Duration(milliseconds: 16 * i);
  tester.binding.handlePointerEvent(finger.down(from));
  Timer.periodic(const Duration(milliseconds: 16), (timer) {
    final i = timer.tick;
    if (i <= steps) {
      final t = Curves.easeInOut.transform(i / steps);
      tester.binding.handlePointerEvent(finger.move(from + by * t, timeStamp: time(i)));
    } else {
      timer.cancel();
      tester.binding.handlePointerEvent(finger.up(timeStamp: time(i)));
    }
  });
}

void main() {
  testWidgets('placing the pin', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    final edge = await app.backend.saveAddress(
      const Address(
        id: '',
        userId: '',
        label: 'Cabin',
        recipient: 'Ananya Rao',
        phone: '55500 00001',
        line1: 'Plot 9',
        city: 'Bengaluru',
        pincode: '560033',
        at: _edge,
      ),
    );
    await app.push(Paths.address(edge.id));
    _slide(tester, tester.getCenter(find.byType(PlacePicker)), const Offset(12, 150));
    await filmstrip(tester, 'account_pin_film', const [
      60,
      160,
      300,
      440,
      520,
      600,
      680,
      740,
      800,
      880,
      980,
      1500,
    ]);
    await app.settle();
  });
  for (final (look, text) in const [('small', 1.0), ('small_large', 2.0)]) {
    testWidgets('a new address, $look', (tester) async {
      await startApp(
        tester,
        role: Role.customer,
        path: Paths.newAddress,
        size: const Size(320, 640),
        text: text,
      );
      await shot(tester, 'account_address_new_$look');
    });
  }
  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('addresses, $look', (tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.addresses, dark: dark);
      await shot(tester, 'account_addresses_$look');
      await app.push(Paths.newAddress);
      await shot(tester, 'account_address_new_$look');
      await tester.drag(find.byType(PlacePicker), const Offset(-60, 90));
      await app.settle();
      await shot(tester, 'account_address_placed_$look');
    });
    testWidgets('account, $look', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.customerAccount,
        dark: dark,
      );
      await shot(tester, 'account_home_$look');
      await tester.drag(find.byType(AppPage), const Offset(0, -700));
      await app.settle();
      await shot(tester, 'account_home_foot_$look');
    });
    testWidgets('family, $look', (tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.family, dark: dark);
      await shot(tester, 'account_family_$look');
      await tester.tap(find.text('Lakshmi Rao'));
      await app.settle();
      await shot(tester, 'account_card_$look');
      await tester.tap(find.bySemanticsLabel('Edit').first);
      await app.settle();
      await shot(tester, 'account_person_$look');
    });
    testWidgets('invite, help and notices, $look', (tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.invite, dark: dark);
      await shot(tester, 'account_invite_$look');
      await tester.drag(find.byType(AppPage), const Offset(0, -500));
      await app.settle();
      await shot(tester, 'account_invite_foot_$look');
      await app.go(Paths.help);
      await shot(tester, 'account_help_$look');
      await tester.tap(find.text('Write to us'));
      await app.settle();
      await shot(tester, 'account_ticket_$look');
      await tester.tap(find.byWidgetPredicate((w) => w is RoundButton && w.label == 'Close'));
      await app.settle();
      await tester.drag(find.byType(AppPage), const Offset(0, -600));
      await app.settle();
      await tester.tap(find.text('How long does delivery take?'));
      await app.settle();
      await shot(tester, 'account_help_answers_$look');
      await app.go(Paths.notices);
      await shot(tester, 'account_notices_$look');
    });
    testWidgets('wallet, $look', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.customerWallet,
        dark: dark,
      );
      await shot(tester, 'account_wallet_$look');
      await tester.tap(find.widgetWithText(CapsuleButton, '₹500'));
      await tester.pump();
      await filmstrip(tester, 'account_wallet_drop_$look', const [
        120, 240, 330, 420, 520, 640, 800, 1000, 1300, 1800, //
      ], columns: 5);
      await app.settle();
      await tester.tap(find.text('Points').first);
      await app.settle();
      await shot(tester, 'account_points_$look');
    });
  }

  const pages = {
    'home': Paths.customerAccount,
    'wallet': Paths.customerWallet,
    'addresses': Paths.addresses,
    'address_new': Paths.newAddress,
    'family': Paths.family,
    'invite': Paths.invite,
    'help': Paths.help,
    'notices': Paths.notices,
  };
  for (final (name, size, text) in const [
    ('small', Size(320, 640), 1.0),
    ('large_text', phone, 2.0),
    ('tablet', Size(834, 1112), 1.0),
  ]) {
    testWidgets('every page, $name', (tester) async {
      final app = await startApp(tester, role: Role.customer, size: size, text: text);
      for (final MapEntry(key: page, value: path) in pages.entries) {
        await app.go(path);
        await app.settle();
        await shot(tester, 'account_${page}_$name');
      }
    });
  }

  for (final (look, dark, text, size) in [
    ('light', false, 1.0, phone),
    ('dark', true, 1.0, phone),
    ('large', false, 2.0, const Size(320, 640)),
  ]) {
    testWidgets('leaving for good, $look', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.settings,
        dark: dark,
        text: text,
        size: size,
        // An account can only go once nothing is on its way any more.
        prepare: (db) => db
            .all(Col.orders)
            .where((o) => o.status.isOpen)
            .toList()
            .forEach((o) => db.remove(Col.orders, o.id)),
      );
      await tester.scrollUntilVisible(
        find.text('Delete account'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await app.settle();
      await tester.tap(find.text('Delete account'));
      await app.settle();
      await shot(tester, 'account_leave_$look');
    });
  }

  testWidgets('first run', (tester) async {
    const me = 'usr_ananya';
    final app = await startApp(
      tester,
      role: Role.customer,
      prepare: (db) {
        void drop<T extends Entity>(Col<T> col, bool Function(T) mine) {
          for (final row in [...db.all(col).where(mine)]) {
            db.remove(col, row.id);
          }
        }

        drop(Col.addresses, (a) => a.userId == me);
        drop(Col.ledger, (e) => e.userId == me);
        drop(Col.notices, (n) => n.userId == me);
        drop(Col.orders, (o) => o.customer.id == me);
        drop(Col.threads, (t) => t.customerId == me);
        db.put(Col.users, db.get(Col.users, me).copyWith(patients: const [], favourites: const []));
      },
    );
    for (final MapEntry(key: page, value: path) in pages.entries) {
      await app.go(path);
      await app.settle();
      await shot(tester, 'account_${page}_first');
    }
  });

  testWidgets('long names and huge amounts', (tester) async {
    const me = 'usr_ananya', long = 'Venkatanarasimharajuvaripeta Subrahmanyam';
    final app = await startApp(
      tester,
      role: Role.customer,
      prepare: (db) {
        final who = db.get(Col.users, me);
        db
          ..put(
            Col.users,
            who.copyWith(
              name: long,
              patients: [
                for (final p in who.patients)
                  p.copyWith(
                    name: '$long ${p.name}',
                    allergies: ['Penicillin', 'Sulfa', 'Peanuts and other nuts', 'Latex', 'Dust'],
                  ),
              ],
            ),
          )
          ..put(
            Col.addresses,
            db.get(Col.addresses, 'adr_work').copyWith(label: 'The office behind the station'),
          );
        for (final kind in [LedgerKind.wallet, LedgerKind.points]) {
          db.put(
            Col.ledger,
            LedgerEntry(
              id: 'led_${kind.name}',
              userId: me,
              kind: kind,
              amount: 12845050,
              title: 'Refund for a very large order of equipment',
              at: DateTime(2026, 6, 18, 9),
            ),
          );
        }
      },
    );
    for (final page in const ['home', 'wallet', 'addresses', 'family']) {
      await app.go(pages[page]!);
      await app.settle();
      await shot(tester, 'account_${page}_huge');
    }
  });

  testWidgets('small motions', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.customerAccount);
    // The halves part under a finger.
    final finger = await tester.startGesture(tester.getCenter(find.text('Points')));
    await filmstrip(
      tester,
      'account_capsule_film',
      const [
        0, 60, 120, 240, 400, //
      ],
      crop: const Rect.fromLTWH(0, 100, 390, 230),
      columns: 5,
    );
    await finger.cancel();
    await app.settle();

    await app.go(Paths.customerWallet);
    await tester.tapAt(
      tester.getCenter(find.byType(CapsuleTabs<LedgerKind>)) + const Offset(90, 0),
    );
    await filmstrip(tester, 'account_wallet_turn_film', const [
      40, 100, 180, 260, 360, 520, //
    ], columns: 6);
    await app.settle();

    await app.go(Paths.addresses);
    app.as('usr_ananya', 'saveAddress', {
      ...app.all.get(Col.addresses, 'adr_work').copyWith(isDefault: true).toJson(),
    });
    await filmstrip(tester, 'account_choose_film', const [
      40, 120, 200, 280, 380, 600, //
    ], columns: 6);
    app.as('usr_ananya', 'deleteAddress', {'id': 'adr_work'});
    await filmstrip(tester, 'account_delete_film', const [
      40, 100, 160, 240, 320, 600, //
    ], columns: 6);

    await app.go(Paths.notices);
    await tester.tap(find.text('Mark all read'));
    await filmstrip(tester, 'account_read_film', const [
      60, 200, 340, 480, 640, 1100, //
    ], columns: 6);
    await app.settle();
  });
}
