import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/kit.dart';
import 'package:pillion/core/state/cart.dart';
import 'package:pillion/core/state/reads.dart';
import 'package:pillion/features/care/doses.dart';
import 'package:pillion/features/care/widgets/dose_row.dart';
import 'package:pillion_core/pillion_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../kit/services_test.dart' show FakePicker, develop, phoneJpeg;
import '../support/app_harness.dart';

const _ananya = 'usr_ananya';

/// A moment in June 2026. The 18th, a Thursday, is today.
DateTime _at(int hour, [int minute = 0, int day = 18]) => DateTime(2026, 6, day, hour, minute);

/// Something that can be pressed, by what it says to a screen reader.
Finder named(String label) => find.byWidgetPredicate(
  (w) => w is Pressable && w.label == label,
  description: 'the button "$label"',
);

/// Something that is read aloud as [label], also while it is out of sight.
Finder spoken(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
  description: 'something that says "$label"',
);

/// Everything Ananya has in [col].
Iterable<T> _hers<T extends Entity>(Db db, Col<T> col) =>
    db.all(col).where((row) => row.toJson()['userId'] == _ananya);

/// Takes away all of Ananya's rows in [cols], as if she had just started.
void Function(Db db) _without(List<Col<Entity>> cols) => (db) {
  for (final col in cols) {
    for (final row in _hers<Entity>(db, col).toList()) {
      db.remove(col, row.id);
    }
  }
};

/// Changes today: the doses due at the moments in [taken] were taken on time, and nothing was
/// said about the others.
void Function(Db db) _onlyTaken([List<DateTime> taken = const []]) => (db) {
  for (final log in db.all(Col.doses).where((d) => dayOf(d.dueAt) == _at(0)).toList()) {
    db.remove(Col.doses, log.id);
  }
  for (final r in _hers(db, Col.reminders).toList()) {
    for (final due in r.dosesOn(_at(0)).where(taken.contains)) {
      db.put(
        Col.doses,
        DoseLog(
          id: 'dose_${r.id}_${due.millisecondsSinceEpoch}',
          userId: _ananya,
          reminderId: r.id,
          dueAt: due,
          state: DoseState.taken,
          at: due.add(const Duration(minutes: 4)),
        ),
      );
    }
  }
};

extension on TestApp {
  /// Lets [ms] pass in larger steps than [settle], which is enough for anything but a picture.
  Future<void> rest([int ms = 1000]) async {
    for (var t = 0; t < ms; t += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Brings something into the middle of the screen and taps it.
  Future<void> press(Finder what) async {
    await reach(what);
    await tester.tap(what.first);
    await rest();
  }

  Future<void> pressText(String words) => press(find.text(words));

  Future<void> type(String field, String words) async {
    final target = find.widgetWithText(AppField, field);
    await reach(target);
    await tester.enterText(
      find.descendant(of: target.first, matching: find.byType(EditableText)),
      words,
    );
    await rest(300);
  }

  /// Scrolls until [what] is in the middle of the screen.
  Future<void> reach(Finder what) async {
    for (var i = 0; i < 30 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(AppPage).last, const Offset(0, -260));
      await rest(200);
    }
    if (Scrollable.maybeOf(tester.element(what.first)) == null) return;
    Scrollable.ensureVisible(tester.element(what.first), alignment: 0.5).ignore();
    await rest(100);
  }

  /// Whether [words] are on the page.
  bool page(String words) => find.text(words).evaluate().isNotEmpty;

  Reminder reminder(String id) => all.get(Col.reminders, id);
  DoseLog? log(String reminder, DateTime due) =>
      all.find(Col.doses, 'dose_${reminder}_${due.millisecondsSinceEpoch}');
  Map<String, int> get basket => container.read(cartProvider).items;

  /// What the ring counts: taken, skipped and all of them.
  (int, int, int) get ring {
    final ring = tester.widget<DoseRing>(find.byType(DoseRing));
    return (ring.taken, ring.skipped, ring.total);
  }

  /// The row of a dose, by its medicine and when it is due.
  Finder row(String medicine, DateTime due) => find.byWidgetPredicate(
    (w) => w is DoseRow && w.dose.reminder.medicine == medicine && w.dose.dueAt == due,
  );

  /// The capsule at the start of a [row].
  Future<void> tapCapsule(Finder row) async {
    await reach(row);
    await tester.tapAt(tester.getTopLeft(row) + const Offset(18 + CapsuleSize.long / 2, 36));
    await rest();
  }
}

void main() {
  final evening = _at(20, 25);

  Future<TestApp> customer(
    WidgetTester tester, {
    String path = Paths.customerCare,
    DateTime? now,
    bool lessMotion = false,
    void Function(Db db)? prepare,
  }) => startApp(
    tester,
    role: Role.customer,
    path: path,
    now: now,
    lessMotion: lessMotion,
    prepare: prepare,
  );

  group('doses', () {
    final morning = [_at(6, 30), _at(8, 30)];

    testWidgets('one tap takes what is due, and one takes it back', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      expect(app.ring, (2, 0, 4));
      expect(find.text('in 5 min'), findsOne);
      expect(find.text('Take now'), findsNWidgets(2));

      await app.press(find.text('Take now'));
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
      expect(app.reminder('rem_sugar').stockLeft, 3);
      expect(app.ring, (3, 0, 4));
      expect(find.text('Taken at 8:25 pm'), findsOne);
      expect(find.text('Take now'), findsOne);

      await app.press(named('Undo, Metformin 500'));
      expect(app.log('rem_sugar', _at(20, 30)), isNull);
      expect(app.reminder('rem_sugar').stockLeft, 4);
      expect(app.ring, (2, 0, 4));
      expect(find.text('Take now'), findsNWidgets(2));
    });

    testWidgets('the ring counts a dose when its grains arrive', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.reach(find.text('Take now'));
      await tester.tap(find.text('Take now').first);
      await tester.pump(const Duration(milliseconds: 60));
      expect(app.log('rem_sugar', _at(20, 30)), isNotNull);
      expect(app.ring, (2, 0, 4), reason: 'They are still in the air.');
      await app.rest();
      expect(app.ring, (3, 0, 4));
    });

    testWidgets('without motion it counts at once', (tester) async {
      final app = await customer(
        tester,
        now: evening,
        lessMotion: true,
        prepare: _onlyTaken(morning),
      );
      await app.reach(find.text('Take now'));
      await tester.tap(find.text('Take now').first);
      await tester.pump(const Duration(milliseconds: 60));
      expect(app.ring, (3, 0, 4));
      await app.rest();
    });

    testWidgets('the last one closes the ring', (tester) async {
      final app = await customer(
        tester,
        now: evening,
        prepare: _onlyTaken([...morning, _at(20, 30)]),
      );
      await app.pressText('Take now');
      await app.rest(2000);
      expect(app.ring, (4, 0, 4));
      expect(find.text('All done for today'), findsOne);
      expect(find.text('Next: Levothyroxine 50 tomorrow at 6:30 am'), findsOne);
    });

    testWidgets('a tap on the capsule takes a dose that is due', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.tapCapsule(app.row('Metformin 500', _at(20, 30)));
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
    });

    testWidgets('hours before its time it asks first', (tester) async {
      final app = await customer(tester, prepare: _onlyTaken(morning));
      final row = app.row('Metformin 500', _at(20, 30));
      await app.tapCapsule(row);
      expect(app.log('rem_sugar', _at(20, 30)), isNull);
      expect(find.text('This one is due at 8:30 pm.'), findsOne);

      // Another tap means it was only a look.
      await app.tapCapsule(row);
      expect(find.text('This one is due at 8:30 pm.'), findsNothing);

      await app.tapCapsule(row);
      await app.pressText('Took it early');
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
      expect(find.text('Taken early at 11:20 am'), findsOne);
    });

