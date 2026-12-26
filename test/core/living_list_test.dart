import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/features/common/living_list.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

void main() {
  Future<void> show(WidgetTester tester, List<String> names) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Role.shopkeeper, Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
          child: LivingList(
            items: names,
            idOf: (name) => name,
            builder: (_, name) => SizedBox(height: 80, child: Text(name)),
          ),
        ),
      ),
    ),
  );
  double height(WidgetTester tester) => tester.getSize(find.byType(LivingList<String>)).height;

  testWidgets('what the page opens with is simply there', (tester) async {
    await show(tester, ['Anjali', 'Ravi']);
    expect(height(tester), 2 * (80 + Gap.m));
  });

  testWidgets('the first card of an empty list unfolds like every other', (tester) async {
    await show(tester, const []);
    expect(height(tester), 0);
    await show(tester, ['Anjali']);
    await tester.pump(const Duration(milliseconds: 60));
    expect(height(tester), inExclusiveRange(0, 80));
    await tester.pumpAndSettle();
    expect(height(tester), 80 + Gap.m);

    await show(tester, const []);
    await tester.pump(const Duration(milliseconds: 60));
    expect(height(tester), inExclusiveRange(0, 80 + Gap.m));
    await tester.pumpAndSettle();
    expect(find.text('Anjali'), findsNothing);
  });
}
