import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/staff/unpack_bag.dart';
import 'package:pharmacy/features/staff/unpack_scene.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

const _shop = 'usr_ravi', _faizan = 'usr_faizan', _kiran = 'usr_kiran';

/// The order that is on the road when the day starts. Its first item has to stay cold.
Order _onTheRoad(Db db) => db.all(Col.orders).firstWhere((o) => o.status == OrderStatus.pickedUp);

void _coolTheFirst(Db db) {
  final order = _onTheRoad(db), first = order.lines.first;
  db.put(
    Col.orders,
    order.copyWith(
      lines: [
        OrderLine.fromJson({...first.toJson(), 'cold': true}),
        ...order.lines.skip(1),
      ],
    ),
  );
}

Finder _button(String label) => find.widgetWithText(CapsuleButton, label);

/// The row of an item in the sheet.
Finder _row(OrderLine line) =>
    find.bySemanticsLabel(RegExp('${RegExp.escape(line.name)}, (Back on the shelf|Throw away)'));

extension on TestApp {
  Order order(String id) => all.get(Col.orders, id);

  int inStock(OrderLine line) => all.get(Col.products, line.productId).stock;

  Money balance(String rider, LedgerKind kind) => Money(balanceOf(all, rider, kind));

  Future<void> press(Finder what) async {
    await tester.ensureVisible(what.first);
    await settle(200);
    await tester.tap(what.first);
    await settle();
  }

  /// Opens the sheet about the money of a rider from their card.
  Future<void> settleUpWith(String name) async {
    await tester.scrollUntilVisible(find.text(name), 200, scrollable: find.byType(Scrollable).last);
    await press(
      find.descendant(
        of: find.ancestor(of: find.text(name), matching: find.byType(Panel)).first,
        matching: _button('Settle up'),
      ),
    );
  }
}

/// A door that stayed shut: the shop sees that the bag is on its way back.
Future<(TestApp, Order)> _comesBack(
  WidgetTester tester, {
  bool dark = false,
  double text = 1,
  bool lessMotion = false,
  Size size = phone,
  Role role = Role.shopkeeper,
}) async {
  final app = await startApp(
    tester,
    role: role,
    path: role == Role.admin ? Paths.adminHome : Paths.shopHome,
    dark: dark,
    text: text,
    lessMotion: lessMotion,
    size: size,
    prepare: _coolTheFirst,
  );
  final order = _onTheRoad(app.all);
  app.as(order.rider!.id, 'failDelivery', {'id': order.id, 'reason': 'Nobody was home'});
  await app.settle();
  return (app, app.order(order.id));
}

