import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/art/ride_scene.dart';
import 'package:pillion/core/art/scooter.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion_core/pillion_core.dart' show Role;

import '../support/shots.dart';

Widget host(Widget child, {Role role = Role.customer, Brightness mode = Brightness.light}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(role, mode),
      home: Scaffold(body: child),
    );

void main() {
  setUpAll(loadFonts);

  testWidgets('scooter large', (tester) async {
    usePhone(tester, size: const Size(760, 720));
    await tester.pumpWidget(host(const Center(child: Scooter(size: 720))));
    await shot(tester, 'ride_scooter_large');
    await tester.pumpWidget(
      host(
        const Center(
          child: Wrap(
            spacing: 20,
            runSpacing: 20,
            children: [
              Scooter(size: 340, wind: 1),
              Scooter(size: 340, stand: 1, wave: 1),
              Scooter(size: 340, lean: 1, squash: 1, wind: 0.5, time: 0.3),
              Scooter(size: 340, lean: -1, wind: 0.7, time: 0.6),
            ],
          ),
        ),
      ),
    );
    await shot(tester, 'ride_scooter_poses');
  });

  testWidgets('scooter roles', (tester) async {
    usePhone(tester, size: const Size(1000, 900), scale: 1);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Row(
          children: [
            for (final mode in Brightness.values.reversed)
              Expanded(
                child: Column(
                  children: [
                    for (final role in Role.values)
                      Expanded(
                        child: Theme(
                          data: buildTheme(role, mode),
                          child: Builder(
                            builder: (context) => ColoredBox(
                              color: context.pal.bg,
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                children: [
                                  Scooter(size: 170),
                                  Scooter(size: 110, rider: false, light: true),
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Scooter(size: 56),
                                      ScooterMark(),
                                      ScooterMark(size: 20),
                                    ],
                                  ),
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [ScooterPin(), ScooterPin(size: 44, heading: 60)],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    await shot(tester, 'ride_scooter_roles');
  });

  testWidgets('small ones', (tester) async {
    usePhone(tester, size: const Size(330, 200), scale: 3);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Row(
          children: [
            for (final (role, mode) in [
              (Role.customer, Brightness.light),
              (Role.rider, Brightness.light),
              (Role.shopkeeper, Brightness.dark),
            ])
              Expanded(
                child: Theme(
                  data: buildTheme(role, mode),
                  child: Builder(
                    builder: (context) => ColoredBox(
                      color: context.pal.bg,
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [ScooterMark(size: 48), ScooterMark(), ScooterMark(size: 20)],
                          ),
                          Scooter(size: 64),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [ScooterPin(), ScooterPin(size: 40, heading: 60)],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    await shot(tester, 'ride_small');
  });

  testWidgets('street roles', (tester) async {
    usePhone(tester, size: const Size(1200, 1240));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Row(
          children: [
            for (final mode in Brightness.values.reversed)
              Expanded(
                child: Column(
                  children: [
                    for (final role in Role.values)
                      Expanded(
                        child: Theme(
                          data: buildTheme(role, mode),
                          child: const RideScene(speed: 1, height: 248),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await shot(tester, 'ride_street_roles');
  });

  testWidgets('street long', (tester) async {
    usePhone(tester, size: const Size(1600, 780));
    for (final mode in Brightness.values.reversed) {
      await tester.pumpWidget(
        host(
          mode: mode,
          const Column(
            children: [
              RideScene(speed: 1, height: 260),
              RideScene(speed: 12, height: 260),
              RideScene(speed: 30, height: 260),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 2000));
      await shot(tester, 'ride_street_long_${mode.name}');
    }
  });

  testWidgets('ride strips', (tester) async {
    usePhone(tester, size: const Size(390, 240));
    final state = ValueNotifier((speed: 0.0, rider: true));
    Widget scene(Brightness mode, Role role) => host(
      mode: mode,
      role: role,
      ValueListenableBuilder(
        valueListenable: state,
        builder: (context, now, _) => RideScene(speed: now.speed, rider: now.rider),
      ),
    );
    await tester.pumpWidget(scene(Brightness.light, Role.rider));
    await tester.pump(const Duration(milliseconds: 500));
    state.value = (speed: 1.0, rider: true);
    await filmstrip(tester, 'ride_go', [
      0,
      80,
      160,
      260,
      380,
      520,
      700,
      900,
      1200,
      1500,
      1900,
      2400,
    ], columns: 4);
    state.value = (speed: 0.0, rider: true);
    await filmstrip(tester, 'ride_stop', [
      0,
      160,
      320,
      500,
      700,
      950,
      1200,
      1400,
      1600,
      1750,
      1900,
      2400,
    ], columns: 4);
    state.value = (speed: 0.0, rider: false);
    await filmstrip(tester, 'ride_off', [0, 60, 120, 180, 240, 300, 380, 600], columns: 4);
    state.value = (speed: 0.0, rider: true);
    await filmstrip(tester, 'ride_on', [0, 60, 140, 220, 300, 360, 420, 480, 560, 700], columns: 5);
  });

  testWidgets('close look', (tester) async {
    usePhone(tester, size: const Size(390, 520), scale: 3);
    for (final mode in Brightness.values.reversed) {
      await tester.pumpWidget(
        host(
          mode: mode,
          const Column(
            children: [RideScene(speed: 1, height: 260), RideScene(speed: 2.6, height: 260)],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await shot(tester, 'ride_close_${mode.name}');
    }
  });
}
