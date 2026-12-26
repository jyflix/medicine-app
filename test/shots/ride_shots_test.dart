import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/ride_scene.dart';
import 'package:pharmacy/core/art/scooter.dart';
import 'package:pharmacy/core/art/welcome_scenes.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../support/shots.dart';

Widget host(Widget child, {Role role = Role.customer, Brightness mode = Brightness.light}) =>
    MaterialApp(
      // A fresh app for each theme. The same one would fade over from the last.
      key: ValueKey((role, mode)),
      debugShowCheckedModeBanner: false,
      theme: buildTheme(role, mode),
      home: Scaffold(body: child),
    );

/// The same thing for every role, light on the left and dark on the right.
Widget everyRole(Widget child) => MaterialApp(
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
                        child: Center(child: child),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
    ],
  ),
);

/// Pictures of one size in rows, with a little air between them.
Widget sheet(Size size, List<Widget> children) => Wrap(
  spacing: 8,
  runSpacing: 8,
  children: [for (final child in children) SizedBox.fromSize(size: size, child: child)],
);

/// Lets anything that moves by itself get going.
Future<void> run(WidgetTester tester, [int ms = 600]) async {
  for (var i = 0; i < ms; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('scooter', (tester) async {
    usePhone(tester, size: const Size(1080, 1060));
    for (final mode in Brightness.values.reversed) {
      await tester.pumpWidget(
        host(
          mode: mode,
          const Center(
            child: Wrap(
              spacing: 20,
              runSpacing: 40,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Scooter(size: 330),
                Scooter(size: 330, wind: 1),
                Scooter(size: 330, stand: 1, wave: 1),
                Scooter(size: 330, lean: 1, squash: 1, wind: 0.5, time: 0.3),
                Scooter(size: 330, lean: -1, wind: 0.7, time: 0.6, light: true),
                Scooter(size: 330, rider: false, stand: 1),
                Scooter(size: 330, parcel: false),
                Scooter(size: 220),
                Scooter(size: 120),
                Scooter(size: 64),
              ],
            ),
          ),
        ),
      );
      await shot(tester, 'ride_scooter_${mode.name}');
    }
  });

  testWidgets('scooter roles', (tester) async {
    usePhone(tester, size: const Size(1000, 900));
    await tester.pumpWidget(
      everyRole(
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Scooter(size: 170),
            Scooter(size: 110, rider: false),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [Scooter(size: 56), ScooterMark(), ScooterMark(size: 20)],
            ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [ScooterPin(), ScooterPin(size: 44, heading: 60)],
            ),
          ],
        ),
      ),
    );
    await shot(tester, 'ride_scooter_roles');
  });

  testWidgets('mark and pin', (tester) async {
    usePhone(tester, size: const Size(390, 300), scale: 3);
    for (final mode in Brightness.values.reversed) {
      await tester.pumpWidget(
        host(
          mode: mode,
          const Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ScooterMark(size: 72),
                  ScooterMark(size: 48),
                  ScooterMark(),
                  ScooterMark(size: 20),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ScooterPin(size: 96),
                  ScooterPin(),
                  ScooterPin(heading: 60),
                  ScooterPin(size: 40, heading: 200),
                ],
              ),
            ],
          ),
        ),
      );
      await shot(tester, 'ride_small_${mode.name}');
    }
  });

  testWidgets('street roles', (tester) async {
    usePhone(tester, size: const Size(1200, 1240));
    await tester.pumpWidget(everyRole(const RideScene(speed: 1, height: 248)));
    await run(tester, 1200);
    await shot(tester, 'ride_street_roles');
  });

  testWidgets('street long', (tester) async {
    usePhone(tester, size: const Size(1600, 780));
    for (final mode in Brightness.values.reversed) {
      await tester.pumpWidget(
        host(
          mode: mode,
          Column(
            children: [
              for (final speed in const [0.0, 1.0, 9.0]) RideScene(speed: speed, height: 260),
            ],
          ),
        ),
      );
      await run(tester, 3000);
      await shot(tester, 'ride_street_long_${mode.name}');
    }
  });

  testWidgets('ride strips', (tester) async {
    usePhone(tester, size: const Size(390, 240));
    final state = ValueNotifier((speed: 0.0, rider: true));
    await tester.pumpWidget(
      host(
        role: Role.rider,
        ValueListenableBuilder(
          valueListenable: state,
          builder: (context, now, _) => RideScene(speed: now.speed, rider: now.rider),
        ),
      ),
    );
    await run(tester);
    for (final (name, next, at) in const [
      (
        'go',
        (speed: 1.0, rider: true),
        [0, 60, 110, 160, 210, 260, 380, 520, 700, 900, 1400, 2400],
      ),
      (
        'stop',
        (speed: 0.0, rider: true),
        [0, 160, 320, 500, 700, 950, 1200, 1300, 1380, 1460, 1600, 2200],
      ),
      ('off', (speed: 0.0, rider: false), [0, 60, 120, 180, 240, 300, 380, 600]),
      ('on', (speed: 0.0, rider: true), [0, 60, 140, 220, 300, 360, 420, 480]),
    ]) {
      state.value = next;
      await filmstrip(tester, 'ride_$name', at, columns: 4);
    }
  });

  testWidgets('close up', (tester) async {
    usePhone(tester, size: const Size(390, 520), scale: 3);
    for (final mode in Brightness.values.reversed) {
      await tester.pumpWidget(
        host(
          mode: mode,
          const Column(
            children: [RideScene(speed: 1, height: 260), RideScene(speed: 2, height: 260)],
          ),
        ),
      );
      await run(tester, 4400);
      await shot(tester, 'ride_close_${mode.name}');
    }
  });

  /// The same picture at many points of a drag, side by side.
  Future<void> scrub(
    WidgetTester tester,
    String name,
    Iterable<Widget> frames, {
    Brightness mode = Brightness.light,
    Size size = const Size(390, 400),
    int columns = 4,
  }) async {
    final down = (frames.length / columns).ceil();
    usePhone(tester, size: Size(columns * (size.width + 8) - 8, down * (size.height + 8) - 8));
    await tester.pumpWidget(
      host(
        mode: mode,
        // Otherwise the ride of the sheet before goes on in this one.
        KeyedSubtree(key: ValueKey(name), child: sheet(size, [...frames])),
      ),
    );
    await run(tester);
    await shot(tester, name);
  }

  testWidgets('welcome scrub', (tester) async {
    for (final (name, from, step) in const [
      ('drop', 0.0, 0.03),
      ('hop', 0.34, 0.03),
      ('town', 0.7, 0.075),
      ('stop', 1.52, 0.03),
      ('doses', 1.86, 0.0127),
    ]) {
      await scrub(tester, 'ride_welcome_$name', [
        for (var i = 0; i < 12; i++) WelcomeScenes(page: from + i * step, height: 400),
      ]);
    }
    await scrub(tester, 'ride_welcome_night', mode: Brightness.dark, [
      for (final page in const [0.0, 0.13, 0.3, 0.46, 0.58, 0.74, 1.0, 1.6, 1.8, 1.86, 1.93, 2.0])
        WelcomeScenes(page: page, height: 400),
    ]);
  });

  testWidgets('welcome still', (tester) async {
    usePhone(tester, size: const Size(390, 400));
    await tester.pumpWidget(host(const WelcomeScenes(page: 0, height: 400)));
    await filmstrip(tester, 'ride_welcome_loop', const [
      0,
      1040,
      1120,
      1250,
      1400,
      1500,
      1640,
      1700,
      1780,
      2700,
      4100,
      4350,
      5000,
      5900,
      6000,
      6120,
      6240,
      6700,
    ]);
    await tester.pumpWidget(host(const WelcomeScenes(page: 2, height: 400)));
    await run(tester, 2600);
    await filmstrip(tester, 'ride_welcome_care', const [
      0,
      300,
      450,
      600,
      900,
      1200,
      1500,
      2000,
      3000,
      3600,
      4000,
      4600,
    ]);
  });

  testWidgets('welcome roles', (tester) async {
    usePhone(tester, size: const Size(1600, 1040));
    await tester.pumpWidget(
      everyRole(
        Row(
          children: [
            for (final page in const [0.0, 0.5, 1.0, 2.0])
              Expanded(child: WelcomeScenes(page: page, height: 208)),
          ],
        ),
      ),
    );
    await run(tester, 2000);
    await shot(tester, 'ride_welcome_roles');
  });

  testWidgets('arrival', (tester) async {
    for (final mode in Brightness.values.reversed) {
      await scrub(tester, 'ride_arrival_${mode.name}', mode: mode, size: const Size(390, 240), [
        for (var i = 0; i < 16; i++) ArrivalScene(t: i / 15),
      ]);
    }
  });

  testWidgets('the way to the door', (tester) async {
    for (final mode in Brightness.values.reversed) {
      const size = Size(390, 270);
      await scrub(tester, 'ride_arrival_way_${mode.name}', mode: mode, size: size, [
        for (var i = 0; i < 24; i++) ArrivalScene(enter: i / 23, t: 0, behind: 28, height: 270),
      ]);
      // Then it toots, and the cat has a look.
      usePhone(tester, size: size);
      Widget at(double enter) =>
          host(mode: mode, ArrivalScene(enter: enter, t: 0.15, behind: 28, height: 270));
      await tester.pumpWidget(at(0.9));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpWidget(at(1));
      await filmstrip(tester, 'ride_arrival_toot_${mode.name}', columns: 4, const [
        0,
        300,
        380,
        460,
        640,
        720,
        900,
        980,
        1060,
        1140,
        1500,
        3000,
      ]);
    }
  });

  testWidgets('sizes', (tester) async {
    for (final (name, size) in const [
      ('small', Size(320, 150)),
      ('tall', Size(390, 560)),
      ('tablet', Size(834, 460)),
    ]) {
      await scrub(tester, 'ride_size_$name', size: size, columns: 2, [
        for (final page in const [0.0, 0.5, 1.0, 2.0])
          WelcomeScenes(page: page, height: size.height),
        ArrivalScene(t: 0, height: size.height),
        ArrivalScene(t: 1, height: size.height),
        RideScene(speed: 0, height: size.height),
        RideScene(speed: 1, height: size.height),
      ]);
    }
  });

  testWidgets('large text and less motion', (tester) async {
    usePhone(tester, size: const Size(390, 740), text: 2);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      host(
        const Column(
          children: [
            RideScene(
              speed: 1,
              height: 180,
              foreground: Align(
                alignment: Alignment.topLeft,
                child: Padding(padding: EdgeInsets.all(Gap.m), child: Text('8 min away')),
              ),
            ),
            RideScene(speed: 0, height: 160),
            WelcomeScenes(page: 2, height: 200),
            ArrivalScene(t: 1, height: 200),
          ],
        ),
      ),
    );
    await shot(tester, 'ride_calm');
  });
}
