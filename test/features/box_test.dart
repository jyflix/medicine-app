import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/staff/shelves.dart';
import 'package:pharmacy/features/stock/buying.dart';
import 'package:pharmacy/features/stock/receive_screen.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Ordering from the wholesaler, and unpacking what came.
void main() {
  group('an order that was sent', () {
    testWidgets('leaves the list and waits on the stock page', (tester) async {
      final app = await _shop(tester);
      final before = app.awaited.length;
      await app.press(find.text('Make an order list'));
      final wanted = {for (final l in app.container.read(buyListProvider)) l.product.id: l.qty};
      await app.press(_button('I have ordered this'));
      await tester.enterText(find.byType(EditableText).last, 'Lakeview Pharma Supply');
      await app.press(_button('Save'));
      final sent = app.awaited.last;
      expect({for (final l in sent.lines) l.productId: l.qty}, wanted);
      expect(sent.supplier, 'Lakeview Pharma Supply');
      expect(app.container.read(buyListProvider), isEmpty);
      expect(find.text('Enough of everything'), findsOne);

      // It can be taken back, and then all of it has to be bought again.
      await app.press(find.text('Undo'));
      expect(app.awaited, hasLength(before));
      expect({for (final l in app.container.read(buyListProvider)) l.product.id: l.qty}, wanted);
    });

    testWidgets('that is not coming is back on the list, with a way back', (tester) async {
      final app = await _shop(tester);
      final order = app.awaited.single;
      final coming = order.lines.map((l) => l.productId).toSet();
      bool isWanted() =>
          app.container.read(buyListProvider).any((l) => coming.contains(l.product.id));
      expect(isWanted(), isFalse);
      await app.press(find.text('Unpack the box'));
      await tester.ensureVisible(find.text('This box is not coming'));
      await app.settle(300);
      await tester.tap(find.text('This box is not coming'));
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('Nothing to unpack here'), findsNothing, reason: 'The page just leaves');
      }
      await app.settle();
      expect(find.byType(ReceiveScreen), findsNothing);
      expect(find.text('Unpack the box'), findsNothing);
      expect(isWanted(), isTrue);
      await app.press(find.text('Undo'));
      expect(find.text('Unpack the box'), findsOne);
      expect(isWanted(), isFalse);
      await app.press(find.text('Unpack the box'));
      await app.press(find.text('This box is not coming'));
      await app.settle(8000);
      expect(app.all.find(Col.purchases, order.id), isNull);
    });
  });

  group('a box that came', () {
    testWidgets('is typed in with nothing but "next"', (tester) async {
      final app = await _shop(tester);
      final order = app.awaited.single;
      final [first, second, third] = order.lines;
      final before = {for (final l in order.lines) l.productId: app.inStock(l.productId)};
      await app.press(find.text('Unpack the box'));
      await app.press(_field('Batch number'));
      final spoken = find.semantics.byPredicate((node) => node.flagsCollection.isLiveRegion);
      expect(spoken.evaluate().single.label, first.name);
      await app.type('cal7711');
      await app.type('828');
      expect(find.text('${first.qty} of CAL7711, until Aug 2028'), findsOne);
      await app.type(null);
      expect(_field('Batch number'), _isIn);
      expect(spoken.evaluate().single.label, second.name, reason: 'the cursor is where it was');
      // Nothing typed means that it was not in the box.
      await app.press(_button('Not in the box'));
      expect(
        find.descendant(
          of: find.ancestor(of: find.text(second.name), matching: find.byType(PanelRow)),
          matching: find.textContaining('Not in the box'),
        ),
        findsOne,
      );
      await app.type('INS5520');
      await app.type('0927');
      await app.type('6');
      await app.press(_button('Put it on the shelves'));
      expect(find.byType(ReceiveScreen), findsNothing);
      expect(app.inStock(first.productId), before[first.productId]! + first.qty);
      expect(app.inStock(second.productId), before[second.productId]);
      expect(app.inStock(third.productId), before[third.productId]! + 6);
      expect(app.batch(first.productId, 'CAL7711').expiry, DateTime(2028, 8, 31));
      expect(
        find.textContaining('Still missing: ${second.name} and ${third.name}'),
        findsOne,
        reason: 'Only 6 of ${third.qty} came',
      );
      expect(find.text('Unpack the box'), findsNothing);
      expect(
        app.container.read(buyListProvider).map((l) => l.product.id),
        contains(second.productId),
      );
    });

    testWidgets('says what is wrong before anything is sent', (tester) async {
      final app = await _shop(tester);
      final order = app.awaited.single, first = order.lines.first;
      await app.press(find.text('Unpack the box'));
      await app.press(_button('Put it on the shelves'));
      expect(find.text('Enter at least one product that was in the box.'), findsOne);
      await app.press(_field('Batch number'));
      await app.type('CAL7711');
      await app.type('0320');
      expect(find.text('This batch has already expired.'), findsOne);
      // It stays with the product, whichever way one tries to go on.
      await app.type(null);
      expect(_field('Good until'), _isIn);
      await app.press(_button('Put it on the shelves'));
      expect(find.byType(ReceiveScreen), findsOne);
      expect(app.awaited, hasLength(1));
      await app.press(_field('Good until'));
      await app.type('13');
      expect(find.text('This batch has already expired.'), findsNothing);
      await app.type(null);
      expect(find.text('Enter the month and year on the pack, such as 07/27.'), findsOne);
      await app.type('0828');
      await app.type('0');
      expect(find.text('Enter how many packs came.'), findsOne);
      await app.type('${first.qty}');
      expect(find.text('Enter how many packs came.'), findsNothing);
    });

    testWidgets('can hold two batches, and something nobody ordered', (tester) async {
      final app = await _shop(tester);
      final first = app.awaited.single.lines.first;
      await app.press(find.text('Unpack the box'));
      await app.press(_field('Batch number'));
      await app.type('CAL7711');
      await app.type('0828');
      await tester.enterText(_field('Packs'), '30');
      await app.press(find.text('Another batch'));
      expect(app.text('Packs'), '${first.qty - 30}', reason: 'The rest of them');
      expect(_button('Not in the box'), findsNothing, reason: 'One batch of it was');
      await app.type('CAL8020');
      await app.type('0129');

      await app.press(find.text('Something else was in the box'));
      await tester.enterText(find.byType(EditableText).last, 'paracetamol 650');
      await app.settle(600);
      // Three companies make it. The first one is the one that sells best.
      await app.press(find.text('Paracetamol 650').first);
      final shelf = app.all.get(Col.products, 'paracetamol-650');
      expect(find.text('${shelf.pack}, ${shelf.maker}'), findsOne);
      final known = shelf.batches.last;
      // A batch that is on the shelf already brings its month along.
      await app.type(known.batchNo.toLowerCase());
      expect(app.text('Good until'), isNotEmpty);
      expect(_field('Packs'), _isIn);
      await app.type('5');
      await app.press(_button('Put it on the shelves'));
      expect(app.batch(first.productId, 'CAL7711').qty, 30);
      expect(app.batch(first.productId, 'CAL8020').qty, first.qty - 30);
      expect(app.batch(shelf.id, known.batchNo).qty, known.qty + 5);
      expect(app.batch(shelf.id, known.batchNo).expiry, known.expiry);
    });

    testWidgets('keeps what a pack cost, for whoever wants to know', (tester) async {
      final app = await _shop(tester);
      final [first, _, third] = app.awaited.single.lines;
      final last = app.all.get(Col.products, first.productId).lastCost!;
      await app.press(find.text('Unpack the box'));
      expect(find.textContaining('Bought for'), findsNothing);
      await app.press(_field('Batch number'));
      await app.type('CAL7711');
      await app.type('0828');
      await app.press(find.text('Bought for $last a pack'));
      expect(_field('Bought for, per pack'), _isIn);
      await app.type('41.5');
      expect(_field('Batch number'), _isIn, reason: 'On to the next product');
      await app.press(_button('Not in the box'));
      // Whoever has asked for it once gets it with every product.
      await app.type('INS5520');
      await app.type('0927');
      await app.type(null);
      expect(_field('Bought for, per pack'), _isIn);
      await app.press(_button('Put it on the shelves'));
      expect(app.batch(first.productId, 'CAL7711').cost, const Money(4150));
      expect(app.all.get(Col.products, first.productId).lastCost, const Money(4150));
      expect(
        app.batch(third.productId, 'INS5520').cost,
        app.all.get(Col.products, third.productId).lastCost,
      );
    });

    testWidgets('does not bring back a batch that was recalled', (tester) async {
      final app = await _shop(tester);
      final first = app.all.get(Col.products, 'insulin-30-70');
      final bad = first.batches.last;
      app.as('usr_ravi', 'recallBatch', {
        'id': first.id,
        'batchNo': bad.batchNo,
        'reason': 'The seal is not tight.',
      });
      await app.press(find.text('Unpack the box'));
      await app.press(find.text(first.name));
      await app.type(bad.batchNo);
      await app.type(null);
      expect(find.textContaining('is recalled'), findsOne);
      expect(_field('Batch number'), _isIn);
      expect(app.text('Batch number'), bad.batchNo);
    });

    testWidgets('that somebody else has unpacked says so', (tester) async {
      final app = await _shop(tester);
      final order = app.awaited.single;
      await app.press(find.text('Unpack the box'));
      app.as('usr_ravi', 'receiveStock', {
        'purchaseId': order.id,
        'items': [
          {
            'productId': order.lines.first.productId,
            'batch': StockBatch(batchNo: 'X1', expiry: DateTime(2028, 8, 31), qty: 1).toJson(),
          },
        ],
      });
      await app.settle();
      expect(find.text('Nothing to unpack here'), findsOne);
      await app.press(_button('Back to the stock'));
      expect(find.byType(ReceiveScreen), findsNothing);
    });

    testWidgets('is not lost by a tap on Back', (tester) async {
      final app = await _shop(tester);
      await app.press(find.text('Unpack the box'));
      await app.press(_field('Batch number'));
      await app.type('CAL7711');
      await tester.binding.handlePopRoute();
      await app.settle();
      expect(find.byType(ReceiveScreen), findsOne);
    });

    for (final (name, dark, text, size) in const [
      ('in the dark', true, 1.0, phone),
      ('in large letters on a small phone', false, 2.0, Size(320, 640)),
      ('on a tablet', false, 1.0, Size(820, 1180)),
    ]) {
      testWidgets('fits $name', (tester) async {
        final app = await startApp(
          tester,
          role: Role.shopkeeper,
          path: Paths.shopStock,
          dark: dark,
          text: text,
          size: size,
        );
        final second = app.awaited.single.lines[1].name;
        final number = _field(text > 1 ? 'Batch' : 'Batch number');
        await app.press(find.text('Unpack the box'));
        await app.press(number);
        tester.view.viewInsets = FakeViewPadding(bottom: 250 * tester.view.devicePixelRatio);
        await app.settle(400);
        await app.type('CAL7711');
        await app.type('0320');
        expect(find.text('This batch has already expired.'), findsOne);
        await app.press(_field('Good until'));
        await app.type('0828');
        await app.type(null);
        await app.settle();
        expect(number, _isIn);
        final desk = find.ancestor(of: number, matching: find.byType(Panel));
        final name = find.descendant(of: desk, matching: find.text(second));
        expect(name.hitTestable(), findsOne, reason: 'whose batch is typed next');
        expect(tester.takeException(), isNull);
      });
    }
  });
}

