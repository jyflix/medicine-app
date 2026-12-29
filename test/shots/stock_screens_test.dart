import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/stock/bill.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/lossy_server.dart';

const _small = Size(320, 640), _tablet = Size(834, 1112), _wide = Size(1112, 834);

void main() {
  setUpAll(loadFonts);

  /// The page from top to bottom, one screen after another.
  Future<void> scrolled(WidgetTester tester, String name, int screens, {double by = 560}) async {
    await shot(tester, name);
    for (var i = 2; i <= screens; i++) {
      await tester.drag(find.byType(CustomScrollView).last, Offset(0, -by));
      for (var step = 0; step < 6; step++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await shot(tester, '${name}_$i');
    }
  }

  /// Brings [what] on the screen and taps it.
  Future<void> press(TestApp app, Finder what, [int ms = 1200]) async {
    final tester = app.tester;
    for (var i = 0; i < 20 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -200));
      await app.settle(200);
    }
    if (Scrollable.maybeOf(tester.element(what.first)) != null) {
      await tester.ensureVisible(what.first);
      await app.settle(400);
    }
    await tester.tap(what.first);
    await app.settle(ms);
  }

  Finder spoken(String start) => find.bySemanticsLabel(RegExp('^${RegExp.escape(start)}'));

  /// Everything the counter goes through, as pictures.
  Future<void> sale(TestApp app, String tail) async {
    final tester = app.tester;
    await shot(tester, 'stock_till_empty_$tail');
    for (final name in ['Paracetamol 650', 'ORS orange', 'Vitamin C 500']) {
      final tile = spoken('Add $name');
      if (tile.evaluate().isNotEmpty) await press(app, tile, 400);
    }
    await app.settle();
    await shot(tester, 'stock_till_bill_$tail');
    await tester.enterText(find.byType(TextField), 'para');
    await app.settle();
    await shot(tester, 'stock_till_search_$tail');
    await tester.enterText(find.byType(TextField), '8900412498612');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await app.settle();
    await shot(tester, 'stock_till_ready_$tail');
    await press(app, find.text('Take payment'));
    await shot(tester, 'stock_till_rx_$tail');
    await press(app, find.text('Mark as checked'));
    await shot(tester, 'stock_till_pay_$tail');
    await press(app, find.text('UPI'));
    await shot(tester, 'stock_till_upi_$tail');
    await press(app, find.text('Cash'));
    await press(app, find.text('₹200'));
    await shot(tester, 'stock_till_change_$tail');
    await press(app, find.text('Mark as paid'), 2600);
    await shot(tester, 'stock_till_done_$tail');
    await press(app, find.text('New sale'), 1600);
    await shot(tester, 'stock_till_next_$tail');
  }

  for (final dark in [false, true]) {
    final tail = dark ? 'dark' : 'light';
    testWidgets('shelves $tail', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock, dark: dark);
      await scrolled(tester, 'stock_list_$tail', 2);
      for (final (label, name) in [
        ('Low stock', 'low'),
        ('Expired', 'expired'),
        ('Hidden', 'hidden'),
      ]) {
        await press(app, find.bySemanticsLabel(RegExp('^$label(, [0-9]+)?\$')));
        await shot(tester, 'stock_${name}_$tail');
      }
    });
    testWidgets('product $tail', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock, dark: dark);
      await app.push(Paths.shopProduct('paracetamol-650'));
      await scrolled(tester, 'stock_product_$tail', 3);
      await tester.tap(find.text('Add stock'));
      await app.settle();
      await shot(tester, 'stock_add_$tail');
      app.router.pop();
      await app.settle();
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 900));
      await app.settle();
      await tester.tap(find.text('KVP8804'));
      await app.settle();
      await shot(tester, 'stock_count_$tail');
      app.router.pop();
      await app.settle();
      await press(app, find.text('Reviews'));
      await shot(tester, 'stock_reviews_$tail');
      while (find.text('Report').evaluate().isNotEmpty) {
        await press(app, find.text('Report'));
        await press(app, find.text('Wrong about a medicine'));
        await press(app, find.text('Send report'), 5200);
      }
      await shot(tester, 'stock_reviews_none_$tail');
      app.router.pop();
      await app.settle();
      await shot(tester, 'stock_reviews_left_$tail');
    });
    testWidgets('buying $tail', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock, dark: dark);
      await press(app, find.text('Order list'));
      await scrolled(tester, 'stock_order_$tail', 2);
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 900));
      await app.settle();
      await press(app, find.text('Home first aid kit'));
      await shot(tester, 'stock_order_many_$tail');
    });
    testWidgets('edit $tail', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock, dark: dark);
      await app.push(Paths.editProduct('paracetamol-650'));
      await shot(tester, 'stock_edit_$tail');
      for (final part in [
        'Basics',
        'Price and tax',
        'Colours and photo',
        'Stock',
        'Prescription',
        'For customers',
      ]) {
        await press(app, find.text(part));
        await shot(tester, 'stock_edit_${part.toLowerCase().split(' ').first}_$tail');
        if (part == 'Prescription') {
          await press(app, find.text('Schedule H1'));
          await shot(tester, 'stock_edit_schedule_$tail');
          await press(app, find.text('Without prescription'));
        }
        await press(app, find.text(part));
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 900));
        await app.settle();
      }
      app.router.pop();
      await app.settle();
      await app.push(Paths.newProduct);
      await scrolled(tester, 'stock_new_$tail', 3);
    });
    testWidgets('categories $tail', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock, dark: dark);
      await app.push(Paths.shopCategories);
      await shot(tester, 'stock_categories_$tail');
      await tester.tap(find.text('Stomach'));
      await app.settle();
      await shot(tester, 'stock_category_$tail');
    });
    testWidgets('counter $tail', (tester) async {
      await sale(
        await startApp(tester, role: Role.shopkeeper, path: Paths.shopCounter, dark: dark),
        tail,
      );
    });
  }

  /// What does not happen every day, but has to look right when it does.
  Future<void> rarely(TestApp app, String tail) async {
    final tester = app.tester;
    final bill = app.container.read(counterBillProvider.notifier);
    Future<void> type(String label, String words) async {
      final field = find.byWidgetPredicate((w) => w is AppField && w.label == label);
      await tester.ensureVisible(field);
      await app.settle(300);
      await tester.enterText(field, words);
      await app.settle();
    }

    // The other till sells some of what is on this bill.
    final para = app.all.get(Col.products, 'paracetamol-650');
    bill.restore(CounterBill(items: {para.id: para.stock, 'ors-orange': 2}));
    app.as(app.person(Role.admin).id, 'counterSale', {
      'items': [CartItem(productId: para.id, qty: 3).toJson()],
      'method': PayMethod.cash.name,
    });
    await app.settle();
    await shot(tester, 'stock_state_short_$tail');
    // The connection goes just when the sale is rung up.
    bill.restore(const CounterBill(items: {'ors-orange': 2, 'paracetamol-650': 1}));
    await app.settle();
    await press(app, find.text('Take payment'));
    final engine = app.backend.engine;
    final inner = LocalBackend.inMemory(
      engine.db,
      engine.vault,
      clock: app.container.read(clockProvider),
    );
    await inner.signIn(demoLogins[Role.shopkeeper]!, demoPassword);
    final server = LossyServer(inner)..faults.add(const AppFault('no-answer', 'No answer came.'));
    app.container.read(backendProvider.notifier).use(server).ignore();
    await app.settle();
    if (find.text('Take payment').evaluate().isNotEmpty) {
      await press(app, find.text('Take payment'));
    }
    await press(app, find.text('Mark as paid'), 5200);
    await shot(tester, 'stock_state_unsure_$tail');
    await press(app, find.text('Try again'), 2600);
    await press(app, find.text('Undo sale'));
    await press(app, find.text('Wrong item'));
    await press(app, find.widgetWithText(CapsuleButton, 'Undo this sale'), 5200);
    await shot(tester, 'stock_state_undone_$tail');
    // Products that need a second look.
    await app.go(Paths.shopStock);
    await app.push(Paths.editProduct(para.id));
    await press(app, find.text('Price and tax'));
    await type('Your price', '35');
    await shot(tester, 'stock_state_over_$tail');
    app.router.go(Paths.shopStock);
    await app.settle();
    await app.push(Paths.newProduct);
    await type('Name', 'Paracetamol 650');
    await shot(tester, 'stock_state_twin_$tail');
    await press(app, find.text('Stock').last);
    await press(app, find.text('It is on the shelf already'));
    await shot(tester, 'stock_state_opening_$tail');
    await press(app, find.text('Add product'));
    await shot(tester, 'stock_state_missing_$tail');
  }

  for (final dark in [false, true]) {
    final tail = dark ? 'dark' : 'light';
    testWidgets('rare moments $tail', (tester) async {
      await rarely(
        await startApp(tester, role: Role.shopkeeper, path: Paths.shopCounter, dark: dark),
        tail,
      );
    });
  }

  testWidgets('the counter on a small phone with large letters', (tester) async {
    await sale(
      await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopCounter,
        size: _small,
        text: 2,
        lessMotion: true,
      ),
      'small',
    );
  });

  testWidgets('the shelves on a small phone with large letters', (tester) async {
    final app = await startApp(
      tester,
      role: Role.shopkeeper,
      path: Paths.shopStock,
      size: _small,
      text: 2,
      lessMotion: true,
    );
    await scrolled(tester, 'stock_list_small', 2, by: 420);
    await app.push(Paths.shopProduct('paracetamol-650'));
    await scrolled(tester, 'stock_product_small', 4, by: 420);
    app.router.pop();
    await app.settle();
    await app.push(Paths.editProduct('paracetamol-650'));
    await shot(tester, 'stock_edit_small');
    await press(app, find.text('Price and tax'));
    await shot(tester, 'stock_edit_small_2');
    app.router.pop();
    await app.settle();
    await app.push(Paths.shopCategories);
    await shot(tester, 'stock_categories_small');
    app.router.pop();
    await app.settle();
    await press(app, find.text('Order list'));
    await scrolled(tester, 'stock_order_small', 3, by: 420);
  });

  testWidgets('on a tablet', (tester) async {
    final app = await startApp(
      tester,
      role: Role.shopkeeper,
      path: Paths.shopStock,
      size: _tablet,
      scale: 1,
    );
    await shot(tester, 'stock_list_tablet');
    await app.push(Paths.shopProduct('paracetamol-650'));
    await shot(tester, 'stock_product_tablet');
    app.router.pop();
    await app.settle();
    await app.push(Paths.newProduct);
    await shot(tester, 'stock_new_tablet');
  });

  for (final (name, size) in [('tablet', _tablet), ('wide', _wide)]) {
    testWidgets('the counter on a $name', (tester) async {
      await sale(
        await startApp(
          tester,
          role: Role.shopkeeper,
          path: Paths.shopCounter,
          size: size,
          scale: 1,
        ),
        name,
      );
    });
  }

  /// A sale that is paid and waits for "Mark as paid".
  Future<TestApp> paid(WidgetTester tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopCounter);
    for (final code in ['8900412569091', '8900412569091']) {
      await tester.enterText(find.byType(TextField), code);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await app.settle(500);
    }
    await tester.tap(spoken('Add ORS').first);
    await app.settle();
    await press(app, find.text('Take payment'));
    await press(app, find.text('₹100'));
    return app;
  }

  testWidgets('film of the bill printing', (tester) async {
    await paid(tester);
    await tester.tap(find.text('Mark as paid'));
    await tester.pump();
    await filmstrip(tester, 'stock_film_print', const [
      100, 300, 500, 700, 900, 1100, 1300, 1500, 1700, 2000, 2400, 3000, //
    ]);
  });

  testWidgets('film of the bill tearing off', (tester) async {
    final app = await paid(tester);
    await press(app, find.text('Mark as paid'), 3200);
    await tester.tap(find.text('New sale'));
    await tester.pump();
    await filmstrip(tester, 'stock_film_tear', const [
      50, 120, 180, 240, 300, 360, 420, 500, 600, 700, 850, 1200, //
    ]);
  });

  testWidgets('film of pulling the bill', (tester) async {
    final app = await paid(tester);
    await press(app, find.text('Mark as paid'), 3200);
    final hand = await tester.startGesture(const Offset(195, 330));
    for (var i = 0; i < 4; i++) {
      await hand.moveBy(const Offset(4, 30));
      await tester.pump(const Duration(milliseconds: 32));
      await shot(tester, 'stock_film_pull_$i');
    }
    await hand.up();
    await tester.pump();
    await filmstrip(tester, 'stock_film_pulled', const [60, 120, 200, 300, 450, 700]);
  });

  testWidgets('film of a pack opening its page', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -260));
    await app.settle();
    await tester.tap(find.text('Amlodipine 5').first);
    await tester.pump();
    await filmstrip(tester, 'stock_film_open', const [40, 100, 160, 220, 280, 340, 420, 700]);
  });

  testWidgets('film of a pack being repainted', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);
    await app.push(Paths.editProduct('paracetamol-650'));
    await press(app, find.text('Colours and photo'));
    await tester.tap(find.bySemanticsLabel('Red').first);
    await tester.pump();
    await filmstrip(tester, 'stock_film_paint', const [40, 120, 200, 300, 420, 700]);
  });

  testWidgets('film of packs dropping onto the bill', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopCounter);
    await app.settle(1000);
    await tester.tap(spoken('Add ORS orange'));
    await filmstrip(tester, 'stock_film_add', const [
      0, 40, 80, 120, 160, 200, 240, 280, 320, 400, 520, 700, //
    ]);
    await tester.tap(spoken('Add Paracetamol 650, Kolvanta'));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.tap(spoken('Add ORS orange'));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.tap(spoken('Add ORS orange'));
    await filmstrip(tester, 'stock_film_add_more', const [0, 60, 120, 180, 240, 300, 400, 600]);
    await tester.enterText(find.byType(TextField), 'vitamin');
    await app.settle();
    await tester.tap(find.textContaining('Vitamin C').first);
    await filmstrip(tester, 'stock_film_choose', const [0, 40, 80, 120, 160, 200, 260, 400]);
  });

  /// From the letter of the maker to the last person who has to hear of it.
  testWidgets('a batch that is called back', (tester) async {
    for (final (name, size, text, dark) in [
      ('light', const Size(390, 844), 1.0, false),
      ('dark', const Size(390, 844), 1.0, true),
      ('large', _small, 2.0, false),
      ('wide', _wide, 1.0, false),
    ]) {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopStock,
        size: size,
        text: text,
        dark: dark,
        scale: 1,
      );
      for (final (who, phone) in [('Nazia', '55501 23456'), ('Salim Khan', '55501 23457')]) {
        app.as(app.person(Role.admin).id, 'counterSale', {
          'items': [const CartItem(productId: 'paracetamol-650', qty: 2).toJson()],
          'method': PayMethod.cash.name,
          'customerName': who,
          'customerPhone': phone,
        });
      }
      await app.push(Paths.shopProduct('paracetamol-650'));
      await press(app, find.text('KVP9457'));
      await shot(tester, 'stock_recall_count_$name');
      await press(app, find.text('Recalled'));
      await shot(tester, 'stock_recall_ask_$name');
      await press(app, find.text('May be too weak'));
      final recall = find.widgetWithText(CapsuleButton, 'Recall batch');
      await tester.ensureVisible(recall);
      await app.settle(400);
      await shot(tester, 'stock_recall_ready_$name');
      await press(app, recall, 1600);
      await shot(tester, 'stock_recall_page_$name');
      await app.settle(5000);
      await press(app, find.text('KVP9457'));
      await shot(tester, 'stock_recall_left_$name');
      await press(app, find.text('Nazia'));
      await tester.drag(find.byType(ListView).last, const Offset(0, -320));
      await app.settle(800);
      await shot(tester, 'stock_recall_people_$name');
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -900));
        await app.settle(600);
      }
      await tester.tap(find.textContaining('without phone number'));
      await app.settle(800);
      await shot(tester, 'stock_recall_end_$name');
      final undo = find.widgetWithText(CapsuleButton, 'Undo recall');
      await press(app, undo);
      await shot(tester, 'stock_recall_sure_$name');
      await press(app, undo.last, 1600);
      await shot(tester, 'stock_recall_freed_$name');
    }
  });

  /// Somebody the shop knows: found by three letters, their usual on the bill with one tap.
  testWidgets('a regular at the till', (tester) async {
    for (final (name, size, text, dark) in [
      ('light', const Size(390, 844), 1.0, false),
      ('dark', const Size(390, 844), 1.0, true),
      ('small', _small, 1.0, false),
      ('large', _small, 2.0, false),
      ('wide', const Size(1024, 768), 1.0, false),
    ]) {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopCounter,
        size: size,
        text: text,
        dark: dark,
        scale: 1,
      );
      await shot(tester, 'stock_regular_nobody_$name');
      await press(app, find.text('Add customer'));
      // Somebody whose number nobody has checked yet.
      await tester.enterText(find.byType(TextField).last, 'adit');
      await app.settle(700);
      await press(app, find.text('Aditya Bose'));
      await shot(tester, 'stock_is_it_them_$name');
      await tester.tap(spoken('Close').last);
      await app.settle(700);
      await tester.enterText(find.byType(TextField).last, 'ana');
      await app.settle(700);
      await shot(tester, 'stock_regular_find_$name');
      await tester.tap(find.text('Ananya Rao'));
      if (name == 'light') {
        await filmstrip(tester, 'stock_film_regular', const [
          0, 80, 160, 240, 320, 400, 480, 560, 640, 760, 900, 1100, //
        ], columns: 6);
      }
      await app.settle(1500);
      await shot(tester, 'stock_regular_known_$name');
      await press(app, find.text('Add usual'), 0);
      if (name == 'light') {
        await filmstrip(tester, 'stock_film_usual', const [
          0, 80, 160, 240, 320, 400, 480, 560, 640, 760, 900, 1100, //
        ], columns: 6);
      }
      await app.settle(1800);
      await shot(tester, 'stock_regular_usual_$name');
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -460));
      await app.settle(600);
      await shot(tester, 'stock_regular_bill_$name');
      await press(app, find.text('Prescription'));
      await shot(tester, 'stock_regular_whom_$name');
      await press(app, find.text('Not now'));
    }
  });

  /// What a pack cost: in a delivery, where nothing is left of the price, and put right later.
  /// After "Next" the cursor is in the same field again, for the next product.
  testWidgets('a box that is unpacked', (tester) async {
    for (final (name, size, text) in [
      ('light', const Size(390, 844), 1.0),
      ('large', _small, 2.0),
    ]) {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopStock,
        size: size,
        text: text,
        scale: 1,
      );
      await press(app, find.text('Receive'));
      await press(app, find.widgetWithText(AppField, 'Batch number'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await app.settle(500);
      for (final typed in ['CAL7711', '0828', '40']) {
        tester.testTextInput.enterText(typed);
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await app.settle(700);
      }
      await shot(tester, 'stock_box_next_$name');
      tester.view.viewInsets = FakeViewPadding.zero;
    }
  });

  testWidgets('what a pack cost', (tester) async {
    for (final (name, size, text, dark) in [
      ('light', const Size(390, 844), 1.0, false),
      ('dark', const Size(390, 844), 1.0, true),
      ('small', _small, 1.0, false),
      ('large', _small, 2.0, false),
    ]) {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopStock,
        size: size,
        text: text,
        dark: dark,
        scale: 1,
      );
      await app.push(Paths.shopProduct('paracetamol-650'));
      await press(app, find.text('Add stock'));
      final field = find.byWidgetPredicate((w) => w is MoneyField);
      await tester.ensureVisible(field);
      await app.settle(400);
      await shot(tester, 'stock_cost_add_$name');
      await tester.enterText(
        find.descendant(of: field, matching: find.byType(EditableText)),
        '29.50',
      );
      await app.settle(600);
      await shot(tester, 'stock_cost_loses_$name');
      app.router.pop();
      await app.settle();
      await press(app, find.text('KVP8804'));
      await shot(tester, 'stock_cost_batch_$name');
      await press(app, find.text('Cost per pack'));
      await shot(tester, 'stock_cost_right_$name');
      app.router.pop();
      await app.settle();
      app.router.pop();
      await app.settle();
    }
  });

  testWidgets('film of a batch being recalled', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock, scale: 1);
    await app.push(Paths.shopProduct('paracetamol-650'));
    await press(app, find.text('KVP8804'));
    await tester.tap(find.text('Recalled'));
    await filmstrip(tester, 'stock_film_recall_ask', const [0, 60, 120, 180, 240, 320]);
    await press(app, find.text('May be too weak'));
    final recall = find.widgetWithText(CapsuleButton, 'Recall batch');
    await tester.ensureVisible(recall);
    await app.settle(400);
    await tester.tap(recall);
    await filmstrip(tester, 'stock_film_recall', const [
      0, 80, 160, 240, 320, 400, 480, 560, 640, 720, 800, 900, //
    ]);
    await app.settle(5000);
  });

  /// What the register wants to know about a medicine on a strict list.
  testWidgets('the doctor of a strict medicine', (tester) async {
    for (final (name, size, text, dark) in [
      ('light', const Size(390, 844), 1.0, false),
      ('dark', const Size(390, 844), 1.0, true),
      ('large', _small, 2.0, false),
    ]) {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopCounter,
        size: size,
        text: text,
        dark: dark,
        scale: 1,
      );
      app.container
          .read(counterBillProvider.notifier)
          .restore(const CounterBill(items: {'paracetamol-650': 1, 'cefixime-200': 2}));
      await app.settle(1000);
      await shot(tester, 'stock_strict_bill_$name');
      await tester.tap(find.text('Take payment'));
      await app.settle(1000);
      await press(app, find.text('Mark as checked'));
      await shot(tester, 'stock_strict_$name');
      await press(app, find.text('Not now'));
    }
  });

  /// Bills that wait beside the one at the counter, wherever there is little room for them.
  testWidgets('bills on hold', (tester) async {
    for (final (name, size, text, dark) in [
      ('dark', const Size(390, 844), 1.0, true),
      ('small', _small, 1.0, false),
      ('large', _small, 2.0, false),
      ('wide', _wide, 1.0, true),
    ]) {
      final app = await startApp(
        tester,
        role: Role.shopkeeper,
        path: Paths.shopCounter,
        size: size,
        text: text,
        dark: dark,
        scale: 1,
      );
      for (final bill in const [
        CounterBill(items: {'paracetamol-650': 2, 'ors-orange': 4}, customer: 'Asha Rao'),
        CounterBill(items: {'ibuprofen-400': 1}),
        CounterBill(items: {'paracetamol-650': 5, 'vitamin-c-500': 40}),
      ]) {
        app.container.read(counterBillProvider.notifier).restore(bill);
        await app.settle(600);
        if (bill.items.length + bill.items.values.first < 7) {
          await press(app, spoken('Hold'));
        }
      }
      await shot(tester, 'stock_aside_$name');
      if (size == _small) {
        await tester.ensureVisible(find.text('Bill'));
        await app.settle();
        await shot(tester, 'stock_aside_${name}_2');
      }
    }
  });

  testWidgets('film of a bill held and opened again', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopCounter);
    final keeper = app.container.read(counterBillProvider.notifier)
      ..restore(
        const CounterBill(items: {'paracetamol-650': 2, 'ors-orange': 4}, customer: 'Asha Rao'),
      );
    await app.settle(1000);
    await tester.tap(spoken('Hold'));
    await filmstrip(tester, 'stock_film_aside', const [
      0, 40, 80, 120, 160, 200, 240, 280, 320, 400, 520, 700, //
    ]);
    keeper.restore(const CounterBill(items: {'ibuprofen-400': 1}));
    await app.settle(1000);
    await tester.tap(spoken('Bill of'));
    await filmstrip(tester, 'stock_film_aside_back', const [
      0, 40, 80, 120, 160, 200, 240, 280, 320, 400, 520, 700, //
    ]);
  });

  testWidgets('film of the amount going along', (tester) async {
    final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopCounter);
    app.container
        .read(counterBillProvider.notifier)
        .restore(const CounterBill(items: {'paracetamol-650': 2, 'ors-orange': 4}));
    await app.settle(1000);
    await tester.tap(find.text('Take payment'));
    await filmstrip(tester, 'stock_film_to_pay', const [
      0, 40, 80, 120, 160, 200, 240, 280, 320, 360, 420, 600, //
    ]);
    await tester.tap(find.bySemanticsLabel('₹200 more'));
    await app.settle();
    await tester.tap(find.text('Mark as paid'));
    await filmstrip(tester, 'stock_film_to_receipt', const [
      0, 40, 80, 120, 160, 200, 240, 280, 320, 360, 420, 600, //
    ]);
    await app.settle(3000);
  });
}
