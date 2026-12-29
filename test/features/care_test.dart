import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/care/widgets/care_row.dart';
import 'package:pharmacy/features/care/widgets/care_sections.dart';
import 'package:pharmacy/features/care/widgets/day_words.dart';
import 'package:pharmacy/features/care/widgets/dose_row.dart';
import 'package:pharmacy/features/care/widgets/history.dart';
import 'package:pharmacy/features/care/widgets/live_capsule.dart';
import 'package:pharmacy/features/care/widgets/pack_row.dart';
import 'package:pharmacy/features/care/widgets/row_button.dart';
import 'package:pharmacy/features/care/widgets/rx_look.dart';
import 'package:pharmacy/features/care/widgets/rx_story.dart';
import 'package:pharmacy/features/care/widgets/share_list.dart';
import 'package:pharmacy/features/common/dose_capsule.dart';
import 'package:pharmacy/features/common/doses.dart';
import 'package:pharmacy/features/common/on_paper.dart';
import 'package:pharmacy/features/common/one_line.dart';
import 'package:pharmacy/features/common/order_choice.dart';
import 'package:pharmacy/features/common/rx_stamp.dart';
import 'package:pharmacy/features/common/tube_steps.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../kit/services_test.dart' show FakePicker, develop, phoneJpeg;
import '../support/app_harness.dart';

const _ananya = 'usr_ananya';

/// A moment in June 2026. The 18th, a Thursday, is today.
DateTime _at(int hour, [int minute = 0, int day = 18]) => DateTime(2026, 6, day, hour, minute);

/// An order in a list of them.
Finder orderRow(Order order) =>
    find.byWidgetPredicate((w) => w is OrderRow && w.order.id == order.id, description: 'its row');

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

