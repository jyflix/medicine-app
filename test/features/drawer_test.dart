import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/common/layout.dart';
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
    await app.tester.tap(find.text(words));
    await app.settle();
  }

  testWidgets('what is typed adds up, and the drawer says whether it fits', (tester) async {
    final app = await open(tester);
    expect(find.text('${due(app)} should be in it'), findsOne);
    await tap(app, 'Start counting');
    expect(
      tester.widget<EditableText>(find.byType(EditableText).first).focusNode.hasFocus,
      isTrue,
      reason: 'It begins with the largest notes.',
    );

    await put(tester, 500, '2');
    await put(tester, 20, '3');
    expect(tester.widget<RollingMoney>(find.byType(RollingMoney)).value, Money.of(1060));
    await put(tester, null, '${(due(app) - Money.of(1080)).major}');
    expect(find.text('₹20 short'), findsOne);
    expect(find.widgetWithText(AppField, 'Note'), findsNothing, reason: 'Not while they type.');
    await put(tester, 20, '4');
    expect(find.text('It fits'), findsOne);
    await put(tester, 20, '5');
    expect(find.text('₹20 too much'), findsOne);
    // Nothing typed is nothing there.
    await put(tester, 20, '');
    expect(find.text('₹80 short'), findsOne);
  });

  testWidgets('the key on the keyboard leads from tray to tray, on an iPhone too', (tester) async {
    final app = await open(tester);
    await tap(app, 'Start counting');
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
    expect(tester.widget<RollingMoney>(find.byType(RollingMoney)).value, Money.of(1760));
  });

  testWidgets('the day is closed, and can be counted again', (tester) async {
    final app = await open(tester);
    final all = due(app);
    await put(tester, null, '${all.major}');
    await tap(app, 'Close the day');
    expect(find.text('Closed for the day'), findsOne);
    expect(today(app)!.counted, all);
    expect(today(app)!.byName, 'Ravi Shenoy');
    expect(find.byType(CashTray).hitTestable(), findsNothing, reason: 'The drawer is shut.');

    await tap(app, 'Count again');
    expect(find.byType(CashTray).hitTestable(), findsOne);
    expect(
      find.text(wholeTimes('It was counted at 9:40 pm already. This takes its place.')),
      findsOne,
    );
    await put(tester, null, '${(all - Money.of(50)).major}');
    FocusManager.instance.primaryFocus!.unfocus();
    await app.settle();
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(AppField, 'Note'),
        matching: find.byType(EditableText),
      ),
      'Somebody paid later',
    );
    await tap(app, 'Close the day');
    expect(today(app)!.counted, all - Money.of(50));
    expect(today(app)!.note, 'Somebody paid later');
    expect(find.text('₹50 short'), findsOne);
    await tap(app, 'Done');
    expect(app.path, Paths.shopMore);
  });

  testWidgets('money that went to the bank changes what should be there', (tester) async {
    final app = await open(tester);
    await tap(app, 'Before the first sale');
    await tester.enterText(find.byType(EditableText).last, '1000');
    await tap(app, 'Use this sum');
    final all = due(app, opening: Money.of(1000));
    expect(find.text('$all should be in it'), findsOne);
    await put(tester, null, '${all.major}');
    await tap(app, 'Close the day');
    expect(today(app)!.opening, Money.of(1000));
    expect(today(app)!.verdict, 'It fits');
  });

  testWidgets('a sale in the meantime is told, and nothing typed is lost', (tester) async {
    final app = await open(tester);
    final seen = due(app);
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
    await tap(app, 'Close the day');
    expect(find.textContaining('Money came or went while you counted.'), findsOne);
    expect(today(app), isNull);
    expect(tester.widget<RollingMoney>(find.byType(RollingMoney)).value, seen);
    await app.settle(6000);
  });

  testWidgets('without motion it is open and shut at once', (tester) async {
    final app = await open(tester, lessMotion: true);
    expect(find.byType(CashTray).hitTestable(), findsOne);
    await put(tester, 500, '3');
    await tap(app, 'Close the day');
    expect(find.byType(CashTray).hitTestable(), findsNothing);
    expect(today(app)!.counted, Money.of(1500));
  });

  testWidgets('it is found from the More page and from the reports of the owner', (tester) async {
    final app = await open(tester, path: Paths.shopMore);
    expect(find.text('Last counted yesterday, it fitted'), findsOne);
    await tap(app, 'Count the drawer');
    expect(app.path, DrawerScreen.path);

    final owner = await open(tester, role: Role.admin, path: Paths.shopReports);
    await tester.scrollUntilVisible(
      find.text('Count the drawer'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(find.text('Count the drawer')), alignment: 0.5);
    await owner.settle();
    await tap(owner, 'Count the drawer');
    expect(owner.path, DrawerScreen.path);
  });

  testWidgets('only the evenings that did not fit are named', (tester) async {
    final app = await open(tester);
    final odd = app.all.all(Col.dayCloses).where((c) => !c.difference.isZero).single;
    expect(find.text('It fitted on 13 of 14 evenings.'), findsOne);
    expect(find.text(odd.note), findsOne);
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
        await app.tester.tap(find.text('Start counting'));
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
      await open(tester, lessMotion: true);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });
  });
}
