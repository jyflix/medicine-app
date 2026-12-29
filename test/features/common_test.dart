import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/common/layout.dart';
import 'package:pharmacy/features/common/order_parts.dart';
import 'package:pharmacy/features/common/sales.dart';
import 'package:pharmacy/features/staff/figures.dart' show Tally;
import 'package:pharmacy/features/staff/sales_figures.dart' show Sales, salesByPayment;
import 'package:pharmacy_core/pharmacy_core.dart';

import '../kit/services_test.dart' show sampleLine, sampleOrder;
import '../support/shots.dart';

final _now = DateTime(2026, 12, 24, 11);

/// A large order, so that its amounts are as long as they get.
final _order = sampleOrder(
  lines: [
    sampleLine('Blood pressure monitor', pack: 'One device for the arm', qty: 4, price: 2899),
    sampleLine('Paracetamol 650', pack: 'Strip of 15 tablets', qty: 3, price: 28.8, mrp: 34),
  ],
  coupon: 'WELCOME50',
  couponOff: 50,
  points: 120,
  tip: 30,
  wallet: 11000,
  method: PayMethod.cash,
  paid: PayStatus.due,
  status: OrderStatus.packed,
);

void main() {
  setUpAll(loadFonts);

  Future<void> show(WidgetTester tester, List<Widget> parts, {Size size = phone, double text = 1}) {
    usePhone(tester, size: size, text: text);
    return tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Role.customer, Brightness.light),
          home: AppPage(title: 'Parts', children: parts),
        ),
      ),
    );
  }

  /// Whether any word of [text] stands on two lines.
  bool isBroken(WidgetTester tester, String text) {
    final words = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)),
    );
    var at = 0;
    return text.split(' ').any((word) {
      final range = TextSelection(baseOffset: at, extentOffset: at + word.length);
      at += word.length + 1;
      return words.getBoxesForSelection(range).map((b) => b.top.round()).toSet().length > 1;
    });
  }

  testWidgets('parts of an order fit the smallest phone with the largest letters', (tester) async {
    for (final (text, size) in [(1.0, phone), (2.0, const Size(320, 640))]) {
      await show(tester, size: Size(size.width, 2600), text: text, [
        OrderTile(order: _order, now: _now, onTap: () {}),
        OrderTile(order: _order, now: _now, showCustomer: true),
        BillPanel(
          bill: _order.bill,
          method: _order.payMethod,
          status: _order.payStatus,
          refunded: Money.of(4000),
        ),
        OrderLinesPanel(lines: _order.lines),
        PanelGroup(
          children: [
            ContactRow(
              contact: const Contact(id: 'usr_2', name: 'Kiran Gowda', phone: '55501 00002'),
              what: 'Your rider',
              chatBadge: 2,
              onChat: () {},
            ),
          ],
        ),
        CapsuleButton(label: 'Checkout', trailing: '${_order.bill.total}', onPressed: () {}),
        PackStack([..._order.lines, ..._order.lines]),
        const CodeBlister(code: '4821', caption: 'Give this code to the rider'),
        const CodeBlister(
          code: '4821',
          title: 'Delivery code',
          caption: 'Share it with Kiran at the door',
        ),
      ]);
      // Not until all is still: the light on a code never is.
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull, reason: 'at $text');
      for (final amount in ['${_order.bill.total}', '${_order.lines.first.total}']) {
        expect(find.text(amount), findsWidgets, reason: 'at $text');
      }
      for (final words in ['Kiran Gowda', 'Checkout', 'Blood pressure monitor']) {
        expect(isBroken(tester, words), isFalse, reason: '"$words" at $text');
      }
      await shot(tester, 'common_order_parts_${text.round()}');
    }
  });

  testWidgets('no word is left alone on the last line of a note', (tester) async {
    const words = 'The date is cut off in the photo.';
    for (final (text, centred) in [(1.0, false), (1.1, true), (1.2, false), (1.3, true)]) {
      await show(tester, size: const Size(320, 640), text: text, [
        Builder(
          builder: (context) => EvenText(words, centred: centred, style: context.text.bodyLarge!),
        ),
      ]);
      await tester.pumpAndSettle();
      final whole = tester.getRect(find.byType(EvenText)), shown = tester.getRect(find.text(words));
      expect(
        centred ? shown.center.dx : shown.left,
        centred ? closeTo(whole.center.dx, 0.5) : whole.left,
        reason: 'at $text',
      );
      final note = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(words), matching: find.byType(RichText)),
      );
      final lines = note
          .getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: words.length))
          .map((box) => box.right - box.left)
          .toList();
      expect(lines.length, lessThanOrEqualTo(2), reason: 'at $text');
      expect(lines.last, greaterThan(lines.first / 2), reason: 'at $text');
    }
  });

  testWidgets('a button on an order can be reached beside the order itself', (tester) async {
    final semantics = tester.ensureSemantics(), done = <String>[];
    await show(tester, [
      OrderTile(
        order: _order,
        now: _now,
        showCustomer: true,
        onTap: () => done.add('open'),
        footer: CapsuleButton(label: 'Accept', onPressed: () => done.add('accept')),
      ),
    ]);
    final tile = find.semantics.byLabel(RegExp('^Asha Rao, .*₹'));
    expect(tile, findsOne);
    tester.semantics.tap(tile);
    tester.semantics.tap(find.semantics.byLabel('Accept'));
    await tester.pumpAndSettle();
    expect(done, ['open', 'accept']);
    semantics.dispose();
  });

  testWidgets('a row and the button at its end are two things', (tester) async {
    final semantics = tester.ensureSemantics(), done = <String>[];
    const kiran = Contact(id: 'usr_2', name: 'Kiran Gowda', phone: '55501 00002');
    await show(tester, [
      PanelGroup(
        children: [
          ContactRow(
            contact: kiran,
            what: 'Rider',
            onTap: () => done.add('open'),
            onChat: () => done.add('chat'),
          ),
        ],
      ),
      // No tap on this one, and a single button. The words around it are not the button.
      const PanelGroup(
        children: [ContactRow(contact: kiran, what: 'Customer')],
      ),
    ]);
    // Their name is said once.
    final row = find.semantics.byLabel('Kiran Gowda\nRider');
    expect(row, findsOne);
    tester.semantics.tap(row);
    tester.semantics.tap(find.semantics.byLabel('Message Kiran Gowda'));
    await tester.pumpAndSettle();
    expect(done, ['open', 'chat']);
    expect(find.semantics.byLabel('Call Kiran Gowda'), findsNWidgets(2));
    semantics.dispose();
  });

  testWidgets('a sale at the counter is not a delivery', (tester) async {
    final sold = sampleOrder(channel: OrderChannel.counter);
    await show(tester, [
      OrderTile(order: sold, now: _now, showCustomer: true),
      OrderTile(order: sold, now: _now),
      BillPanel(bill: sold.bill, atCounter: true),
    ]);
    expect(find.text('Sold at the counter'), findsOne);
    expect(find.text('In store'), findsOne);
    expect(find.textContaining('Deliver'), findsNothing);
  });

  test('the shopkeeper and the owner count the same sales', () {
    final whole = sampleOrder().bill.total;
    final tipped = sampleOrder(tip: 30), partly = sampleOrder(refunded: Money.of(40));
    final wallet = sampleOrder(wallet: 100, tip: 20, method: PayMethod.cash);
    final nothing = [
      sampleOrder(status: OrderStatus.cancelled),
      sampleOrder(paid: PayStatus.refunded, refunded: whole),
    ];
    expect(tipped.sale, whole, reason: 'a tip belongs to the rider');
    expect(partly.sale, whole - Money.of(40));
    expect([for (final o in nothing) (o.isSale, o.sale)], everyElement((false, Money.zero)));

    final orders = [tipped, partly, wallet, ...nothing, sampleOrder(channel: OrderChannel.counter)];
    final shop = Sales.of(orders);
    final owner = orders.map((o) => Tally.of(o, _now)).reduce((a, b) => a + b);
    expect((shop.total, shop.orders), (owner.sales, owner.orders));
    expect(shop.orders, 4);
    expect(Money.sum(salesByPayment(orders).values), shop.total);
  });

  testWidgets('small buttons and links are as easy to hit as large ones', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, [
      SectionTitle('Offers', action: 'Show all', onAction: () {}),
      Row(
        children: [CapsuleButton(label: 'Add', small: true, expand: false, onPressed: () {})],
      ),
    ]);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('a long label on a swipe track gets smaller instead of losing its end', (
    tester,
  ) async {
    const long = 'Swipe to hand over ₹12,345.60 at the counter';
    await show(tester, size: const Size(320, 640), text: 2, [
      SwipeToConfirm(label: 'Swipe to order', onConfirmed: () async {}),
      SwipeToConfirm(label: long, onConfirmed: () async {}),
    ]);
    for (final track in tester.widgetList<SwipeToConfirm>(find.byType(SwipeToConfirm))) {
      final words = tester.getRect(find.text(track.label));
      expect(words.left, greaterThan(20 + 98), reason: track.label);
      expect(words.right, lessThanOrEqualTo(300), reason: track.label);
    }
  });
}