    testWidgets('pulling the halves apart takes it, a short pull does not', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      final row = app.row('Metformin 500', _at(20, 30));
      await app.reach(row);
      final words = tester.getTopLeft(row) + const Offset(160, 30);

      var finger = await tester.startGesture(words);
      await finger.moveBy(const Offset(20, 0));
      await finger.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Let go to mark it taken'), findsNothing);
      await finger.up();
      await app.rest();
      expect(app.log('rem_sugar', _at(20, 30)), isNull);

      finger = await tester.startGesture(words);
      await finger.moveBy(const Offset(20, 0));
      await finger.moveBy(const Offset(70, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Let go to mark it taken'), findsOne);

      // Pushing the halves together again calls it off.
      await finger.moveBy(const Offset(-60, 0));
      await app.rest(300);
      expect(find.text('Let go to mark it taken'), findsNothing);
      await finger.moveBy(const Offset(60, 0));
      await finger.up();
      await app.rest();
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
    });

    testWidgets('one that is skipped counts as skipped, until it is undone', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.pressText('Skip');
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.skipped);
      expect(app.reminder('rem_sugar').stockLeft, 4);
      expect(app.ring, (2, 1, 4));
      expect(find.text('Skipped'), findsOne);
      await app.press(named('Undo, Metformin 500'));
      expect(app.log('rem_sugar', _at(20, 30)), isNull);
      expect(app.ring, (2, 0, 4));
    });

    testWidgets('a missed one is asked about kindly', (tester) async {
      final app = await customer(tester, now: _at(13, 10), prepare: _onlyTaken([_at(6, 30)]));
      expect(find.text('Did Lakshmi take it?'), findsOne);
      await app.pressText('Took it');
      expect(app.log('rem_sugar', _at(8, 30))!.state, DoseState.taken);
      expect(find.text('Marked taken at 1:10 pm'), findsOne);
      await app.press(named('Undo, Metformin 500'));
      await app.pressText('Skipped');
      expect(app.log('rem_sugar', _at(8, 30))!.state, DoseState.skipped);
    });

    testWidgets('several missed ones take one answer', (tester) async {
      final app = await customer(tester, now: _at(13, 10), prepare: _onlyTaken());
      expect(find.text('Were these taken?'), findsOne);
      expect(find.text('Did Lakshmi take it?'), findsNothing);
      await app.pressText('Took both');
      await app.rest(600);
      expect(app.log('rem_thyroid', _at(6, 30))!.state, DoseState.taken);
      expect(app.log('rem_sugar', _at(8, 30))!.state, DoseState.taken);
      expect(app.ring, (2, 0, 4));
      expect(find.text('Were these taken?'), findsNothing);
    });

    testWidgets('only one of several can be answered too', (tester) async {
      final app = await customer(tester, now: _at(13, 10), prepare: _onlyTaken());
      await app.press(app.row('Metformin 500', _at(8, 30)));
      expect(find.text('Did Lakshmi take it?'), findsOne);
      await app.pressText('Skipped');
      expect(app.log('rem_sugar', _at(8, 30))!.state, DoseState.skipped);
      expect(app.log('rem_thyroid', _at(6, 30)), isNull);
      expect(find.text('Did you take it?'), findsOne, reason: 'The other one is alone now.');
    });

    testWidgets('a day that has not come cannot be ticked off', (tester) async {
      final app = await customer(tester, prepare: _onlyTaken(morning));
      await app.pressText('19');
      expect(app.ring, (0, 0, 4));
      expect(find.text('From 6:30 am. You can tick them off on the day.'), findsOne);
      final row = app.row('Levothyroxine 50', _at(6, 30, 19));
      await app.tapCapsule(row);
      await tester.drag(row, const Offset(140, 0));
      await app.rest();
      expect(app.log('rem_thyroid', _at(6, 30, 19)), isNull);
      expect(find.text('Took it early'), findsNothing);

      await app.pressText('Back to today');
      expect(app.ring, (2, 0, 4));
    });

    testWidgets('an earlier day can be put right', (tester) async {
      final app = await customer(tester, prepare: _without(const [Col.doses]));
      await app.pressText('16');
      expect(app.ring, (0, 0, 4));
      expect(find.text('0 of 4 taken'), findsOne);
      expect(find.text('4 without an answer'), findsOne);
      await app.pressText('Took both');
      await app.rest(600);
      expect(app.log('rem_thyroid', _at(6, 30, 16))!.state, DoseState.taken);
      expect(app.ring, (2, 0, 4));
      expect(find.text('Marked taken later'), findsNWidgets(2));
    });

    testWidgets('days slide in from the side they are on', (tester) async {
      final app = await customer(tester);
      Future<double> arrivesFrom(String day) async {
        await tester.tap(find.text(day).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        final early = tester.getTopLeft(find.byType(DoseRing).last).dx;
        await app.rest();
        return early - tester.getTopLeft(find.byType(DoseRing)).dx;
      }

      expect(await arrivesFrom('16'), lessThan(-10));
      expect(await arrivesFrom('17'), greaterThan(10));
      expect(await arrivesFrom('19'), greaterThan(10));
      expect(await arrivesFrom('18'), lessThan(-10));
    });

    testWidgets('what is done folds away and opens again', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      final row = app.row('Levothyroxine 50', _at(6, 30));
      expect(find.text('2 taken'), findsOne);
      expect(row, findsNothing);
      await app.pressText('Morning');
      expect(row, findsOne);
      expect(find.text('Taken at 6:34 am'), findsOne);
      await app.pressText('Morning');
      expect(row, findsNothing);
    });

    testWidgets('one that is answered here does not fold away under the finger', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.pressText('Take now');
      expect(app.row('Metformin 500', _at(20, 30)), findsOne);
      expect(find.text('1 taken'), findsNothing);
    });

    testWidgets('a refused answer is taken back, with the reason', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      // Deleted on another phone a moment ago, and this one has not heard of it yet.
      app.all.remove(Col.reminders, 'rem_sugar');
      await app.press(find.text('Take now'));
      expect(find.text('That is no longer available.'), findsOne);
      expect(app.ring, (2, 0, 4));
      expect(find.text('Take now'), findsNWidgets(2));
      await app.rest(6000);
    });

    testWidgets('time passes while the page is open', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      expect(find.text('in 5 min'), findsOne);
      await tester.pump(const Duration(minutes: 1));
      await app.rest();
      expect(find.text('in 4 min'), findsOne);
      await tester.pump(const Duration(minutes: 5));
      await app.rest();
      expect(find.text('Time for'), findsOne);
      expect(find.text('now'), findsOne);
      await tester.pump(const Duration(minutes: 70));
      await app.rest();
      expect(find.text('Did Lakshmi take it?'), findsNWidgets(1));
      await tester.pump(const Duration(hours: 3));
      await app.rest();
      expect(find.text('Today, 19 Jun'), findsOne);
      expect(app.ring, (0, 0, 4));
    });

    testWidgets('the first time it says how', (tester) async {
      const how = 'When you take a dose, tap its capsule or pull it apart.';
      final app = await customer(tester, now: evening, prepare: _without(const [Col.doses]));
      expect(find.text(how), findsOne);
      await app.press(find.text('Take now'));
      expect(find.text(how), findsNothing);
    });

    testWidgets('it can be used by ear', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      expect(find.bySemanticsLabel('2 of 4 doses taken'), findsOne);
      await app.reach(app.row('Metformin 500', _at(20, 30)));
      expect(
        find.bySemanticsLabel(
          'Metformin 500, for Lakshmi Rao, 1 tablet, with food, due at 8:30 pm',
        ),
        findsOne,
      );
      expect(find.bySemanticsLabel('Take now'), findsWidgets);
    });
  });

  group('running low', () {
    const pack = 'Metformin 500';

    /// Packs of the medicine that is running low came yesterday.
    void delivered(Db db) {
      final p = db.get(Col.products, 'metformin-500');
      final order = db
          .all(Col.orders)
          .firstWhere((o) => o.customer.id == _ananya && o.status == OrderStatus.delivered);
      db.put(
        Col.orders,
        order.copyWith(
          lines: [
            OrderLine(
              productId: p.id,
              name: p.name,
              pack: p.pack,
              form: p.form,
              colorA: p.colorA,
              colorB: p.colorB,
              qty: 2,
              price: p.price,
              mrp: p.mrp,
            ),
          ],
          events: [
            ...order.events.where((e) => e.status != OrderStatus.delivered),
            OrderEvent(status: OrderStatus.delivered, at: _at(18, 0, 17)),
          ],
        ),
      );
    }

    testWidgets('what runs out goes into the basket from here', (tester) async {
      final app = await customer(tester);
      await app.press(find.bySemanticsLabel('Add $pack'));
      expect(app.basket, {'metformin-500': 1});
      expect(find.text('4 tablets left, about 2 days\nFor Lakshmi\nStrip of 15 tablets'), findsOne);
      await app.press(find.bySemanticsLabel('One more $pack'));
      expect(app.basket, {'metformin-500': 2});
      expect(find.bySemanticsLabel('Basket, 2 items'), findsOne);
    });

    testWidgets('it stops at what is on the shelf', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) => db.put(
          Col.products,
          db
              .get(Col.products, 'metformin-500')
              .copyWith(
                batches: [StockBatch(batchNo: 'L1', expiry: DateTime(2027, 6), qty: 1)],
              ),
        ),
      );
      await app.press(find.bySemanticsLabel('Add $pack'));
      await app.press(find.bySemanticsLabel('One more $pack'));
      expect(app.basket, {'metformin-500': 1});
      expect(find.text('Only 1 of Metformin 500 left.'), findsOne);
      await app.rest(5000);
    });

    testWidgets('what is on its way can be followed', (tester) async {
      final app = await customer(tester);
      final now = app.container.read(clockProvider)();
      app.as(
        _ananya,
        'placeOrder',
        OrderDraft(
          items: const [CartItem(productId: 'metformin-500', qty: 2)],
          addressId: 'adr_home',
          slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
          payMethod: PayMethod.cash,
          prescriptionId: 'rx_ananya',
        ).toJson(),
      );
      await app.rest();
      await app.reach(find.text('Track'));
      expect(find.textContaining('More is coming with P-'), findsOne);
      expect(find.bySemanticsLabel('Add $pack'), findsNothing, reason: 'Enough is coming.');
      await app.pressText('Track');
      expect(app.path, startsWith('/c/order/'));
    });

    testWidgets('what came is counted in with one tap', (tester) async {
      final app = await customer(tester, prepare: delivered);
      await app.reach(find.text('Count them'));
      expect(find.textContaining('30 tablets came yesterday'), findsOne);
      await app.pressText('Count them');
      expect(app.reminder('rem_sugar').stockLeft, 34);
      expect(find.text('Count them'), findsNothing);
      expect(find.text('Metformin 500: 34 tablets left, about 17 days'), findsOne);
      await app.pressText('Undo');
      expect(app.reminder('rem_sugar').stockLeft, 4);
      expect(find.text('Count them'), findsOne);
      await app.rest(5000);
    });

    testWidgets('what the shop no longer sells can be looked for', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) =>
            db.put(Col.products, db.get(Col.products, 'metformin-500').copyWith(active: false)),
      );
      await app.pressText('Find it');
      expect(app.path, '${Paths.search}?q=Metformin+500');
    });

    testWidgets('a long list starts short', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) {
          for (var i = 0; i < 9; i++) {
            final low = db.get(Col.reminders, 'rem_sugar');
            db.put(Col.reminders, low.copyWith(id: 'rem_$i', medicine: 'Medicine $i'));
          }
        },
      );
      await app.pressText('Show 6 more');
      expect(find.text('Show 6 more'), findsNothing);
    });
  });

  group('the care page', () {
    testWidgets('leads everywhere', (tester) async {
      final app = await customer(tester);
      final waiting = _hers(
        app.all,
        Col.prescriptions,
      ).firstWhere((rx) => rx.status == RxStatus.pending);
      for (final (what, path) in [
        (named('Add a reminder'), Paths.newReminder),
        (find.bySemanticsLabel('Basket, empty'), Paths.cart),
        (find.text('All reminders'), Paths.reminders),
        (app.row('Metformin 500', _at(20, 30)), null),
        (find.textContaining('tablets left, about'), Paths.reminder('rem_sugar')),
        (find.text("Amma's monthly tablets"), Paths.refill('ref_amma')),
        (find.text('New plan'), Paths.newRefill),
        (find.text(waiting.patientName), Paths.customerPrescription(waiting.id)),
        (find.text('See all'), Paths.customerPrescriptions),
        (find.text('Add a prescription'), Paths.newPrescription),
      ]) {
        await app.press(what);
        expect(app.path, path ?? Paths.customerCare, reason: '$what');
        if (path == null) continue;
        app.router.pop();
        await app.rest();
        expect(app.path, Paths.customerCare);
      }
    });

    testWidgets('fills the basket from a plan that is due', (tester) async {
      final app = await customer(tester);
      await app.pressText('Add all');
      expect(app.basket, {'metformin-500': 4, 'telmisartan-40': 2, 'atorvastatin-10': 2});
      expect(find.text('3 medicines in your basket'), findsOne);
      await app.rest(4000);
    });

    testWidgets('says what a plan could not bring', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) => db.put(
          Col.products,
          db.get(Col.products, 'telmisartan-40').copyWith(batches: const []),
        ),
      );
      await app.pressText('Add all');
      expect(app.basket, {'metformin-500': 4, 'atorvastatin-10': 2});
      expect(find.text('Added what we could. Not in full: Telmisartan 40.'), findsOne);
      await app.rest(6500);
    });

    testWidgets('begins with one button', (tester) async {
      final app = await customer(
        tester,
        prepare: _without(const [Col.reminders, Col.refills, Col.prescriptions, Col.doses]),
      );
      expect(find.text('Never miss a dose'), findsOne);
      expect(find.byType(CapsuleButton), findsOne);
      expect(find.byType(DoseRing), findsNothing);
      await app.pressText('Add a medicine');
      expect(app.path, Paths.newReminder);
    });

    testWidgets('invites somebody who has only prescriptions', (tester) async {
      final app = await customer(tester, prepare: _without(const [Col.reminders, Col.doses]));
      expect(find.text('Never miss a dose'), findsOne);
      await app.reach(find.text("Amma's monthly tablets"));
      await app.pressText('Add a medicine');
      expect(app.path, Paths.newReminder);
    });

    testWidgets('invites to a first plan and a first prescription', (tester) async {
      final app = await customer(tester, prepare: _without(const [Col.refills, Col.prescriptions]));
      await app.pressText('Plan a refill');
      expect(app.path, Paths.newRefill);
      app.router.pop();
      await app.rest();
      await app.reach(find.text('Send a photo, and the pharmacist fills your basket.'));
      expect(find.text('See all'), findsNothing);
    });
  });

  group('refill plans', () {
    RefillPlan plan(TestApp app, String id) => app.all.get(Col.refills, id);
    RefillPlan newest(TestApp app) =>
        _hers(app.all, Col.refills).reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

    testWidgets('one starts from a past order in a tap', (tester) async {
      final app = await customer(tester, path: Paths.newRefill);
      final order = app.all
          .all(Col.orders)
          .where((o) => o.customer.id == _ananya)
          .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);
      expect(find.text('Save plan'), findsNothing);
      await app.pressText('Ordered today');
      expect(named('Next on Sat, 18 Jul'), findsOne);
      expect(spoken('Then Mon, 17 Aug'), findsOne);
      expect(spoken('Then Wed, 16 Sep'), findsOne);
      expect(spoken('Then Fri, 16 Oct'), findsOne);
      await app.press(named('Every 15 days'));
      expect(named('Next on Fri, 3 Jul'), findsOne);
      await app.pressText('Save plan');
      final saved = newest(app);
      expect(
        {for (final i in saved.items) i.productId: i.qty},
        {for (final line in order.lines) line.productId: line.qty},
      );
      expect(saved.everyDays, 15);
      expect(saved.nextOn, DateTime(2026, 7, 3));
      expect(saved.title, 'Regular medicines');
      expect(app.path, Paths.customerCare);
      expect(find.text('Saved. We remind you on Fri, 3 Jul.'), findsOne);
      await app.rest(4000);
    });

    testWidgets('the days count from when that order was made', (tester) async {
      final app = await customer(tester, path: Paths.newRefill);
      await app.pressText('Ordered on 14 Jun');
      expect(named('Next on Tue, 14 Jul'), findsOne);
    });

    testWidgets('one is put together from the shop', (tester) async {
      final app = await customer(tester, path: Paths.newRefill);
      await app.pressText('Choose products');
      await tester.enterText(find.byType(EditableText).last, 'multivit');
      await app.rest(400);
      await app.press(spoken('Add Daily multivitamin'));
      await app.press(spoken('One more Daily multivitamin'));
      await app.pressText('Done');
      expect(find.text('Daily multivitamin'), findsOne);
      await tester.enterText(find.byType(EditableText), 'For the kids');
      await app.pressText('Save plan');
      final saved = newest(app);
      expect((saved.title, saved.everyDays), ('For the kids', 30));
      expect({for (final i in saved.items) i.productId: i.qty}, {'multivitamin-30': 2});
      await app.rest(4000);
    });

    testWidgets('any number of days will do', (tester) async {
      final app = await customer(tester, path: Paths.refill('ref_vitamins'));
      await app.pressText('Other');
      await app.press(named('7 days more'));
      await app.press(named('1 day less'));
      await app.pressText('Every 36 days');
      await app.pressText('Save plan');
      expect(plan(app, 'ref_vitamins').everyDays, 36);
      expect(plan(app, 'ref_vitamins').nextOn, DateTime(2026, 7, 11), reason: 'It was set before.');
      await app.rest(4000);
    });

    testWidgets('it never goes under a week or over half a year', (tester) async {
      final app = await customer(
        tester,
        path: Paths.refill('ref_vitamins'),
        prepare: (db) =>
            db.put(Col.refills, db.get(Col.refills, 'ref_vitamins').copyWith(everyDays: 10)),
      );
      await app.pressText('Other');
      await app.press(named('7 days less'));
      expect(find.text('Every 10 days'), findsWidgets);
      for (var i = 0; i < 4; i++) {
        await app.press(named('1 day less'));
      }
      expect(find.text('Every 7 days'), findsOne);
      for (var i = 0; i < 26; i++) {
        await tester.tap(named('7 days more'));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await app.rest();
      expect(find.text('Every 175 days'), findsOne);
    });

    testWidgets('a date chosen by hand stays', (tester) async {
      final app = await customer(tester, path: Paths.newRefill);
      await app.pressText('Ordered today');
      await app.press(named('Next on Sat, 18 Jul'));
      await tester.tap(find.text('25').last);
      await app.rest(300);
      await app.pressText('OK');
      expect(named('Next on Sat, 25 Jul'), findsOne);
      await app.press(named('Every 60 days'));
      expect(named('Next on Sat, 25 Jul'), findsOne);
      expect(spoken('Then Wed, 23 Sep'), findsOne);
    });

    testWidgets('a paused one keeps quiet', (tester) async {
      final app = await customer(tester);
      await app.pressText("Amma's monthly tablets");
      await app.pressText('Remind me');
      await app.pressText('Save plan');
      expect(plan(app, 'ref_amma').active, isFalse);
      expect(find.text('Saved and paused'), findsOne);
      await app.reach(find.text('3 medicines, paused'));
      expect(find.text('Add all'), findsNothing);
      await app.rest(4000);
    });

    testWidgets('its products can change, down to none', (tester) async {
      final app = await customer(tester, path: Paths.refill('ref_vitamins'));
      await app.press(find.bySemanticsLabel('One more Daily multivitamin'));
      expect(find.text('Save plan'), findsOne);
      await app.press(find.bySemanticsLabel('One less Daily multivitamin'));
      await app.press(find.bySemanticsLabel('Remove Daily multivitamin'));
      expect(find.text('Daily multivitamin'), findsNothing);
      await app.press(find.bySemanticsLabel('Remove Vitamin D3 60K'));
      expect(find.text('Save plan'), findsNothing);
      expect(find.text('Choose products'), findsOne);
    });

    testWidgets('it fills the basket at any time', (tester) async {
      final app = await customer(tester, path: Paths.refill('ref_vitamins'));
      await app.pressText('Add all to basket now');
      expect(app.basket, {'multivitamin-30': 1, 'vitamin-d3-60k': 1});
      await app.rest(4000);
    });

    testWidgets('a deleted one can be brought back for a moment', (tester) async {
      final app = await customer(tester);
      await app.pressText("Amma's monthly tablets");
      await app.pressText('Delete plan');
      expect(app.path, Paths.customerCare);
      expect(find.text("Amma's monthly tablets"), findsNothing);
      await app.pressText('Undo');
      await app.rest(6500);
      expect(plan(app, 'ref_amma').everyDays, 30);
      expect(find.text("Amma's monthly tablets"), findsOne);

      await app.pressText("Amma's monthly tablets");
      await app.pressText('Delete plan');
      await app.rest(6500);
      expect(app.all.find(Col.refills, 'ref_amma'), isNull);
    });

    testWidgets('more than 20 are refused and nothing is lost', (tester) async {
      final app = await customer(
        tester,
        path: Paths.newRefill,
        prepare: (db) {
          for (var i = 0; i < 18; i++) {
            db.put(Col.refills, db.get(Col.refills, 'ref_amma').copyWith(id: 'ref_$i'));
          }
        },
      );
      await app.pressText('Ordered today');
      await app.pressText('Save plan');
      expect(find.text('You can keep up to 20 refill plans.'), findsOne);
      expect(find.text('Save plan'), findsOne);
      expect(_hers(app.all, Col.refills), hasLength(20));
      await app.rest(6000);
    });

    testWidgets('leaving asks only when there is something to lose', (tester) async {
      final app = await customer(tester);
      await app.pressText("Amma's monthly tablets");
      await app.press(named('Back'));
      expect(app.path, Paths.customerCare);
      await app.pressText("Amma's monthly tablets");
      await app.press(named('Every 60 days'));
      await app.press(named('Back'));
      expect(find.text('Leave without saving?'), findsOne);
      await app.pressText('Keep editing');
      expect(app.path, Paths.refill('ref_amma'));
      await app.press(named('Back'));
      await app.pressText('Leave');
      expect(app.path, Paths.customerCare);
      expect(plan(app, 'ref_amma').everyDays, 30);
    });

    testWidgets('one that was deleted elsewhere says so', (tester) async {
      final app = await customer(tester);
      await app.pressText("Amma's monthly tablets");
      app.as(_ananya, 'deleteRefill', {'id': 'ref_amma'});
      await app.rest();
      expect(find.text('This plan is not here any more'), findsOne);
      await app.pressText('Go to Care');
      expect(app.path, Paths.customerCare);
    });
  });

  group('reminders', () {
    final shared = <ShareParams>[];
    setUp(() {
      shared.clear();
      final before = Share.sender;
      Share.sender = (params) async {
        shared.add(params);
        return const ShareResult('', ShareResultStatus.success);
      };
      addTearDown(() => Share.sender = before);
    });

    Finder pause(String medicine) =>
        find.byWidgetPredicate((w) => w is CapsuleSwitch && w.label == '$medicine reminders');

    testWidgets('they are grouped by who takes them', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      double top(Finder what) => tester.getTopLeft(what).dy;
      final mother = top(find.text('Lakshmi Rao  Mother', findRichText: true));
      expect(
        top(find.text('You', findRichText: true)),
        lessThan(top(find.text('Levothyroxine 50'))),
      );
      expect(top(find.text('Vitamin D3 60K')), lessThan(mother));
      expect(top(find.text('Metformin 500')), greaterThan(mother));
      expect(top(find.text('Telmisartan 40')), greaterThan(mother));
      await app.pressText('Metformin 500');
      expect(app.path, Paths.reminder('rem_sugar'));
    });

    testWidgets('one for somebody who was removed still shows', (tester) async {
      await customer(
        tester,
        path: Paths.reminders,
        prepare: (db) => db.put(
          Col.reminders,
          db.get(Col.reminders, 'rem_sugar').copyWith(patientId: 'pat_gone'),
        ),
      );
      expect(find.text('Metformin 500'), findsOne);
      expect(find.text('Family member', findRichText: true), findsOne);
    });

    testWidgets('a switch pauses one and starts it again', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      expect(app.alerts.planned.where((a) => a.title.contains('Metformin')), isNotEmpty);
      await app.press(pause('Metformin 500'));
      expect(app.reminder('rem_sugar').active, isFalse);
      expect(find.textContaining('Paused'), findsOne);
      expect(app.alerts.planned.where((a) => a.title.contains('Metformin')), isEmpty);
      await app.press(pause('Metformin 500'));
      expect(app.reminder('rem_sugar').active, isTrue);
      expect(find.textContaining('Paused'), findsNothing);
    });

    testWidgets('a refused pause goes back, with the reason', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      app.all.remove(Col.reminders, 'rem_sugar');
      await app.press(pause('Metformin 500'));
      expect(find.text('That is no longer available.'), findsOne);
      expect(tester.widget<CapsuleSwitch>(pause('Metformin 500')).value, isTrue);
      await app.rest(6000);
    });

    testWidgets('one that is over has nothing to pause', (tester) async {
      await customer(
        tester,
        path: Paths.reminders,
        prepare: (db) => db.put(
          Col.reminders,
          db.get(Col.reminders, 'rem_sugar').copyWith(endsOn: () => _at(0, 0, 10)),
        ),
      );
      expect(find.textContaining('Ended on 10 Jun'), findsOne);
      expect(pause('Metformin 500'), findsNothing);
    });

    testWidgets('a day of the month opens and can be put right', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      final grid = find.byWidgetPredicate((w) => w is HeatGrid);
      await app.reach(grid);
      await app.press(find.descendant(of: grid, matching: find.text('16')));
      expect(find.text('Tue, 16 Jun'), findsOne);
      final row = app.row('Telmisartan 40', _at(21, 0, 16));
      await app.reach(row);
      final was = app.log('rem_pressure', _at(21, 0, 16));
      if (was != null) {
        await app.press(find.descendant(of: row, matching: named('Undo, Telmisartan 40')));
      }
      expect(app.log('rem_pressure', _at(21, 0, 16)), isNull);
      await app.press(row);
      expect(find.text('Did Lakshmi take it?'), findsOne);
      await app.pressText('Took it');
      expect(app.log('rem_pressure', _at(21, 0, 16))!.state, DoseState.taken);

      // The same day again closes it.
      await app.press(find.descendant(of: grid, matching: find.text('16')));
      expect(find.text('Tue, 16 Jun'), findsNothing);
    });

    testWidgets('the calendar goes back to the first reminder and no further', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      await app.reach(find.text('Jun 2026'));
      await app.press(named('The month before'));
      expect(find.text('May 2026'), findsOne);
      expect(tester.widget<Pressable>(named('The month before')).onTap, isNull);
      await app.press(named('The next month'));
      expect(find.text('Jun 2026'), findsOne);
      expect(tester.widget<Pressable>(named('The next month')).onTap, isNull);
    });

    testWidgets('a doctor gets one list, a relative all of them', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      await app.press(named('Share this list'));
      expect(find.text('Whose medicines?'), findsOne);
      await app.press(find.widgetWithText(PanelRow, 'Lakshmi Rao').last);
      expect(
        shared.single.text,
        'Medicines for Lakshmi Rao\n'
        '\n'
        'Metformin 500 (tablet)\n'
        '1 tablet, with food\n'
        'Every day at 8:30 am and 8:30 pm\n'
        '\n'
        'Telmisartan 40 (tablet)\n'
        '1 tablet, after food\n'
        'Every day at 9 pm\n'
        '\n'
        'As of 18 Jun 2026',
      );
      await app.press(named('Share this list'));
      await app.pressText('Share all of them');
      expect(shared.last.text, contains('Medicines for Ananya Rao\n\nLevothyroxine 50'));
      expect(shared.last.text, contains('Note: With water, before tea.'));
      expect(shared.last.text, contains('Medicines for Lakshmi Rao'));

      await app.press(named('Share this list'));
      await app.press(named('Close'));
      expect(shared, hasLength(2), reason: 'Closing the question shares nothing.');
    });

    testWidgets('with everything paused there is nothing to share', (tester) async {
      final app = await customer(
        tester,
        path: Paths.reminders,
        prepare: (db) {
          for (final r in _hers(db, Col.reminders).toList()) {
            db.put(Col.reminders, r.copyWith(active: false));
          }
        },
      );
      await app.press(named('Share this list'));
      expect(shared, isEmpty);
      expect(find.text('Every reminder is paused, so there is nothing to share.'), findsOne);
      await app.rest(4000);
    });

    testWidgets('the first one is asked for', (tester) async {
      final app = await customer(
        tester,
        path: Paths.reminders,
        prepare: _without(const [Col.reminders, Col.doses]),
      );
      expect(find.text('No reminders yet'), findsOne);
      expect(find.byType(CapsuleButton), findsOne);
      await app.pressText('Add a medicine');
      expect(app.path, Paths.newReminder);
    });
  });

  group('one reminder', () {
    /// The reminder that was made last.
    Reminder newest(TestApp app) =>
        _hers(app.all, Col.reminders).reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

    Future<TestApp> fresh(WidgetTester tester, {void Function(Db db)? prepare}) =>
        customer(tester, path: Paths.newReminder, prepare: prepare);

    testWidgets('a name and a time are all it needs', (tester) async {
      final app = await fresh(tester);
      final before = _hers(app.all, Col.reminders).length;
      await app.pressText('Save reminder');
      expect(find.text('Which medicine is it?'), findsOne);
      expect(_hers(app.all, Col.reminders), hasLength(before));

      await app.type('Medicine', '  Thyme drops ');
      expect(find.text('What is it?'), findsOne);
      await app.press(named('Drops'));
      await app.pressText('Save reminder');
      final saved = newest(app);
      expect(
        (saved.medicine, saved.form, saved.dose, saved.patientId, saved.productId),
        ('Thyme drops', DosageForm.drops, '1 drop', '', null),
      );
      expect(saved.times, [8 * 60]);
      expect(saved.weekdays, isEmpty, reason: 'Every day.');
      expect(saved.stockLeft, isNull);
      expect(find.text('Saved. The first one is tomorrow at 8 am.'), findsOne);
      expect(find.text('New reminder'), findsNothing);
      await app.rest(4000);
    });

    testWidgets('choosing from the shop fills in the rest', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'metfor');
      await app.press(find.widgetWithText(PanelRow, 'Metformin 500'));
      expect(find.text('What is it?'), findsNothing, reason: 'The shop knows.');
      expect(find.textContaining('Strip of 15 tablets, from'), findsOne);
      await app.pressText('Save reminder');
      final saved = newest(app), product = app.all.get(Col.products, 'metformin-500');
      expect(
        (saved.medicine, saved.form, saved.productId, saved.stockLeft),
        ('Metformin 500', DosageForm.tablet, 'metformin-500', 15),
      );
      expect((saved.colorA, saved.colorB), (product.colorA, product.colorB));
      await app.rest(4000);
    });

    testWidgets('what was bought before is offered at once', (tester) async {
      final app = await fresh(tester);
      expect(find.text('Bought before'), findsWidgets);
      expect(find.widgetWithText(PanelRow, 'Metformin 500'), findsNothing);
      await app.press(find.text('Bought before'));
      expect(find.text('Bought before'), findsNothing);
      await app.pressText('Save reminder');
      final bought = app.all
          .all(Col.orders)
          .where((o) => o.customer.id == _ananya)
          .expand((o) => o.lines.map((l) => l.productId));
      expect(bought, contains(newest(app).productId));
      await app.rest(4000);
    });

    testWidgets('another page can bring the product', (tester) async {
      final app = await customer(tester);
      app.router.push<void>(Paths.newReminder, extra: 'telmisartan-40').ignore();
      await app.rest();
      expect(find.text('Telmisartan 40'), findsOne);
      await app.pressText('Save reminder');
      expect(newest(app).productId, 'telmisartan-40');
      expect(app.path, Paths.customerCare);
      await app.rest(4000);

      app.router.push<void>(Paths.newReminder, extra: 'gone').ignore();
      await app.rest();
      expect(find.text('Bought before'), findsWidgets);
    });

    testWidgets('another name is another medicine', (tester) async {
      final app = await customer(tester, path: Paths.reminder('rem_sugar'));
      expect(find.text('What is it?'), findsNothing);
      await app.type('Medicine', 'Glimepiride');
      expect(find.text('What is it?'), findsOne);
      await app.pressText('Save reminder');
      final saved = app.reminder('rem_sugar');
      expect((saved.medicine, saved.productId), ('Glimepiride', null));
      expect(find.text('Reminder saved'), findsOne);
      await app.rest(4000);
    });

    testWidgets('times are added, moved and taken away', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'Thyme drops');
      expect(named('Remove 8 am'), findsNothing, reason: 'One has to stay.');
      await app.press(named('Add a time'));
      await app.pressText('OK');
      expect(named('Evening, 8 pm'), findsOne);
      expect(find.text('1 tablet at 8 am and 8 pm'), findsOne);

      // Moving one onto the other is not a change.
      await app.press(named('Evening, 8 pm'));
      await app.pressText('AM');
      await app.pressText('OK');
      expect(find.text('8 am is there already.'), findsOne);
      await app.rest(4000);

      await app.press(named('Remove 8 am'));
      await app.pressText('Save reminder');
      expect(newest(app).times, [20 * 60]);
      expect(find.text('Saved. The first one is at 8 pm.'), findsOne);
      await app.rest(4000);
    });

    testWidgets('days, food and how much', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'Thyme drops');
      await app.press(named('On chosen days'));
      await app.press(named('Mon'));
      await app.press(named('Thu'));
      await app.press(named('Mon'));
      expect(find.text('1 tablet at 8 am, on Mon'), findsOne, reason: 'One day has to stay.');
      await app.press(named('Before food'));
      await app.press(named('Other'));
      await tester.enterText(find.byType(EditableText).last, 'Two spoons');
      await app.rest(300);
      await app.pressText('Use this');
      await app.pressText('Save reminder');
      final saved = newest(app);
      expect(saved.weekdays, [1]);
      expect((saved.meal, saved.dose), (MealTiming.before, 'Two spoons'));
      expect(find.text('Saved. The first one is on Monday at 8 am.'), findsOne);
      await app.rest(4000);
    });

    testWidgets('how long, what is left, a note and the colours', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'Thyme drops');
      await app.pressText('More');
      await app.pressText('Starts');
      await tester.tap(find.text('22').last);
      await app.rest(300);
      await app.pressText('OK');
      await app.pressText('Ends');
      await app.pressText('5 days');
      expect(find.text('Fri, 26 Jun'), findsOne);

      await app.pressText('Count what is left');
      expect(
        find.text('10 tablets left, about 10 days. The warning comes at 5 tablets.'),
        findsOne,
      );
      await app.type('Left now', '24');
      await app.type('Warn me at', '6');
      expect(
        find.text('24 tablets left, about 24 days. The warning comes at 6 tablets.'),
        findsOne,
      );
      await app.type('Note', 'In warm water');
      await app.press(named('Left half, pink'));
      await app.press(named('Right half, blue'));
      await app.pressText('Save reminder');
      final saved = newest(app);
      expect((saved.startsOn, saved.endsOn), (DateTime(2026, 6, 22), DateTime(2026, 6, 26)));
      expect((saved.stockLeft, saved.refillAt, saved.note), (24, 6, 'In warm water'));
      expect((saved.colorA, saved.colorB), (0xFFFF8FA8, 0xFF2F62DB));
      await app.rest(4000);
    });

    testWidgets('numbers that cannot be are not accepted', (tester) async {
      final app = await customer(tester, path: Paths.reminder('rem_sugar'));
      await app.type('Left now', '');
      await app.pressText('Save reminder');
      expect(find.text('How many?'), findsOne);
      await app.type('Left now', '99999');
      await app.pressText('Save reminder');
      expect(find.text('At most 10,000'), findsOne);
      expect(app.reminder('rem_sugar').stockLeft, 4);
      await app.pressText('Count what is left');
      await app.pressText('Save reminder');
      expect(app.reminder('rem_sugar').stockLeft, isNull);
      await app.rest(4000);
    });

    testWidgets('a new person can be added on the way', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'Thyme drops');
      await app.press(named('Someone else'));
      await app.pressText('Add to family');
      expect(find.text('Please enter a name.'), findsOne);
      await app.type('Full name', 'Sita Rao');
      await app.press(named('Grandmother'));
      await app.pressText('Add to family');
      final sita = app.me.patients.singleWhere((p) => p.name == 'Sita Rao');
      expect(sita.relation, 'Grandmother');
      expect(tester.widget<Pressable>(named('Sita Rao')).selected, isTrue);
      await app.pressText('Save reminder');
      expect(newest(app).patientId, sita.id);
      await app.rest(4000);
    });

    group('may the phone remind', () {
      Future<TestApp> saved(WidgetTester tester, AlertAccess answer) async {
        final app = await fresh(tester);
        app.alerts.answer = answer;
        await app.type('Medicine', 'Thyme drops');
        await app.pressText('Save reminder');
        expect(newest(app).medicine, 'Thyme drops', reason: 'It is safe before anything is asked.');
        expect(find.text('Shall we remind you?'), findsOne);
        return app;
      }

      const inside = 'Saved. With notifications off it only shows inside the app.';

      testWidgets('yes', (tester) async {
        final app = await saved(tester, AlertAccess.denied);
        app.alerts.answer = AlertAccess.granted;
        await app.pressText('Turn on reminders');
        expect(find.text('Saved. The first one is tomorrow at 8 am.'), findsOne);
        expect(find.text('New reminder'), findsNothing);
        await app.rest(4000);
      });

      testWidgets('no, not now', (tester) async {
        final app = await saved(tester, AlertAccess.denied);
        await app.pressText('Not now');
        expect(find.text(inside), findsOne);
        expect(find.text('Settings'), findsOne);
        expect(find.text('New reminder'), findsNothing);
        await app.rest(6000);
      });

      testWidgets('no, said the phone', (tester) async {
        final app = await saved(tester, AlertAccess.denied);
        await app.pressText('Turn on reminders');
        expect(find.text(inside), findsOne);
        expect(find.text('Settings'), findsOne);
        await app.rest(6000);
      });

      testWidgets('only from its settings', (tester) async {
        final app = await saved(tester, AlertAccess.blocked);
        await app.pressText('Turn on reminders');
        expect(find.text('Open settings'), findsOne);
        await app.pressText('Not now');
        expect(find.text(inside), findsOne);
        await app.rest(6000);
      });

      testWidgets('is not asked again for a change', (tester) async {
        final app = await customer(tester, path: Paths.reminder('rem_sugar'));
        app.alerts.answer = AlertAccess.denied;
        await app.press(named('After food'));
        await app.pressText('Save reminder');
        expect(find.text('Shall we remind you?'), findsNothing);
        expect(app.reminder('rem_sugar').meal, MealTiming.after);
        await app.rest(4000);
      });
    });

    testWidgets('days that never come are refused, and nothing is lost', (tester) async {
      final app = await fresh(tester);
      final before = _hers(app.all, Col.reminders).length;
      await app.type('Medicine', 'Thyme drops');
      await app.press(named('On chosen days'));
      await app.press(named('Mon'));
      await app.press(named('Thu'));
      await app.pressText('More');
      await app.pressText('Ends');
      await app.pressText('3 days');
      await app.pressText('Save reminder');
      expect(find.text('None of those days are between the first and last day.'), findsOne);
      expect(_hers(app.all, Col.reminders), hasLength(before));
      expect(find.text('New reminder'), findsOne);
      await app.rest(6000);
    });

    testWidgets('more than 50 are refused', (tester) async {
      final app = await fresh(
        tester,
        prepare: (db) {
          for (var i = _hers(db, Col.reminders).length; i < 50; i++) {
            db.put(Col.reminders, db.get(Col.reminders, 'rem_sugar').copyWith(id: 'rem_$i'));
          }
        },
      );
      await app.type('Medicine', 'Thyme drops');
      await app.pressText('Save reminder');
      expect(
        find.text('You can keep up to 50 reminders. Delete one you no longer need.'),
        findsOne,
      );
      await app.rest(6000);
    });

    testWidgets('leaving asks only when there is something to lose', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      await app.pressText('Add a reminder');
      await app.press(named('Back'));
      expect(app.path, Paths.reminders);
      await app.pressText('Add a reminder');
      await app.type('Medicine', 'Thyme drops');
      await app.press(named('Back'));
      await app.pressText('Keep editing');
      expect(find.text('Thyme drops'), findsOne);
      await app.press(named('Back'));
      await app.pressText('Leave');
      expect(app.path, Paths.reminders);
    });

    testWidgets('a deleted one comes back with everything that was ticked off', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      int logs() => app.all.all(Col.doses).where((d) => d.reminderId == 'rem_sugar').length;
      final before = logs();
      expect(before, greaterThan(20));
      await app.pressText('Metformin 500');
      await app.pressText('Delete reminder');
      expect(app.path, Paths.reminders);
      expect(find.text('Metformin 500'), findsNothing);
      expect(find.text('Reminder for Metformin 500 deleted'), findsOne);
      await app.pressText('Undo');
      expect(find.text('Metformin 500'), findsOne);
      await app.rest(6500);
      expect(logs(), before);

      await app.pressText('Metformin 500');
      await app.pressText('Delete reminder');
      await app.go(Paths.customerCare);
      await app.rest(6000);
      expect(app.all.find(Col.reminders, 'rem_sugar'), isNull);
      expect(logs(), 0);
    });

    testWidgets('it is gone for good when the app is put away', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      await app.pressText('Metformin 500');
      await app.pressText('Delete reminder');
      expect(app.all.find(Col.reminders, 'rem_sugar'), isNotNull);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(app.all.find(Col.reminders, 'rem_sugar'), isNull);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await app.rest(6000);
    });

    testWidgets('a deletion that is refused brings it back, with the reason', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      await app.pressText('Metformin 500');
      await app.pressText('Delete reminder');
      app.all.remove(Col.reminders, 'rem_sugar');
      await app.rest(6000);
      expect(find.text('That is no longer available.'), findsOne);
      expect(find.text('Metformin 500'), findsOne);
      await app.rest(6000);
    });

    testWidgets('one that was deleted elsewhere says so', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      await app.pressText('Metformin 500');
      app.as(_ananya, 'deleteReminder', {'id': 'rem_sugar'});
      await app.rest();
      expect(find.text('This reminder is not here any more'), findsOne);
      await app.pressText('See your reminders');
      expect(app.path, Paths.reminders);
    });
  });

  group('prescriptions', () {
    const lakshmi = Paths.customerPrescriptions + '/rx_ananya';

    Prescription rx(TestApp app, [String id = 'rx_ananya']) => app.all.get(Col.prescriptions, id);
    Iterable<Prescription> hers(Db db) => _hers(db, Col.prescriptions);
    Prescription waiting(TestApp app) =>
        hers(app.all).firstWhere((rx) => rx.status == RxStatus.pending);
    Prescription newest(TestApp app) =>
        hers(app.all).reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

    /// The pharmacist's answer to [id].
    void review(TestApp app, String id, {bool approve = true, Map<String, int> packs = const {}}) =>
        app.as('usr_ravi', 'reviewPrescription', {
          'id': id,
          'approve': approve,
          'note': approve ? '' : 'The photo is blurred.',
          'validDays': 90,
          'suggested': [
            for (final MapEntry(key: id, value: qty) in packs.entries)
              {'productId': id, 'qty': qty},
          ],
        });

    Future<void> addSample(TestApp app, int n) async {
      await app.press(find.text(app.page('Add a page') ? 'Add a page' : 'Add a photo'));
      await app.press(find.bySemanticsLabel('Sample prescription $n'));
    }

    testWidgets('each shows how it stands', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      for (final (name, state) in [
        ('Karthik Rao', 'Being checked'),
        ('Vihaan Rao', 'Not accepted'),
        ('Lakshmi Rao', 'Approved'),
      ]) {
        await app.reach(find.text(name));
        expect(find.text(state), findsOne, reason: name);
      }
      await app.pressText('Lakshmi Rao');
      expect(app.path, lakshmi);
      expect(find.text('Valid until 5 Aug, 48 more days.'), findsOne);
      expect(find.text('Checked. A month of each is in your basket.'), findsOne);
      expect(find.text('For my mother. Same tablets every month.'), findsOne);
    });

    testWidgets('one is sent with its pages in order', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      await app.pressText('Add a prescription');
      expect(find.text('Send to the pharmacist'), findsNothing);
      await addSample(app, 1);
      await addSample(app, 1);
      expect(find.text('This page is there already.'), findsOne);
      await app.rest(4000);
      await addSample(app, 2);
      await addSample(app, 3);
      expect(named('Page 3 of 3'), findsOne);
      await app.press(named('Remove page 3'));
      expect(named('Page 2 of 2'), findsOne);

      // Hold the first page and carry it behind the second.
      final finger = await tester.startGesture(tester.getCenter(named('Page 1 of 2')));
      await app.rest(700);
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(35, 0));
        await app.rest(100);
      }
      await finger.up();
      await app.rest();

      await app.press(named('Lakshmi Rao'));
      await app.press(named('Dr. S. Hegde'));
      await app.type('Note to the pharmacist', 'Only the first one');
      await app.pressText('Send to the pharmacist');
      await app.rest();
      final sent = newest(app);
      expect(sent.photos, ['sample:2', 'sample:1']);
      expect(
        (sent.patientName, sent.doctorName, sent.note, sent.status),
        ('Lakshmi Rao', 'Dr. S. Hegde', 'Only the first one', RxStatus.pending),
      );
      expect(app.path, Paths.customerPrescription(sent.id));
      expect(find.text('Sent. We tell you as soon as it is checked.'), findsOne);
      await app.rest(4000);
      app.router.pop();
      await app.rest();
      expect(app.path, Paths.customerPrescriptions, reason: 'The form is not under it.');
    });

    testWidgets('another page gets the new one back', (tester) async {
      final app = await customer(tester);
      String? got;
      app.router.push<String>(Paths.newPrescription).then((id) => got = id).ignore();
      await app.rest();
      await addSample(app, 3);
      await app.pressText('Send to the pharmacist');
      await app.rest();
      expect(got, newest(app).id);
      expect(app.path, Paths.customerCare);
      await app.rest(4000);
    });

    testWidgets('without motion it is sent all the same', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions, lessMotion: true);
      final before = hers(app.all).length;
      await app.pressText('Add a prescription');
      await addSample(app, 1);
      await app.pressText('Send to the pharmacist');
      expect(hers(app.all), hasLength(before + 1));
      expect(app.path, Paths.customerPrescription(newest(app).id));
      await app.rest(4000);
    });

    testWidgets('five pages are the most', (tester) async {
      final real = Photos.picker;
      addTearDown(() => Photos.picker = real);
      Photos.picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
      final app = await customer(tester, path: Paths.newPrescription);
      for (var i = 1; i <= 5; i++) {
        await app.press(find.text(i == 1 ? 'Add a photo' : 'Add a page'));
        await tester.tap(find.text('Gallery'));
        await develop(tester);
        await app.rest();
        await tester.drag(find.byType(ReorderableListView), const Offset(-900, 0));
        await app.rest(500);
      }
      expect(named('Page 5 of 5'), findsOne);
      expect(find.text('Add a page'), findsNothing);
      await app.pressText('Send to the pharmacist');
      await app.rest(1500);
      expect(newest(app).photos, hasLength(5));
      await app.rest(4000);
    });

    testWidgets('a refused one keeps its pages', (tester) async {
      final app = await customer(
        tester,
        path: Paths.newPrescription,
        prepare: (db) {
          final one = hers(db).firstWhere((rx) => rx.status == RxStatus.pending);
          for (var i = 1; i < 10; i++) {
            db.put(Col.prescriptions, one.copyWith(id: 'rx_$i'));
          }
        },
      );
      await addSample(app, 1);
      await app.pressText('Send to the pharmacist');
      expect(
        find.text('We are still checking 10 of yours. Please wait for those first.'),
        findsOne,
      );
      expect(named('Photo of the prescription'), findsOne);
      expect(hers(app.all).where((rx) => rx.status == RxStatus.pending), hasLength(10));
      await app.rest(6000);
    });

    testWidgets('leaving asks only when there is something to lose', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      await app.pressText('Add a prescription');
      await app.press(named('Back'));
      expect(app.path, Paths.customerPrescriptions);
      await app.pressText('Add a prescription');
      await addSample(app, 1);
      await app.press(named('Back'));
      expect(find.text('Leave without saving?'), findsOne);
      await app.pressText('Leave');
      expect(app.path, Paths.customerPrescriptions);
    });

    testWidgets('the answer arrives while somebody looks', (tester) async {
      final app = await customer(tester);
      final id = waiting(app).id;
      app.router.push<void>(Paths.customerPrescription(id)).ignore();
      await app.rest();
      expect(find.text('Being checked'), findsOne);
      expect(find.byType(CapsuleButton).hitTestable(), findsNothing, reason: 'Nothing to do yet.');

      review(app, id, packs: {'azithromycin-500': 1, 'cetirizine-10': 2});
      await app.rest(1600);
      expect(find.text('Being checked'), findsNothing);
      expect(find.text('Approved'), findsOne);
      await app.reach(find.text('Your medicines'));
      await app.pressText('Add all to basket');
      expect(app.basket, {'azithromycin-500': 1, 'cetirizine-10': 2});
      expect(app.container.read(cartProvider).prescriptionId, id);
      await app.rest(4000);
      await app.pressText('Go to your basket');
      expect(app.path, Paths.cart);
    });

    testWidgets('a suggestion can be changed once it is in the basket', (tester) async {
      final app = await customer(tester, path: lakshmi);
      await app.reach(find.text('Atorvastatin 10'));
      expect(spoken('One more Atorvastatin 10'), findsNothing);
      await app.pressText('Add all to basket');
      await app.press(spoken('One more Atorvastatin 10'));
      expect(app.basket['atorvastatin-10'], 3);
      await app.press(spoken('One less Atorvastatin 10'));
      await app.press(spoken('One less Atorvastatin 10'));
      expect(app.basket['atorvastatin-10'], 1);
      expect(find.text('Add all to basket'), findsOne, reason: 'One of them is not all there.');
      await app.rest(4000);
    });

    testWidgets('one that is not accepted says why and is sent again', (tester) async {
      final app = await customer(tester);
      final id = waiting(app).id;
      app.router.push<void>(Paths.customerPrescription(id)).ignore();
      await app.rest();
      review(app, id, approve: false);
      await app.rest(1600);
      expect(find.text('Not accepted'), findsOne);
      expect(find.text('The photo is blurred.'), findsOne);
      expect(find.text('Ravi Shenoy, pharmacist'), findsOne);
      await app.pressText('Send a new photo');
      expect(app.path, Paths.newPrescription);
      expect(find.text('Dr. Anita Paul'), findsOne);
      await app.reach(named('Karthik Rao'));
      expect(tester.widget<Pressable>(named('Karthik Rao')).selected, isTrue);
    });

    testWidgets('one that is over can no longer be ordered from', (tester) async {
      final app = await customer(
        tester,
        path: lakshmi,
        prepare: (db) => db.put(
          Col.prescriptions,
          db.get(Col.prescriptions, 'rx_ananya').copyWith(validUntil: () => _at(9, 0, 17)),
        ),
      );
      expect(find.text('Expired'), findsOne);
      expect(find.text('Add all to basket'), findsNothing);
      await app.pressText('Add a new prescription');
      expect(app.path, Paths.newPrescription);
      expect(find.text('Dr. S. Hegde'), findsOne);
    });

    testWidgets('its last day counts in full', (tester) async {
      await customer(
        tester,
        path: lakshmi,
        prepare: (db) => db.put(
          Col.prescriptions,
          db.get(Col.prescriptions, 'rx_ananya').copyWith(validUntil: () => _at(9)),
        ),
      );
      expect(find.text('Today is the last day to order from it.'), findsOne);
      expect(find.text('Add all to basket'), findsOne);
    });

    testWidgets('without a suggestion the person looks for the medicines', (tester) async {
      final app = await customer(
        tester,
        path: lakshmi,
        prepare: (db) => db.put(
          Col.prescriptions,
          db.get(Col.prescriptions, 'rx_ananya').copyWith(suggested: const []),
        ),
      );
      await app.pressText('Find the medicines');
      expect(app.path, Paths.search);
      expect(app.container.read(cartProvider).prescriptionId, 'rx_ananya');
    });

    testWidgets('a photo opens large', (tester) async {
      final app = await customer(tester, path: lakshmi);
      await app.press(named('Photo of the prescription'));
      expect(app.path, lakshmi);
      expect(find.text('Lakshmi Rao').hitTestable(), findsNothing);
      await app.press(named('Close'));
      expect(find.text('Lakshmi Rao').hitTestable(), findsOne);
    });

    testWidgets('reminders are set one after another', (tester) async {
      final app = await customer(
        tester,
        path: lakshmi,
        prepare: _without(const [Col.reminders, Col.doses]),
      );
      await app.pressText('Set reminders for these');
      expect(find.text('1 of 3'), findsOne);
      expect(find.text('Metformin 500'), findsOne);
      expect(tester.widget<Pressable>(named('Lakshmi Rao')).selected, isTrue);
      await app.pressText('Save reminder');
      expect(find.text('2 of 3'), findsOne);
      expect(find.text('Telmisartan 40'), findsOne);
      await app.pressText('Skip this one');
      expect(find.text('3 of 3'), findsOne);
      await app.pressText('Save reminder');
      expect(app.path, lakshmi);
      expect(find.text('2 reminders set'), findsOne);
      expect([
        for (final r in _hers(app.all, Col.reminders)) (r.productId, r.patientId),
      ], unorderedEquals([('metformin-500', 'pat_lakshmi'), ('atorvastatin-10', 'pat_lakshmi')]));
      await app.rest(4000);
    });

    testWidgets('closing one of them ends the row', (tester) async {
      final app = await customer(
        tester,
        path: lakshmi,
        prepare: _without(const [Col.reminders, Col.doses]),
      );
      await app.pressText('Set reminders for these');
      await app.press(named('Back'));
      if (find.text('Leave').evaluate().isNotEmpty) await app.pressText('Leave');
      expect(app.path, lakshmi);
      expect(_hers(app.all, Col.reminders), isEmpty);
    });

    testWidgets('only what has no reminder yet is asked about', (tester) async {
      final app = await customer(tester, path: lakshmi);
      await app.pressText('Set reminders for these');
      expect(find.text('Atorvastatin 10'), findsOne);
      expect(find.textContaining(' of '), findsNothing, reason: 'It is the only one.');
      await app.pressText('Save reminder');
      await app.rest(4000);
      await app.pressText('Set reminders for these');
      expect(find.text('All of these have a reminder already.'), findsOne);
      await app.rest(4000);
    });

    testWidgets('a deleted one can be brought back for a moment', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      await app.pressText('Vihaan Rao');
      await app.pressText('Delete prescription');
      expect(app.path, Paths.customerPrescriptions);
      expect(find.text('Vihaan Rao'), findsNothing);
      await app.pressText('Undo');
      expect(find.text('Vihaan Rao'), findsOne);
      await app.rest(6500);
      final id = hers(app.all).singleWhere((rx) => rx.patientName == 'Vihaan Rao').id;

      await app.pressText('Vihaan Rao');
      await app.pressText('Delete prescription');
      await app.rest(6500);
      expect(app.all.find(Col.prescriptions, id), isNull);
    });

    testWidgets('one that something was ordered on stays', (tester) async {
      final app = await customer(tester, path: lakshmi);
      void order() {
        final now = app.container.read(clockProvider)();
        app.as(
          _ananya,
          'placeOrder',
          OrderDraft(
            items: const [CartItem(productId: 'metformin-500', qty: 1)],
            addressId: 'adr_home',
            slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
            payMethod: PayMethod.cash,
            prescriptionId: 'rx_ananya',
          ).toJson(),
        );
      }

      // Ordered on another phone, just after it was deleted here.
      await app.pressText('Delete prescription');
      order();
      await app.rest(6500);
      expect(find.text('An open order uses this prescription.'), findsOne);
      expect(rx(app).patientName, 'Lakshmi Rao');
      await app.rest(6000);

      await app.go(lakshmi);
      await app.reach(find.textContaining('The pharmacy keeps this prescription, because P-'));
      expect(find.text('Delete prescription'), findsNothing);
    });

    testWidgets('one that was deleted elsewhere says so', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      await app.pressText('Vihaan Rao');
      final id = hers(app.all).singleWhere((rx) => rx.patientName == 'Vihaan Rao').id;
      app.as(_ananya, 'deletePrescription', {'id': id});
      await app.rest();
      expect(find.text('This prescription is not here any more'), findsOne);
      await app.pressText('See your prescriptions');
      expect(app.path, Paths.customerPrescriptions);
    });

    testWidgets('the first one is asked for', (tester) async {
      final app = await customer(
        tester,
        path: Paths.customerPrescriptions,
        prepare: _without(const [Col.prescriptions]),
      );
      expect(find.text('No prescriptions yet'), findsOne);
      expect(find.byType(CapsuleButton), findsOne);
      await app.pressText('Add a prescription');
      expect(app.path, Paths.newPrescription);
    });
  });
}
