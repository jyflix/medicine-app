import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/widgets/motion.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget? child, {bool still = false}) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [Unfold(child: child)]),
      ),
    ),
  );
  const box = SizedBox(key: ValueKey('box'), height: 100, width: 50);
  double height(WidgetTester tester) => tester.getSize(find.byType(Unfold)).height;

  testWidgets('makes room for what arrives and lets it fade out as it closes', (tester) async {
    await show(tester, null);
    expect(height(tester), 0);
    await show(tester, box);
    await tester.pump(const Duration(milliseconds: 60));
    expect(height(tester), inExclusiveRange(0, 100));
    await tester.pumpAndSettle();
    expect(height(tester), 100);

    await show(tester, null);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('box')), findsOneWidget, reason: 'Still fading out');
    expect(height(tester), inExclusiveRange(0, 100));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('box')), findsNothing);
    expect(height(tester), 0);
  });

  testWidgets('what leaves stays in sight while the space closes over it', (tester) async {
    await show(tester, box);
    await tester.pumpAndSettle();
    Clip clip() => tester
        .widget<ClipRect>(
          find.descendant(of: find.byType(Unfold), matching: find.byType(ClipRect)).first,
        )
        .clipBehavior;
    expect(clip(), Clip.none, reason: 'Shadows may reach out while it is open');

    await show(tester, null);
    expect(clip(), Clip.hardEdge, reason: 'It may not cover what moves up from below');
    final stack = tester.widget<Stack>(
      find.descendant(of: find.byType(Unfold), matching: find.byType(Stack)).last,
    );
    expect(stack.clipBehavior, Clip.none, reason: 'Its own box is already empty');
    await tester.pumpAndSettle();
    expect(clip(), Clip.none);
  });

  testWidgets('opens at once for people who want no movement', (tester) async {
    await show(tester, null, still: true);
    await show(tester, box, still: true);
    expect(height(tester), 100);
    await show(tester, const SizedBox(key: ValueKey('box'), height: 40), still: true);
    await tester.pump();
    expect(height(tester), 40);
    await show(tester, null, still: true);
    await tester.pump();
    expect(height(tester), 0);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('box')), findsNothing);
  });

  testWidgets('can change its mind halfway', (tester) async {
    await show(tester, box);
    for (final child in [null, box, null, box]) {
      await show(tester, child);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(height(tester), 100);
    expect(find.byKey(const ValueKey('box')), findsOneWidget);
  });
}