void main() {
  group('a bag that comes back', () {
    testWidgets('is unpacked: the good packs return to the shelf, the others go', (tester) async {
      final (app, order) = await _comesBack(tester);
      expect(order.lines.length, greaterThan(1));
      final cold = order.lines.first, good = order.lines[1];
      final before = {for (final l in order.lines) l.productId: app.inStock(l)};

      await app.press(find.text('${bringsBackWords(order)}, ${order.number}'));
      expect(app.path, Paths.shopOrder(order.id));
      expect(find.text(bringsBackWords(order)), findsOne);
      expect(find.text('Nobody was home'), findsWidgets);
      expect(find.text('Brought back'), findsNothing, reason: 'It is not here yet');

      await app.press(_button('Unpack the bag'));
      expect(find.text('Throw away, it was out of the fridge'), findsOne);
      expect(find.text('Back on the shelf'), findsNWidgets(order.lines.length - 1));

      // One tap sends a torn pack after it, another one takes it back.
      await app.press(_row(good));
      expect(find.text('Throw away'), findsOne);
      await app.press(_row(good));
      expect(find.text('Throw away'), findsNothing);

      await app.press(_button('Put it away'));
      await app.settle();
      expect(find.byType(UnpackScene), findsNothing);
      expect(app.order(order.id).comingBack, isFalse);
      expect(app.inStock(cold), before[cold.productId]);
      expect(app.inStock(good), before[good.productId]! + good.qty);
      expect(find.text('Brought back'), findsOne);
      expect(_button('Unpack the bag'), findsNothing);
      await app.go(Paths.shopHome);
      expect(find.textContaining(order.number), findsNothing, reason: 'Nothing waits any more');
    });

    for (final (how, close) in [
      ('beside it', (WidgetTester tester) => tester.tapAt(const Offset(190, 20))),
      ('with back', (WidgetTester tester) => tester.binding.handlePopRoute()),
    ]) {
      testWidgets('leaves the order open when a tap $how is faster', (tester) async {
        final (app, order) = await _comesBack(tester);
        await app.push(Paths.shopOrder(order.id));
        await app.press(_button('Unpack the bag'));
        await tester.ensureVisible(_button('Put it away'));
        await app.settle(200);
        await tester.tap(_button('Put it away'));
        // Everything is in its place, and the sheet is about to close by itself.
        await app.settle(650);
        expect(find.byType(UnpackScene), findsOne);
        await close(tester);
        await app.settle(2000);
        expect(find.byType(UnpackScene), findsNothing);
        expect(app.path, Paths.shopOrder(order.id));
      });
    }

    testWidgets('may go to waste as a whole', (tester) async {
      final (app, order) = await _comesBack(tester, lessMotion: true);
      final before = {for (final l in order.lines) l.productId: app.inStock(l)};
      await app.push(Paths.shopOrder(order.id));
      await app.press(_button('Unpack the bag'));
      for (final line in order.lines.skip(1)) {
        await app.press(_row(line));
      }
      await app.press(_button('Put it away'));
      expect(find.text('${order.number} is thrown away'), findsOne);
      expect({for (final l in order.lines) l.productId: app.inStock(l)}, before);
    });

    testWidgets('that somebody else has unpacked says so', (tester) async {
      final (app, order) = await _comesBack(tester);
      await app.push(Paths.shopOrder(order.id));
      await app.press(_button('Unpack the bag'));
      app.as(_shop, 'bagIsBack', {'id': order.id, 'waste': <String>[]});
      await app.settle(300);
      await app.press(_button('Put it away'));
      expect(find.text('${order.number} is already unpacked.'), findsOne);
      expect(find.byType(UnpackScene), findsOne, reason: 'Nothing was put away here');
    });

    testWidgets('waits for the owner as well', (tester) async {
      final (app, order) = await _comesBack(tester, role: Role.admin);
      await app.push(Paths.adminOrder(order.id));
      await app.press(_button('Unpack the bag'));
      await app.press(_button('Put it away'));
      await app.settle();
      expect(app.order(order.id).comingBack, isFalse);
    });

    for (final (name, dark, text, size) in const [
      ('in the dark', true, 1.0, phone),
      ('in large letters on a small phone', false, 2.0, Size(320, 640)),
      ('on a tablet', false, 1.0, Size(820, 1180)),
    ]) {
      testWidgets('fits $name', (tester) async {
        final (app, order) = await _comesBack(tester, dark: dark, text: text, size: size);
        await app.push(Paths.shopOrder(order.id));
        await app.press(_button('Unpack the bag'));
        await app.press(_row(order.lines[1]));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('settling up with a rider', () {
    testWidgets('leaves only the difference to change hands', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopRiders);
      final cash = app.balance(_kiran, LedgerKind.cash);
      final pay = app.balance(_kiran, LedgerKind.earning);
      expect(cash.isPositive && pay.isPositive, isTrue);
      await app.settleUpWith('Kiran Gowda');
      expect(find.text(settleWords('Kiran', cash: cash, pay: pay)), findsOne);
      await app.press(_button('We are even'));
      await app.settle();
      expect(app.balance(_kiran, LedgerKind.cash), Money.zero);
      expect(app.balance(_kiran, LedgerKind.earning), Money.zero);
      expect(find.text('You and Kiran are even'), findsOne);
      expect(find.text('Settle up with Kiran'), findsNothing);
    });

    testWidgets('can pay by UPI, and then both sums move', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopRiders);
      final cash = app.balance(_kiran, LedgerKind.cash);
      final pay = app.balance(_kiran, LedgerKind.earning);
      await app.settleUpWith('Kiran Gowda');
      await app.press(find.bySemanticsLabel('Pay by UPI'));
      expect(find.text('Kiran gives you $cash, and you send Kiran $pay by UPI.'), findsOne);
      await app.press(_button('We are even'));
      final paid = app.all
          .all(Col.ledger)
          .where((e) => e.userId == _kiran && e.kind == LedgerKind.earning)
          .reduce((a, b) => b.at.isBefore(a.at) ? a : b);
      expect(paid.paidBy, PayMethod.upi);
      expect(paid.amount, -pay.minor);
    });

    testWidgets('takes the new sums when more came in meanwhile', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopRiders);
      final cash = app.balance(_kiran, LedgerKind.cash);
      final pay = app.balance(_kiran, LedgerKind.earning);
      await app.settleUpWith('Kiran Gowda');
      app.as(_shop, 'settleCash', {'riderId': _kiran, 'amount': 10000});
      await app.settle();
      final words = settleWords('Kiran', cash: cash - const Money(10000), pay: pay);
      expect(find.text(words), findsOne);
      await app.press(_button('We are even'));
      await app.settle();
      expect(app.balance(_kiran, LedgerKind.cash), Money.zero);
    });

    testWidgets('still takes a part of it', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopRiders);
      final all = app.balance(_faizan, LedgerKind.cash);
      await app.settleUpWith('Faizan Ahmed');
      await app.press(find.text('Only the cash'));
      expect(find.text('Cash from Faizan'), findsOne);
      await tester.enterText(find.byType(EditableText), '100');
      await app.settle(400);
      await app.press(_button('Cash received'));
      expect(app.balance(_faizan, LedgerKind.cash), all - Money.of(100));
    });

    for (final (name, dark, text, size) in const [
      ('in the dark', true, 1.0, phone),
      ('in large letters on a small phone', false, 2.0, Size(320, 640)),
    ]) {
      testWidgets('fits $name', (tester) async {
        final app = await startApp(
          tester,
          role: Role.shopkeeper,
          path: Paths.shopRiders,
          dark: dark,
          text: text,
          size: size,
        );
        await app.settleUpWith('Kiran Gowda');
        await app.press(find.bySemanticsLabel('Pay by UPI'));
        expect(tester.takeException(), isNull);
      });
    }
  });
}
