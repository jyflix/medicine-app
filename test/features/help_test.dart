import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/common/help_bag.dart';
import 'package:pharmacy/features/common/order_choice.dart';
import 'package:pharmacy/features/common/tick_mark.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../kit/services_test.dart' show FakePicker, develop, phoneJpeg;
import '../support/app_harness.dart';

const _ananya = 'usr_ananya';

/// A round button, by what it says to a screen reader.
Finder round(String label) =>
    find.byWidgetPredicate((w) => w is RoundButton && w.label == label, description: label);

extension on TestApp {
  Iterable<Order> get orders => all.all(Col.orders).where((o) => o.customer.id == _ananya);

  /// One that has arrived, with three things in the bag, two packs of the second.
  Order get delivered => all.get(Col.orders, 'help_done');

  Future<void> press(Finder what) async {
    for (var i = 0; i < 14 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -240));
      await settle(300);
    }
    // A sheet lies over the page, which may say the same.
    final target = tester.element(what.last);
    if (Scrollable.maybeOf(target) != null) {
      Scrollable.ensureVisible(target, alignment: 0.5).ignore();
      await settle(200);
    }
    await tester.tap(what.last);
    await settle();
  }

  Future<void> say(String words) => press(find.text(words));

  Future<void> write(String words) async {
    await tester.enterText(find.byType(EditableText).last, words);
    await settle(300);
  }

  /// The question that has just been sent, which is what is on show now.
  ChatThread get sent {
    expect(path, startsWith('/chat/'));
    return all.get(Col.threads, path.split('/').last);
  }

  bool ticked(String name) => tester
      .widget<TickMark>(
        find.descendant(
          of: find.ancestor(of: find.text(name), matching: find.byType(PanelRow)),
          matching: find.byType(TickMark),
        ),
      )
      .on;
}

