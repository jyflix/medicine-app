import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../test/support/shots.dart';
import 'phone.dart';

/// Four phones for the start and for each role, in front of its wall. Every screen is one that the
/// tests in `test/shots` have drawn, and is shown with a few words above it.
const _pictures = <String, (Role, List<(String screen, String words)>)>{
  'start': (
    Role.customer,
    [
      ('made_by_light', 'Open the demo'),
      ('made_by_dark', 'By day or by night'),
      ('welcome_tour_0_light', 'Take the tour'),
      ('welcome_roles_light', 'Choose a role'),
    ],
  ),
  'customer': (
    Role.customer,
    [
      ('shop_home_light_1', 'Order in a few taps'),
      ('shop_product_light_1', 'Find it for less'),
      ('order_live_light', 'Track your order'),
      ('care_today_light', 'Never miss a dose'),
    ],
  ),
  'shopkeeper': (
    Role.shopkeeper,
    [
      ('counter_today_light', 'See what to do'),
      ('counter_review_light', 'Review prescriptions'),
      ('counter_order_packing_light', 'Pack orders'),
      ('stock_till_done_light', 'Sell at the counter'),
    ],
  ),
  'rider': (
    Role.rider,
    [
      ('ride_home_offers_light', 'Accept or decline'),
      ('ride_job_3ride_light', 'Find the way'),
      ('ride_job_5change_light', 'Give the right change'),
      ('ride_job_7done_light', 'See your earnings'),
    ],
  ),
  'admin': (
    Role.admin,
    [
      ('admin_home_light', 'See today at a glance'),
      ('office_reports_light', 'Reports for any day'),
      ('admin_people_light', 'Approve staff'),
      ('manage_place_set_light', 'Set the delivery area'),
    ],
  ),
  'support': (
    Role.support,
    [
      ('support_inbox_light', 'See who is waiting'),
      ('support_chat_answered_light', 'Reply in the app'),
      ('support_refund_item_light', 'Refund an item'),
      ('support_order_road_light', 'Find any order'),
    ],
  ),
  'dark': (
    Role.customer,
    [
      ('order_live_dark', 'Customer'),
      ('counter_order_packing_dark', 'Shop'),
      ('ride_job_3ride_dark', 'Rider'),
      ('admin_home_dark', 'Owner'),
    ],
  ),
};

void main() {
  for (final MapEntry(key: name, value: (role, screens)) in _pictures.entries) {
    testWidgets('the picture of $name', (tester) async {
      final images = <ui.Image>[
        for (final (screen, _) in screens)
          (await tester.runAsync(() => _screen(screen, dark: screen.contains('_dark'))))!,
      ];
      const across = 1480.0, down = 830.0;
      tester.view
        ..devicePixelRatio = 1.2
        ..physicalSize = const Size(across, down) * 1.2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(role, Brightness.light),
          home: Material(
            type: MaterialType.transparency,
            child: RoleWall(
              role,
              night: name == 'dark',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final (i, (_, words)) in screens.indexed)
                    _Captioned(words, role: role, screen: images[i]),
                ],
              ),
            ),
          ),
        ),
      );
      await saveWebp(tester, 'docs/media/$name.webp');
    });
  }

  testWidgets('the picture for links', (tester) async {
    final screens = <ui.Image>[
      for (final name in [
        'counter_order_packing_light',
        'order_live_light',
        'ride_home_offers_light',
      ])
        (await tester.runAsync(() => _screen(name, dark: false)))!,
    ];
    // Exactly what GitHub asks for.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 640);
    addTearDown(tester.view.reset);
    final pal = Pal.of(Role.customer, Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Role.customer, Brightness.light),
        home: Material(
          child: RoleWall(
            Role.customer,
            corner: 0,
            child: Stack(
              children: [
                for (var i = 0; i < 3; i++)
                  Positioned(
                    left: const [574.0, 1002.0, 788.0][i],
                    top: const [118.0, 118.0, 52.0][i],
                    child: PhoneBody(width: 252, screen: screens[const [0, 2, 1][i]]),
                  ),
                Positioned(
                  left: 64,
                  top: 0,
                  bottom: 0,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CustomPaint(
                        size: const Size(150, 66),
                        painter: CapsulePainter(a: Colors.white, b: pal.accent),
                      ),
                      const SizedBox(height: 34),
                      Text(
                        appName,
                        style: numberStyle(92, weight: FontWeight.w800, color: Colors.white),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Medicines from the\npharmacy around the corner',
                        style: numberStyle(
                          31,
                          weight: FontWeight.w500,
                          color: Colors.white,
                        ).copyWith(height: 1.3),
                      ),
                      const SizedBox(height: 34),
                      DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          color: pal.accent,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
                          child: Text(
                            'Android and iPhone',
                            style: numberStyle(22, weight: FontWeight.w600, color: pal.onAccent),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await savePng(tester, 'docs/media/social.png');
  });
}

/// One of the screens that the tests drew, with the phone's own symbols on it.
Future<ui.Image> _screen(String name, {required bool dark}) async {
  final file = File('build/shots/$name.png');
  if (!file.existsSync()) {
    fail('Draw the screens first: flutter test test/shots --dart-define=SHOT_SCALE=2');
  }
  final codec = await ui.instantiateImageCodec(await file.readAsBytes());
  final image = (await codec.getNextFrame()).image;
  return dressed(
    image,
    scale: image.width / phone.width,
    time: DateTime(2026, 6, 18, 11, 20),
    symbols: dark ? Brightness.light : Brightness.dark,
  );
}

class _Captioned extends StatelessWidget {
  const _Captioned(this.words, {required this.role, required this.screen});

  final String words;
  final Role role;
  final ui.Image screen;

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(role, Brightness.light);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          words,
          style: numberStyle(22, weight: FontWeight.w600, color: pal.onPrimary),
        ),
        const SizedBox(height: 20),
        PhoneBody(width: 300, screen: screen),
      ],
    );
  }
}