Future<TestApp> _shop(WidgetTester tester) =>
    startApp(tester, role: Role.shopkeeper, path: Paths.shopStock);

Finder _button(String label) => find.widgetWithText(CapsuleButton, label);

Finder _field(String label) =>
    find.descendant(of: find.widgetWithText(AppField, label), matching: find.byType(EditableText));

/// The field somebody is typing in.
final _isIn = predicate<Finder>(
  (field) => (field.evaluate().single.widget as EditableText).focusNode.hasFocus,
  'has the cursor',
);

extension on TestApp {
  List<Purchase> get awaited => container.read(awaitedProvider);

  int inStock(String id) => all.get(Col.products, id).batches.fold(0, (sum, b) => sum + b.qty);

  StockBatch batch(String id, String no) =>
      all.get(Col.products, id).batches.firstWhere((b) => b.batchNo == no);

  String text(String label) => tester.widget<EditableText>(_field(label)).controller.text;

  Future<void> press(Finder what) async {
    // A message from before may still lie over the top of the page.
    if (what.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(what);
      await settle(300);
    }
    await tester.tap(what);
    await settle();
  }

  /// Types [words] where the cursor is and goes on with the key for "next". Null only goes on.
  Future<void> type(String? words) async {
    if (words != null) tester.testTextInput.enterText(words);
    await settle(200);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await settle(400);
  }
}
