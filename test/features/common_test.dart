import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/kit.dart';
import 'package:pillion/features/common/order_parts.dart';
import 'package:pillion_core/pillion_core.dart';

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
        const CodeBlister(code: '4821', caption: 'Give this code to the rider'),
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
