import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/kit.dart';
import 'package:pillion/core/state/reads.dart';
import 'package:pillion/features/stock/bill.dart';
import 'package:pillion/features/stock/send_home_screen.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';
import '../support/lossy_server.dart';

const _ananya = 'usr_ananya';
const _tea = 'ors-orange', _rx = 'azithromycin-500';

Finder _field(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is AppField && w.label == label, description: 'field $label'),
  matching: find.byType(EditableText),
);

Finder _button(String label) => find.widgetWithText(CapsuleButton, label);

extension on TestApp {
  CounterBill get bill => container.read(counterBillProvider);

  /// The orders that came by phone, the latest first.
  List<Order> get byPhone =>
      [...all.all(Col.orders).where((o) => o.byPhone)]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// Opens the page with [items] on the bill.
  Future<void> open(Map<String, int> items, {String customerId = ''}) async {
    final keeper = container.read(counterBillProvider.notifier)..restore(CounterBill(items: items));
    if (customerId.isNotEmpty) keeper.chooseCustomer(all.get(Col.users, customerId));
    openSendHome(tester.element(find.byType(Scaffold).last));
    await settle();
  }

  Future<void> reach(Finder what) async {
    for (var i = 0; i < 14 && what.evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(20, 500), const Offset(0, -240));
      await settle(300);
    }
    Scrollable.ensureVisible(tester.element(what.first), alignment: 0.5).ignore();
    await settle(300);
  }

  Future<void> press(Finder what) async {
    await reach(what);
    await tester.tap(what.first);
    await settle();
  }

  Future<void> say(String words) => press(find.text(words));

  Future<void> type(String label, String words) async {
    await reach(_field(label));
    await tester.enterText(_field(label), words);
    await settle(500);
  }

  /// Pushes the map a little, so that the pin comes down somewhere else.
  Future<void> pin([Offset by = const Offset(40, 30)]) async {
    await reach(find.byType(PlacePicker));
    await tester.drag(find.byType(PlacePicker), by);
    await settle(1500);
  }

  Future<void> send() async {
    await tester.tap(_button('Send it'));
    await settle(1800);
  }
}

