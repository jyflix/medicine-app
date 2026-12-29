import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/counter/widgets/packing_list.dart';
import 'package:pharmacy/features/staff/rx_register.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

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

  /// Orders something for Ananya on a prescription. Returns the id of the order.
  String order(TestApp app, Map<String, int> items, String? prescriptionId) {
    final draft = OrderDraft(
      items: [for (final e in items.entries) CartItem(productId: e.key, qty: e.value)],
      addressId: 'adr_home',
      slot: DeliverySlot(
        kind: SlotKind.express,
        start: DateTime(2026, 6, 18),
        end: DateTime(2026, 6, 18),
      ),
      payMethod: PayMethod.cash,
      prescriptionId: prescriptionId,
    );
    app.as('usr_ananya', 'placeOrder', draft.toJson());
    return latestOf(app, 'usr_ananya').id;
  }

  Order past(TestApp app, bool Function(Order) test) => app.all
      .all(Col.orders)
      .where((o) => o.status == OrderStatus.delivered && test(o))
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  /// Brings something to the middle of the screen, clear of the bars, and taps it.
  Future<void> tapOn(TestApp app, Finder what, {bool hold = false}) async {
    for (var i = 0; i < 8 && what.evaluate().isEmpty; i++) {
      await app.tester.drag(find.byType(CustomScrollView).last, const Offset(0, -240));
      await app.settle(300);
    }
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
    'queue_reviewed': (
      (app) async {
        await app.push(Paths.shopPrescriptions);
        await tapOn(app, find.text('Reviewed').first);
      },
      2,
    ),
    'review': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.pending))),
      3,
    ),
    'review_order': (
      (app) => app.push(Paths.shopPrescription(rxOf(app, (r) => r.patientName == 'Pooja Patil'))),
      2,
    ),
    // How a medicine is taken, copied from the paper.
    'review_how': (
      (app) async {
        await app.push(Paths.shopPrescription(rxOf(app, (r) => r.patientName == 'Pooja Patil')));
        final offer = find.text('Add directions');
        for (var i = 0; i < 20 && offer.evaluate().isEmpty; i++) {
          await app.tester.drag(find.byType(CustomScrollView).last, const Offset(0, -240));
          await app.settle(300);
        }
        await tapOn(app, offer.first);
        for (final (time, much) in [(0, '1'), (2, '½')]) {
          final wells = find.byType(CapsuleTabs<double>).at(time);
          await tapOn(app, find.descendant(of: wells, matching: find.text(much)).first);
        }
        await tapOn(app, find.text('After food'));
        await tapOn(app, find.text('5 days'));
      },
      2,
    ),
    // One medicine with directions and one without.
    'review_told': (
      (app) async {
        final paper = rxOf(app, (r) => r.patientName == 'Karthik Rao');
        app.as('usr_ravi', 'reviewPrescription', {
          'id': paper,
          'approve': true,
          'suggested': [
            {'productId': 'azithromycin-500', 'qty': 1},
            {'productId': 'pantoprazole-40', 'qty': 1},
          ],
          'directions': {
            'azithromycin-500': const Directions(
              morning: 1,
              meal: MealTiming.after,
              days: 5,
            ).toJson(),
          },
        });
        await app.push(Paths.shopPrescription(paper));
        for (final words in ['Change decision', 'Add directions']) {
          final what = find.text(words);
          for (var i = 0; i < 20 && what.evaluate().isEmpty; i++) {
            await app.tester.drag(find.byType(CustomScrollView).last, const Offset(0, -240));
            await app.settle(300);
          }
          await Scrollable.ensureVisible(app.tester.element(what.first), alignment: 0.6);
          await app.settle(300);
          if (words != 'Add directions') await tapOn(app, what);
        }
      },
      1,
    ),
    // Two medicines on one paper, and one of them is not there.
    'review_two': (
      (app) async {
        final paper = rxOf(app, (r) => r.patientName == 'Karthik Rao');
        order(app, {'azithromycin-500': 1, 'pantoprazole-40': 1}, paper);
        await app.push(Paths.shopPrescription(paper));
        await tapOn(app, find.bySemanticsLabel('Pantoprazole 40, not found'));
      },
      2,
    ),
    'refuse_two': (
      (app) async {
        final paper = rxOf(app, (r) => r.patientName == 'Karthik Rao');
        order(app, {'azithromycin-500': 1, 'pantoprazole-40': 1}, paper);
        await app.push(Paths.shopPrescription(paper));
        await tapOn(app, find.bySemanticsLabel('Pantoprazole 40, not found'));
        await app.tester.tap(find.text('Reject'));
        await app.settle();
      },
      1,
    ),
    // One that was approved before, with something new on the order.
    'review_new': (
      (app) async {
        final paper = rxOf(app, (r) => r.patientName == 'Lakshmi Rao');
        order(app, {'metformin-500': 1, 'pantoprazole-40': 1}, paper);
        await app.push(Paths.shopPrescription(paper));
      },
      1,
    ),
    'order_another': (
      (app) async {
        final paper = rxOf(app, (r) => r.patientName == 'Lakshmi Rao');
        final id = order(app, {'metformin-500': 1, 'pantoprazole-40': 1}, paper);
        app.as('usr_ravi', 'reviewPrescription', {
          'id': paper,
          'approve': false,
          'found': {'pantoprazole-40': false},
        });
        await app.push(Paths.shopOrder(id));
      },
      1,
    ),
    'sale_refunded': (
      (app) => app.push(Paths.shopOrder(past(app, (o) => o.isCounter && o.refunds.isNotEmpty).id)),
      2,
    ),
    'sale_refund': (
      (app) async {
        await app.push(Paths.shopOrder(past(app, (o) => o.isCounter && o.lines.length > 1).id));
        await tapOn(app, find.text('Refund'));
      },
      1,
    ),
    'road_recalled': (
      (app) async {
        final order = latestOf(app, 'usr_gurpreet'), line = order.lines.first;
        app.as('usr_ravi', 'recallBatch', {
          'id': line.productId,
          'batchNo': line.batches.first.batchNo,
          'reason': 'The seal may be broken.',
        });
        await app.push(Paths.shopOrder(order.id));
      },
      2,
    ),
    // The answer that it is not there comes down on the paper.
    'review_missing': (
      (app) async {
        final paper = rxOf(app, (r) => r.patientName == 'Lakshmi Rao');
        order(app, {'metformin-500': 1, 'pantoprazole-40': 1}, paper);
        await app.push(Paths.shopPrescription(paper));
        await app.tester.tap(find.text('Not found'));
        await app.settle(560);
      },
      1,
    ),
    // Something else for an item that is missing: what to offer, and while they think about it.
    for (final step in ['offer', 'asked'])
      'instead_$step': (
        (app) async {
          final id = order(app, {'paracetamol-650': 2, 'ors-orange': 1}, null);
          app.as('usr_ravi', 'acceptOrder', {'id': id});
          final line = app.all.get(Col.orders, id).lines.first;
          await app.push(Paths.shopOrder(id));

          /// In the middle, clear of the bag above and the button below.
          Future<void> middle(Finder what) async {
            Scrollable.ensureVisible(app.tester.element(what), alignment: 0.5).ignore();
            await app.settle();
          }

          final row = find.descendant(of: find.byType(PackingList), matching: find.text(line.name));
          await middle(row);
          await app.tester.longPress(row);
          await app.settle();
          await middle(find.text('Offer replacement'));
          await app.tester.tap(find.text('Offer replacement'));
          await app.settle();
          if (step == 'offer') return;
          await middle(find.text('Ask Ananya'));
          await app.tester.tap(find.text('Ask Ananya'));
          await app.settle(7000);
        },
        2,
      ),
    // A medicine that went on another list while somebody waited for it.
    for (final status in ['new', 'packing'])
      'stays_$status': (
        (app) async {
          final paper = rxOf(app, (r) => r.patientName == 'Lakshmi Rao');
          final id = status == 'packing'
              ? latestOf(app, 'usr_lalitha').id
              : order(app, {'metformin-500': 1, 'atorvastatin-10': 1}, paper);
          app.as('usr_ravi', 'saveProduct', {
            ...app.all.get(Col.products, 'atorvastatin-10').toJson(),
            'schedule': 'h1',
          });
          await app.push(Paths.shopOrder(id));
        },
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
        await tapOn(app, find.text('Settle up').first);
        await app.settle();
        await tapOn(app, find.text('Cash only'));
      },
      1,
    ),
    'rider_money': (
      (app) async {
        await app.push(Paths.shopRiders);
        await tapOn(app, find.text('Payments').first);
        await app.tester.tap(find.bySemanticsLabel('Pay'));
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
        await app.tester.tap(find.text('Assign rider'));
        await app.settle();
      },
      1,
    ),
    'refuse': (
      (app) async {
        await app.push(Paths.shopPrescription(rxOf(app, (r) => r.status == RxStatus.pending)));
        await app.tester.tap(find.text('Reject'));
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
    // The last one is still behind the bar at the bottom, whose button brings it up.
    await tester.tap(button('1 item left'));
    await app.settle();
    await tester.tap(button('Lubricating eye drops'));
    await filmstrip(tester, 'counter_film_shut', const [
      0, 150, 300, 450, 600, 750, 900, 1050, 1200, 1400, 1700, 2200, //
    ]);
    await tester.tap(button('Mark as packed'));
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
    await tester.tap(button('Swap'));
    await filmstrip(tester, 'counter_film_swapped', const [
      0, 80, 160, 260, 400, 600, 800, 1100, //
    ]);
  });

  testWidgets('film something else that comes in place of a missing item', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
    final id = order(app, {'paracetamol-650': 2, 'ors-orange': 1}, null);
    app.as('usr_ravi', 'acceptOrder', {'id': id});
    final line = app.all.get(Col.orders, id).lines.first;
    final other = app.all
        .all(Col.products)
        .firstWhere(
          (p) =>
              p.isSubstituteFor(app.all.get(Col.products, line.productId)) &&
              p.stockOn(DateTime(2026, 6, 18)) > 1,
        );
    await app.push(Paths.shopOrder(id));
    app.as('usr_ravi', 'offerInstead', {
      'id': id,
      'productId': line.productId,
      'insteadId': other.id,
      'qty': 2,
    });
    await app.settle(1000);
    app.as('usr_ananya', 'answerOffer', {'id': id, 'yes': true});
    await filmstrip(tester, 'counter_film_instead', const [
      0, 60, 120, 180, 240, 300, 380, 460, 560, 700, 900, 1200, //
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

  for (final (tail, dark, text, size) in [
    ('', false, 1.0, phone),
    ('_dark', true, 1.0, phone),
    ('_small', false, 1.0, const Size(320, 640)),
    ('_large', false, 2.0, const Size(320, 640)),
    ('_tablet', false, 1.0, const Size(834, 1112)),
  ]) {
    testWidgets('film a rider who is here$tail', (tester) async {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopHome,
        dark: dark,
        text: text,
        size: size,
      );
      final order = latestOf(app, 'usr_meenakshi'), open = latestOf(app, 'usr_lalitha');
      app
        ..as('usr_santhosh', 'setOnline', {'online': true})
        ..as('usr_ravi', 'assignRider', {'id': order.id, 'riderId': 'usr_santhosh'})
        ..as('usr_ravi', 'assignRider', {'id': open.id, 'riderId': 'usr_santhosh'});
      await app.settle();
      app.as('usr_santhosh', 'atCounter');
      await filmstrip(tester, 'counter_film_here$tail', const [
        0, 60, 120, 180, 240, 320, 400, 480, 560, 660, 800, 1100, //
      ]);
      await shot(tester, 'counter_here${tail.isEmpty ? '_light' : tail}');
      app.as('usr_santhosh', 'pickUp', {'id': order.id, 'code': order.pickupCode});
      await filmstrip(tester, 'counter_film_here_gone$tail', const [
        0, 100, 200, 300, 400, 500, 580, 640, 700, 760, 840, 920, 1000, 1100, 1200, 1320, 1460, //
        1700,
      ]);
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
    await tester.tap(button('Review prescription'));
    await app.settle();
    await tester.tap(button('Approve order'));
    await filmstrip(tester, 'counter_film_both', const [
      0, 160, 400, 780, 880, 980, 1100, 1250, 1400, 1500, 1600, 1700, 1800, 1900, 2000, 2200, //
      2500, 3000,
    ]);
  });
}
