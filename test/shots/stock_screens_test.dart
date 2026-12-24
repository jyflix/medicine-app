import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

void main() {
  setUpAll(loadFonts);

  /// The page from top to bottom, one screen after another.
  Future<void> scrolled(WidgetTester tester, String name, int screens, {double by = 560}) async {
    await shot(tester, name);
    for (var i = 2; i <= screens; i++) {
      await tester.drag(find.byType(CustomScrollView).last, Offset(0, -by));
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, '${name}_$i');
    }
  }

  for (final dark in [false, true]) {
    final tail = dark ? 'dark' : 'light';
    testWidgets('shelves $tail', (tester) async {
      final app = await startApp(tester, role: Role.shopkeeper, path: Paths.shopStock, dark: dark);
      await scrolled(tester, 'stock_list_$tail', 2);
      for (final (label, name) in [('Low', 'low'), ('Expired', 'expired'), ('Hidden', 'hidden')]) {
        final chip = find.bySemanticsLabel(RegExp('^$label(, [0-9]+)?\$')).first;
        await tester.ensureVisible(chip);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(chip);
        await app.settle();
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
    });
  }
}
