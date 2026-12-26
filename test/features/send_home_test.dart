import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/stock/bill.dart';
import 'package:pharmacy/features/stock/send_home_screen.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/lossy_server.dart';
import '../support/pharmacy_server.dart';

const _ananya = 'usr_ananya';
const _tea = 'ors-orange', _rx = 'azithromycin-500';

Finder _field(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is AppField && w.label == label, description: 'field $label'),
  matching: find.byType(EditableText),
);

Finder _button(String label) => find.widgetWithText(CapsuleButton, label);

/// Takes its time to answer an order by phone.
final class _SlowServer extends PharmacyServer {
  _SlowServer(super.inner);

  int asked = 0;

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    if (method == 'phoneOrder') {
      asked++;
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    return inner.call(method, args);
  }
}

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

    testWidgets('asks whether it is really them, until the shop has made sure', (tester) async {
      const newcomer = 'usr_aditya';
      final app = await till(tester);
      await app.open({_tea: 2});
      Future<void> pick() async {
        await app.type('Name', 'adit');
        await tester.tap(find.text('Aditya Bose'));
        await app.settle();
      }

      await pick();
      expect(find.text('Is it really Aditya?'), findsOne);
      expect(find.textContaining('whether they are calling from this number'), findsOne);
      await tester.tap(_button('Go on without the account'));
      await app.settle();
      // The door that somebody has saved with this number may not be theirs.
      final home = app.all.all(Col.addresses).firstWhere((a) => a.userId == newcomer);
      expect(app.bill.customerId, isEmpty);
      expect(app.bill.customer, 'Aditya Bose');
      expect(tester.widget<EditableText>(_field('Name')).controller.text, 'Aditya Bose');
      expect(find.textContaining(home.line1, findRichText: true), findsNothing);

      await pick();
      await tester.tap(_button('Yes, it is them'));
      await app.settle();
      expect(app.all.get(Col.users, newcomer).isConfirmed, isTrue);
      expect(app.bill.customerId, newcomer);
      await app.reach(find.textContaining(home.line1, findRichText: true));
      await app.send();
      expect(app.byPhone.first.customer.id, newcomer);
      expect(app.byPhone.first.address!.id, home.id);
    });

    testWidgets('somebody new needs a name, a number, a street and the pin', (tester) async {
      final app = await till(tester);
      final before = app.byPhone.length;
      await app.open({_tea: 3});
      await app.send();
      expect(find.text('Ask for their name.'), findsOne);
      await app.type('Name', 'Sunita Kulkarni');
      await app.type('Phone number', '55501 11223');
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
      final why = find.text('Look at the prescription, then turn this on.');
      expect(why, findsNothing);
      await app.send();
      expect(app.byPhone, hasLength(before));
      expect(why.hitTestable(), findsOne);
      expect(tester.getSemantics(why).flagsCollection.isLiveRegion, isTrue);
      await app.say('I have seen the prescription');
      expect(why, findsNothing);
      await app.type('Doctor', 'Dr. Meera Iyer');
      await app.send();
      final order = app.byPhone.first;
      expect(app.byPhone, hasLength(before + 1));
      expect(order.doctorName, 'Dr. Meera Iyer');
      expect(order.checkedBy, isNotEmpty);
    });

    testWidgets('a prescription is not taken over for somebody else', (tester) async {
      final app = await till(tester);
      await app.open({_rx: 1}, customerId: _ananya);
      await app.say('I have seen the prescription');
      await app.type('Doctor', 'Dr. Meera Iyer');
      expect((app.bill.rxSeen, app.bill.doctor), (true, 'Dr. Meera Iyer'));
      await app.press(find.bySemanticsLabel('Not for Ananya'));
      expect((app.bill.rxSeen, app.bill.doctor), (false, ''));
      await app.type('Name', 'Joseph');
      await app.say('I have seen the prescription');
      expect(tester.widget<EditableText>(_field('Doctor')).controller.text, isEmpty);
      expect((app.bill.rxSeen, app.bill.customer), (true, 'Joseph'));
      // A letter more is not somebody else.
      await app.type('Name', 'Joseph D');
      expect(app.bill.rxSeen, isTrue);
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

    /// Goes back to the till, where the bill is.
    Future<void> leave(TestApp app) async {
      await app.tester.tap(find.bySemanticsLabel('Back').hitTestable().last);
      await app.settle(700);
      expect(find.byType(SendHomeScreen), findsNothing);
    }

    Future<void> comeBack(TestApp app) async {
      openSendHome(app.tester.element(find.byType(Scaffold).last));
      await app.settle();
    }

    testWidgets('is asked for again as it was, also after the page was left', (tester) async {
      final app = await till(tester);
      final server = await app.connectTo(LossyServer.new, Role.shopkeeper);
      await app.go(Paths.shopCounter);
      await app.open({_tea: 2}, customerId: _ananya);
      await app.say('Amma');
      await app.say('Tomorrow');
      await app.say('UPI');
      final before = app.byPhone.length;
      server.faults.addAll(const [AppFault.offline(), AppFault.offline()]);
      await app.send();
      expect(find.text('No answer yet'), findsOne);
      await leave(app);
      await comeBack(app);
      expect(find.text('No answer yet'), findsOne);
      await app.send();
      // The next customer is quicker. Then it is their turn again.
      await leave(app);
      app.container.read(asideBillsProvider.notifier).putAside();
      expect(app.bill, const CounterBill());
      app.container
          .read(asideBillsProvider.notifier)
          .open(app.container.read(asideBillsProvider).single);
      await comeBack(app);
      await app.send();
      expect(server.asked, hasLength(3));
      expect(server.asked.toSet(), hasLength(1), reason: 'the shop must recognise it');
      expect(app.byPhone, hasLength(before + 1));
      final order = app.byPhone.first;
      expect((order.address!.label, order.payMethod), ('Amma', PayMethod.upi));
      expect(order.isScheduled, isTrue);
      expect(find.text('Tell them this code'), findsWidgets);
    });

    testWidgets('is another order once something about it has changed', (tester) async {
      final app = await till(tester);
      final server = await app.connectTo(LossyServer.new, Role.shopkeeper);
      await app.go(Paths.shopCounter);
      await app.open({_tea: 2}, customerId: _ananya);
      server.faults.add(const AppFault.offline());
      await app.send();
      await app.say('Already packed');
      expect(find.text('No answer yet'), findsNothing);
      await app.send();
      expect(server.asked.toSet(), hasLength(2));
      expect(app.byPhone.first.status, OrderStatus.packed);
    });

    testWidgets('turns up by itself when only the answer got lost', (tester) async {
      final app = await till(tester);
      final server = await app.connectTo(LossyServer.new, Role.shopkeeper);
      await app.go(Paths.shopCounter);
      await app.open({_tea: 2}, customerId: _ananya);
      final before = app.byPhone.length;
      server.faults.add(const AppFault('no-answer', 'The shop is taking too long to answer.'));
      await app.send();
      expect(server.asked, hasLength(1));
      expect(app.byPhone, hasLength(before + 1));
      expect(find.text('Tell them this code'), findsWidgets);
      expect(app.bill, const CounterBill());
    });

    testWidgets('whoever does not wait for the answer hears of it, and the bill is gone', (
      tester,
    ) async {
      final app = await till(tester);
      final server = await app.connectTo(_SlowServer.new, Role.shopkeeper);
      await app.go(Paths.shopCounter);
      await app.open({_tea: 2}, customerId: _ananya);
      final before = app.byPhone.length;
      await tester.tap(_button('Send it'));
      await app.settle(500);
      await leave(app);
      expect(app.bill.items, {_tea: 2}, reason: 'the shop has not said yes yet');
      // Sent once more, still without an answer: it is on its way already.
      await comeBack(app);
      await tester.tap(_button('Send it'));
      await app.settle(200);
      await leave(app);
      expect(server.asked, 1);
      await app.settle(1500);
      expect(app.byPhone, hasLength(before + 1));
      expect(app.bill, const CounterBill());
      final order = app.byPhone.first;
      expect(find.text('${order.number} for Ananya went through'), findsOne);
      await tester.tap(find.text('See the code'));
      await app.settle();
      expect(find.text('Tell them this code'), findsWidgets);
    });

    testWidgets('whoever does not wait hears that it was refused, too', (tester) async {
      final app = await till(tester);
      await app.connectTo(_SlowServer.new, Role.shopkeeper);
      await app.go(Paths.shopCounter);
      await app.open({_tea: 2}, customerId: _ananya);
      app.as(_ananya, 'deleteAddress', {'id': 'adr_home'});
      await tester.tap(_button('Send it'));
      await app.settle(500);
      await leave(app);
      await app.settle(2500);
      expect(app.bill.items, {_tea: 2});
      await tester.tap(find.text('Check it'));
      await app.settle();
      expect(find.byType(SendHomeScreen), findsOne);
    });
  });
}
