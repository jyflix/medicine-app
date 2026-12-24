import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion/core/widgets/numbers.dart';
import 'package:pillion/core/widgets/panel.dart';
import 'package:pillion/core/widgets/stepper.dart';
import 'package:pillion_core/pillion_core.dart' show Money, Role;

import '../support/shots.dart';

/// The same widgets in light and dark, side by side.
Widget both(Widget Function(BuildContext context) build, {Role role = Role.customer}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: buildTheme(role, Brightness.light),
  home: Row(
    children: [
      for (final mode in Brightness.values.reversed)
        Expanded(
          child: Theme(
            data: buildTheme(role, mode),
            child: Scaffold(
              body: Padding(padding: const EdgeInsets.all(16), child: Builder(builder: build)),
            ),
          ),
        ),
    ],
  ),
);

/// Shows a value that the test changes.
Widget live<T>(ValueNotifier<T> value, Widget Function(T value) build) =>
    ValueListenableBuilder(valueListenable: value, builder: (_, now, _) => build(now));

void main() {
  setUpAll(loadFonts);

  testWidgets('numbers roll', (tester) async {
    usePhone(tester, size: const Size(420, 250), scale: 1.5);
    final count = ValueNotifier(9);
    final money = ValueNotifier(const Money(99900));
    await tester.pumpWidget(
      both(
        (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            live(count, (n) => RollingNumber(value: n, style: numberStyle(40))),
            live(money, (m) => RollingMoney(value: m, style: numberStyle(34))),
            live(money, (m) => RollingMoney(value: m, compact: true, style: numberStyle(26))),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                live(money, (m) => RollingMoney(value: m, style: numberStyle(20))),
                Text(' per strip', style: context.text.bodyMedium),
              ],
            ),
            live(count, (n) => RollingNumber(value: n, suffix: ' min', minDigits: 2)),
          ],
        ),
      ),
    );
    await tester.pump();
    count.value = 10;
    money.value = const Money(105050);
    await tester.pump();
    await filmstrip(tester, 'inputs_numbers_up', [0, 40, 80, 120, 160, 200, 260, 320, 400, 500, 640, 900], columns: 4);
    count.value = 9;
    money.value = const Money(24000);
    await tester.pump();
    await filmstrip(tester, 'inputs_numbers_down', [0, 40, 80, 120, 160, 200, 260, 320, 400, 500, 640, 900], columns: 4);
    await tester.pumpAndSettle();
  });

  testWidgets('stepper opens and shuts', (tester) async {
    usePhone(tester, size: const Size(400, 176), scale: 2);
    final count = ValueNotifier(0);
    await tester.pumpWidget(
      both(
        (context) => Panel(
          child: Column(
            spacing: 12,
            children: [
              live(count, (n) => QuantityStepper(value: n, onChanged: (v) => count.value = v)),
              live(
                count,
                (n) => QuantityStepper(value: n, small: true, onChanged: (v) => count.value = v),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    count.value = 1;
    await tester.pump();
    await filmstrip(tester, 'inputs_stepper_open', [
      0, 32, 64, 96, 128, 160, 200, 260, 320, 400, 520, 800, //
    ], columns: 4);
    count.value = 0;
    await tester.pump();
    await filmstrip(tester, 'inputs_stepper_shut', [
      0, 32, 64, 96, 128, 160, 200, 260, 320, 400, 520, 800, //
    ], columns: 4);
    await tester.pumpAndSettle();
  });

  testWidgets('stepper states', (tester) async {
    for (final (name, text) in [('states', 1.0), ('states_large', 2.0)]) {
      usePhone(tester, size: const Size(640, 408), scale: 2, text: text);
      await tester.pumpWidget(
        both(
          (context) => Panel(
            child: Column(
              spacing: 10,
              children: [
                for (final (value, max, on) in [
                  (0, 5, true),
                  (3, 5, true),
                  (5, 5, true),
                  (12, 99, true),
                  (0, 5, false),
                  (2, 5, false),
                ])
                  Row(
                    spacing: 16,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final small in [false, true])
                        QuantityStepper(
                          value: value,
                          max: max,
                          enabled: on,
                          small: small,
                          onChanged: (_) {},
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await shot(tester, 'inputs_stepper_$name');
    }
  });
}
