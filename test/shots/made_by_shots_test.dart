import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/app.dart';
import 'package:pharmacy/app/boot.dart';

import '../support/app_harness.dart';

/// The page that says who made the demo, to check by eye: `build/shots/made_by_*.png`.
void main() {
  for (final dark in [false, true]) {
    final name = dark ? 'night' : 'day';
    testWidgets('by $name', (tester) async {
      await startApp(tester, dark: dark, lessMotion: true, madeBy: true);
      await shot(tester, 'made_by_${dark ? 'dark' : 'light'}');
    });

    testWidgets('by $name, from its start into the demo', (tester) async {
      await startApp(tester, dark: dark, welcomed: false, madeBy: true, wait: false);
      await filmstrip(tester, 'made_by_$name', const [
        0, 500, 700, 900, 1100, 1300, 1600, 1900, 2400, 2800, 3300, 4300, //
        6000, 6200, 6600, 8300, 8900, 9400,
      ]);
      await tester.tap(find.text('Open the demo'));
      await filmstrip(tester, 'made_by_${name}_opens', const [0, 200, 350, 500, 650, 1200]);
    });
  }

  testWidgets('behind the doors of the opening', (tester) async {
    final app = await startApp(tester, welcomed: false, madeBy: true);
    await tester.pumpWidget(
      Boot(
        start: () async =>
            UncontrolledProviderScope(container: app.container, child: const PharmacyApp()),
      ),
    );
    await filmstrip(tester, 'made_by_doors', const [
      800, 1100, 1250, 1350, 1450, 1550, 1700, 1900, 2200, 2600, 3200, 4000, //
    ]);
  });

  for (final (name, size, text) in const [
    ('small', Size(320, 568), 1.0),
    ('small_large_text', Size(320, 640), 2.0),
    ('tablet', Size(834, 1112), 1.0),
    ('sideways', Size(844, 390), 1.0),
    ('sideways_large_text', Size(844, 390), 2.0),
    ('tablet_sideways', Size(1112, 834), 1.0),
    ('half', Size(390, 400), 1.0),
  ]) {
    testWidgets('on a screen that is $name', (tester) async {
      await startApp(tester, size: size, text: text, lessMotion: true, madeBy: true);
      await shot(tester, 'made_by_$name');
    });
  }
}