/// [words] on the page, whichever of them are held together where the line breaks.
Finder says(String words) => find.byWidgetPredicate(
  (w) => w is Text && w.data?.replaceAll('\u00a0', ' ') == words,
  description: 'the words "$words"',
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

/// Packs of the medicine that is running low came yesterday.
void _delivered(Db db) {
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

/// The demo pharmacy at the end of a connection that can fail.
final class _Line implements Backend {
  _Line(this._inner);

  final LocalBackend _inner;

  /// Commands that do not get through, once for each time they are in here.
  final lost = <String>[];

  /// Every command that was sent, also those that did not get through.
  final sent = <String>[];

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    sent.add(method);
    if (lost.remove(method)) throw const AppFault.offline();
    return _inner.call(method, args);
  }

  @override
  bool get isDemo => _inner.isDemo;
  @override
  Db get db => _inner.db;
  @override
  Stream<Set<Col<Entity>>> get changes => _inner.changes;
  @override
  ValueListenable<Session?> get session => _inner.session;
  @override
  ValueListenable<Link> get link => _inner.link;
  @override
  Future<void> open() => _inner.open();
  @override
  Future<Session> signIn(String login, String password) => _inner.signIn(login, password);
  @override
  Future<Session> signUp(SignUp form) => _inner.signUp(form);
  @override
  Future<void> signOut() => _inner.signOut();
  @override
  Future<String> privacyUrl() => _inner.privacyUrl();
  @override
  Future<String> putPhoto(Uint8List bytes) => _inner.putPhoto(bytes);
  @override
  Future<Uint8List?> photo(String id) => _inner.photo(id);
  @override
  void setActive(bool active) => _inner.setActive(active);
  @override
  Future<void> dispose() => _inner.dispose();
}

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

  /// Presses the bin at the top of the page of [what], and says that it is meant.
  Future<void> throwAway(String what) async {
    await press(named('Delete $what'));
    expect(find.text('Delete $what?'), findsOne);
    await pressText('Delete');
  }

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

  /// The pharmacist's answer to the prescription with this [id].
  void review(String id, {bool approve = true, Map<String, int> packs = const {}}) =>
      as('usr_ravi', 'reviewPrescription', {
        'id': id,
        'approve': approve,
        'note': approve ? '' : 'The photo is blurred.',
        'validDays': 90,
        'suggested': [
          for (final MapEntry(key: id, value: qty) in packs.entries) {'productId': id, 'qty': qty},
        ],
      });

  /// Orders something on the prescription with this [id], as if from another phone.
  Order orderOn(String id, [Map<String, int> packs = const {'metformin-500': 1}]) {
    final now = container.read(clockProvider)();
    final made = as(
      _ananya,
      'placeOrder',
      OrderDraft(
        items: [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value)],
        addressId: 'adr_home',
        slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
        payMethod: PayMethod.cash,
        prescriptionId: id,
      ).toJson(),
    );
    return Order.fromJson(asJson(made));
  }

  /// What the ring counts: taken, skipped and all of them.
  (int, int, int) get ring {
    final ring = tester.widget<DoseRing>(find.byType(DoseRing));
    return (ring.taken, ring.skipped, ring.total);
  }

  /// The row of a dose, by its medicine and when it is due.
  Finder row(String medicine, DateTime due) => find.byWidgetPredicate(
    (w) => w is DoseRow && w.dose.reminder.medicine == medicine && w.dose.dueAt == due,
  );

  /// How many lines each of the texts in [what] takes, by its words.
  Map<String, int> linesIn(Finder what) => {
    for (final text in tester.renderObjectList<RenderParagraph>(
      find.descendant(of: what, matching: find.byType(RichText)),
    ))
      text.text.toPlainText(): {
        for (final box in text.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.text.toPlainText().length),
          boxHeightStyle: BoxHeightStyle.max,
        ))
          box.top.round(),
      }.length,
  };

  /// Words on this [page] that go on in the next line, "Morni" above "ng".
  Set<String> brokenWords(Finder page) => {
    for (final text in tester.renderObjectList<RenderParagraph>(
      find.descendant(of: page, matching: find.byType(RichText)),
    ))
      for (final word in RegExp(r'[^\s/-]+').allMatches(text.text.toPlainText()))
        if ({
              for (final box in text.getBoxesForSelection(
                TextSelection(baseOffset: word.start, extentOffset: word.end),
                boxHeightStyle: BoxHeightStyle.max,
              ))
                box.top.round(),
            }.length >
            1)
          word[0]!,
  };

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
    final sugar = named('Take Metformin 500'), pressure = named('Take Telmisartan 40');

    testWidgets('one tap takes what is due, and one takes it back', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      expect(app.ring, (2, 0, 4));
      expect(find.text('in 5 min'), findsOne);
      expect(pressure, findsOne);

      await app.press(sugar);
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
      expect(app.reminder('rem_sugar').stockLeft, 3);
      expect(app.ring, (3, 0, 4));
      expect(says('Taken at 8:25 pm'), findsOne);
      expect(sugar, findsNothing);
      expect(pressure, findsOne);

      await app.press(named('Undo, Metformin 500'));
      expect(app.log('rem_sugar', _at(20, 30)), isNull);
      expect(app.reminder('rem_sugar').stockLeft, 4);
      expect(app.ring, (2, 0, 4));
      expect(sugar, findsOne);
    });

    testWidgets('the ring counts a dose when its grains arrive', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.reach(sugar);
      await tester.tap(sugar);
      await tester.pump(const Duration(milliseconds: 60));
      expect(app.log('rem_sugar', _at(20, 30)), isNotNull);
      expect(app.ring, (2, 0, 4), reason: 'They are still in the air.');
      await app.rest();
      expect(app.ring, (3, 0, 4));
    });

    testWidgets('a tap on the row unfolds its choices, and an answer folds them away', (
      tester,
    ) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      final row = app.row('Metformin 500', _at(20, 30));
      final take = find.descendant(of: row, matching: find.text('Take now'));
      await app.reach(row);
      final shut = tester.getSize(row).height;
      expect(take, findsNothing);

      /// How high the row is shortly after a tap, and once everything is still.
      Future<(double, double)> after(Finder button) async {
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final soon = tester.getSize(row).height;
        await app.rest();
        return (soon, tester.getSize(row).height);
      }

      final (unfolding, open) = await after(row);
      expect(take, findsOne);
      expect(open, greaterThan(shut + 40));
      expect(unfolding, inExclusiveRange(shut + 4, open - 4));
      final (folding, again) = await after(take);
      expect(folding, inExclusiveRange(shut + 4, open - 4));
      expect(again, shut);
    });

    testWidgets('the app may close while the grains fly', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.reach(sugar);
      await tester.tap(sugar);
      await app.rest(300);
      await tester.pumpWidget(const SizedBox());
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
    });

    testWidgets('without motion it counts at once', (tester) async {
      final app = await customer(
        tester,
        now: evening,
        lessMotion: true,
        prepare: _onlyTaken(morning),
      );
      await app.reach(sugar);
      await tester.tap(sugar);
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
      await app.press(pressure);
      await app.rest(2000);
      expect(app.ring, (4, 0, 4));
      expect(find.text('All done'), findsOne);
      expect(says('Next: tomorrow, 6:30 am'), findsOne);
    });

    testWidgets('a tap on the capsule takes a dose that is due', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.tapCapsule(app.row('Metformin 500', _at(20, 30)));
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
    });

    testWidgets('hours before its time it asks first', (tester) async {
      final app = await customer(tester, prepare: _onlyTaken(morning));
      final row = app.row('Metformin 500', _at(20, 30));
      for (final tap in [() => app.tapCapsule(row), () => app.press(sugar)]) {
        await tap();
        expect(app.log('rem_sugar', _at(20, 30)), isNull);
        expect(find.text('Take early'), findsOne);

        // Another tap means it was only a look.
        await tap();
        expect(find.text('Take early'), findsNothing);
      }

      await app.tapCapsule(row);
      await app.pressText('Take early');
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
      expect(says('Taken at 11:20 am'), findsOne);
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
      expect(find.text('Let go to take it'), findsNothing);
      await finger.up();
      await app.rest();
      expect(app.log('rem_sugar', _at(20, 30)), isNull);

      finger = await tester.startGesture(words);
      await finger.moveBy(const Offset(20, 0));
      await finger.moveBy(const Offset(70, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Let go to take it'), findsOne);

      // Pushing the halves together again calls it off.
      await finger.moveBy(const Offset(-60, 0));
      await app.rest(300);
      expect(find.text('Let go to take it'), findsNothing);
      await finger.moveBy(const Offset(60, 0));
      await finger.up();
      await app.rest();
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
    });

    testWidgets('one that is skipped counts as skipped, until it is undone', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.press(app.row('Metformin 500', _at(20, 30)));
      await app.pressText('Skip');
      expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.skipped);
      expect(app.reminder('rem_sugar').stockLeft, 4);
      expect(app.ring, (2, 1, 4));
      expect(find.text('Skipped'), findsOne);
      await app.press(named('Undo, Metformin 500'));
      expect(app.log('rem_sugar', _at(20, 30)), isNull);
      expect(app.ring, (2, 0, 4));
    });

    testWidgets('a missed one asks by itself', (tester) async {
      final app = await customer(tester, now: _at(13, 10), prepare: _onlyTaken([_at(6, 30)]));
      final row = app.row('Metformin 500', _at(8, 30));
      Finder there(String words) => find.descendant(of: row, matching: find.text(words));
      expect(
        find.descendant(of: row, matching: find.byType(RowButton)),
        findsNothing,
        reason: 'It has its two buttons.',
      );
      await app.press(there('Taken'));
      expect(app.log('rem_sugar', _at(8, 30))!.state, DoseState.taken);
      expect(there('Taken'), findsOne, reason: 'When it was taken, nobody said.');
      expect(there('Skipped'), findsNothing);
      await app.press(named('Undo, Metformin 500'));
      await app.press(there('Skipped'));
      expect(app.log('rem_sugar', _at(8, 30))!.state, DoseState.skipped);
    });

    testWidgets('several missed ones take one answer', (tester) async {
      final app = await customer(tester, now: _at(13, 10), prepare: _onlyTaken());
      expect(named('Levothyroxine 50 was taken'), findsOne);
      expect(named('Metformin 500 was taken'), findsOne);
      expect(find.text('Taken'), findsNothing, reason: 'One pair of buttons is enough.');
      await app.pressText('All taken');
      await app.rest(600);
      expect(app.log('rem_thyroid', _at(6, 30))!.state, DoseState.taken);
      expect(app.log('rem_sugar', _at(8, 30))!.state, DoseState.taken);
      expect(app.ring, (2, 0, 4));
      expect(find.text('All taken'), findsNothing);
    });

    testWidgets('only one of several can be answered too', (tester) async {
      final app = await customer(tester, now: _at(13, 10), prepare: _onlyTaken());
      final one = app.row('Metformin 500', _at(8, 30));
      final other = app.row('Levothyroxine 50', _at(6, 30));
      Finder there(Finder row, String words) =>
          find.descendant(of: row, matching: find.text(words));
      await app.press(one);
      expect(there(one, 'Taken'), findsOne);
      expect(there(other, 'Taken'), findsNothing);
      await app.press(there(one, 'Skipped'));
      expect(app.log('rem_sugar', _at(8, 30))!.state, DoseState.skipped);
      expect(app.log('rem_thyroid', _at(6, 30)), isNull);
      expect(find.text('All taken'), findsNothing);
      expect(there(other, 'Taken'), findsOne, reason: 'It is alone now.');
    });

    testWidgets('the round button stands out as much as it matters', (tester) async {
      RowTone tone(String label) => tester
          .widget<RowButton>(find.byWidgetPredicate((w) => w is RowButton && w.label == label))
          .tone;
      await customer(tester, now: _at(20, 34), prepare: _onlyTaken());
      expect(tone('Levothyroxine 50 was taken'), RowTone.warn);
      expect(tone('Metformin 500 was taken'), RowTone.warn);
      expect(tone('Take Metformin 500'), RowTone.strong);
      expect(tone('Take Telmisartan 40'), RowTone.soft);
      await customer(tester, now: _at(19), prepare: _onlyTaken(morning));
      expect(tone('Take Metformin 500'), RowTone.quiet);
    });

    testWidgets('a day that has not come cannot be ticked off', (tester) async {
      final app = await customer(tester, prepare: _onlyTaken(morning));
      await app.pressText('19');
      expect(app.ring, (0, 0, 4));
      expect(find.text('4 doses'), findsOne);
      expect(says('From 6:30 am'), findsOne);
      final row = app.row('Levothyroxine 50', _at(6, 30, 19));
      await app.tapCapsule(row);
      await tester.drag(row, const Offset(140, 0));
      await app.rest();
      expect(app.log('rem_thyroid', _at(6, 30, 19)), isNull);
      for (final button in [RowButton, AnswerButtons]) {
        expect(find.descendant(of: row, matching: find.byType(button)), findsNothing);
      }

      await app.pressText('Today');
      expect(app.ring, (2, 0, 4));
    });

    testWidgets('an earlier day can be put right', (tester) async {
      final app = await customer(tester, prepare: _without(const [Col.doses]));
      await app.pressText('16');
      expect(app.ring, (0, 0, 4));
      expect(find.text('4 missed'), findsOne);
      await app.pressText('All taken');
      await app.rest(600);
      expect(app.log('rem_thyroid', _at(6, 30, 16))!.state, DoseState.taken);
      expect(app.ring, (2, 0, 4));
      expect(find.text('2 missed'), findsOne);
      for (final (medicine, due) in [
        ('Levothyroxine 50', _at(6, 30, 16)),
        ('Metformin 500', _at(8, 30, 16)),
      ]) {
        final row = app.row(medicine, due);
        expect(find.descendant(of: row, matching: find.text('Taken')), findsOne);
      }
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
      expect(says('Taken at 6:34 am'), findsOne);
      await app.pressText('Morning');
      expect(row, findsNothing);
    });

    testWidgets('one that is answered here does not fold away under the finger', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      await app.press(sugar);
      expect(app.row('Metformin 500', _at(20, 30)), findsOne);
      expect(find.text('1 taken'), findsNothing);
    });

    testWidgets('a refused answer is taken back, with the reason', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      // Deleted on another phone a moment ago, and this one has not heard of it yet.
      app.all.remove(Col.reminders, 'rem_sugar');
      await app.press(sugar);
      expect(find.text('That is no longer available.'), findsOne);
      expect(app.ring, (2, 0, 4));
      expect(sugar, findsOne);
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
      expect(find.text('Due now'), findsOne);
      expect(find.text('Skipped'), findsNothing);
      await tester.pump(const Duration(minutes: 70));
      await app.rest();
      expect(find.text('Skipped'), findsOne, reason: 'The first one was missed, and asks.');
      await tester.pump(const Duration(hours: 3));
      await app.rest();
      expect(find.text('Today, 19 Jun'), findsOne);
      expect(app.ring, (0, 0, 4));
    });

    group('once its time has come', () {
      final late = _at(20, 34);

      /// Somebody else in the family takes something at the same time.
      void three(Db db) {
        _onlyTaken(morning)(db);
        final one = db.get(Col.reminders, 'rem_sugar');
        db
          ..put(Col.reminders, one.copyWith(id: 'rem_b', medicine: 'Vitamin D3', times: [1230]))
          ..put(Col.reminders, one.copyWith(id: 'rem_c', medicine: 'Zinc 50', times: [1230]));
      }

      testWidgets('there is a button for it beside the ring', (tester) async {
        final app = await customer(tester, now: late, prepare: _onlyTaken(morning));
        final take = find.text('Take now');
        expect(tester.getCenter(take).dy, lessThan(tester.getBottomLeft(find.byType(DoseRing)).dy));

        await tester.tap(take);
        await tester.pump(const Duration(milliseconds: 60));
        expect(app.log('rem_sugar', _at(20, 30))!.state, DoseState.taken);
        expect(app.ring, (2, 0, 4), reason: 'Its grains are still in the air.');
        expect(find.text('Due now'), findsOne, reason: 'The words wait for the ring.');
        await app.rest(2000);
        expect(app.ring, (3, 0, 4));
        expect(find.text('Due now'), findsNothing);
        expect(find.text('in 26 min'), findsOne);
        expect(named('Undo, Metformin 500'), findsOne);
        expect(find.text('Undo'), findsNothing, reason: 'The one in the row is in sight.');
      });

      testWidgets('it takes everything of that time, and one tap takes it all back', (
        tester,
      ) async {
        final app = await customer(tester, now: late, prepare: three);
        await tester.tap(find.text('Take all 3'));
        await app.rest(3000);
        for (final id in ['rem_sugar', 'rem_b', 'rem_c']) {
          expect(app.log(id, _at(20, 30))!.state, DoseState.taken);
        }
        expect(app.ring, (5, 0, 6));
        // The last of the rows is below the screen, and so is its Undo.
        expect(find.text('3 medicines taken'), findsOne);
        await tester.tap(find.text('Undo'));
        await app.rest(2000);
        expect(app.log('rem_b', _at(20, 30)), isNull);
        expect(app.ring, (2, 0, 6));
        expect(find.text('Take all 3'), findsOne);
      });

      testWidgets('a refused one brings its button back', (tester) async {
        final app = await customer(tester, now: late, prepare: _onlyTaken(morning));
        await app.reach(find.byType(DoseRing));
        app.all.remove(Col.reminders, 'rem_sugar');
        await tester.tap(find.text('Take now'));
        await app.rest(3000);
        expect(find.text('That is no longer available.'), findsOne);
        expect(app.ring, (2, 0, 4));
        expect(find.text('Due now'), findsOne);
        expect(find.bySemanticsLabel('Take now').hitTestable(), findsWidgets);
        await app.rest(6000);
      });

      testWidgets('a tap on the ring goes to it and asks', (tester) async {
        final app = await customer(tester, now: late, prepare: _onlyTaken(morning));
        final row = app.row('Metformin 500', _at(20, 30));
        final before = tester.getTopLeft(row).dy;
        await tester.tap(find.byType(DoseRing));
        await app.rest();
        expect(tester.getTopLeft(row).dy, lessThan(before - 100));
        expect(find.descendant(of: row, matching: find.text('Take now')), findsOne);
        expect(find.descendant(of: row, matching: find.text('Skip')), findsOne);
      });

      testWidgets('large letters bring it before the week, and to the top of a small phone', (
        tester,
      ) async {
        Future<List<double>> order(Size size) async {
          await startApp(
            tester,
            role: Role.customer,
            path: Paths.customerCare,
            now: late,
            text: 2,
            size: size,
            prepare: _onlyTaken(morning),
          );
          return [
            for (final what in [
              find.byType(DoseRing),
              find.text('Take now'),
              find.byType(WeekStrip),
            ])
              tester.getCenter(what).dy,
          ];
        }

        final [ring, take, week] = await order(const Size(390, 844));
        expect(ring, lessThan(take));
        expect(take, lessThan(week));
        expect(take, lessThan(844 - 120), reason: 'Above the bar with the areas.');
        final [ringSmall, takeSmall, weekSmall] = await order(const Size(320, 640));
        expect(takeSmall, lessThan(ringSmall));
        expect(ringSmall, lessThan(weekSmall));
        expect(takeSmall, lessThan(640 - 120));
      });
    });

    testWidgets('the tab says how many doses wait for an answer', (tester) async {
      final app = await customer(
        tester,
        path: Paths.customerHome,
        now: _at(20, 34),
        prepare: _onlyTaken([_at(8, 30)]),
      );
      expect(find.bySemanticsLabel('Care, 2 waiting'), findsOne, reason: 'One of them is late.');
      app.as(_ananya, 'logDose', {
        'id': 'rem_thyroid',
        'dueAt': _at(6, 30).millisecondsSinceEpoch,
        'state': 'taken',
      });
      await app.rest();
      expect(find.bySemanticsLabel('Care, 1 waiting'), findsOne);
      await tester.pump(const Duration(minutes: 30));
      await app.rest();
      expect(find.bySemanticsLabel('Care, 2 waiting'), findsOne, reason: 'It is 9 pm now.');
    });

    testWidgets('it can be used by ear', (tester) async {
      final app = await customer(tester, now: evening, prepare: _onlyTaken(morning));
      expect(find.bySemanticsLabel('2 of 4 doses taken'), findsOne);
      final row = app.row('Metformin 500', _at(20, 30));
      await app.reach(row);
      expect(
        find.bySemanticsLabel(
          'Metformin 500, for Lakshmi Rao, 1 tablet, with food, due at 8:30 pm',
        ),
        findsOne,
      );
      expect(find.bySemanticsLabel('Take Metformin 500'), findsOne);
      await app.press(row);
      expect(find.bySemanticsLabel('Skip'), findsOne);
    });
  });

  group('running low', () {
    const pack = 'Metformin 500';

    testWidgets('what runs out goes into the basket from here', (tester) async {
      final app = await customer(tester);
      final row = find.widgetWithText(CareRow, pack);
      await app.press(find.bySemanticsLabel('Add $pack'));
      expect(app.basket, {'metformin-500': 1});
      expect(find.descendant(of: row, matching: find.text('2 days left')), findsOne);
      expect(
        find.descendant(of: row, matching: find.byType(Avatar)),
        findsOne,
        reason: 'Whose.',
      );
      await app.press(find.bySemanticsLabel('One more $pack'));
      expect(app.basket, {'metformin-500': 2});
      expect(find.bySemanticsLabel('Basket, 2 packs'), findsOne);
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
      await app.reach(named('Track order'));
      expect(find.text('On the way'), findsOne);
      expect(find.bySemanticsLabel('Add $pack'), findsNothing, reason: 'Enough is coming.');
      await app.press(named('Track order'));
      expect(app.path, startsWith('/c/order/'));
    });

    testWidgets('what came is counted in with one tap', (tester) async {
      final app = await customer(tester, prepare: _delivered);
      await app.reach(find.text('Add to stock'));
      expect(find.text('30 tablets delivered'), findsOne);
      await app.pressText('Add to stock');
      expect(app.reminder('rem_sugar').stockLeft, 34);
      expect(find.text('Add to stock'), findsNothing);
      expect(find.text('30 tablets added'), findsOne);
      await app.pressText('Undo');
      expect(app.reminder('rem_sugar').stockLeft, 4);
      expect(find.text('Add to stock'), findsOne);
      await app.rest(5000);
    });

    testWidgets('what is below moves up gently when a row is done', (tester) async {
      final app = await customer(tester, prepare: _delivered);
      final below = find.text('Refill plans');
      await app.reach(find.text('Add to stock'));
      final before = tester.getTopLeft(below).dy;
      await tester.tap(find.text('Add to stock'));
      await app.rest(200);
      final halfway = tester.getTopLeft(below).dy;
      await app.rest();
      final after = tester.getTopLeft(below).dy;
      expect(after, lessThan(before - 40));
      expect(halfway, inExclusiveRange(after, before));
      await app.rest(4000);
    });

    testWidgets('what the shop no longer sells can be looked for', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) =>
            db.put(Col.products, db.get(Col.products, 'metformin-500').copyWith(active: false)),
      );
      await app.press(named('Find Metformin 500'));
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
        (named('Add reminder'), Paths.newReminder),
        (find.bySemanticsLabel('Basket, empty'), Paths.cart),
        (find.text('All reminders'), Paths.reminders),
        (app.row('Metformin 500', _at(20, 30)), null),
        (find.text('2 days left'), Paths.reminder('rem_sugar')),
        (find.text("Amma's monthly tablets"), Paths.refill('ref_amma')),
        (find.text('New plan'), Paths.newRefill),
        (find.text(waiting.patientName), Paths.customerPrescription(waiting.id)),
        (find.text('See all'), Paths.customerPrescriptions),
        (find.text('Upload prescription'), Paths.newPrescription),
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
      expect(find.text('No reminders yet'), findsOne);
      expect(find.byType(CapsuleButton), findsOne);
      expect(find.byType(DoseRing), findsNothing);
      await app.pressText('Add reminder');
      expect(app.path, Paths.newReminder);
    });

    testWidgets('invites somebody who has only prescriptions', (tester) async {
      final app = await customer(tester, prepare: _without(const [Col.reminders, Col.doses]));
      expect(find.text('Medicine reminders'), findsOne);
      await app.reach(find.text("Amma's monthly tablets"));
      await app.pressText('Add reminder');
      expect(app.path, Paths.newReminder);
    });

    testWidgets('invites to a first plan and a first prescription', (tester) async {
      final app = await customer(tester, prepare: _without(const [Col.refills, Col.prescriptions]));
      expect(find.text('New plan'), findsNothing, reason: 'The row says it.');
      await app.pressText('New refill plan');
      expect(app.path, Paths.newRefill);
      app.router.pop();
      await app.rest();
      await app.reach(find.text('Upload prescription'));
      expect(find.text('See all'), findsNothing);
    });
  });

  group('refill plans', () {
    /// The past order of a day that a plan can start from.
    Finder orderOf(String day) => find.textContaining(RegExp(r'^\d products?, ' + day + r'$'));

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
      await app.press(orderOf('today'));
      expect(named('Next on Sat, 18 Jul'), findsOne);
      expect(spoken('Then Mon, 17 Aug'), findsOne);
      expect(spoken('Then Wed, 16 Sep'), findsOne);
      expect(spoken('Then Fri, 16 Oct'), findsOne);
      await app.press(named('15 days'));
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
      expect(find.text('Saved. Reminder on Fri, 3 Jul'), findsOne);
      await app.rest(4000);
    });

    testWidgets('the days count from when that order was made', (tester) async {
      final app = await customer(tester, path: Paths.newRefill);
      await app.press(orderOf('14 Jun'));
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
      expect(spoken('36 days'), findsOne);
      await app.pressText('Save');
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
      expect(spoken('10 days').hitTestable(), findsOne, reason: 'It would be 3.');
      for (var i = 0; i < 4; i++) {
        await app.press(named('1 day less'));
      }
      expect(spoken('7 days'), findsOne);
      for (var i = 0; i < 26; i++) {
        await tester.tap(named('7 days more'));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await app.rest();
      expect(spoken('175 days'), findsOne);
    });

    testWidgets('a date chosen by hand stays', (tester) async {
      final app = await customer(tester, path: Paths.newRefill);
      await app.press(orderOf('today'));
      await app.press(named('Next on Sat, 18 Jul'));
      await tester.tap(find.text('25').last);
      await app.rest(300);
      await app.pressText('OK');
      expect(named('Next on Sat, 25 Jul'), findsOne);
      await app.press(named('60 days'));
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
      await app.reach(find.text('Paused'));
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
      await app.pressText('Add to basket');
      expect(app.basket, {'multivitamin-30': 1, 'vitamin-d3-60k': 1});
      await app.rest(4000);
    });

    testWidgets('a deleted one can be brought back for a moment', (tester) async {
      final app = await customer(tester);
      await app.pressText("Amma's monthly tablets");
      await app.throwAway('refill plan');
      expect(app.path, Paths.customerCare);
      expect(find.text("Amma's monthly tablets"), findsNothing);
      await app.pressText('Undo');
      await app.rest(6500);
      expect(plan(app, 'ref_amma').everyDays, 30);
      expect(find.text("Amma's monthly tablets"), findsOne);

      await app.pressText("Amma's monthly tablets");
      await app.throwAway('refill plan');
      await app.rest(6500);
      expect(app.all.find(Col.refills, 'ref_amma'), isNull);
    });

    testWidgets('a deleted one is gone for whoever signs out right away', (tester) async {
      final app = await customer(tester);
      await app.pressText("Amma's monthly tablets");
      await app.throwAway('refill plan');
      await app.go(Paths.customerAccount);
      await app.pressText('Sign out');
      await app.rest(2500);
      expect(app.path, Paths.signIn);
      expect(find.text('Undo'), findsNothing);
      await app.backend.signIn(demoLogins[Role.customer]!, demoPassword);
      expect(app.backend.db.find(Col.refills, 'ref_amma'), isNull);
      await app.rest(6500);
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
      await app.press(orderOf('today'));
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
      await app.press(named('60 days'));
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
      final mother = top(find.text('Lakshmi Rao'));
      expect(top(find.text('You')), lessThan(top(find.text('Levothyroxine 50'))));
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
      expect(find.text('Family member'), findsOne);
    });

    testWidgets('a switch pauses one and starts it again', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      final row = find.widgetWithText(CareRow, 'Metformin 500');
      expect(app.alerts.planned.where((a) => a.title.contains('Metformin')), isNotEmpty);
      await app.press(pause('Metformin 500'));
      expect(app.reminder('rem_sugar').active, isFalse);
      expect(tester.widget<CareRow>(row).quiet, isTrue);
      expect(find.text('2 days left'), findsNothing, reason: 'Nothing is taken from it.');
      expect(app.alerts.planned.where((a) => a.title.contains('Metformin')), isEmpty);
      await app.press(pause('Metformin 500'));
      expect(app.reminder('rem_sugar').active, isTrue);
      expect(tester.widget<CareRow>(row).quiet, isFalse);
      expect(find.text('2 days left'), findsOne);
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
      expect(find.text('Ended 10 Jun'), findsOne);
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
      await app.press(find.descendant(of: row, matching: find.text('Skipped')));
      expect(app.log('rem_pressure', _at(21, 0, 16))!.state, DoseState.skipped);
      await app.press(find.descendant(of: row, matching: named('Undo, Telmisartan 40')));
      await app.press(find.descendant(of: row, matching: named('Telmisartan 40 was taken')));
      expect(app.log('rem_pressure', _at(21, 0, 16))!.state, DoseState.taken);

      // The same day again closes it.
      await app.press(find.descendant(of: grid, matching: find.text('16')));
      expect(find.text('Tue, 16 Jun'), findsNothing);
    });

    testWidgets('the last 30 days are counted', (tester) async {
      final app = await customer(
        tester,
        path: Paths.reminders,
        now: _at(13),
        prepare: (db) {
          _without([Col.reminders, Col.doses])(db);
          final began = _at(0, 0, 9);
          final r = Reminder(
            id: 'rem_new',
            userId: _ananya,
            medicine: 'Zinc 50',
            times: const [8 * 60, 20 * 60],
            dose: '1 tablet',
            form: DosageForm.tablet,
            meal: MealTiming.any,
            startsOn: began,
            createdAt: began,
          );
          db.put(Col.reminders, r);
          // In the mornings from the 9th to the 14th, and on the 15th only a word about it.
          for (var day = 9; day <= 15; day++) {
            final due = _at(8, 0, day);
            db.put(
              Col.doses,
              DoseLog(
                id: 'dose_${r.id}_${due.millisecondsSinceEpoch}',
                userId: _ananya,
                reminderId: r.id,
                dueAt: due,
                state: day == 15 ? DoseState.skipped : DoseState.taken,
                at: due,
              ),
            );
          }
        },
      );
      // Twice a day for nine days, and this morning. This evening is still to come.
      await app.reach(find.text('Last 30 days'));
      expect(spoken('31%'), findsOne);
      for (final (doses, words) in [('6', 'Taken'), ('1', 'Skipped'), ('12', 'Missed')]) {
        final column = find.ancestor(of: find.text(words), matching: find.byType(Column)).first;
        expect(
          find.descendant(of: column, matching: find.text(doses)),
          findsOne,
          reason: words,
        );
      }
      expect(app.container.read(keptProvider(_at(0))).total, 19);
    });

    testWidgets('a dose missed long ago is only there to look at', (tester) async {
      final app = await customer(
        tester,
        path: Paths.reminders,
        prepare: (db) {
          final row = db.get(Col.reminders, 'rem_pressure').toJson();
          final start = DateTime(2026).millisecondsSinceEpoch;
          db.put(Col.reminders, Reminder.fromJson({...row, 'startsOn': start, 'createdAt': start}));
        },
      );
      final grid = find.byWidgetPredicate((w) => w is HeatGrid);
      await app.reach(find.text('Jun 2026'));
      for (final (month, asks) in [('May 2026', findsOne), ('Feb 2026', findsNothing)]) {
        while (!app.page(month)) {
          await app.press(named('The month before'));
        }
        await app.press(find.descendant(of: grid, matching: find.text('16')));
        await app.press(find.widgetWithText(DoseRow, 'Telmisartan 40').last);
        expect(find.byType(AnswerButtons), asks, reason: month);
      }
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
      await app.press(named('Share list'));
      expect(find.text('Share medicines'), findsOne);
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
      await app.press(named('Share list'));
      await app.pressText('Share all');
      expect(shared.last.text, contains('Medicines for Ananya Rao\n\nLevothyroxine 50'));
      expect(shared.last.text, contains('Note: With water, before tea.'));
      expect(shared.last.text, contains('Medicines for Lakshmi Rao'));

      await app.press(named('Share list'));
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
      await app.press(named('Share list'));
      expect(shared, isEmpty);
      expect(find.text('All reminders are paused'), findsOne);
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
      expect(named('Share list'), findsNothing);
      await app.pressText('Add reminder');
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
      expect(find.text('Enter a medicine'), findsOne);
      expect(_hers(app.all, Col.reminders), hasLength(before));

      await app.type('Medicine', '  Thyme drops ');
      expect(find.text('Type'), findsOne);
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
      expect(find.text('Saved. Next dose tomorrow at 8 am'), findsOne);
      expect(find.text('New reminder'), findsNothing);
      await app.rest(4000);
    });

    testWidgets('choosing from the shop fills in the rest', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'metfor');
      await app.press(find.widgetWithText(CareRow, 'Metformin 500'));
      expect(find.text('Type'), findsNothing, reason: 'The shop knows.');
      expect(find.text('Strip of 15 tablets'), findsOne);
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
      expect(find.text('Bought before'), findsOne);
      expect(find.widgetWithText(CareRow, 'Metformin 500'), findsNothing, reason: 'It has one.');
      await app.press(find.byType(CareRow));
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
      expect(find.text('Bought before'), findsOne);
    });

    testWidgets('another name is another medicine', (tester) async {
      final app = await customer(tester, path: Paths.reminder('rem_sugar'));
      expect(find.text('Type'), findsNothing);
      await app.type('Medicine', 'Glimepiride');
      expect(find.text('Type'), findsOne);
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
      await app.press(named('Add time'));
      await app.pressText('OK');
      expect(named('Evening, 8 pm'), findsOne);
      expect(says('8 am and 8 pm'), findsOne);

      // Moving one onto the other is not a change.
      await app.press(named('Evening, 8 pm'));
      await app.pressText('AM');
      await app.pressText('OK');
      expect(find.text('8 am is already added'), findsOne);
      await app.rest(4000);

      await app.press(named('Remove 8 am'));
      await app.pressText('Save reminder');
      expect(newest(app).times, [20 * 60]);
      expect(find.text('Saved. Next dose at 8 pm'), findsOne);
      await app.rest(4000);
    });

    testWidgets('without motion the times change all the same', (tester) async {
      final app = await customer(tester, path: Paths.newReminder, lessMotion: true);
      for (final time in ['Evening, 8 pm', 'Afternoon, 2 pm', 'Night, 10 pm']) {
        await app.press(named('Add time'));
        await app.pressText('OK');
        expect(named(time), findsOne);
      }
      await app.press(named('Remove 2 pm'));
      expect(says('8 am, 8 pm and 10 pm'), findsOne);
    });

    testWidgets('days, food and how much', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'Thyme drops');
      await app.press(named('Specific days'));
      await app.press(named('Mon'));
      await app.press(named('Thu'));
      await app.press(named('Mon'));
      expect(says('Mon at 8 am'), findsOne, reason: 'One day has to stay.');
      await app.press(named('Before food'));
      await app.press(named('Other').last);
      await tester.enterText(find.byType(EditableText).last, 'Two spoons');
      await app.rest(300);
      await app.pressText('Save');
      expect(find.text('Two spoons, before food'), findsOne);
      await app.pressText('Save reminder');
      final saved = newest(app);
      expect(saved.weekdays, [1]);
      expect((saved.meal, saved.dose), (MealTiming.before, 'Two spoons'));
      expect(find.text('Saved. Next dose on Monday at 8 am'), findsOne);
      await app.rest(4000);
    });

    testWidgets('how long, what is left, a note and the colours', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'Thyme drops');
      await app.pressText('More options');
      expect(find.text('No end date'), findsOne);
      await app.pressText('Start');
      await tester.tap(find.text('22').last);
      await app.rest(300);
      await app.pressText('OK');
      await app.pressText('End');
      await app.pressText('5 days');
      expect(find.text('Fri, 26 Jun'), findsOne);

      await app.pressText('Track stock');
      expect(find.text('10 tablets left, about 10 days'), findsOne);
      await app.type('Left now', '24');
      await app.type('Alert at', '6');
      expect(find.text('24 tablets left, about 24 days'), findsOne);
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

    testWidgets('the form is not painted again while its capsule sways', (tester) async {
      await fresh(tester);
      final painted = <RenderObject>[];
      debugOnProfilePaint = painted.add;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnProfilePaint = null;
      final capsule = tester.renderObject(
        find.descendant(of: find.byType(LiveCapsule), matching: find.byType(CustomPaint)),
      );
      expect(painted.where((it) => it == capsule), hasLength(5));
      expect(painted.whereType<RenderParagraph>(), isEmpty);
    });

    testWidgets('numbers that cannot be are not accepted', (tester) async {
      final app = await customer(tester, path: Paths.reminder('rem_sugar'));
      await app.type('Left now', '');
      await app.pressText('Save reminder');
      expect(find.text('Enter a number'), findsOne);
      await app.type('Left now', '99999');
      await app.pressText('Save reminder');
      expect(find.text('At most 10,000'), findsOne);
      expect(app.reminder('rem_sugar').stockLeft, 4);
      await app.pressText('Track stock');
      await app.pressText('Save reminder');
      expect(app.reminder('rem_sugar').stockLeft, isNull);
      await app.rest(4000);
    });

    testWidgets('a new person can be added on the way', (tester) async {
      final app = await fresh(tester);
      await app.type('Medicine', 'Thyme drops');
      await app.press(named('Add person'));
      final add = find.widgetWithText(CapsuleButton, 'Add person');
      await app.press(add);
      expect(find.text('Enter a name'), findsOne);
      await app.type('Full name', 'Sita Rao');
      await app.press(named('Grandmother'));
      await app.press(add);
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
        expect(find.text('Medicine reminders'), findsOne);
        return app;
      }

      const inside = 'Saved. Notifications are off';

      testWidgets('yes', (tester) async {
        final app = await saved(tester, AlertAccess.denied);
        app.alerts.answer = AlertAccess.granted;
        await app.pressText('Turn on reminders');
        expect(find.text('Saved. Next dose tomorrow at 8 am'), findsOne);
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

      const silent = 'Notifications are off';

      testWidgets('the Care page says so when it may not', (tester) async {
        final app = await startApp(tester, role: Role.customer, path: Paths.customerCare);
        expect(find.text(silent), findsNothing);
        // It was switched off in the settings of the phone.
        app.alerts.answer = AlertAccess.denied;
        await app.putAway(const Duration(seconds: 5));
        await app.pressText(silent);
        expect(find.text('Medicine reminders'), findsOne);
        await app.pressText('Not now');
        await app.pressText(silent);
        app.alerts.answer = AlertAccess.granted;
        await app.pressText('Turn on reminders');
        expect(find.text('Medicine reminders'), findsNothing);
        expect(find.text(silent), findsNothing);
      });

      testWidgets('nothing is said while there is nothing to ring for', (tester) async {
        final app = await startApp(
          tester,
          role: Role.customer,
          path: Paths.customerCare,
          prepare: (db) {
            for (final r in _hers(db, Col.reminders).toList()) {
              db.put(Col.reminders, r.copyWith(active: false));
            }
          },
        );
        app.alerts.answer = AlertAccess.denied;
        await app.putAway(const Duration(seconds: 5));
        expect(app.path, Paths.customerCare);
        expect(find.text(silent), findsNothing);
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
        expect(find.text('Medicine reminders'), findsNothing);
        expect(app.reminder('rem_sugar').meal, MealTiming.after);
        await app.rest(4000);
      });
    });

    testWidgets('days that never come are refused, and nothing is lost', (tester) async {
      final app = await fresh(tester);
      final before = _hers(app.all, Col.reminders).length;
      await app.type('Medicine', 'Thyme drops');
      await app.press(named('Specific days'));
      await app.press(named('Mon'));
      await app.press(named('Thu'));
      await app.pressText('More options');
      await app.pressText('End');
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
      await app.pressText('Add reminder');
      await app.press(named('Back'));
      expect(app.path, Paths.reminders);
      await app.pressText('Add reminder');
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
      await app.throwAway('reminder');
      expect(app.path, Paths.reminders);
      expect(find.text('Metformin 500'), findsNothing);
      expect(find.text('Reminder deleted'), findsOne);
      await app.pressText('Undo');
      expect(find.text('Metformin 500'), findsOne);
      await app.rest(6500);
      expect(logs(), before);

      await app.pressText('Metformin 500');
      await app.throwAway('reminder');
      await app.go(Paths.customerCare);
      await app.rest(6000);
      expect(app.all.find(Col.reminders, 'rem_sugar'), isNull);
      expect(logs(), 0);
    });

    testWidgets('the bin asks first', (tester) async {
      final app = await customer(tester, path: Paths.reminder('rem_sugar'));
      await app.press(named('Delete reminder'));
      await app.pressText('Keep');
      expect(app.path, Paths.reminder('rem_sugar'));
      expect(find.text('Undo'), findsNothing);
      await app.rest(6500);
      expect(app.reminder('rem_sugar').medicine, 'Metformin 500');
      await app.go(Paths.newReminder);
      expect(named('Delete reminder'), findsNothing, reason: 'There is nothing to delete yet.');
    });

    testWidgets('it is gone for good when the app is put away', (tester) async {
      final app = await customer(tester, path: Paths.reminders);
      await app.pressText('Metformin 500');
      await app.throwAway('reminder');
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
      await app.throwAway('reminder');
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
      await app.pressText('See reminders');
      expect(app.path, Paths.reminders);
    });
  });

  group('prescriptions', () {
    final lakshmi = Paths.customerPrescription('rx_ananya');

    Prescription rx(TestApp app, [String id = 'rx_ananya']) => app.all.get(Col.prescriptions, id);
    Iterable<Prescription> hers(Db db) => _hers(db, Col.prescriptions);
    Prescription waiting(TestApp app) =>
        hers(app.all).firstWhere((rx) => rx.status == RxStatus.pending);
    Prescription newest(TestApp app) =>
        hers(app.all).reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

    /// Something the steps under the photo say.
    Finder step(String words) =>
        find.descendant(of: find.byType(RxStory), matching: find.textContaining(words));

    /// The last of these steps. Until there is an answer it stands there as what is still to come.
    TubeStep answer(TestApp app) => app.tester.widget<TubeStep>(
      find.descendant(of: find.byType(RxStory), matching: find.byType(TubeStep)).last,
    );

    Future<void> addSample(TestApp app, int n) async {
      await app.pressText(app.page('Add page') ? 'Add page' : 'Use a sample');
      await app.press(find.bySemanticsLabel('Sample prescription $n'));
    }

    testWidgets('each shows how it stands', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      for (final (name, state) in [
        ('Karthik Rao', 'Under review'),
        ('Vihaan Rao', 'Rejected'),
        ('Lakshmi Rao', 'Approved'),
      ]) {
        await app.reach(find.text(name));
        expect(find.text(state), findsOne, reason: name);
      }
      await app.pressText('Lakshmi Rao');
      expect(app.path, lakshmi);
      expect(find.text('Valid until 5 Aug'), findsOne);
      expect(find.text('Checked. A month of each is in your basket.'), findsOne);
      await app.reach(find.text('For my mother. Same tablets every month.'));
    });

    testWidgets('a page can be opened and moved without seeing it', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await customer(tester, path: Paths.newPrescription);
      await addSample(app, 1);
      await addSample(app, 2);
      await app.reach(spoken('Page 1 of 2'));
      SemanticsData said(String label) =>
          tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData();
      final first = said('Page 1 of 2');
      expect(first.hasAction(SemanticsAction.tap), isTrue);
      expect(said('Remove page 1').hasAction(SemanticsAction.tap), isTrue);
      final ways = {
        for (final id in first.customSemanticsActionIds ?? const <int>[])
          CustomSemanticsAction.getAction(id)?.label: id,
      };
      expect(ways.keys, contains('Move to the right'));
      tester.semantics.customAction(
        find.semantics.byLabel('Page 1 of 2'),
        CustomSemanticsAction.getAction(ways['Move to the right']!)!,
      );
      await app.rest();
      await app.pressText('Upload');
      expect(newest(app).photos, ['sample:2', 'sample:1']);
      semantics.dispose();
    });

    testWidgets('one is sent with its pages in order', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      await app.pressText('Upload prescription');
      final upload = find.widgetWithText(CapsuleButton, 'Upload');
      expect(tester.widget<CapsuleButton>(upload).onPressed, isNull, reason: 'It has no page.');
      await addSample(app, 1);
      await addSample(app, 1);
      expect(find.text('This page is already added'), findsOne);
      await app.rest(4000);
      await addSample(app, 2);
      await addSample(app, 3);
      expect(spoken('Page 3 of 3'), findsOne);
      await app.press(named('Remove page 3'));
      expect(spoken('Page 2 of 2'), findsOne);

      // Hold the first page and carry it behind the second.
      await app.reach(spoken('Page 1 of 2'));
      final finger = await tester.startGesture(tester.getCenter(spoken('Page 1 of 2')));
      await app.rest(700);
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(35, 0));
        await app.rest(100);
      }
      await finger.up();
      await app.rest();

      await app.press(named('Lakshmi Rao'));
      await app.press(named('Dr. S. Hegde'));
      await app.type('Note for pharmacist', 'Only the first one');
      await app.pressText('Upload');
      await app.rest();
      final sent = newest(app);
      expect(sent.photos, ['sample:2', 'sample:1']);
      expect(
        (sent.patientName, sent.doctorName, sent.note, sent.status),
        ('Lakshmi Rao', 'Dr. S. Hegde', 'Only the first one', RxStatus.pending),
      );
      expect(app.path, Paths.customerPrescription(sent.id));
      expect(step('Takes a few minutes'), findsOne);
      app.router.pop();
      await app.rest();
      expect(app.path, Paths.customerPrescriptions, reason: 'The form is not under it.');
    });

    testWidgets('the start page leads to the new one as well', (tester) async {
      final app = await customer(tester, path: Paths.customerHome);
      await app.pressText('Upload prescription');
      await addSample(app, 2);
      await app.pressText('Upload');
      await app.rest();
      expect(app.path, Paths.customerPrescription(newest(app).id));
      await app.rest(4000);
    });

    testWidgets('another page gets the new one back', (tester) async {
      final app = await customer(tester);
      String? got;
      app.router
          .push<String>(Paths.newPrescription, extra: const {'then': 'back'})
          .then((id) => got = id)
          .ignore();
      await app.rest();
      await addSample(app, 3);
      await app.pressText('Upload');
      await app.rest();
      expect(got, newest(app).id);
      expect(app.path, Paths.customerCare);
      await app.rest(4000);
    });

    testWidgets('the app may close while the paper folds', (tester) async {
      final app = await customer(tester, path: Paths.newPrescription);
      final before = hers(app.all).length;
      await addSample(app, 1);
      await app.reach(find.text('Upload'));
      await tester.tap(find.text('Upload'));
      await app.rest(500);
      await tester.pumpWidget(const SizedBox());
      expect(hers(app.all), hasLength(before + 1));
    });

    testWidgets('without motion it is sent all the same', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions, lessMotion: true);
      final before = hers(app.all).length;
      await app.pressText('Upload prescription');
      await addSample(app, 1);
      await app.pressText('Upload');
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
        // The first one comes straight from the gallery. For more pages a sheet asks where from.
        if (i > 1) await app.pressText('Add page');
        await app.reach(find.text('Gallery'));
        await tester.tap(find.text('Gallery'));
        await develop(tester);
        await app.rest();
        await tester.drag(find.byType(ReorderableListView), const Offset(-900, 0));
        await app.rest(500);
      }
      expect(spoken('Page 5 of 5'), findsOne);
      expect(find.text('Add page'), findsNothing);
      await app.pressText('Upload');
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
      await app.pressText('Upload');
      expect(find.text('10 of yours are under review. Wait for those first.'), findsOne);
      expect(spoken('Photo of the prescription'), findsOne);
      expect(hers(app.all).where((rx) => rx.status == RxStatus.pending), hasLength(10));
      await app.rest(6000);
    });

    testWidgets('leaving asks only when there is something to lose', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      await app.pressText('Upload prescription');
      await app.press(named('Back'));
      expect(app.path, Paths.customerPrescriptions);
      await app.pressText('Upload prescription');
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
      expect(find.text('Under review'), findsOne);
      expect(answer(app).ahead, isTrue);
      final felt = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
        return null;
      });

      app.review(id, packs: {'azithromycin-500': 1, 'cetirizine-10': 2});
      await app.rest(300);
      expect(find.text('Reviewed'), findsOne);
      expect(answer(app).ahead, isTrue, reason: 'The line is on its way there.');
      expect(find.byType(RxStamp), findsNothing);
      expect(find.text('Medicines'), findsNothing);
      expect(felt, isEmpty);
      await app.rest(1600);
      expect(find.text('Under review'), findsNothing);
      expect((answer(app).title, answer(app).ahead), ('Approved', false));
      expect(step('Valid until'), findsOne);
      expect(find.byType(RxStamp), findsOne);
      expect(felt, hasLength(1), reason: 'Once, when the stamp comes down.');
      final news = _hers(app.all, Col.notices).where((n) => n.kind == NoticeKind.prescription);
      expect(news.map((n) => n.route), contains(Paths.customerPrescription(id)));
      expect(
        find.byWidgetPredicate((w) => w is Text && news.any((n) => n.title == w.data)),
        findsNothing,
        reason: 'The page tells it itself. A message would only cover the stamp.',
      );
      expect(find.text('Add to basket').hitTestable(), findsOne);
      await app.reach(find.text('Medicines'));
      await app.pressText('Add to basket');
      expect(app.basket, {'azithromycin-500': 1, 'cetirizine-10': 2});
      expect(app.container.read(cartProvider).prescriptionId, id);
      await app.rest(4000);
      await app.pressText('Go to basket');
      expect(app.path, Paths.cart);
    });

    testWidgets('without motion the answer is there at once', (tester) async {
      final app = await customer(tester, lessMotion: true);
      final id = waiting(app).id;
      app.router.push<void>(Paths.customerPrescription(id)).ignore();
      await app.rest();
      app.review(id, packs: {'cetirizine-10': 2});
      await tester.pump();
      await tester.pump();
      expect((answer(app).title, answer(app).ahead), ('Approved', false));
      expect(tester.widget<RxStamp>(find.byType(RxStamp)).still, isTrue);
      expect(find.text('Add to basket').hitTestable(), findsOne);
      await app.rest(4000);
    });

    testWidgets('while it is being checked its medicines can be looked for', (tester) async {
      final app = await customer(tester);
      final id = waiting(app).id;
      await app.push(Paths.customerPrescription(id));
      expect(find.byType(RxStamp), findsNothing);
      await app.pressText('Add medicines');
      expect(app.path, Paths.search);
      expect(app.container.read(cartProvider).prescriptionId, id);
    });

    testWidgets('at night it says when somebody looks', (tester) async {
      void hours(Db db) => db.put(
        Col.settings,
        db.get(Col.settings, 'shop').copyWith(opensAt: 8 * 60, closesAt: 20 * 60),
      );
      final app = await customer(tester, now: _at(21), prepare: hours);
      await app.push(Paths.customerPrescription(waiting(app).id));
      expect(says('Starts tomorrow at 8 am'), findsOne);
    });

    testWidgets('the stamp lies beside what is written, on the screen', (tester) async {
      await customer(tester, path: lakshmi);
      final paper = tester.getRect(spoken('Photo of the prescription'));
      final stamp = tester.getRect(find.byType(RxStamp));
      expect(stamp.center.dx, closeTo(paper.left, 3));
      expect(stamp.left, greaterThan(0));
      expect(stamp.width, closeTo(RxStamp.kept, 1));
    });

    testWidgets('a suggestion can be changed once it is in the basket', (tester) async {
      final app = await customer(tester, path: lakshmi);
      await app.reach(find.text('Atorvastatin 10'));
      expect(spoken('One more Atorvastatin 10'), findsNothing);
      await app.pressText('Add to basket');
      await app.press(spoken('One more Atorvastatin 10'));
      expect(app.basket['atorvastatin-10'], 3);
      await app.press(spoken('One less Atorvastatin 10'));
      await app.press(spoken('One less Atorvastatin 10'));
      expect(app.basket['atorvastatin-10'], 1);
      expect(find.text('Add to basket'), findsOne, reason: 'One of them is not all there.');
      await app.rest(4000);
    });

    testWidgets('one that is not accepted says why and is sent again', (tester) async {
      final app = await customer(tester);
      final id = waiting(app).id;
      app.router.push<void>(Paths.customerPrescription(id)).ignore();
      await app.rest();
      app.review(id, approve: false);
      await app.rest(1600);
      expect((answer(app).title, answer(app).ahead), ('Rejected', false));
      expect(tester.widget<RxStamp>(find.byType(RxStamp)).approved, isFalse);
      expect(find.text('The photo is blurred.'), findsOne);
      expect(find.text('Ravi Shenoy, pharmacist'), findsOne);
      await app.pressText('Upload new photo');
      expect(app.path, Paths.newPrescription);
      expect(find.text('Dr. Anita Paul'), findsOne);
      await app.reach(named('Karthik Rao'));
      expect(tester.widget<Pressable>(named('Karthik Rao')).selected, isTrue);
    });

    testWidgets('an order that got stuck on it goes on with the new photo', (tester) async {
      final app = await customer(tester);
      final id = waiting(app).id, order = app.orderOn(id);
      app.router.push<void>(Paths.customerPrescription(id)).ignore();
      await app.rest();
      expect(step('Then we pack ${order.number}'), findsOne);
      await app.reach(find.text('The pharmacy has to keep this prescription'));
      app.review(id, approve: false);
      await app.rest(1600);
      await app.reach(find.text('${order.number} needs a new photo'));
      expect(named('Delete prescription'), findsNothing);
      expect(
        find.text('The pharmacy has to keep this prescription'),
        findsNothing,
        reason: 'Only until there is a new photo.',
      );

      await app.pressText('Upload new photo');
      await addSample(app, 1);
      await app.pressText('Upload');
      await app.rest();
      final sent = newest(app);
      expect(sent.patientName, 'Karthik Rao');
      expect(app.all.get(Col.orders, order.id).prescriptionId, sent.id);
      expect(step('Then we pack ${order.number}'), findsOne);
      expect(app.path, Paths.customerPrescription(sent.id));

      app.router.pop();
      await app.rest();
      expect(step('Upload a new photo'), findsOne);
      expect(named('Delete prescription'), findsOne);
    });

    testWidgets('says of every medicine whether it is there', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) => db.put(
          Col.prescriptions,
          db
              .get(Col.prescriptions, 'rx_ananya')
              .copyWith(
                suggested: const [CartItem(productId: 'telmisartan-40', qty: 2)],
                covers: ['telmisartan-40', 'metformin-500'],
                lacks: ['azithromycin-500'],
              ),
        ),
      );
      final order = app.orderOn('rx_ananya', {'metformin-500': 3, 'cetirizine-10': 1});
      await app.push(lakshmi);
      PackRow row(String name) => tester.widget<PackRow>(find.widgetWithText(PackRow, name));
      Finder under(String name, String words) =>
          find.descendant(of: find.widgetWithText(CareRow, name), matching: find.text(words));
      await app.reach(find.text('Azithromycin 500'));
      expect(row('Telmisartan 40').directions, '1 in the morning, for 30 days');
      expect(row('Telmisartan 40').pack, '2 x strip of 15 tablets');
      expect(row('Metformin 500').pack, '3 x strip of 15 tablets', reason: 'As many as last time.');
      expect(under('Cetirizine 10', 'Under review for ${order.number}'), findsOne);
      expect(under('Azithromycin 500', 'Not on this prescription'), findsOne);

      await app.pressText('Add to basket');
      expect(app.basket, {'telmisartan-40': 2, 'metformin-500': 3});
      await app.rest(4000);
      await app.press(orderRow(order));
      expect(app.path, Paths.customerOrder(order.id));
    });

    testWidgets('one for a single order is used up after it', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) {
          for (final o
              in db.all(Col.orders).where((o) => o.prescriptionId == 'rx_ananya').toList()) {
            db.put(Col.orders, o.copyWith(prescriptionId: () => null));
          }
          db.put(
            Col.prescriptions,
            db.get(Col.prescriptions, 'rx_ananya').copyWith(onceOnly: true, directions: const {}),
          );
        },
      );
      await app.push(lakshmi);
      expect(step('For one order, until 5 Aug'), findsOne);
      final order = app.orderOn('rx_ananya');
      await app.rest();
      expect(answer(app).title, 'Used');
      expect(step('It was for one order'), findsOne);
      expect(find.text('Add to basket'), findsNothing);
      expect(find.byType(RxStamp), findsNothing);
      await app.reach(orderRow(order));
      await app.pressText('Upload prescription');
      expect(app.path, Paths.newPrescription);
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
      expect(step('Ended 17 Jun'), findsOne);
      expect(find.byType(RxStamp), findsNothing, reason: 'It would say the opposite.');
      expect(find.text('Add to basket'), findsNothing);
      await app.pressText('Upload prescription');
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
      expect(find.text('Valid until today'), findsOne);
      expect(find.text('Add to basket'), findsOne);
    });

    testWidgets('without a suggestion the person looks for the medicines', (tester) async {
      final app = await customer(
        tester,
        path: lakshmi,
        prepare: (db) => db.put(
          Col.prescriptions,
          db.get(Col.prescriptions, 'rx_ananya').copyWith(suggested: const [], covers: const []),
        ),
      );
      await app.pressText('Add medicines');
      expect(app.path, Paths.search);
      expect(app.container.read(cartProvider).prescriptionId, 'rx_ananya');
    });

    testWidgets('a photo opens large', (tester) async {
      final app = await customer(tester, path: lakshmi);
      await app.press(spoken('Photo of the prescription'));
      expect(app.path, lakshmi);
      expect(find.text('Lakshmi Rao').hitTestable(), findsNothing);
      await app.press(named('Close'));
      expect(find.text('Lakshmi Rao').hitTestable(), findsOne);
    });

    /// What the pharmacist wrote beside the medicines of Lakshmi's prescription.
    void Function(Db db) written(Map<String, Directions> directions, {bool alone = false}) => (db) {
      db.put(
        Col.prescriptions,
        db.get(Col.prescriptions, 'rx_ananya').copyWith(directions: directions),
      );
      if (alone) _without(const [Col.reminders, Col.doses])(db);
    };

    testWidgets('reminders are set one after another', (tester) async {
      final app = await customer(tester, path: lakshmi, prepare: written(const {}, alone: true));
      await app.pressText('Set reminders');
      expect(find.text('1 of 3'), findsOne);
      expect(find.text('Metformin 500'), findsOne);
      expect(tester.widget<Pressable>(named('Lakshmi Rao')).selected, isTrue);
      await app.pressText('Save reminder');
      expect(find.text('2 of 3'), findsOne);
      expect(find.text('Telmisartan 40'), findsOne);
      await app.pressText('Skip');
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
      final app = await customer(tester, path: lakshmi, prepare: written(const {}, alone: true));
      await app.pressText('Set reminders');
      await app.press(named('Back'));
      if (find.text('Leave').evaluate().isNotEmpty) await app.pressText('Leave');
      expect(app.path, lakshmi);
      expect(_hers(app.all, Col.reminders), isEmpty);
    });

    testWidgets('only what has no reminder yet is asked about', (tester) async {
      final app = await customer(tester, path: lakshmi, prepare: written(const {}));
      await app.pressText('Set 1 more reminder');
      expect(find.text('Atorvastatin 10'), findsOne);
      expect(find.textContaining(RegExp(r'^\d of \d$')), findsNothing, reason: 'The only one.');
      await app.pressText('Save reminder');
      expect(app.path, lakshmi);
      expect(find.textContaining(RegExp('^Set ')), findsNothing, reason: 'All of them have one.');
      await app.rest(4000);
    });

    group('what the doctor wrote', () {
      const paper = {
        'metformin-500': Directions(morning: 1, night: 1, meal: MealTiming.after),
        'telmisartan-40': Directions(morning: 1),
        'atorvastatin-10': Directions(night: 1, meal: MealTiming.after),
      };
      final starts = startRemindersPath('rx_ananya');
      List<(String?, String, String)> made(TestApp app) => [
        for (final r in _hers(app.all, Col.reminders))
          (r.productId, r.patientId, r.times.join(' and ')),
      ];

      testWidgets('becomes reminders with one tap, and undone with another', (tester) async {
        final app = await customer(tester, path: lakshmi, prepare: written(paper, alone: true));
        await app.pressText('Set 3 reminders');
        expect(app.path, starts);
        expect(find.text('For Lakshmi'), findsOne);
        expect(spoken('0 doses a day'), findsOne);
        // Her evening is earlier than most.
        await app.press(named('Night, 9 pm'));
        await app.pressText('OK');
        await app.pressText('Set 3 reminders');
        expect(
          made(app),
          unorderedEquals([
            ('metformin-500', 'pat_lakshmi', '480 and 1260'),
            ('telmisartan-40', 'pat_lakshmi', '480'),
            ('atorvastatin-10', 'pat_lakshmi', '1260'),
          ]),
        );
        await app.rest(1500);
        expect(spoken('4 doses a day'), findsOne);
        await app.pressText('Undo');
        expect(made(app), isEmpty);
        await app.pressText('Set 3 reminders');
        await app.rest(1500);
        await app.pressText('Done');
        expect(app.path, lakshmi);
        expect(find.text('Set 3 reminders'), findsNothing);
        expect(made(app), hasLength(3));
      });

      testWidgets('is the next step in the week after an order', (tester) async {
        final app = await customer(tester, path: lakshmi, prepare: written(paper, alone: true));
        // The last one is eleven days old, so they come to order again.
        expect(find.widgetWithText(CapsuleButton, 'Add to basket'), findsOne);
        final row = find.widgetWithText(PanelRow, 'Set 3 reminders');
        await app.reach(row);
        app.orderOn('rx_ananya');
        await app.rest();
        expect(find.widgetWithText(CapsuleButton, 'Set 3 reminders'), findsOne);
        expect(row, findsNothing);
      });

      testWidgets('leaves out what has a reminder already', (tester) async {
        final app = await customer(tester, path: lakshmi, prepare: written(paper));
        final before = {for (final r in _hers(app.all, Col.reminders)) r.id};
        await app.pressText('Set 1 reminder');
        await app.pressText('Set 1 reminder');
        final more = _hers(app.all, Col.reminders).where((r) => !before.contains(r.id));
        expect((more.single.productId, more.single.patientId), ('atorvastatin-10', 'pat_lakshmi'));
        await app.rest(4000);
      });

      testWidgets('starts again with a new paper, and not because a course is over', (
        tester,
      ) async {
        /// Her Metformin of before, which is over or paused by now.
        Future<Finder> offers(DateTime madeOn, {bool paused = false}) async {
          await customer(
            tester,
            path: lakshmi,
            prepare: (db) {
              final sugar = db.get(Col.reminders, 'rem_sugar');
              written(paper, alone: true)(db);
              final yesterday = DateTime(2026, 6, 17);
              db.put(
                Col.reminders,
                paused
                    ? sugar.copyWith(active: false, createdAt: madeOn)
                    : sugar.copyWith(endsOn: () => yesterday, createdAt: madeOn),
              );
            },
          );
          return find.text('Set 3 reminders');
        }

        final db = (await customer(tester)).all;
        final latest = db
            .all(Col.orders)
            .where((o) => o.prescriptionId == 'rx_ananya' && !o.status.isFailed)
            .map((o) => o.createdAt)
            .reduce((a, b) => a.isAfter(b) ? a : b);
        final before = latest.subtract(const Duration(days: 10));
        expect(await offers(before), findsOne);
        expect(await offers(before, paused: true), findsOne);
        // Started with the medicines, or shortly before they were ordered, it has had its turn.
        for (final hours in [-20, 20]) {
          final then = latest.add(Duration(hours: hours));
          expect(await offers(then), findsNothing);
          expect(find.text('Set 2 reminders'), findsOne);
          expect(await offers(then, paused: true), findsNothing);
        }
      });

      testWidgets('is there at once without motion', (tester) async {
        final app = await customer(
          tester,
          path: starts,
          lessMotion: true,
          prepare: written(paper, alone: true),
        );
        await app.pressText('Set 3 reminders');
        await tester.pump(const Duration(milliseconds: 400));
        expect(spoken('4 doses a day'), findsOne);
        expect(find.text('Done'), findsOne);
      });

      testWidgets('asks who takes them when nobody at home has that name', (tester) async {
        final app = await customer(
          tester,
          path: starts,
          prepare: (db) {
            written(paper, alone: true)(db);
            db.put(
              Col.prescriptions,
              db.get(Col.prescriptions, 'rx_ananya').copyWith(patientName: 'L. Rao'),
            );
          },
        );
        expect(find.text('Patient'), findsOne);
        await app.press(named('Lakshmi Rao'));
        await app.pressText('Set 3 reminders');
        expect({for (final (_, who, _) in made(app)) who}, {'pat_lakshmi'});
        await app.rest(4000);
      });

      testWidgets('waits on the care page for a week', (tester) async {
        void Function(Db db) checked(DateTime on) => (db) {
          written(paper, alone: true)(db);
          final rx = db.get(Col.prescriptions, 'rx_ananya');
          db.put(Col.prescriptions, rx.copyWith(reviewedAt: () => on));
        };
        final app = await customer(tester, prepare: checked(DateTime(2026, 6, 17, 10)));
        await app.pressText('Set 3 reminders');
        expect(app.path, starts);

        await customer(tester, prepare: checked(DateTime(2026, 6, 10, 10)));
        expect(find.text('Set 3 reminders'), findsNothing);
        expect(find.text('Add reminder'), findsOne);
      });

      testWidgets('is offered with the order that has arrived', (tester) async {
        final app = await customer(tester, prepare: written(paper, alone: true));
        final [order, before, ...] =
            app.all
                .all(Col.orders)
                .where((o) => o.prescriptionId == 'rx_ananya' && !o.status.isFailed)
                .toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        await app.push(Paths.customerOrder(before.id));
        await app.tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await app.rest();
        expect(find.text('Set 3 reminders'), findsNothing, reason: 'Only with the latest one.');
        app.router.pop();
        await app.push(Paths.customerOrder(order.id));
        await app.pressText('Set 3 reminders');
        expect(app.path, starts);
        await app.pressText('Set 3 reminders');
        await app.rest(1500);
        await app.pressText('Done');
        expect(app.path, Paths.customerOrder(order.id));
        expect(find.text('Set 3 reminders'), findsNothing);
      });

      testWidgets('no longer counts once the paper is over', (tester) async {
        final app = await customer(
          tester,
          path: lakshmi,
          prepare: (db) {
            written(paper, alone: true)(db);
            final rx = db.get(Col.prescriptions, 'rx_ananya');
            db.put(Col.prescriptions, rx.copyWith(validUntil: () => DateTime(2026, 6, 17)));
          },
        );
        expect(find.text('Set 3 reminders'), findsNothing);
        await app.reach(find.text('Set reminders'));
      });

      testWidgets('has nothing left once all of them are there', (tester) async {
        final app = await customer(tester, path: starts, prepare: written(const {}));
        expect(find.text('Reminders already set'), findsOne);
        await app.pressText('See reminders');
        expect(app.path, Paths.reminders);
      });
    });

    testWidgets('a deleted one can be brought back for a moment', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      await app.pressText('Vihaan Rao');
      await app.throwAway('prescription');
      expect(app.path, Paths.customerPrescriptions);
      expect(find.text('Vihaan Rao'), findsNothing);
      await app.pressText('Undo');
      expect(find.text('Vihaan Rao'), findsOne);
      await app.rest(6500);
      final id = hers(app.all).singleWhere((rx) => rx.patientName == 'Vihaan Rao').id;

      await app.pressText('Vihaan Rao');
      await app.throwAway('prescription');
      await app.rest(6500);
      expect(app.all.find(Col.prescriptions, id), isNull);
    });

    testWidgets('one that something was ordered on stays', (tester) async {
      final app = await customer(
        tester,
        path: lakshmi,
        prepare: (db) {
          for (final o
              in db.all(Col.orders).where((o) => o.prescriptionId == 'rx_ananya').toList()) {
            db.put(Col.orders, o.copyWith(prescriptionId: () => null));
          }
        },
      );
      // Ordered on another phone, just after it was deleted here.
      await app.throwAway('prescription');
      app.orderOn('rx_ananya');
      await app.rest(6500);
      expect(find.text('An open order uses this prescription.'), findsOne);
      expect(rx(app).patientName, 'Lakshmi Rao');
      await app.rest(6000);

      await app.go(lakshmi);
      await app.reach(find.text('The pharmacy has to keep this prescription'));
      expect(named('Delete prescription'), findsNothing);
    });

    testWidgets('one that was deleted elsewhere says so', (tester) async {
      final app = await customer(tester, path: Paths.customerPrescriptions);
      await app.pressText('Vihaan Rao');
      final id = hers(app.all).singleWhere((rx) => rx.patientName == 'Vihaan Rao').id;
      app.as(_ananya, 'deletePrescription', {'id': id});
      await app.rest();
      expect(find.text('This prescription is not here any more'), findsOne);
      await app.pressText('See prescriptions');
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
      await app.pressText('Upload prescription');
      expect(app.path, Paths.newPrescription);
    });
  });

  group('without a connection', () {
    const reason = 'No connection. Check your internet and try again.';

    /// Opens [path] over a connection on which [lost] does not get through at first.
    Future<_Line> open(TestApp app, String path, String lost) async {
      final inner = LocalBackend.inMemory(
        app.all,
        app.backend.engine.vault,
        clock: app.container.read(clockProvider),
      );
      await inner.signIn(demoLogins[Role.customer]!, demoPassword);
      final line = _Line(inner)..lost.add(lost);
      app.container.read(backendProvider.notifier).use(line).ignore();
      await app.rest();
      await app.go(path);
      return line;
    }

    testWidgets('a dose is not ticked off, and says why', (tester) async {
      final app = await customer(
        tester,
        now: evening,
        prepare: _onlyTaken([_at(6, 30), _at(8, 30)]),
      );
      await open(app, Paths.customerCare, 'logDose');
      final take = named('Take Metformin 500');
      await app.press(take);
      await app.rest();
      expect(find.text(reason), findsOne);
      expect(app.ring, (2, 0, 4));
      expect(take, findsOne);
      await app.rest(6000);
      await app.press(take);
      expect(app.ring, (3, 0, 4));
      await app.rest(4000);
    });

    testWidgets('an Undo that does not get through says why', (tester) async {
      final app = await customer(tester, prepare: _delivered);
      final line = await open(app, Paths.customerCare, 'nothing yet');
      await app.pressText('Add to stock');
      expect(app.reminder('rem_sugar').stockLeft, 34);
      line.lost.add('saveReminder');
      await app.pressText('Undo');
      expect(find.text(reason), findsOne);
      expect(app.reminder('rem_sugar').stockLeft, 34);
      await app.rest(6000);
    });

    testWidgets('a reminder keeps what was typed for the next try', (tester) async {
      final app = await customer(tester);
      final line = await open(app, Paths.newReminder, 'saveReminder');
      final before = _hers(app.all, Col.reminders).length;
      await app.type('Medicine', 'Calcium 500');
      await app.pressText('Save reminder');
      expect(find.text(reason), findsOne);
      expect(app.path, Paths.newReminder);
      expect(_hers(app.all, Col.reminders), hasLength(before));
      await app.rest(6000);
      await app.pressText('Save reminder');
      expect(line.sent.where((c) => c == 'saveReminder'), hasLength(2));
      expect(_hers(app.all, Col.reminders).where((r) => r.medicine == 'Calcium 500'), hasLength(1));
      await app.rest(4000);
    });

    testWidgets('a plan that could not be deleted is back', (tester) async {
      final app = await customer(tester);
      await open(app, Paths.refill('ref_amma'), 'deleteRefill');
      await app.throwAway('refill plan');
      expect(app.path, Paths.customerCare);
      await app.rest(6500);
      expect(find.text(reason), findsOne);
      await app.reach(find.text(app.all.get(Col.refills, 'ref_amma').title));
      await app.rest(6000);
    });

    testWidgets('a prescription is sent once, whatever fails after it', (tester) async {
      final app = await customer(tester);
      final old = _hers(
        app.all,
        Col.prescriptions,
      ).firstWhere((rx) => rx.status == RxStatus.pending);
      final order = app.orderOn(old.id);
      app.review(old.id, approve: false);
      final line = await open(app, Paths.customerPrescription(old.id), 'swapPrescription');
      final before = _hers(app.all, Col.prescriptions).length;
      await app.pressText('Upload new photo');
      await app.pressText('Use a sample');
      await app.press(find.bySemanticsLabel('Sample prescription 1'));
      await app.pressText('Upload');
      expect(find.text(reason), findsOne);
      expect(app.path, Paths.newPrescription);
      await app.rest(6000);

      await app.pressText('Upload');
      await app.rest();
      expect(line.sent.where((c) => c == 'addPrescription'), hasLength(1));
      expect(_hers(app.all, Col.prescriptions), hasLength(before + 1));
      final now = app.all.get(Col.orders, order.id).prescriptionId!;
      expect(now, isNot(old.id));
      expect(app.path, Paths.customerPrescription(now));
      await app.rest(4000);
    });
  });

  group('every page', () {
    /// The gallery has one of each kind: checked, waiting and not accepted.
    List<String> pages(TestApp app) => [
      Paths.customerCare,
      Paths.reminders,
      Paths.newReminder,
      Paths.reminder('rem_sugar'),
      Paths.reminder('gone'),
      Paths.newRefill,
      Paths.refill('ref_amma'),
      Paths.refill('gone'),
      Paths.customerPrescriptions,
      for (final rx in _hers(app.all, Col.prescriptions)) Paths.customerPrescription(rx.id),
      Paths.customerPrescription('gone'),
      startRemindersPath('rx_ananya'),
      startRemindersPath('gone'),
      Paths.newPrescription,
    ];

    /// Names, notes and amounts as long as they get in life.
    void stretch(Db db) {
      const long = 'Venkatanarasimharajuvaripeta Subrahmanyam';
      const words =
          'Please send the same strips as last time, because the others were hard to open. ';
      final me = db.get(Col.users, _ananya);
      db.put(
        Col.users,
        me.copyWith(
          name: long,
          patients: [for (final p in me.patients) p.copyWith(name: '$long ${p.name}')],
        ),
      );
      final p = db.get(Col.products, 'metformin-500');
      // ₹1,28,450 for the four packs in the plan.
      db.put(
        Col.products,
        p.copyWith(
          name: 'Methylcobalamin, Pregabalin and Nortriptyline 1500',
          price: const Money(3211250),
          mrp: const Money(3300000),
        ),
      );
      for (final r in _hers(db, Col.reminders).toList()) {
        db.put(
          Col.reminders,
          r.copyWith(
            medicine: '${r.medicine} Methylcobalamin, Pregabalin and Nortriptyline',
            dose: 'What the small spoon in the box holds',
            times: const [390, 510, 630, 750, 870, 990, 1110, 1230],
            stockLeft: () => 3,
            note: words * 3,
          ),
        );
      }
      for (final plan in _hers(db, Col.refills).toList()) {
        db.put(
          Col.refills,
          plan.copyWith(title: '${plan.title} for the whole house and more', everyDays: 180),
        );
      }
      for (final rx in _hers(db, Col.prescriptions).toList()) {
        db.put(
          Col.prescriptions,
          rx.copyWith(
            patientName: '$long Rao',
            doctorName: 'Dr. $long',
            note: words * 6,
            photos: ['sample:1', 'sample:2', 'sample:3', 'sample:1', 'sample:2'],
          ),
        );
      }
    }

    for (final (name, size, text, dark, prepare) in [
      ('a small phone with large text', const Size(320, 640), 2.0, true, stretch),
      // Ordinary names stand beside their buttons, where long ones move those down.
      (
        'a small phone with large text and short names',
        const Size(320, 640),
        2.0,
        false,
        _delivered,
      ),
      ('a small phone with larger text', const Size(320, 640), 1.5, false, _delivered),
      (
        'a small phone with the largest text of the app',
        const Size(320, 640),
        1.3,
        false,
        _delivered,
      ),
      ('a small phone with small text', const Size(320, 640), 0.92, false, _delivered),
      ('a phone with large text', phone, 2.0, false, _delivered),
      ('a small phone', const Size(320, 640), 1.0, false, _delivered),
      ('a phone', phone, 1.0, false, stretch),
      ('a tablet', const Size(834, 1112), 1.3, false, stretch),
      ('a tablet with large text', const Size(834, 1112), 2.0, false, _delivered),
    ]) {
      testWidgets('fits $name from top to bottom', (tester) async {
        final app = await startApp(
          tester,
          role: Role.customer,
          size: size,
          text: text,
          dark: dark,
          prepare: prepare,
        );
        final broken = <String>{};
        for (final path in pages(app)) {
          await app.go(path);
          final page = find.byType(AppPage).last;
          for (var i = 0; i < 12; i++) {
            expect(tester.takeException(), isNull, reason: '$path, $i screens down');
            broken.addAll({for (final word in app.brokenWords(page)) '$word on $path'});
            await tester.dragFrom(
              tester.getBottomLeft(page) + const Offset(8, -150),
              Offset(0, -size.height * 0.5),
            );
            await app.rest(200);
          }
        }
        // The names made up above are longer than any line.
        if (prepare != stretch) expect(broken, isEmpty);
      });
    }

    /// What stands beside each other stays there, and what has one line keeps to it.
    for (final (width, text) in [
      for (final text in [0.92, 1.0, 1.1, 1.2, 1.3]) (360.0, text),
      (390.0, 1.3),
    ]) {
      testWidgets('keeps its shape at $text on a phone ${width.round()} wide', (tester) async {
        final app = await startApp(
          tester,
          role: Role.customer,
          // As tall as the longest page, so that all of it is there to be measured.
          size: Size(width, 3400),
          text: text,
          now: _at(20, 25),
          lessMotion: true,
          prepare: _delivered,
        );
        for (final path in pages(app)) {
          await app.go(path);
          final page = find.byType(AppPage).last;
          Finder on(Finder what) => find.descendant(of: page, matching: what);
          for (final type in [OneLine, SectionTitle, CapsuleButton, Tag, PanelRow]) {
            for (final it in on(find.byType(type)).evaluate().toList()) {
              // Those of the orders are another page's.
              if (it.findAncestorWidgetOfExactType<OrderRow>() != null) continue;
              for (final MapEntry(key: words, value: lines)
                  in app.linesIn(find.byWidget(it.widget)).entries) {
                expect(lines, 1, reason: '$path, "$words"');
              }
            }
          }

          /// Where [what] is, which has to be in the same line as [words] and beside it.
          void beside(Finder what, Finder words, {required bool before, required String reason}) {
            final (a, b) = (tester.getRect(what.first), tester.getRect(words.first));
            expect(a.top < b.bottom && b.top < a.bottom, isTrue, reason: '$path, $reason');
            expect(
              before ? a.right <= b.left : a.left >= b.right,
              isTrue,
              reason: '$path, $reason',
            );
          }

          for (final row in tester.widgetList<CareRow>(on(find.byType(CareRow))).toList()) {
            Finder part(Finder what) => find.descendant(of: find.byWidget(row), matching: what);
            final words = find.ancestor(
              of: part(find.text(row.title)),
              matching: find.byType(Column),
            );
            beside(part(find.byWidget(row.picture)), words, before: true, reason: row.title);
            if (part(find.byType(RowButton)) case final button when button.evaluate().isNotEmpty) {
              beside(button, words, before: false, reason: row.title);
            }
          }
          for (final row in tester.widgetList<PackRow>(on(find.byType(PackRow))).toList()) {
            Finder part(Finder what) => find.descendant(of: find.byWidget(row), matching: what);
            final name = part(find.text(row.product.name)), pack = part(find.text(row.pack));
            beside(part(find.byType(MedicineArt)), name, before: true, reason: row.product.name);
            if (row.stepper case final stepper?) {
              beside(part(find.byWidget(stepper)), pack, before: false, reason: row.product.name);
            }
          }
          for (final row in tester.widgetList<DoseRow>(on(find.byType(DoseRow))).toList()) {
            Finder part(Finder what) => find.descendant(of: find.byWidget(row), matching: what);
            final name = part(find.text(row.dose.reminder.medicine));
            final capsule = tester.getTopLeft(find.byWidget(row)).dx + 18 + CapsuleSize.long;
            expect(tester.getTopLeft(name).dx, greaterThan(capsule), reason: path);
            beside(part(find.byType(RowButton)), name, before: false, reason: '${row.dose}');
          }
          if (path == Paths.customerCare) {
            beside(find.byType(DoseRing), find.byType(DayWords), before: true, reason: 'the ring');
          }
        }
      });
    }

    testWidgets('its questions fit a small phone with large text too', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        size: const Size(320, 640),
        text: 2,
        prepare: stretch,
      );
      Future<void> asks(String path, Finder button) async {
        await app.go(path);
        await app.press(button);
        expect(tester.takeException(), isNull, reason: '$path, $button');
        expect(find.byType(AppPage).last.hitTestable(), findsNothing, reason: '$path, $button');
        app.router.pop();
        await app.rest();
      }

      await asks(Paths.reminders, named('Share list'));
      await asks(Paths.newReminder, named('Add person'));
      await asks(Paths.newReminder, named('Add time'));
      await asks(Paths.reminder('rem_sugar'), named('Other'));
      await asks(Paths.reminder('rem_sugar'), find.text('End'));
      await asks(Paths.reminder('rem_sugar'), named('Delete reminder'));
      await asks(Paths.refill('ref_amma'), named('Other'));
      await asks(Paths.refill('ref_amma'), named('Delete refill plan'));
      await asks(Paths.newPrescription, find.text('Use a sample'));
    });

    testWidgets('can be used by touch and by ear', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        // As tall as the longest page: what an edge cuts off would count as too small.
        size: const Size(390, 3400),
        now: _at(20, 25),
        lessMotion: true,
      );
      for (final path in pages(app)) {
        await app.go(path);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: path);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: path);
      }
    });
  });

  group('words', () {
    /// Sets [words] as wide as [width], with letters that are [text] times as large.
    Future<RenderParagraph> set(
      WidgetTester tester,
      Widget Function(TextStyle style) words, {
      required double width,
      required double text,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: Center(
            child: SizedBox(width: width, child: words(const TextStyle(fontSize: 20))),
          ),
        ),
      );
      return tester.renderObject(find.byType(RichText));
    }

    double sizeOf(RenderParagraph words) => words.textScaler.scale(20);
    int linesOf(RenderParagraph words) => words
        .getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: words.text.toPlainText().length),
        )
        .map((box) => box.top)
        .toSet()
        .length;

    testWidgets('a name gets smaller before it takes another line', (tester) async {
      Widget name(TextStyle style) => OneLine('Metformin 500', style: style);
      // In the letters of the tests each one is as wide as it is high: 13 of them.
      final roomy = await set(tester, name, width: 400, text: 1.3);
      expect((sizeOf(roomy), linesOf(roomy)), (26, 1));
      final tight = await set(tester, name, width: 270, text: 1.3);
      expect(linesOf(tight), 1);
      expect(sizeOf(tight), inInclusiveRange(20, 270 / 13));
      final least = await set(tester, name, width: 200, text: 1.3);
      expect(linesOf(least), 2, reason: 'It would be too small to read.');
      expect(sizeOf(least), greaterThan(20));
      expect(least.text.toPlainText(), 'Metformin 500', reason: 'Nothing is cut off.');
    });

    testWidgets('parts stay together, and no word is left alone', (tester) async {
      Widget parts(TextStyle style) => InParts('1 at night, for 30 days', style: style);
      final words = await set(tester, parts, width: 300, text: 1);
      final text = words.text.toPlainText();
      final second = words.getBoxesForSelection(
        TextSelection(baseOffset: text.indexOf('for'), extentOffset: text.length),
      );
      expect(linesOf(words), 2);
      expect(second.map((box) => box.top).toSet(), hasLength(1), reason: 'It goes on as a whole.');
      expect(second.first.left, 0);
    });
  });

  group('the rules', () {
    final day = _at(0);

    Reminder reminder({
      String medicine = 'Metformin 500',
      List<int> times = const [8 * 60, 20 * 60],
      List<int> weekdays = const [],
      String dose = '1 tablet',
      DosageForm form = DosageForm.tablet,
      MealTiming meal = MealTiming.any,
      DateTime? startsOn,
      DateTime? endsOn,
      DateTime? createdAt,
      int? left,
      String note = '',
      bool active = true,
    }) => Reminder(
      id: medicine,
      userId: _ananya,
      medicine: medicine,
      times: times,
      weekdays: weekdays,
      dose: dose,
      form: form,
      meal: meal,
      startsOn: startsOn ?? _at(0, 0, 1),
      endsOn: endsOn,
      createdAt: createdAt ?? _at(9, 0, 1),
      stockLeft: left,
      note: note,
      active: active,
    );

    Map<String, List<DoseLog>> logs(Reminder r, List<DateTime> taken) => {
      r.id: [
        for (final due in taken)
          DoseLog(
            id: '$due',
            userId: _ananya,
            reminderId: r.id,
            dueAt: due,
            state: DoseState.taken,
            at: due,
          ),
      ],
    };

    List<DateTime> due(List<Dose> doses) => [for (final d in doses) d.dueAt];

    test('a day has parts, and a night runs past midnight', () {
      expect(
        [
          for (final h in [0, 3, 4, 11, 12, 16, 17, 20, 21, 23]) DayPart.of(h * 60).label,
        ],
        [
          'Night', 'Night', 'Morning', 'Morning', 'Afternoon', //
          'Afternoon', 'Evening', 'Evening', 'Night', 'Night',
        ],
      );
    });

    test('a dose is early, due or late, an hour to either side', () {
      final Dose dose = (reminder: reminder(), dueAt: _at(8), log: null);
      expect(dose.timing(_at(6, 59)), Timing.early);
      expect(dose.timing(_at(7)), Timing.due);
      expect(dose.timing(_at(9)), Timing.due);
      expect(dose.timing(_at(9, 1)), Timing.late);
      expect(dose.isLate(_at(9, 1)), isTrue);
    });

    test('an answer says when, unless it came later', () {
      String said(DateTime at, [DoseState state = DoseState.taken]) => (
        reminder: reminder(),
        dueAt: _at(8),
        log: DoseLog(id: '', userId: _ananya, reminderId: '', dueAt: _at(8), state: state, at: at),
      ).outcome;
      expect(said(_at(8, 4)), 'Taken at 8:04 am');
      expect(said(_at(6, 30)), 'Taken at 6:30 am');
      expect(said(_at(13, 10)), 'Taken');
      expect(said(_at(7, 0, 20)), 'Taken');
      expect(said(_at(8), DoseState.skipped), 'Skipped');
    });

    test('nothing was missed before a reminder was there', () {
      final r = reminder(startsOn: day, createdAt: _at(10));
      List<DateTime> on(List<int> times) => due(
        dosesOf(
          day,
          today: day,
          reminders: [r.copyWith(times: times)],
          logs: const {},
        ),
      );
      expect(on([8 * 60, 20 * 60]), [_at(20)]);
      expect(on([9 * 60 + 30]), [_at(9, 30)], reason: 'That one can still be taken.');
    });

    test('moving a time does not turn the past into missed doses', () {
      final r = reminder(times: const [9 * 60, 20 * 60]), before = _at(0, 0, 17);
      final doses = dosesOf(
        before,
        today: day,
        reminders: [r],
        logs: logs(r, [_at(8, 0, 17), _at(20, 0, 17)]),
      );
      expect(due(doses), [_at(8, 0, 17), _at(20, 0, 17)]);
      expect(tally(before, doses).isDone, isTrue);
    });

    test('a dose taken at another time is not asked for again', () {
      final r = reminder();
      final doses = dosesOf(day, today: day, reminders: [r], logs: logs(r, [_at(6, 30)]));
      expect(due(doses), [_at(6, 30), _at(20)]);
      expect(doses.first.isTaken, isTrue);
    });

    test('a paused reminder keeps what was taken and asks for nothing', () {
      final r = reminder(active: false);
      final doses = dosesOf(day, today: day, reminders: [r], logs: logs(r, [_at(8)]));
      expect(due(doses), [_at(8)]);
      expect(doses.single.isTaken, isTrue);
    });

    test('next is everything due at the first moment that is not over', () {
      final a = reminder(), b = reminder(medicine: 'Amlodipine 5', times: const [20 * 60]);
      List<Dose> next(DateTime now, [List<Reminder>? of]) => upNext(
        now,
        (day) => dosesOf(day, today: dayOf(now), reminders: of ?? [a, b], logs: const {}),
      );
      expect(due(next(_at(8, 30))), [_at(8)], reason: 'Half an hour late is still due.');
      expect(
        [for (final d in next(_at(9, 30))) d.reminder.medicine],
        ['Amlodipine 5', 'Metformin 500'],
      );
      expect(due(next(_at(21, 30))), [_at(8, 0, 19)]);
      expect(
        due(
          next(_at(9), [
            reminder(weekdays: const [3]),
          ]),
        ).first,
        _at(8, 0, 24),
      );
      expect(next(_at(9), const []), isEmpty);
    });

    test('a reminder is first due after now, or never', () {
      expect(nextDue(reminder(), _at(9)), _at(20));
      expect(nextDue(reminder(startsOn: _at(0, 0, 25)), _at(9)), _at(8, 0, 25));
      expect(nextDue(reminder(active: false), _at(9)), isNull);
      expect(nextDue(reminder(endsOn: _at(0, 0, 17)), _at(9)), isNull);
    });

    test('what is left is said in days', () {
      expect(stockWords(reminder(left: 15)), '15 tablets left, about 7 days');
      expect(stockWords(reminder(left: 3)), '3 tablets left, about 1 day');
      expect(stockWords(reminder(left: 1)), '1 tablet left, less than a day');
      expect(stockWords(reminder(left: 0)), 'None left');
      expect(
        stockWords(reminder(left: 9, form: DosageForm.syrup, dose: '10 ml')),
        '9 doses left, about 4 days',
      );
    });

    test('a list only says for how many days it lasts', () {
      expect(lastsWords(reminder(left: 15)), '7 days left');
      expect(lastsWords(reminder(left: 3)), '1 day left');
      expect(lastsWords(reminder(left: 1)), 'Runs out today');
      expect(lastsWords(reminder(left: 0)), 'None left');
      expect(lastsWords(reminder()), isEmpty, reason: 'Nobody counts.');
    });

    test('a pack says how many it holds', () {
      final world = buildDemoWorld(_at(11)).db;
      int? inPack(String words) =>
          unitsInPack(world.get(Col.products, 'metformin-500').copyWith(pack: words));
      expect(inPack('Strip of 15 tablets'), 15);
      expect(inPack('Strip of 10 chewable tablets'), 10);
      expect(inPack('2 strips of 10 tablets'), 20);
      expect(inPack('Box of 1,000 capsules'), 1000);
      expect(inPack('Bottle of 100 ml'), isNull);
      expect(inPack('1 device'), isNull);
    });

    test('times, days and dates read like speech', () {
      final r = reminder(times: const [510, 1230], meal: MealTiming.withFood);
      expect(scheduleWords(r), '8:30 am and 8:30 pm');
      expect(
        scheduleWords(r.copyWith(weekdays: const [1, 3, 5])),
        startsWith('Mon, Wed and Fri at'),
      );
      expect(daysWords(const [1, 2, 3, 4, 5]), 'Monday to Friday');
      expect(daysWords(const [6, 7]), 'Weekends');
      expect(daysWords(const [1, 2, 3, 4, 5, 6, 7]), 'Every day');
      expect(doseWords(r), '1 tablet, with food');
      expect(dayTitle(_at(9), _at(11)), 'Today, 18 Jun');
      expect(dayTitle(_at(9, 0, 15), _at(11)), 'Mon, 15 Jun');
      expect(whenWords(_at(20), _at(11)), 'at 8 pm');
      expect(whenWords(_at(8, 0, 19), _at(11)), 'tomorrow at 8 am');
      expect(whenWords(_at(8, 0, 21), _at(11)), 'on Sunday at 8 am');
      expect(standing(r, day), isEmpty);
      expect(standing(r.copyWith(active: false), day), isEmpty, reason: 'Its switch is off.');
      expect(standing(reminder(startsOn: _at(0, 0, 22)), day), 'Starts 22 Jun');
      expect(standing(reminder(endsOn: _at(0, 0, 22)), day), isEmpty);
      expect(standing(reminder(endsOn: _at(0, 0, 12)), day), 'Ended 12 Jun');
    });

    test('a list says in a few words when a medicine is due', () {
      for (final (times, days, words) in [
        ([510], const <int>[], '8:30 am'),
        ([510, 1230], const [1, 2, 3, 4, 5, 6, 7], '8:30 am, 8:30 pm'),
        ([480, 780, 1200], const <int>[], '3 times a day'),
        ([810], const [7], 'Sun, 1:30 pm'),
        ([480], const [1, 4], 'Mon, Thu, 8 am'),
        ([480], const [1, 3, 5], '3 days a week, 8 am'),
        ([480], const [1, 2, 3, 4, 5], 'Mon to Fri, 8 am'),
        ([480, 1200], const [6, 7], 'Weekends, 2 times'),
      ]) {
        expect(rhythmWords(reminder(times: times, weekdays: days)), words);
      }
    });

    test('a plan says when it comes round', () {
      RefillPlan plan(DateTime next) => RefillPlan(
        id: 'ref',
        userId: _ananya,
        title: 'Regular medicines',
        items: const [],
        nextOn: next,
        createdAt: _at(9, 0, 1),
      );
      for (final (next, words, fills) in [
        (_at(0), 'Due today', true),
        (_at(0, 0, 19), 'Due tomorrow', true),
        (_at(0, 0, 21), 'Due Sunday', true),
        (_at(0, 0, 22), 'Due Monday', false),
        (DateTime(2026, 7, 9), 'Due 9 Jul', false),
        // The date moves on by itself on the day, when the reminder is sent.
        (DateTime(2026, 7, 18), 'Due today', true),
        (DateTime(2026, 7, 17), 'Due now', true),
      ]) {
        expect(plan(next).nextWords(day), words, reason: '$next');
        expect(plan(next).isDue(day), fills, reason: '$next');
      }
      final paused = plan(_at(0)).copyWith(active: false);
      expect(paused.isDue(day), isFalse);
      expect(paused.nextWords(day), 'Paused');
    });

    test('a prescription says where it stands', () {
      Prescription rx(RxStatus status, {DateTime? until, String? usedOn}) => Prescription(
        id: 'rx',
        userId: _ananya,
        customerName: 'Ananya Rao',
        patientName: 'Lakshmi Rao',
        photos: const ['sample:1'],
        createdAt: _at(9),
        status: status,
        validUntil: until,
        onceOnly: usedOn != null,
        usedOn: usedOn,
      );
      final now = _at(11);
      for (final (rx, label, tone) in [
        (rx(RxStatus.pending), 'Under review', Tone.warn),
        (rx(RxStatus.rejected), 'Rejected', Tone.bad),
        (rx(RxStatus.approved), 'Approved', Tone.good),
        (rx(RxStatus.approved, until: _at(9)), 'Approved', Tone.good),
        (rx(RxStatus.approved, until: _at(9, 0, 17)), 'Expired', Tone.plain),
        (rx(RxStatus.approved, usedOn: 'P-1400'), 'Used', Tone.plain),
      ]) {
        expect(rx.label(now), label);
        expect(rx.tone(now), tone, reason: label);
      }
    });

    test('the shared list has what a doctor asks for', () {
      expect(
        medicineList({
          'Ananya Rao': [
            reminder(
              medicine: 'Azithromycin 500',
              times: const [9 * 60],
              weekdays: const [1, 4],
              meal: MealTiming.after,
              startsOn: _at(0, 0, 22),
              endsOn: _at(0, 0, 26),
              note: ' Finish the strip. ',
            ),
          ],
        }, day),
        'Medicines for Ananya Rao\n'
        '\n'
        'Azithromycin 500 (tablet)\n'
        '1 tablet, after food\n'
        'Mon and Thu at 9 am\n'
        'From 22 Jun 2026\n'
        'Until 26 Jun 2026\n'
        'Note: Finish the strip.\n'
        '\n'
        'As of 18 Jun 2026',
      );
    });
  });
}
