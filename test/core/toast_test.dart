import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/kit.dart';
import 'package:pillion_core/pillion_core.dart' show Role;

void main() {
  late BuildContext page;

  Future<void> start(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Role.customer, Brightness.light),
      home: Builder(
        builder: (context) {
          page = context;
          return const SizedBox.expand();
        },
      ),
    ),
  );

  /// Lets [time] go by in frames, as on a phone.
  Future<void> wait(WidgetTester tester, Duration time) async {
    for (var gone = Duration.zero; gone < time; gone += const Duration(milliseconds: 50)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('every message stays its own time', (tester) async {
    await start(tester);
    Toast.show(page, 'First');
    await wait(tester, const Duration(seconds: 3));
    Toast.show(page, 'Second');
    await wait(tester, const Duration(milliseconds: 900));
    expect(find.text('First'), findsNothing);
    await wait(tester, const Duration(milliseconds: 1900));
    expect(find.text('Second'), findsOneWidget);
    await wait(tester, const Duration(milliseconds: 1500));
    expect(find.text('Second'), findsNothing);
  });

  testWidgets('a message shown by the button of another one stays', (tester) async {
    await start(tester);
    Toast.show(
      page,
      'Removed',
      action: 'Undo',
      onAction: () => Toast.show(page, 'It is back', tone: Tone.good),
    );
    await wait(tester, const Duration(milliseconds: 600));
    await tester.tap(find.text('Undo'));
    await wait(tester, const Duration(seconds: 2));
    expect(find.text('Removed'), findsNothing);
    expect(find.text('It is back'), findsOneWidget);
    await wait(tester, const Duration(seconds: 3));
    expect(find.text('It is back'), findsNothing);
  });

  testWidgets('the same words again stay up longer instead of dropping in twice', (tester) async {
    await start(tester);
    Toast.show(page, 'Only 3 left');
    await wait(tester, const Duration(seconds: 2));
    final at = tester.getTopLeft(find.text('Only 3 left'));
    Toast.show(page, 'Only 3 left');
    await tester.pump();
    expect(find.text('Only 3 left'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Only 3 left')), at);
    await wait(tester, const Duration(milliseconds: 2500));
    expect(find.text('Only 3 left'), findsOneWidget, reason: 'Counted from the second time');
    await wait(tester, const Duration(seconds: 2));
    expect(find.text('Only 3 left'), findsNothing);
  });

  testWidgets('two in the same moment leave only the last one', (tester) async {
    await start(tester);
    Toast.show(page, 'One');
    Toast.show(page, 'Two');
    await wait(tester, const Duration(milliseconds: 600));
    expect(find.text('One'), findsNothing);
    expect(find.text('Two'), findsOneWidget);
    Toast.hide();
    await wait(tester, const Duration(seconds: 1));
    expect(find.text('Two'), findsNothing);
  });
}
