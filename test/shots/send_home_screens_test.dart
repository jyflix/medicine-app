import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/stock/bill.dart';
import 'package:pharmacy/features/stock/send_home_screen.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

const _small = Size(320, 640);

void main() {
  setUpAll(loadFonts);

  Finder field(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is AppField && w.label == label),
    matching: find.byType(EditableText),
  );

  Future<void> reach(TestApp app, Finder what, {double at = 0.5}) async {
    Scrollable.ensureVisible(app.tester.element(what.first), alignment: at).ignore();
    await app.settle(400);
  }

  for (final (name, size, text, dark) in [
    ('light', const Size(390, 844), 1.0, false),
    ('dark', const Size(390, 844), 1.0, true),
    ('small', _small, 1.0, false),
    ('large', _small, 2.0, false),
    ('tablet', const Size(834, 1112), 1.0, false),
  ]) {
    testWidgets('send it home $name', (tester) async {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopCounter,
        size: size,
        text: text,
        dark: dark,
        lessMotion: name == 'large',
        scale: 1,
      );
      app.container
          .read(counterBillProvider.notifier)
          .restore(const CounterBill(items: {'ors-orange': 4, 'azithromycin-500': 1}));
      openSendHome(tester.element(find.byType(Scaffold).last));
      await app.settle();
      await tester.enterText(field('Name'), 'ana');
      await app.settle(700);
      await shot(tester, 'home_who_$name');
      await tester.enterText(field('Name'), 'Sunita Kulkarni');
      await tester.enterText(field('Phone number'), '55501 11223');
      await tester.enterText(field('House and street'), '14, 3rd Cross, HAL Stage');
      await app.settle(500);
      await reach(app, find.byType(PlacePicker), at: 0.8);
      await shot(tester, 'home_where_$name');
      // Somebody whose number nobody has checked yet.
      await tester.enterText(field('Name'), 'adit');
      await app.settle(700);
      await reach(app, find.text('Aditya Bose'));
      await tester.tap(find.text('Aditya Bose'));
      await app.settle(900);
      await shot(tester, 'home_is_it_them_$name');
      await reach(app, find.text('Go on without the account'));
      await tester.tap(find.text('Go on without the account'));
      await app.settle(900);
      await shot(tester, 'home_without_$name');
      await tester.enterText(field('Name'), 'ana');
      await app.settle(700);
      await reach(app, find.text('Ananya Rao'));
      await tester.tap(find.text('Ananya Rao'));
      if (name == 'light') {
        await filmstrip(tester, 'home_film_chosen', const [
          0, 80, 160, 240, 320, 400, 480, 560, 640, 760, 900, 1100, //
        ], columns: 6);
      }
      await app.settle(1400);
      await reach(app, find.text('Who is it for?'), at: 0);
      await shot(tester, 'home_door_$name');
      await reach(app, find.text('When?'), at: 0);
      await shot(tester, 'home_when_$name');
      await reach(app, find.text('₹500'));
      await tester.tap(find.text('₹500'));
      await app.settle(500);
      await shot(tester, 'home_pay_$name');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Send it'));
      await app.settle();
      await shot(tester, 'home_paper_$name');
      await reach(app, find.text('I have seen the prescription'), at: 0.2);
      await tester.tap(find.text('I have seen the prescription'));
      await app.settle();
      await reach(app, find.byType(CapsuleButton).last, at: 1);
      await shot(tester, 'home_all_$name');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Send it'));
      if (name == 'light') {
        await filmstrip(tester, 'home_film_sent', const [
          0, 120, 240, 360, 480, 600, 720, 840, 960, 1080, 1200, 1400, //
        ], columns: 6);
      }
      await app.settle(2000);
      await shot(tester, 'home_sent_$name');
      final order = app.all.all(Col.orders).where((o) => o.byPhone).last;
      await tester.tap(find.widgetWithText(CapsuleButton, 'Done'));
      await app.settle();
      await app.go(Paths.shopOrders);
      await tester.tap(find.bySemanticsLabel(RegExp('^Packing')).first);
      await app.settle();
      await shot(tester, 'home_lists_$name');
      await app.push(Paths.shopOrder(order.id));
      await reach(app, find.text('Tell them this code'));
      await shot(tester, 'home_order_$name');
    });
  }
}