void main() {
  /// Ananya with one order that arrived half an hour ago.
  void withDelivered(Db db, {List<OrderLine>? lines}) {
    final now = DateTime(2026, 6, 18, 10, 50);
    final like = db
        .all(Col.orders)
        .firstWhere(
          (o) => o.customer.id == _ananya && o.status == OrderStatus.delivered && o.rider != null,
        );
    OrderLine line(String id, int qty) {
      final p = db.get(Col.products, id);
      return like.lines.first.copyWith(
        productId: p.id,
        name: p.name,
        pack: p.pack,
        qty: qty,
        maker: p.maker,
      );
    }

    db.put(
      Col.orders,
      Order.fromJson(
        {
          ...like.toJson(),
          'id': 'help_done',
          'number': 'P-2000',
          'createdAt': now.millisecondsSinceEpoch,
          'updatedAt': now.millisecondsSinceEpoch,
        }..remove('rating'),
      ).copyWith(
        lines:
            lines ?? [line('paracetamol-650', 1), line('vitamin-c-500', 2), line('ors-orange', 1)],
      ),
    );
  }

  Future<TestApp> customer(
    WidgetTester tester, {
    String path = Paths.customerHome,
    void Function(Db db)? prepare,
    DateTime? now,
    bool lessMotion = false,
  }) => startApp(
    tester,
    role: Role.customer,
    path: path,
    prepare: prepare ?? withDelivered,
    now: now,
    lessMotion: lessMotion,
  );

  Future<TestApp> atTheOrder(WidgetTester tester, {bool lessMotion = false, DateTime? now}) async {
    final app = await customer(tester, lessMotion: lessMotion, now: now);
    await app.push(Paths.customerOrder(app.delivered.id));
    return app;
  }

  test('says what is missing or wrong in one line', () {
    const at = Money.zero;
    OrderLine line(String name, int qty, [String maker = '']) => OrderLine(
      productId: '$name$maker',
      name: name,
      pack: 'Strip',
      form: DosageForm.tablet,
      colorA: 0,
      colorB: 0,
      price: at,
      mrp: at,
      qty: qty,
      needsRx: false,
      maker: maker,
    );
    final lines = [line('Zinc 20', 1), line('Vitamin C 500', 2), line('Baby wipes', 3)];
    expect(bagWords(lines, const {}, missing: true), isEmpty);
    expect(bagWords(lines, const {0: 0}, missing: true), isEmpty);
    expect(
      bagWords(lines, const {1: 1, 0: 1}, missing: true),
      'Missing: Zinc 20, Vitamin C 500 (1 of 2)',
    );
    expect(bagWords(lines, const {2: 3}, missing: false), 'Wrong or damaged: Baby wipes (3 of 3)');
    expect(bagWords(lines, const {0: 1}, missing: false, way: 'Too old'), 'Too old: Zinc 20');
    // Two of one name are told apart by who made them.
    expect(
      bagWords(
        [line('Zinc 20', 1, 'Vellaroy'), line('Zinc 20', 1)],
        const {0: 1, 1: 1},
        missing: true,
      ),
      'Missing: Zinc 20 from Vellaroy, Zinc 20',
    );
  });

  group('something is missing', () {
    testWidgets('two taps on the bag say it all, and the chat says what happens next', (
      tester,
    ) async {
      final app = await atTheOrder(tester);
      await app.say('Something wrong with it?');
      await app.say('Something is missing');
      expect(find.text('What was not in the bag?'), findsOne);
      // Nothing chosen yet, and no words either.
      await app.say('Send');
      expect(find.text('Tick what was missing, or write a few words.'), findsOne);

      expect(app.ticked('Vitamin C 500'), isFalse);
      await app.say('Vitamin C 500');
      expect(app.ticked('Vitamin C 500'), isTrue);
      expect(find.text('How many of the 2?'), findsOne);
      final stepper = find.byType(QuantityStepper);
      await tester.tapAt(tester.getCenter(stepper) - const Offset(36, 0));
      await app.settle();
      await app.say('Send');

      final ticket = app.sent;
      expect(ticket.subject, 'Missing: Vitamin C 500 (1 of 2)');
      expect(ticket.messages.single.text, 'Missing: Vitamin C 500 (1 of 2)');
      expect((ticket.topic, ticket.orderId), ('Order', app.delivered.id));
      const next = 'We look at it now. You get the right one or your money back.';
      expect(find.text(next), findsOne);
      expect(find.text('Please send the right one'), findsOne);
      expect(find.text('It works now'), findsNothing);
      // The words make way for the answer.
      app.as('usr_farah', 'sendMessage', {'id': ticket.id, 'text': 'It is on its way.'});
      await app.settle();
      expect(find.text(next), findsNothing);
      expect(find.text('Thank you'), findsOne);

      app.router.pop();
      await app.settle();
      await app.say('Get help with this order');
      expect(find.text('Go on with your question'), findsOne);
    });

    testWidgets('taking all packs off again takes the tick off', (tester) async {
      final app = await atTheOrder(tester);
      await app.say('Something wrong with it?');
      await app.say('Something is missing');
      await app.say('Vitamin C 500');
      final stepper = find.byType(QuantityStepper);
      for (var i = 0; i < 2; i++) {
        await tester.tapAt(tester.getCenter(stepper) - const Offset(36, 0));
        await app.settle(500);
      }
      expect(app.ticked('Vitamin C 500'), isFalse);
      expect(find.text('How many of the 2?'), findsNothing);
    });

    testWidgets('at night it says when somebody looks at it', (tester) async {
      final app = await customer(
        tester,
        now: DateTime(2026, 6, 18, 23),
        prepare: (db) {
          withDelivered(db);
          db.put(Col.settings, db.shop.copyWith(opensAt: 8 * 60, closesAt: 22 * 60));
        },
      );
      await app.push(Paths.customerOrder(app.delivered.id));
      await app.say('Something wrong with it?');
      await app.say('Something is missing');
      await app.say('Vitamin C 500');
      await app.say('Send');
      expect(find.textContaining('We look at it when we open, tomorrow at 8 am.'), findsOne);
    });
  });

  group('something is wrong or damaged', () {
    testWidgets('asks how only once it knows what', (tester) async {
      final app = await atTheOrder(tester);
      await app.say('Something wrong with it?');
      await app.say('Something is wrong or damaged');
      expect(find.text('Broken or leaking'), findsNothing);
      await app.say('Paracetamol 650');
      await app.say('Broken or leaking');
      await app.write('It is wet.');
      await app.say('Send');
      expect(app.sent.subject, 'Broken or leaking: Paracetamol 650');
      expect(app.sent.messages.single.text, 'Broken or leaking: Paracetamol 650\nIt is wet.');
    });

    testWidgets('with one thing in the bag there is nothing to choose', (tester) async {
      final app = await customer(
        tester,
        prepare: (db) {
          withDelivered(db);
          final o = db.get(Col.orders, 'help_done');
          db.put(Col.orders, o.copyWith(lines: [o.lines.first]));
        },
      );
      await app.push(Paths.customerOrder(app.delivered.id));
      await app.say('Something wrong with it?');
      await app.say('Something is wrong or damaged');
      expect(app.ticked('Paracetamol 650'), isTrue);
      expect(find.text('Too old'), findsOne);
      await app.say('Send');
      expect(app.sent.subject, 'Wrong or damaged: Paracetamol 650');
    });

    testWidgets('a photo is enough', (tester) async {
      final real = Photos.picker;
      addTearDown(() => Photos.picker = real);
      Photos.picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
      final app = await atTheOrder(tester);
      await app.say('Something wrong with it?');
      await app.say('Something is wrong or damaged');
      await app.say('Add a photo');
      await tester.tap(find.text('Camera'));
      await develop(tester);
      await app.settle();
      await app.press(round('Remove photo'));
      expect(find.text('Add a photo'), findsOne);
      await app.say('Add a photo');
      await tester.tap(find.text('Camera'));
      await develop(tester);
      await app.settle();
      await app.say('Send');
      expect(app.sent.subject, 'Something is wrong or damaged');
      expect(await app.backend.photo(app.sent.messages.single.photo!), isNotNull);
    });
  });

  testWidgets('it never came needs no other word', (tester) async {
    final app = await atTheOrder(tester);
    await app.say('Get help with this order');
    await app.say('It never came');
    await app.say('Send');
    expect(app.sent.messages.single.text, 'It never came.');
    expect(app.sent.topic, 'Delivery');
    expect(find.textContaining('money back'), findsNothing);
  });

  testWidgets('what cannot wait goes to whoever has the bag', (tester) async {
    final app = await customer(tester);
    final open = app.orders.firstWhere((o) => o.status.isOpen);
    await app.push(Paths.customerOrder(open.id));
    await app.press(round('Get help'));
    expect(find.text('Something is missing'), findsNothing, reason: 'it is not here yet');
    await app.say('It is taking too long');
    expect(app.sent.kind, ThreadKind.order);
    expect(app.sent.orderId, open.id);
  });

  testWidgets('is there at the door as well', (tester) async {
    final app = await customer(tester);
    final open = app.orders.firstWhere((o) => o.status == OrderStatus.pickedUp);
    app.as(open.rider!.id, 'arrive', {'id': open.id});
    await app.push(Paths.customerOrder(open.id));
    expect(find.byType(ArrivalScene), findsOne);
    await app.press(round('Get help'));
    expect(find.text('Help with ${open.number}'), findsOne);
  });

  group('without an order to begin with', () {
    testWidgets('starts with the latest ones and leads back to them', (tester) async {
      final app = await customer(tester, path: Paths.help);
      await app.say('Write to us');
      expect(find.byType(OrderRow), findsExactly(3));
      expect(tester.widget<OrderRow>(find.byType(OrderRow).first).order.status.isOpen, isTrue);
      await app.press(find.textContaining('P-2000'));
      expect(find.text('Order P-2000'), findsOne);
      await app.say('A question about the money');
      await app.write('Why did it cost more?');
      await app.press(round('Back'));
      await app.press(round('Back'));
      expect(find.byType(OrderRow), findsExactly(3));
      // The words are still there.
      await app.say('The app or my account');
      expect(find.text('Why did it cost more?'), findsOne);
      await app.write('My number has changed. What now?');
      await app.say('Send');
      expect(app.sent.subject, 'My number has changed');
      expect((app.sent.topic, app.sent.orderId), ('Account', null));
      expect(find.text('It works now'), findsOne);
      expect(find.text('Please send the right one'), findsNothing);
    });

    testWidgets('names a request by its whole first sentence', (tester) async {
      final app = await customer(tester, path: Paths.help);
      await app.say('Write to us');
      await app.say('Something else');
      // The dot of "Rs." does not end a sentence.
      await app.write('Rs. 50 too much was charged. Why?');
      await app.say('Send');
      expect(app.sent.subject, 'Rs. 50 too much was charged');
    });

    testWidgets('finds any other order', (tester) async {
      final app = await customer(tester, path: Paths.help);
      await app.say('Write to us');
      await app.say('Another order');
      final old = app.orders.firstWhere((o) => o.number == 'P-1400');
      await tester.tap(
        find.descendant(of: find.byType(OrderRow), matching: find.textContaining('P-1400')).last,
      );
      await app.settle();
      expect(find.text('Order P-1400'), findsOne);
      await app.say('A question about the money');
      await app.say('Send');
      expect(find.text('Write a few words, or add a photo.'), findsOne);
      await app.write('I paid twice');
      await app.say('Send');
      expect((app.sent.orderId, app.sent.topic), (old.id, 'Payment'));
    });

    testWidgets('an open order on the help page leads to the same sheet', (tester) async {
      final app = await customer(tester, path: Paths.help);
      final open = app.container.read(openOrdersProvider).first;
      await app.say('Help with ${open.number}');
      expect(find.text('It is taking too long'), findsOne);
      expect(app.path, Paths.help);
    });

    testWidgets('explains why it cannot take more questions, and keeps the words', (tester) async {
      final app = await customer(tester, path: Paths.help);
      for (var i = 0; i < 10; i++) {
        app.as(_ananya, 'openTicket', {'subject': 'No $i', 'text': 'Hello', 'topic': 'Order'});
      }
      await app.settle();
      await app.say('Write to us');
      await app.say('Something else');
      await app.write('One more');
      await app.say('Send');
      expect(find.textContaining('You already have 10 open requests'), findsOne);
      expect(app.path, Paths.help);
      expect(find.text('One more'), findsOne);
    });

    testWidgets('asks before it throws words away', (tester) async {
      final app = await customer(tester, path: Paths.help);
      await app.say('Write to us');
      await app.say('Something else');
      await app.write('One more');
      await app.press(round('Close'));
      expect(find.text('Leave without saving?'), findsOne);
      await app.say('Keep editing');
      expect(find.text('One more'), findsOne);
    });
  });

  group('stars', () {
    StarPicker onThePage(WidgetTester tester) => tester.widget(
      find.byWidgetPredicate((w) => w is StarPicker && w.label == 'Rating for this order'),
    );
    StarPicker inTheSheet(WidgetTester tester, String who) => tester.widget(
      find.byWidgetPredicate((w) => w is StarPicker && w.label == 'Rating for $who'),
    );

    Future<Rect> stars(WidgetTester tester, TestApp app) async {
      final ask = find.byType(StarPicker).first;
      Scrollable.ensureVisible(tester.element(ask), alignment: 0.5).ignore();
      await app.settle(300);
      return tester.getRect(ask);
    }

    testWidgets('light up under the finger, and again in the sheet', (tester) async {
      final app = await atTheOrder(tester);
      final box = await stars(tester, app);
      await tester.tapAt(Offset(box.left + box.width * 0.7, box.center.dy));
      await tester.pump(const Duration(milliseconds: 60));
      expect(onThePage(tester).value, 4);
      expect(find.text('Send'), findsNothing, reason: 'the stars come first');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));
      final rider = firstWord(app.delivered.rider!.name);
      expect(inTheSheet(tester, 'The pharmacy').value, 0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(inTheSheet(tester, 'The pharmacy').value, 4);
      expect(inTheSheet(tester, rider).value, 0);
      await tester.pump(const Duration(milliseconds: 200));
      expect(inTheSheet(tester, rider).value, 4);
      // Nothing sent, nothing given.
      await app.settle();
      await app.press(round('Close'));
      expect(app.delivered.rating, isNull);
      expect(onThePage(tester).value, 0);
    });

    testWidgets('a finger that runs across them opens one sheet, when it lets go', (tester) async {
      final app = await atTheOrder(tester);
      final box = await stars(tester, app);
      final finger = await tester.startGesture(box.centerLeft + const Offset(20, 0));
      for (var i = 0; i < 12; i++) {
        await finger.moveBy(Offset(box.width / 14, 0));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Anything else?'), findsNothing, reason: 'it has not let go yet');
      await finger.up();
      await app.settle();
      expect(find.text('Anything else?'), findsOne);
      await app.press(round('Close'));
      expect(find.text('Anything else?'), findsNothing);
    });

    testWidgets('one or two for the pharmacy lead to help', (tester) async {
      final app = await atTheOrder(tester);
      final box = await stars(tester, app);
      await tester.tapAt(Offset(box.left + box.width * 0.3, box.center.dy));
      await app.settle();
      await tester.tap(find.text('Send'));
      await app.settle(2500);
      expect(app.delivered.rating!.shopStars, 2);
      expect(find.text('What went wrong?'), findsOne);
      expect(find.text('Thank you for telling us'), findsNothing);
      await app.say('Something is missing');
      expect(find.byType(TickMark), findsExactly(3));
    });

    testWidgets('with less motion they are simply there', (tester) async {
      final app = await atTheOrder(tester, lessMotion: true);
      final box = await stars(tester, app);
      await tester.tapAt(Offset(box.left + box.width * 0.9, box.center.dy));
      await app.settle(500);
      expect(inTheSheet(tester, 'The pharmacy').value, 5);
      await tester.tap(find.text('Send'));
      await app.settle();
      expect(app.delivered.rating!.riderStars, 5);
      expect(find.text('Thank you for telling us'), findsOne);
    });
  });
}

String firstWord(String name) => name.split(' ').first;
