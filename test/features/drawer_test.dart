import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/counter/drawer.dart';
import 'package:pharmacy/features/counter/drawer_screen.dart';
import 'package:pharmacy/features/counter/widgets/cash_tray.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

void main() {
  final evening = DateTime(2026, 6, 18, 21, 40);

  Future<TestApp> open(
    WidgetTester tester, {
    Role role = Role.shopkeeper,
    String path = DrawerScreen.path,
    bool lessMotion = false,
    void Function(Db db)? prepare,
  }) => startApp(
    tester,
    role: role,
    path: path,
    now: evening,
    lessMotion: lessMotion,
    // As tall as the page, so that nothing has to be scrolled for.
    size: const Size(390, 1500),
    prepare: prepare,
  );

  /// What should be in the drawer, by the rules.
  Money due(TestApp app, {Money? opening}) => drawerSince(
    app.all.all(Col.dayCloses),
    shop: app.all.shop,
    orders: app.all.all(Col.orders),
    ledger: app.all.all(Col.ledger),
    now: evening,
    opening: opening,
  ).expected;

  DayClose? today(TestApp app) => app.all.find(Col.dayCloses, DayClose.idOf(DateTime(2026, 6, 18)));

  /// Types into a tray: 500 for the notes of ₹500, null for the coins.
  Future<void> put(WidgetTester tester, int? worth, String typed) async {
    await tester.enterText(
      find.descendant(
        of: worth == null ? find.byType(MoneyField) : find.byKey(ValueKey(worth)),
        matching: find.byType(EditableText),
      ),
      typed,
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> tap(TestApp app, String words) async {
    await app.tester.tap(find.text(words).last);
    await app.settle();
  }

  Future<void> tab(TestApp app, String words) async {
    await app.tester.tap(find.bySemanticsLabel(words));
    await app.settle();
  }

  Finder label(String words) => find.bySemanticsLabel(words);

  /// The notes, when the drawer is open and they can be reached.
  final tray = find.widgetWithIcon(RoundButton, Icons.add_rounded).hitTestable();

  /// What the front of the drawer says there is.
  Money sum(WidgetTester tester) =>
      tester.widget<RollingMoney>(find.byType(RollingMoney).hitTestable()).value;

  testWidgets('what is typed adds up, and the drawer says whether it matches', (tester) async {
    final app = await open(tester);
    expect(find.text('Expected cash'), findsOne);
    expect(sum(tester), due(app));
    await tap(app, 'Count cash');
    expect(find.text('Expected ${due(app)}'), findsOne);
    final close = find.widgetWithText(CapsuleButton, 'Close day');
    expect(tester.widget<CapsuleButton>(close).onPressed, isNull, reason: 'Nothing is counted.');

    await put(tester, 500, '2');
    await put(tester, 20, '3');
    await app.settle();
    expect(sum(tester), Money.of(1060));
    expect(find.text('₹1,000'), findsOne, reason: 'What the notes of ₹500 come to.');
    expect(tester.widget<CapsuleButton>(close).trailing, '₹1,060');
    await put(tester, null, '${(due(app) - Money.of(1080)).major}');
    await app.settle();
    expect(find.text('₹20 short'), findsOne);
    await put(tester, 20, '4');
    await app.settle();
    expect(find.text('Matches'), findsOne);
    await put(tester, 20, '5');
    await app.settle();
    expect(find.text('₹20 over'), findsOne);
    // Nothing typed is nothing there.
    await put(tester, 20, '');
    await app.settle();
    expect(find.text('₹80 short'), findsOne);
  });

  testWidgets('notes are counted with plus and minus as well', (tester) async {
    final app = await open(tester);
    await tap(app, 'Count cash');
    EditableText field() => tester.widget(
      find.descendant(of: find.byKey(const ValueKey(200)), matching: find.byType(EditableText)),
    );
    await put(tester, 200, '9');
    for (var i = 0; i < 2; i++) {
      await tester.tap(label('One ₹200 note more'));
      await app.settle(400);
    }
    expect(field().controller.text, '11');
    await tester.tap(label('One ₹200 note less'));
    await app.settle();
    expect(field().controller.text, '10');
    expect(sum(tester), Money.of(2000));

    // The last one goes, and the tray is as if nobody had looked at it.
    await tester.tap(label('One ₹50 note more'));
    await app.settle();
    expect(sum(tester), Money.of(2050));
    await tester.tap(label('One ₹50 note less'));
    await app.settle();
    expect(sum(tester), Money.of(2000));
    await tester.tap(label('One ₹50 note less'), warnIfMissed: false);
    await app.settle();
    expect(sum(tester), Money.of(2000));
  });

  testWidgets('all of it can be one total, and the notes are kept', (tester) async {
    final app = await open(tester);
    await tap(app, 'Count cash');
    await put(tester, 500, '2');
    await tab(app, 'Total');
    expect(find.text('Expected ${due(app)}'), findsOne, reason: 'No total yet.');
    await put(tester, null, '${due(app).major}');
    await app.settle();
    expect(find.text('Matches'), findsOne);
    await tab(app, 'Notes');
    expect(sum(tester), Money.of(1000));
    await tab(app, 'Total');
    await tap(app, 'Close day');
    expect(today(app)!.counted, due(app));
  });

  testWidgets('the key on the keyboard leads from note to note, on an iPhone too', (tester) async {
    final app = await open(tester);
    await tap(app, 'Count cash');
    await tester.tap(
      find.descendant(
        of: find.byKey(ValueKey(CashTray.kinds.first)),
        matching: find.byType(EditableText),
      ),
    );
    await tester.pump();
    for (final worth in CashTray.kinds) {
      final typing = tester
          .stateList<EditableTextState>(find.byType(EditableText))
          .singleWhere((field) => field.widget.focusNode.hasFocus);
      expect(
        find.ancestor(of: find.byWidget(typing.widget), matching: find.byKey(ValueKey(worth))),
        findsOne,
      );
      final keys = tester.testTextInput.setClientArgs!;
      expect(keys['inputAction'], 'TextInputAction.next');
      // The keys for digits alone have nothing below them there, so this one would be missing.
      expect(keys['inputType'], containsPair('signed', true));
      await put(tester, worth, '-2');
      expect(typing.textEditingValue.text, '2');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
    }
    await app.settle();
    expect(sum(tester), Money.of(1760));
  });

  testWidgets('the day is closed, and can be counted again', (tester) async {
    final app = await open(tester);
    final all = due(app);
    await tap(app, 'Count cash');
    await put(tester, null, '${all.major}');
    await tap(app, 'Close day');
    expect(find.text('Day closed'), findsOne);
    expect(find.text('Matches'), findsOne);
    expect(today(app)!.counted, all);
    expect(today(app)!.byName, 'Ravi Shenoy');
    expect(tray, findsNothing, reason: 'The drawer is shut.');

    await tap(app, 'Count again');
    expect(tray, findsNWidgets(CashTray.kinds.length));
    expect(find.text('Replaces the count of 9:40 pm'), findsOne);
    await put(tester, null, '${(all - Money.of(50)).major}');
    // It does not match, so somebody has to look at it before the day is closed.
    await tap(app, 'Close day');
    expect(find.text('Expected $all'), findsOne);
    expect(today(app)!.counted, all);
    await tap(app, 'Check again');
    expect(tray, findsNWidgets(CashTray.kinds.length));
    await tap(app, 'Close day');
    await tester.enterText(
      find.descendant(of: find.byType(AppField), matching: find.byType(EditableText)).last,
      'Somebody paid later',
    );
    await tap(app, 'Close day');
    expect(today(app)!.counted, all - Money.of(50));
    expect(today(app)!.note, 'Somebody paid later');
    expect(find.text('₹50 short'), findsOne);
    await tap(app, 'Done');
    expect(app.path, Paths.shopMore);
  });

  testWidgets('going back while counting shuts the drawer and keeps the count', (tester) async {
    final app = await open(tester, path: Paths.shopMore);
    await tap(app, 'Cash drawer');
    await tap(app, 'Count cash');
    await put(tester, 500, '3');
    await tester.tap(label('Back'));
    await app.settle();
    expect(app.path, DrawerScreen.path);
    expect(sum(tester), due(app));
    await tap(app, 'Count cash');
    expect(sum(tester), Money.of(1500));
    await tester.tap(label('Back'));
    await app.settle();
    await tester.tap(label('Back'));
    await app.settle();
    expect(app.path, Paths.shopMore);
    expect(today(app), isNull);
  });

  testWidgets('money that went to the bank changes what should be there', (tester) async {
    final app = await open(tester);
    await tap(app, 'Opening cash');
    await tester.enterText(find.byType(EditableText).last, '1000');
    await tap(app, 'Save');
    final all = due(app, opening: Money.of(1000));
    expect(sum(tester), all);
    await tap(app, 'Count cash');
    await put(tester, null, '${all.major}');
    await tap(app, 'Close day');
    expect(today(app)!.opening, Money.of(1000));
    expect(today(app)!.verdict, 'Matches');
  });

  testWidgets('a sale in the meantime is told, and nothing typed is lost', (tester) async {
    final app = await open(tester);
    final seen = due(app);
    await tap(app, 'Count cash');
    await put(tester, null, '${seen.major}');
    // On another phone, and this one has not heard of it yet.
    final old = app.all.all(Col.orders).firstWhere((o) => o.isCounter);
    app.all.put(
      Col.orders,
      Order.fromJson({
        ...old.toJson(),
        'id': 'ord_late',
        'createdAt': evening.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
        'payMethod': PayMethod.cash.name,
      }),
    );
    expect(due(app), isNot(seen));
    await tap(app, 'Close day');
    expect(find.textContaining('Expected cash is now ${due(app)}.'), findsOne);
    expect(today(app), isNull);
    expect(sum(tester), seen);
    await app.settle(6000);
  });

  testWidgets('without motion it is open and shut at once', (tester) async {
    final app = await open(tester, lessMotion: true);
    expect(tray, findsNothing);
    await tap(app, 'Count cash');
    expect(tray, findsNWidgets(CashTray.kinds.length));
    await put(tester, null, '${due(app).major}');
    await tap(app, 'Close day');
    expect(tray, findsNothing);
    expect(today(app)!.counted, due(app));
  });

  testWidgets('it is found from the More page and from the reports of the owner', (tester) async {
    final app = await open(tester, path: Paths.shopMore);
    await tap(app, 'Cash drawer');
    expect(app.path, DrawerScreen.path);

    final owner = await open(tester, role: Role.admin, path: Paths.shopReports);
    await tester.scrollUntilVisible(
      find.text('Cash drawer'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(find.text('Cash drawer')), alignment: 0.5);
    await owner.settle();
    await tap(owner, 'Cash drawer');
    expect(owner.path, DrawerScreen.path);
  });

  testWidgets('earlier days say how they went, and more with a tap', (tester) async {
    final app = await open(tester);
    final odd = app.all.all(Col.dayCloses).where((c) => !c.difference.isZero).single;
    expect(find.text('Matches'), findsNWidgets(5));
    await tap(app, 'See all');
    expect(find.text('Matches'), findsNWidgets(13));
    expect(find.text(odd.note), findsNothing);
    await Scrollable.ensureVisible(tester.element(find.text(odd.verdict)), alignment: 0.5);
    await app.settle();
    await tap(app, odd.verdict);
    expect(find.text(odd.note), findsOne);
    expect(find.text('Counted'), findsOne);
    expect(find.text('${odd.counted}'), findsWidgets);
  });

  testWidgets('a day without a count is named, but none before the first', (tester) async {
    await open(
      tester,
      prepare: (db) {
        for (final c in [...db.all(Col.dayCloses)]) {
          final gone = c.day.isBefore(DateTime(2026, 6, 14)) || c.day.day == 16;
          if (gone) db.remove(Col.dayCloses, c.id);
        }
      },
    );
    expect(find.text('Matches'), findsNWidgets(3));
    expect(find.text('Not counted'), findsOne);
    expect(find.text('See all'), findsNothing);
  });

  test('the table for the books has a row for each evening, the oldest first', () {
    DayClose on(int day, int counted) => DayClose(
      id: 'day_$day',
      day: DateTime(2026, 6, day),
      since: DateTime(2026, 6, day - 1, 22),
      opening: Money.of(100),
      sales: Money.of(50),
      counted: Money.of(counted),
      at: DateTime(2026, 6, day, 22),
    );
    final [head, first, second] = drawerTable([on(9, 150), on(8, 130)]);
    expect((first.first, second.first), ('2026-06-08', '2026-06-09'));
    expect(first[head.indexOf('Difference')], Money.of(-20));
    expect(second[head.indexOf('Difference')], Money.zero);
  });

  group('the page', () {
    for (final (name, size, text, dark) in [
      ('a small phone with large text', const Size(320, 640), 2.0, true),
      ('a small phone', const Size(320, 640), 1.0, false),
      ('a phone with large text', phone, 2.0, false),
      ('a tablet', const Size(834, 1112), 1.3, false),
    ]) {
      testWidgets('fits $name', (tester) async {
        final app = await startApp(
          tester,
          role: Role.shopkeeper,
          path: DrawerScreen.path,
          size: size,
          text: text,
          dark: dark,
          now: evening,
        );
        await tap(app, 'Count cash');
        await tester.enterText(find.byType(EditableText).first, '9999');
        await app.settle();
        FocusManager.instance.primaryFocus!.unfocus();
        await app.settle();
        for (var i = 0; i < 8; i++) {
          expect(tester.takeException(), isNull, reason: '$i screens down');
          await tester.drag(find.byType(AppPage).last, Offset(0, -size.height * 0.4));
          await app.settle(300);
        }
      });
    }

    testWidgets('can be used by touch and by ear', (tester) async {
      final app = await open(tester, lessMotion: true);
      for (final next in ['Count cash', null]) {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        if (next != null) await tap(app, next);
      }
    });
  });
}
