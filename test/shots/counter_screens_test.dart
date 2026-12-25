import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/features/staff/rx_register.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

/// Pictures of every page at the counter: light and dark, on a small phone, there with very
/// large text too, on a tablet, and strips of what moves.
void main() {
  setUpAll(loadFonts);

  Order latestOf(TestApp app, String customer) => app.all
      .all(Col.orders)
      .where((o) => o.customer.id == customer)
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  String rxOf(TestApp app, bool Function(Prescription) test) =>
      app.all.all(Col.prescriptions).firstWhere(test).id;

  Order past(TestApp app, bool Function(Order) test) => app.all
      .all(Col.orders)
      .where((o) => o.status == OrderStatus.delivered && test(o))
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  /// Brings something to the middle of the screen, clear of the bars, and taps it.
  Future<void> tapOn(TestApp app, Finder what, {bool hold = false}) async {
    await Scrollable.ensureVisible(app.tester.element(what), alignment: 0.5);
    await app.settle(300);
    hold ? await app.tester.longPress(what) : await app.tester.tap(what);
    await app.settle();
  }

  /// Every page: its name, how to get there, and how many screens of it are worth a look.
  final pages = <String, (Future<void> Function(TestApp app), int)>{
    'today': ((app) => app.go(Paths.shopHome), 3),
    'orders_new': ((app) => app.go(Paths.shopOrders), 1),
    for (final (label, name) in [('Packing', 'packing'), ('On the way', 'road'), ('Done', 'done')])
      'orders_$name': (
        (app) async {
          await app.go(Paths.shopOrders);
          final tab = find.bySemanticsLabel(RegExp('^$label(, [0-9]+)?\$')).first;
          await app.tester.ensureVisible(tab);
          await app.tester.tap(tab);
          await app.settle();
        },
        1,
      ),
    for (final (customer, name, screens) in [
      ('usr_rohan', 'new', 3),
      ('usr_pooja', 'rx', 3),
      ('usr_lalitha', 'packing', 3),
      ('usr_meenakshi', 'packed', 2),
      ('usr_gurpreet', 'road', 3),
    ])
      'order_$name': ((app) => app.push(Paths.shopOrder(latestOf(app, customer).id)), screens),
    for (final (customer, name) in [
      ('usr_rohan', 'new'),
      ('usr_lalitha', 'packing'),
      ('usr_meenakshi', 'packed'),
    ])
      'recalled_$name': (
        (app) async {
          final order = latestOf(app, customer), line = order.lines.first;
          app.as('usr_ravi', 'recallBatch', {
            'id': line.productId,
            'batchNo': line.batches.first.batchNo,
            'reason': 'The seal may be broken.',
          });
          await app.push(Paths.shopOrder(order.id));
          // The bag has to be opened first.
          await app.settle(1500);
        },
        2,
      ),
    'order_done': (
      (app) => app.push(Paths.shopOrder(past(app, (o) => !o.isCounter && o.rating != null).id)),
      2,
    ),
    'order_sale': (
      (app) => app.push(Paths.shopOrder(past(app, (o) => o.isCounter && o.needsRx).id)),
      2,
    ),
    'queue': ((app) => app.push(Paths.shopPrescriptions), 2),
    'review': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.pending))),
      3,
    ),
    'review_order': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.patientName == 'Pooja Patil'))),
      2,
    ),
    'paper_open': (
      (app) async {
        await app.push(Paths.shopPrescription(rxOf(app, (r) => r.patientName == 'Pooja Patil')));
        await app.tester.tap(find.byIcon(Icons.zoom_in_rounded).first);
        await app.settle();
      },
      1,
    ),
    'review_rejected': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.rejected))),
      2,
    ),
    'review_approved': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.approved))),
      2,
    ),
    'register': (
      (app) async {
        await app.go(Paths.shopMore);
        await tapOn(app, find.byType(RegisterRow));
        await app.settle();
      },
      2,
    ),
    'riders': ((app) => app.push(Paths.shopRiders), 2),
    'cash': (
      (app) async {
        await app.push(Paths.shopRiders);
        await tapOn(app, find.text('Cash received').first);
      },
      1,
    ),
    'rider_money': (
      (app) async {
        await app.push(Paths.shopRiders);
        await tapOn(app, find.text('Faizan Ahmed'));
        await app.tester.tap(find.text('Earned').first);
        await app.settle();
      },
      1,
    ),
    'missing': (
      (app) async {
        await app.push(Paths.shopOrder(latestOf(app, 'usr_lalitha').id));
        await tapOn(app, find.text('Glucose test strips', findRichText: true), hold: true);
      },
      1,
    ),
    'give': (
      (app) async {
        await app.push(Paths.shopOrder(latestOf(app, 'usr_meenakshi').id));
        await app.tester.tap(find.text('Give to rider'));
        await app.settle();
      },
      1,
    ),
    'refuse': (
      (app) async {
        await app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.pending)));
        await app.tester.tap(find.text('Refuse'));
        await app.settle();
      },
      1,
    ),
    'reports': ((app) => app.push(Paths.shopReports), 5),
    'more': ((app) => app.go(Paths.shopMore), 2),
  };

  Future<void> picture(
    WidgetTester tester,
    String name, {
    required String tail,
    bool dark = false,
    double text = 1,
    Size size = phone,
  }) async {
    final (open, screens) = pages[name]!;
    final app = await startApp(
      tester,
      role: Role.shopkeeper,
      path: Paths.shopHome,
      dark: dark,
      text: text,
      size: size,
    );
    await open(app);
    await shot(tester, 'counter_${name}_$tail');
    for (var i = 2; i <= screens; i++) {
      final step = size.height * 0.66;
      await tester.dragFrom(Offset(size.width / 2, size.height * 0.72), Offset(0, -step));
      await tester.pump(const Duration(milliseconds: 700));
      await shot(tester, 'counter_${name}_${tail}_$i');
    }
  }

  for (final name in pages.keys) {
    testWidgets('light $name', (t) => picture(t, name, tail: 'light'));
    testWidgets('dark $name', (t) => picture(t, name, tail: 'dark', dark: true));
    testWidgets(
      'large $name',
      (t) => picture(t, name, tail: 'large', text: 2, size: const Size(320, 640)),
    );
    testWidgets('small $name', (t) => picture(t, name, tail: 'small', size: const Size(360, 640)));
    testWidgets(
      'tablet $name',
      (t) => picture(t, name, tail: 'tablet', size: const Size(834, 1112)),
    );
  }

  testWidgets('an allergy, and what an admin sees', (tester) async {
    void allergy(Db db) {
      final her = db.get(Col.users, 'usr_lalitha');
      db.put(
        Col.users,
        her.copyWith(
          patients: [
            for (final p in her.patients) p.copyWith(allergies: ['Amlodipine']),
          ],
        ),
      );
    }

    var app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome, prepare: allergy);
    await app.push(Paths.shopOrder(latestOf(app, 'usr_lalitha').id));
    await shot(tester, 'counter_allergy_light');
    app = await startApp(tester, role: Role.admin, path: Paths.adminHome);
    await app.push(Paths.shopOrder(latestOf(app, 'usr_pooja').id));
    await shot(tester, 'counter_admin_rx_light');
    app = await startApp(tester, role: Role.admin, path: Paths.adminHome);
    await app.push(Paths.shopOrder(latestOf(app, 'usr_meenakshi').id));
    await shot(tester, 'counter_admin_packed_light');
  });

  /// What moves, moment by moment.
  Finder button(String words) => find.text(words, findRichText: true).last;

  testWidgets('film packing', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
    await app.push(Paths.shopOrder(latestOf(app, 'usr_lalitha').id));
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -150));
    await app.settle();
    await tester.tap(button('Glucose test strips'));
    await filmstrip(tester, 'counter_film_drop', const [
      0, 90, 180, 270, 360, 450, 560, 680, 820, 1000, 1200, 1500, //
    ]);
    await tester.tap(button('Lubricating eye drops'));
    await filmstrip(tester, 'counter_film_shut', const [
      0, 150, 300, 450, 600, 750, 900, 1050, 1200, 1400, 1700, 2200, //
    ]);
    await tester.tap(button('Packed'));
    await filmstrip(tester, 'counter_film_packed', const [
      0, 60, 120, 180, 240, 300, 360, 450, 600, 800, 1100, 1500, //
    ]);
  });

  testWidgets('film a recall, and packs that are swapped', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
    final order = latestOf(app, 'usr_lalitha'), line = order.lines.first;
    await app.push(Paths.shopOrder(order.id));
    app.as('usr_ravi', 'recallBatch', {
      'id': line.productId,
      'batchNo': line.batches.first.batchNo,
      'reason': 'The seal may be broken.',
    });
    await filmstrip(tester, 'counter_film_recalled', const [
      0, 80, 160, 260, 400, 600, 800, 1100, //
    ]);
    await tester.tap(button('Swap it'));
    await filmstrip(tester, 'counter_film_swapped', const [
      0, 80, 160, 260, 400, 600, 800, 1100, //
    ]);
  });

  for (final (tail, size, down) in [
    ('', phone, 0.0),
    ('_small', const Size(320, 640), 0.0),
    ('_low', phone, 300.0),
  ]) {
    testWidgets('film leaving$tail', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome, size: size);
      final order = latestOf(app, 'usr_meenakshi');
      app
        ..as('usr_santhosh', 'setOnline', {'online': true})
        ..as('usr_ravi', 'assignRider', {'id': order.id, 'riderId': 'usr_santhosh'});
      await app.push(Paths.shopOrder(order.id));
      if (down > 0) {
        await tester.drag(find.byType(CustomScrollView).last, Offset(0, -down));
        await app.settle();
      }
      app.as('usr_santhosh', 'pickUp', {'id': order.id, 'code': order.pickupCode});
      await filmstrip(tester, 'counter_film_leaving$tail', const [
        0, 80, 160, 240, 320, 360, 400, 440, 480, 520, 560, 600, 640, 680, 720, 760, 800, 860, //
        920, 980, 1040, 1100, 1160, 1220, 1280, 1340, 1420, 1500, 1600, 1700, 1900, 2200,
      ], columns: 8);
    });
  }

  testWidgets('film accepting', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopOrders);
    await tester.tap(button('Accept'));
    await filmstrip(tester, 'counter_film_accept', const [
      0, 80, 160, 240, 320, 400, 480, 560, 640, 720, 850, 1100, //
    ]);
    final draft = OrderDraft(
      items: const [CartItem(productId: 'ors-orange', qty: 6)],
      addressId: 'adr_home',
      slot: DeliverySlot(
        kind: SlotKind.express,
        start: DateTime(2026, 6, 18),
        end: DateTime(2026, 6, 18),
      ),
      payMethod: PayMethod.cash,
    );
    app.as('usr_ananya', 'placeOrder', draft.toJson());
    await filmstrip(tester, 'counter_film_new', const [0, 80, 160, 240, 340, 460, 620, 900]);
  });

  testWidgets('film accept on the page', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
    await app.push(Paths.shopOrder(latestOf(app, 'usr_rohan').id));
    await tester.tap(button('Accept order'));
    await filmstrip(tester, 'counter_film_start', const [
      0, 60, 120, 180, 240, 300, 400, 550, 750, 1000, 1500, 2600, //
    ]);
  });

  testWidgets('film reviewing', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
    await app.push(Paths.shopPrescription(rxOf(app, (r) => r.patientName == 'Karthik Rao')));
    await tester.tap(button('Approve'));
    await filmstrip(tester, 'counter_film_review', const [
      0, 80, 160, 240, 400, 780, 860, 940, 1040, 1300, 1900, 2300, //
    ]);
    await tester.tap(button('Undo'));
    await filmstrip(tester, 'counter_film_undone', const [0, 80, 160, 240, 400, 700]);
  });

  testWidgets('film approving and accepting', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopOrders);
    await tester.tap(button('Check prescription'));
    await app.settle();
    await tester.tap(button('Approve and accept'));
    await filmstrip(tester, 'counter_film_both', const [
      0, 160, 400, 780, 880, 980, 1100, 1250, 1400, 1500, 1600, 1700, 1800, 1900, 2000, 2200, //
      2500, 3000,
    ]);
  });
}