void main() {
  Future<TestApp> till(WidgetTester tester) =>
      startApp(tester, role: Role.shopkeeper, path: Paths.shopCounter);

  group('send it home', () {
    testWidgets('a regular is found by a few letters, and their usual door is chosen', (
      tester,
    ) async {
      final app = await till(tester);
      final before = app.byPhone.length;
      await app.open({_tea: 2});
      await app.type('Name', 'anan');
      await tester.tap(find.text('Ananya Rao'));
      await app.settle();
      expect(app.bill.customerId, _ananya);
      expect(_field('Name'), findsNothing);
      final home = app.all.all(Col.addresses).firstWhere((a) => a.userId == _ananya && a.isDefault);
      expect(find.textContaining(home.line1, findRichText: true), findsWidgets);
      // Nothing else has to be said.
      await app.send();
      expect(app.byPhone, hasLength(before + 1));
      final order = app.byPhone.first;
      expect(order.customer.id, _ananya);
      expect(order.address!.id, home.id);
      expect(order.status, OrderStatus.accepted);
      expect(order.payMethod, PayMethod.cash);
      expect(find.text('Tell them this code'), findsWidgets);
      for (final digit in order.deliveryCode!.split('')) {
        expect(find.text(digit), findsWidgets);
      }
      // The till is free for the next one.
      expect(app.bill.isEmpty, isTrue);
      expect(app.bill.customerId, isEmpty);
      await tester.tap(_button('Done'));
      await app.settle();
      expect(find.byType(SendHomeScreen), findsNothing);
      expect(app.path, Paths.shopCounter);
    });

    testWidgets('somebody new needs a name, a number, a street and the pin', (tester) async {
      final app = await till(tester);
      final before = app.byPhone.length;
      await app.open({_tea: 3});
      await app.send();
      expect(find.text('Ask for their name.'), findsOne);
      await app.type('Name', 'Sunita Kulkarni');
      await app.type('Phone number', '98450 11223');
      await app.send();
      expect(find.text('Ask for the house and the street.'), findsOne);
      await app.type('House and street', '14, 3rd Cross, HAL Stage');
      expect(tester.widget<EditableText>(_field('City')).controller.text, 'Bengaluru');
      await app.send();
      expect(find.textContaining('Ask what is close to their door'), findsOne);
      expect(app.byPhone, hasLength(before));
      await app.pin();
      expect(find.textContaining('from the pharmacy'), findsWidgets);
      await app.send();
      final order = app.byPhone.first;
      expect(app.byPhone, hasLength(before + 1));
      expect(order.hasAccount, isFalse);
      expect(order.customer.name, 'Sunita Kulkarni');
      expect(order.address!.line1, '14, 3rd Cross, HAL Stage');
      // There is no app that could show them the code.
      final sent = <Uri>[], opener = Launch.opener;
      addTearDown(() => Launch.opener = opener);
      Launch.opener = (uri, _) async {
        sent.add(uri);
        return true;
      };
      await app.say('Send Sunita the code');
      expect(sent.single.host, 'wa.me');
      expect(
        sent.single.queryParameters['text'],
        allOf(contains(order.deliveryCode!), contains('${order.bill.payable}')),
      );
    });

    testWidgets('the price, the time and the notes are said while they are on the phone', (
      tester,
    ) async {
      final app = await till(tester);
      await app.open({_tea: 2}, customerId: _ananya);
      final shop = app.container.read(shopProvider), now = app.container.read(clockProvider)();
      Bill bill(SlotKind slot) => quote(
        shop: shop,
        items: [(product: app.all.get(Col.products, _tea), qty: 2)],
        now: now,
        slot: slot,
      ).bill;
      final soon = bill(SlotKind.express), later = bill(SlotKind.scheduled);
      expect(tester.widget<CapsuleButton>(_button('Send it')).trailing, '${soon.total}');
      await app.say('Tomorrow');
      expect(tester.widget<CapsuleButton>(_button('Send it')).trailing, '${later.total}');
      final note = notesFor(later.payable).last;
      await app.say('$note');
      expect(find.text('The rider brings ${note - later.payable} change.'), findsOne);
      await app.say('Already packed');
      await app.send();
      final order = app.byPhone.first;
      expect(order.isScheduled, isTrue);
      expect(order.payWith, note);
      expect(order.status, OrderStatus.packed);
      expect(order.bill.total, later.total);
    });

    testWidgets('a prescription has to be seen, and the doctor is written down', (tester) async {
      final app = await till(tester);
      final rx = app.all
          .all(Col.products)
          .firstWhere(
            (p) => p.needsRx && !p.schedule.counterOnly && p.stockOn(DateTime.now()) > 3,
            orElse: () => app.all.get(Col.products, _rx),
          );
      await app.open({rx.id: 1}, customerId: _ananya);
      final before = app.byPhone.length;
      await app.send();
      expect(app.byPhone, hasLength(before));
      await app.say('I have seen the prescription');
      await app.type('Doctor', 'Dr. Meera Iyer');
      await app.send();
      final order = app.byPhone.first;
      expect(app.byPhone, hasLength(before + 1));
      expect(order.doctorName, 'Dr. Meera Iyer');
      expect(order.checkedBy, isNotEmpty);
    });

    testWidgets('what only goes over the counter comes off first', (tester) async {
      final app = await till(tester);
      final own = app.all
          .all(Col.products)
          .firstWhere((p) => p.active && p.schedule.counterOnly && p.stock > 0);
      await app.open({_tea: 1, own.id: 1}, customerId: _ananya);
      expect(find.text('${own.name} stays in the shop'), findsOne);
      expect(_button('Send it'), findsNothing);
      await tester.tap(_button('Take ${own.name} off'));
      await app.settle();
      expect(app.bill.items.keys, [_tea]);
      expect(_button('Send it'), findsOne);
    });

    testWidgets('an answer that got lost is asked for again, not ordered twice', (tester) async {
      final app = await till(tester);
      final server = await app.connectTo(LossyServer.new, Role.shopkeeper);
      await app.go(Paths.shopCounter);
      await app.open({_tea: 2}, customerId: _ananya);
      final before = app.byPhone.length;
      server.faults.add(const AppFault('no-answer', 'The shop is taking too long to answer.'));
      await app.send();
      expect(find.text('The shop is taking too long to answer.'), findsOne);
      await app.settle(4000);
      await app.send();
      expect(server.asked, hasLength(2));
      expect(server.asked.toSet(), hasLength(1));
      expect(app.byPhone, hasLength(before + 1));
      expect(find.text('Tell them this code'), findsWidgets);
    });
  });
}
