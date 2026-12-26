import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/care/widgets/rx_look.dart';
import 'package:pharmacy/features/common/order_parts.dart';
import 'package:pharmacy/features/shop/widgets/product_card.dart';
import 'package:pharmacy/features/stock/widgets/till_products.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Scrolling moves what is on the page and builds only what comes into sight. A list whose cards
/// are all built again in every frame stutters on a simple phone.
void main() {
  setUpAll(loadFonts);

  for (final (name, role, path, card, size) in [
    ('a shelf', Role.customer, Paths.category('heart'), ProductCard, phone),
    ('the offers', Role.customer, Paths.offers, ProductCard, phone),
    ('past orders', Role.customer, Paths.customerOrders, OrderTile, phone),
    ('prescriptions', Role.customer, Paths.customerPrescriptions, RxTag, const Size(390, 500)),
    ('the tiles of the till', Role.shopkeeper, Paths.shopCounter, QuickTile, const Size(900, 420)),
  ]) {
    testWidgets(name, (tester) async {
      final app = await startApp(tester, role: role, path: path, size: size);
      final cards = find.byType(card);
      final list = Scrollable.of(tester.element(cards.first)).position;
      expect(list.maxScrollExtent, greaterThan(12));
      final before = tester.widget(cards.first);
      for (var i = 0; i < 2; i++) {
        list.jumpTo(list.pixels + 6);
        await tester.pump();
      }
      expect(tester.widget(cards.first), same(before));
      // Turned to its side, the page has another width.
      tester.view.physicalSize = Size(size.height, size.width) * tester.view.devicePixelRatio;
      await app.settle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a sliver that goes by its width is built again only for a reason', (tester) async {
    final page = ScrollController(), widths = <double>[];
    addTearDown(page.dispose);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    var tall = 90.0;
    Future<void> show(double width) async {
      tester.view.physicalSize = Size(width, 400);
      await tester.pumpWidget(
        MediaQuery.fromView(
          view: tester.view,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: CustomScrollView(
              controller: page,
              slivers: [
                SliverWidthBuilder(
                  builder: (context, width) {
                    widths.add(width);
                    return SliverFixedExtentList.builder(
                      itemExtent: MediaQuery.textScalerOf(context).scale(tall),
                      itemCount: 50,
                      itemBuilder: (_, i) => Text('$i'),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    await show(300);
    for (var i = 0; i < 9; i++) {
      page.jumpTo(page.offset + 50);
      await tester.pump();
    }
    expect(find.text('5'), findsOne);
    expect(find.text('4'), findsNothing);
    expect(widths, [300]);

    tester.view.physicalSize = const Size(500, 400);
    await tester.pump();
    expect(widths, [300, 500]);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pump();
    expect(widths, [300, 500, 500]);
    expect(find.text('2'), findsOne);
    tall = 45;
    await show(500);
    expect(widths, [300, 500, 500, 500]);
    expect(find.text('5'), findsOne);
  });
}
