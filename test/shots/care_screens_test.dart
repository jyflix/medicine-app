import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/common/on_paper.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Pictures of the care screens, for looking at. Run with the care area's own mirror.
void main() {
  setUpAll(loadFonts);

  Future<void> down(WidgetTester tester, TestApp app, double by) async {
    await tester.drag(find.byType(Scrollable).first, Offset(0, -by));
    await app.settle(900);
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('care $mode', (tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.customerCare, dark: dark);
      await shot(tester, 'care_today_$mode');
      await down(tester, app, 560);
      await shot(tester, 'care_today_${mode}_2');
      await down(tester, app, 900);
      await shot(tester, 'care_today_${mode}_3');
    });

    testWidgets('reminders $mode', (tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.reminders, dark: dark);
      await shot(tester, 'care_reminders_$mode');
      await down(tester, app, 620);
      await shot(tester, 'care_reminders_${mode}_2');
      await tester.tap(find.text('9').last);
      await app.settle(700);
      await down(tester, app, 300);
      await shot(tester, 'care_reminders_${mode}_3');
    });

    testWidgets('reminder form $mode', (tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.newReminder, dark: dark);
      await shot(tester, 'care_reminder_new_$mode');
      await tester.enterText(find.byType(EditableText).first, 'telmi');
      await app.settle();
      await shot(tester, 'care_reminder_offers_$mode');
      app.router.go(Paths.reminder('rem_sugar'));
      await app.settle();
      await shot(tester, 'care_reminder_edit_$mode');
      await down(tester, app, 700);
      await shot(tester, 'care_reminder_edit_${mode}_2');
      await down(tester, app, 900);
      await shot(tester, 'care_reminder_edit_${mode}_3');
    });

    testWidgets('refill form $mode', (tester) async {
      final app = await startApp(tester, role: Role.customer, path: Paths.newRefill, dark: dark);
      await shot(tester, 'care_refill_new_$mode');
      app.router.go(Paths.refill('ref_amma'));
      await app.settle();
      await shot(tester, 'care_refill_edit_$mode');
      await down(tester, app, 700);
      await shot(tester, 'care_refill_edit_${mode}_2');
    });

    testWidgets('prescriptions $mode', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.customerPrescriptions,
        dark: dark,
      );
      await shot(tester, 'care_prescriptions_$mode');
      app.router.go(Paths.customerPrescription('rx_ananya'));
      await app.settle();
      await shot(tester, 'care_prescription_$mode');
      await down(tester, app, 600);
      await shot(tester, 'care_prescription_${mode}_2');
      final waiting = app.all
          .all(Col.prescriptions)
          .firstWhere((rx) => rx.userId == app.me.id && rx.status == RxStatus.pending);
      app.router.go(Paths.customerPrescription(waiting.id));
      await app.settle();
      await shot(tester, 'care_prescription_waiting_$mode');
      app.router.go(Paths.newPrescription);
      await app.settle();
      await shot(tester, 'care_prescription_new_$mode');
    });
  }

  testWidgets('taking a dose', (tester) async {
    final app = await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerCare,
      now: DateTime(2026, 6, 18, 20, 25),
    );
    await shot(tester, 'care_due');
    await tester.tap(find.bySemanticsLabel('Take Metformin 500'));
    await filmstrip(tester, 'care_take', [
      for (final ms in [0, 48, 96, 160, 240, 336, 448, 560, 672, 784, 900, 1050, 1250, 1500]) ms,
      1900,
      2600,
    ], columns: 8);
    await down(tester, app, 160);
    await tester.tap(find.bySemanticsLabel('Take Telmisartan 40'));
    await filmstrip(tester, 'care_take_last', [
      for (final ms in [0, 80, 160, 240, 336, 448, 560, 672, 784, 900, 1050, 1250, 1500]) ms,
      1900,
      2600,
      3600,
    ], columns: 8);
    await shot(tester, 'care_all_done');
  });

  testWidgets('pulling a capsule apart', (tester) async {
    await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerCare,
      now: DateTime(2026, 6, 18, 20, 25),
    );
    final finger = await tester.startGesture(
      tester.getCenter(find.text('1 tablet, with food').first),
    );
    for (final x in [20.0, 30.0, 40.0]) {
      await finger.moveBy(Offset(x, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'care_pull');
    await finger.up();
    await filmstrip(tester, 'care_pull_let_go', [0, 60, 120, 200, 320, 480, 700, 1000], columns: 8);
  });

  testWidgets('sending a prescription', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.customerPrescriptions);
    await tester.tap(find.text('Upload prescription'));
    await app.settle();
    Future<void> add(String button, int sample) async {
      await tester.tap(find.text(button).last);
      await app.settle(800);
      if (sample == 1) await shot(tester, 'care_photo_sheet');
      await tester.tap(find.bySemanticsLabel('Sample prescription $sample'));
      await app.settle();
    }

    await add('Use a sample', 1);
    await shot(tester, 'care_prescription_page');
    await add('Add page', 2);
    await shot(tester, 'care_prescription_pages');
    await tester.tap(find.text('Upload'));
    await filmstrip(tester, 'care_send', [for (var ms = 0; ms <= 1500; ms += 100) ms], columns: 8);
    await app.settle();
    await shot(tester, 'care_prescription_sent');
    await down(tester, app, 260);
    final sent = app.all
        .all(Col.prescriptions)
        .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);
    app.as('usr_ravi', 'reviewPrescription', {
      'id': sent.id,
      'approve': true,
      'note': 'Both are in stock.',
      'validDays': 90,
      'suggested': [
        {'productId': 'metformin-500', 'qty': 2},
        {'productId': 'vitamin-c-500', 'qty': 1},
      ],
    });
    await filmstrip(tester, 'care_approved', [
      0,
      120,
      260,
      420,
      560,
      640,
      720,
      800,
      880,
      960,
      1060,
      1160,
      1280,
      1400,
      1600,
      1900,
    ], columns: 8);
    await app.settle();
    await tester.tap(find.text('Add to basket'));
    await filmstrip(tester, 'care_add_all', [0, 100, 200, 350, 500, 700, 900, 1300], columns: 8);
  });

  testWidgets('what the doctor wrote becomes reminders', (tester) async {
    final app = await startApp(
      tester,
      role: Role.customer,
      path: startRemindersPath('rx_ananya'),
      prepare: (db) {
        for (final r in db.all(Col.reminders).toList()) {
          db.remove(Col.reminders, r.id);
        }
      },
    );
    await shot(tester, 'care_start');
    await tester.tap(find.byType(CapsuleButton).last);
    await app.settle(700);
    await shot(tester, 'care_start_leap');
    await app.settle(2000);
    await shot(tester, 'care_start_done');
  });

  testWidgets('another day', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.customerCare);
    await tester.tap(find.text('16').first);
    await filmstrip(tester, 'care_day', [0, 48, 96, 160, 240, 336, 480, 700], columns: 8);
    await shot(tester, 'care_day_before');
    await tester.tap(find.text('15').first);
    await app.settle();
    await shot(tester, 'care_day_skipped');
    await tester.tap(find.text('19').first);
    await app.settle();
    await shot(tester, 'care_day_after');
  });

  testWidgets('missed doses', (tester) async {
    final app = await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerCare,
      now: DateTime(2026, 6, 18, 13, 10),
      prepare: (db) => db
          .all(Col.doses)
          .where((d) => dayOf(d.dueAt) == DateTime(2026, 6, 18))
          .toList()
          .forEach((d) => db.remove(Col.doses, d.id)),
    );
    await shot(tester, 'care_late');
    await down(tester, app, 300);
    await shot(tester, 'care_late_2');
  });

  testWidgets('nothing set up', (tester) async {
    void none(Db db) {
      for (final col in <Col<Entity>>[Col.reminders, Col.refills, Col.prescriptions, Col.doses]) {
        db.all(col).toList().forEach((row) => db.remove(col, row.id));
      }
    }

    final app = await startApp(
      tester,
      role: Role.customer,
      path: Paths.customerCare,
      prepare: none,
    );
    await shot(tester, 'care_empty');
    await app.go(Paths.reminders);
    await shot(tester, 'care_empty_reminders');
    await app.go(Paths.customerPrescriptions);
    await shot(tester, 'care_empty_prescriptions');
    await app.go(Paths.reminder('gone'));
    await shot(tester, 'care_gone');
  });

  testWidgets('an order waits for a better photo', (tester) async {
    final app = await startApp(tester, role: Role.customer);
    final rx = app.all
        .all(Col.prescriptions)
        .firstWhere((rx) => rx.userId == app.me.id && rx.status == RxStatus.pending);
    final now = app.container.read(clockProvider)();
    app.as(
      app.me.id,
      'placeOrder',
      OrderDraft(
        items: const [CartItem(productId: 'metformin-500', qty: 1)],
        addressId: 'adr_home',
        slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
        payMethod: PayMethod.cash,
        prescriptionId: rx.id,
      ).toJson(),
    );
    app.as('usr_ravi', 'reviewPrescription', {
      'id': rx.id,
      'approve': false,
      'note': 'The lower half is out of focus. Please take it again in daylight.',
    });
    await app.go(Paths.customerPrescription(rx.id));
    await shot(tester, 'care_prescription_stuck');
    await down(tester, app, 600);
    await shot(tester, 'care_prescription_stuck_2');
  });

  testWidgets('rows come and go', (tester) async {
    final app = await startApp(tester, role: Role.customer, path: Paths.reminders);
    await tester.tap(find.text('Telmisartan 40'));
    await app.settle();
    await tester.tap(find.bySemanticsLabel('Delete reminder'));
    await app.settle();
    await shot(tester, 'care_delete');
    await tester.tap(find.text('Delete'));
    await app.settle();
    await tester.tap(find.text('Undo'));
    await filmstrip(tester, 'care_undo', [0, 60, 120, 200, 300, 420, 560, 800], columns: 8);
  });

  for (final (name, size, text) in [
    ('big', phone, 2.0),
    ('small', const Size(320, 640), 1.0),
    ('tiny', const Size(320, 640), 2.0),
    ('tablet', const Size(834, 1112), 1.0),
  ]) {
    testWidgets('$name screens', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.customerCare,
        size: size,
        text: text,
      );
      final step = size.height * 0.62;
      for (final (screen, path, pages) in [
        ('today', Paths.customerCare, 4),
        ('reminders', Paths.reminders, 3),
        ('reminder', Paths.reminder('rem_sugar'), 5),
        ('new_reminder', Paths.newReminder, 2),
        ('refill', Paths.refill('ref_amma'), 4),
        ('prescriptions', Paths.customerPrescriptions, 1),
        ('prescription', Paths.customerPrescription('rx_ananya'), 3),
        ('new_prescription', Paths.newPrescription, 3),
      ]) {
        await app.go(path);
        await shot(tester, 'care_${name}_$screen');
        for (var page = 2; page <= pages; page++) {
          await down(tester, app, step);
          await shot(tester, 'care_${name}_${screen}_$page');
        }
      }
    });
  }
}
