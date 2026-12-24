import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/art/role_emblem.dart';
import 'package:pillion/core/art/shop_front.dart';
import 'package:pillion/core/art/spot_art.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion_core/pillion_core.dart' show Role;

import '../support/shots.dart';

Widget host(Widget child, {Role role = Role.customer, Brightness mode = Brightness.light}) =>
    MaterialApp(
      key: ValueKey((role, mode)),
      debugShowCheckedModeBanner: false,
      theme: buildTheme(role, mode),
      home: Scaffold(body: child),
    );

void main() {
  setUpAll(loadFonts);

  testWidgets('spots at rest', (tester) async {
    usePhone(tester, size: const Size(860, 700), scale: 1.6);
    for (final (role, mode) in [
      (Role.customer, Brightness.light),
      (Role.customer, Brightness.dark),
      (Role.shopkeeper, Brightness.light),
    ]) {
      await tester.pumpWidget(
        host(
          role: role,
          mode: mode,
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Wrap(
              children: [
                for (final kind in SpotKind.values)
                  Padding(padding: const EdgeInsets.all(6), child: Spot(kind)),
              ],
            ),
          ),
        ),
      );
      await shot(tester, 'shopart_spots_${role.name}_${mode.name}');
    }
  });

  testWidgets('spots moving', (tester) async {
    usePhone(tester, size: const Size(728, 208), scale: 1.25);
    await tester.pumpWidget(
      host(
        Wrap(
          children: [
            for (final kind in SpotKind.values)
              Padding(padding: const EdgeInsets.all(2), child: Spot(kind, size: 100)),
          ],
        ),
      ),
    );
    await filmstrip(tester, 'shopart_spots_moving', [
      for (var i = 0; i < 16; i++) i * 300,
    ], columns: 2);
  });

  testWidgets('roles', (tester) async {
    usePhone(tester, size: const Size(1040, 220), scale: 1.6);
    for (final mode in Brightness.values) {
      await tester.pumpWidget(
        host(
          mode: mode,
          Row(
            children: [
              for (final role in Role.values)
                Padding(padding: const EdgeInsets.all(4), child: RoleEmblem(role, size: 200)),
            ],
          ),
        ),
      );
      await shot(tester, 'shopart_roles_${mode.name}');
    }
  });

  testWidgets('roles moving', (tester) async {
    usePhone(tester, size: const Size(600, 120), scale: 1.4);
    final run = AnimationController(vsync: tester, duration: Motion.scene);
    addTearDown(run.dispose);
    await tester.pumpWidget(
      host(
        AnimatedBuilder(
          animation: run,
          builder: (context, _) => Row(
            children: [for (final role in Role.values) RoleEmblem(role, size: 120, t: run.value)],
          ),
        ),
      ),
    );
    run.forward().ignore();
    await tester.pump();
    await filmstrip(tester, 'shopart_roles_moving', [
      for (var i = 0; i < 16; i++) i * 75,
    ], columns: 2);
  });

  testWidgets('role picker', (tester) async {
    for (final (mode, text, width) in [
      (Brightness.light, 1.0, 390.0),
      (Brightness.dark, 1.0, 390.0),
      (Brightness.light, 2.0, 320.0),
    ]) {
      usePhone(tester, size: Size(width, text == 1 ? 620 : 1100), scale: 2, text: text);
      await tester.pumpWidget(
        host(
          mode: mode,
          ListView(
            padding: const EdgeInsets.fromLTRB(20, 30, 20, 20),
            children: [
              for (final (role, title, words) in const [
                (Role.customer, 'Customer', 'Order medicines to your door'),
                (Role.shopkeeper, 'Shopkeeper', 'Run the counter and pack orders'),
                (Role.rider, 'Delivery partner', 'Deliver nearby and get paid'),
                (Role.admin, 'Admin', 'Look after the shop and the team'),
                (Role.support, 'Support', 'Help people when something is wrong'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: RoleCapsule(role: role, title: title, subtitle: words, onTap: () {}),
                ),
            ],
          ),
        ),
      );
      await shot(tester, 'shopart_picker_${mode.name}_$text');
    }
  });

  testWidgets('shop front', (tester) async {
    usePhone(tester, size: const Size(800, 560), scale: 1.8);
    for (final (role, mode) in [
      (Role.customer, Brightness.light),
      (Role.customer, Brightness.dark),
      (Role.shopkeeper, Brightness.light),
      (Role.shopkeeper, Brightness.dark),
    ]) {
      await tester.pumpWidget(
        host(
          role: role,
          mode: mode,
          const Padding(
            padding: EdgeInsets.all(20),
            child: Wrap(
              spacing: 40,
              runSpacing: 30,
              children: [
                SizedBox(width: 350, child: ShopFront(open: 1, name: 'Asha Medicals')),
                SizedBox(width: 350, child: ShopFront(open: 0, name: 'Asha Medicals')),
                SizedBox(
                  width: 350,
                  child: ShopFront(open: 0.5, name: 'Sri Venkateshwara Medical and General Stores'),
                ),
              ],
            ),
          ),
        ),
      );
      await shot(tester, 'shopart_front_${role.name}_${mode.name}');
    }
  });
}
