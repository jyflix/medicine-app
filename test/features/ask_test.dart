import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/features/care/widgets/how_to.dart';
import 'package:pharmacy/features/counter/widgets/needs_you.dart';
import 'package:pharmacy/features/order/widgets/safety_block.dart';
import 'package:pharmacy/features/shop/widgets/product_facts.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Wherever the app says that somebody should ask the pharmacist, one tap does it.
void main() {
  const shop = 'usr_ravi', meenakshi = 'usr_meenakshi';
  const allergy = 'Lakshmi Rao is allergic to penicillin. Is Amoxicillin 500 all right?';

  Future<TestApp> customer(
    WidgetTester tester,
    String path, {
    double text = 1,
    Size size = phone,
  }) => startApp(tester, role: Role.customer, path: path, text: text, size: size);

  /// Asks from inside [panel], as it stands there. What the sheet had written is given back.
  Future<String> ask(TestApp app, Finder panel, {String? words}) async {
    final tester = app.tester;
    final button = find.descendant(of: panel, matching: find.text('Ask the pharmacist'));
    await tester.scrollUntilVisible(button, 160, scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(button), alignment: 0.5);
    await app.settle();
    await tester.tap(button);
    await app.settle();
    final field = find.byType(EditableText).last;
    final draft = tester.widget<EditableText>(field).controller.text;
    if (words != null) await tester.enterText(field, words);
    await tester.tap(find.text('Send'));
    await app.settle();
    return draft;
  }

  ChatThread latest(TestApp app) => app.all
      .all(Col.threads)
      .where((t) => t.isForPharmacist && t.customerId == app.me.id)
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  testWidgets('an allergy on the page of a medicine asks by itself', (tester) async {
    final app = await customer(tester, Paths.product('amoxicillin-500'));
    expect(await ask(app, find.byType(SafetyPanel)), allergy);
    final question = latest(app);
    expect(app.path, Paths.chat(question.id));
    expect(question.subject, 'Amoxicillin 500');
    expect(question.productId, 'amoxicillin-500');
    expect(question.messages.single.text, allergy);
  });

  testWidgets('two medicines with the same in them are asked about together', (tester) async {
    final app = await customer(tester, Paths.product('cold-relief-tablets-10'));
    app.container.read(cartProvider.notifier)
      ..setQty(app.all.get(Col.products, 'paracetamol-650'), 1)
      ..setQty(app.all.get(Col.products, 'cold-relief-tablets-10'), 1);
    await app.settle();
    final draft = await ask(app, find.byType(SafetyPanel));
    expect(draft, startsWith('Can I take '));
    expect(draft, contains('Paracetamol 650'));
    expect(draft, contains('Cold relief tablets'));
    expect(draft, endsWith(' together?'));
    expect(app.path, Paths.chat(latest(app).id));
  });

  testWidgets('the basket asks as well, and what is typed is what goes', (tester) async {
    final app = await customer(tester, Paths.customerHome);
    app.container
        .read(cartProvider.notifier)
        .setQty(app.all.get(Col.products, 'amoxicillin-500'), 1);
    await app.push(Paths.cart);
    expect(find.text('Call'), findsWidgets, reason: 'Some would rather talk.');
    expect(await ask(app, find.byType(SafetyBlock), words: 'It is for me, not for her.'), allergy);
    expect(latest(app).messages.single.text, 'It is for me, not for her.');
    // The basket waits behind the conversation.
    app.router.pop();
    await app.settle();
    expect(app.path, Paths.cart);
  });

  testWidgets('a reminder says how to use the medicine, and asks', (tester) async {
    final app = await customer(tester, Paths.reminders);
    final reminder = app.all
        .all(Col.reminders)
        .firstWhere((r) => r.userId == app.me.id && r.productId != null);
    final product = app.all.get(Col.products, reminder.productId!);
    await app.push(Paths.reminder(reminder.id));
    await tester.scrollUntilVisible(
      find.byType(HowTo),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(product.howToUse), findsOne);
    expect(await ask(app, find.byType(HowTo)), 'I have a question about ${product.name}. ');
    expect(latest(app).productId, product.id);
  });

  testWidgets('a medicine that is not from the shop has nothing to say here', (tester) async {
    final app = await customer(tester, Paths.reminders);
    app.as(app.me.id, 'saveReminder', {
      ...app.all.all(Col.reminders).firstWhere((r) => r.userId == app.me.id).toJson(),
      'id': '',
      'productId': null,
      'medicine': 'Drops from the village',
    });
    final own = app.all.all(Col.reminders).firstWhere((r) => r.medicine.startsWith('Drops'));
    await app.push(Paths.reminder(own.id));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await app.settle();
    expect(find.byType(HowTo), findsNothing);
  });

  group('the shop', () {
    Finder inNeeds(String words) =>
        find.descendant(of: find.byType(NeedsYou), matching: find.text(words));

    testWidgets('sees who has waited longest, until it is answered', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopHome);
      final first = app.all
          .all(Col.threads)
          .singleWhere((t) => t.isForPharmacist && t.status == TicketStatus.open);
      expect(first.customerId, meenakshi);
      expect(inNeeds('Question'), findsOne);
      expect(inNeeds('Meenakshi has waited 11 min'), findsOne);

      // A second question comes in, and the older one stays the one that opens.
      app.as('usr_ananya', 'openTicket', const {
        'subject': 'Amoxicillin 500',
        'text': 'Can I take it with tea?',
        'topic': pharmacistTopic,
      });
      await app.settle();
      expect(inNeeds('Questions'), findsOne);
      await tester.tap(inNeeds('Questions'));
      await app.settle();
      expect(app.path, Paths.chat(first.id));

      app.as(shop, 'sendMessage', {'id': first.id, 'text': 'Yes, he can.'});
      app.router.pop();
      await app.settle();
      expect(inNeeds('Question'), findsOne);
      expect(inNeeds('Ananya has waited less than a minute'), findsOne);
    });
  });

  testWidgets('everything fits a small phone with large letters', (tester) async {
    final app = await customer(
      tester,
      Paths.product('amoxicillin-500'),
      text: 2,
      size: const Size(320, 640),
    );
    await ask(app, find.byType(SafetyPanel));
    app.container
        .read(cartProvider.notifier)
        .setQty(app.all.get(Col.products, 'amoxicillin-500'), 1);
    await app.go(Paths.cart);
    await ask(app, find.byType(SafetyBlock));
    final reminder = app.all
        .all(Col.reminders)
        .firstWhere((r) => r.userId == app.me.id && r.productId != null);
    await app.go(Paths.reminder(reminder.id));
    await ask(app, find.byType(HowTo));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the button can be found by touch and by ear', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await customer(tester, Paths.product('amoxicillin-500'));
    await tester.scrollUntilVisible(
      find.byType(SafetyPanel),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await app.settle();
    expect(find.bySemanticsLabel('Ask the pharmacist'), findsWidgets);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });
}
