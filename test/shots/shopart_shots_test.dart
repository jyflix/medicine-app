import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/promo_art.dart';
import 'package:pharmacy/core/art/receipt.dart';
import 'package:pharmacy/core/art/role_emblem.dart';
import 'package:pharmacy/core/art/shop_front.dart';
import 'package:pharmacy/core/art/spot_art.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Promo, Role;
import 'package:pharmacy_core/src/seed/catalogue.dart' show demoPromos;

import '../support/shots.dart';

Widget host(Widget child, {Role role = Role.customer, Brightness mode = Brightness.light}) =>
    MaterialApp(
      key: ValueKey((role, mode)),
      debugShowCheckedModeBanner: false,
      theme: buildTheme(role, mode),
      home: Scaffold(body: child),
    );

/// A bill the way a screen would fill it in.
class Bill extends StatelessWidget {
  const Bill({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text('Asha Medicals', textAlign: TextAlign.center, style: context.text.titleLarge),
      Text('Order 1042', textAlign: TextAlign.center, style: context.text.bodySmall),
      const ReceiptRule(),
      const ReceiptLine('Dolvita 650, 2 strips', '₹60.00'),
      const ReceiptLine('Zincolex syrup', '₹118.00'),
      const ReceiptLine('Delivery', '₹20.00'),
      ReceiptLine('You saved', '-₹20.00', color: context.pal.good),
      const ReceiptRule(),
      const ReceiptLine('Total paid', '₹178.00', strong: true),
    ],
  );
}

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
    usePhone(tester, size: const Size(1120, 560), scale: 1.6);
    for (final (role, mode) in [
      (Role.customer, Brightness.light),
      (Role.customer, Brightness.dark),
      (Role.shopkeeper, Brightness.light),
      (Role.shopkeeper, Brightness.dark),
      (Role.rider, Brightness.light),
      (Role.admin, Brightness.dark),
    ]) {
      await tester.pumpWidget(
        host(
          role: role,
          mode: mode,
          const Padding(
            padding: EdgeInsets.all(20),
            child: Wrap(
              spacing: 24,
              runSpacing: 24,
              children: [
                SizedBox(width: 350, child: ShopFront(open: 1, name: 'Asha Medicals')),
                SizedBox(width: 350, child: ShopFront(open: 0, name: 'Asha Medicals')),
                SizedBox(
                  width: 300,
                  child: ShopFront(open: 1, name: 'Sri Venkateshwara Medical and General Stores'),
                ),
                SizedBox(
                  width: 420,
                  child: ShopFront(open: 0.5, name: 'Sri Venkateshwara Medicals'),
                ),
                SizedBox(width: 260, child: ShopFront(open: 1, name: 'Asha Medicals', height: 160)),
                SizedBox(width: 180, child: ShopFront(open: 1, name: 'Asha Medicals')),
              ],
            ),
          ),
        ),
      );
      await shot(tester, 'shopart_front_${role.name}_${mode.name}');
    }
  });

  testWidgets('shutter moving', (tester) async {
    usePhone(tester, size: const Size(300, 200), scale: 1.3);
    final open = ValueNotifier<double>(0);
    addTearDown(open.dispose);
    for (final mode in Brightness.values) {
      open.value = 0;
      await tester.pumpWidget(
        host(
          mode: mode,
          Center(
            child: ValueListenableBuilder(
              valueListenable: open,
              builder: (context, at, _) => ShopFront(open: at, name: 'Asha Medicals', height: 172),
            ),
          ),
        ),
      );
      open.value = 1;
      await tester.pump();
      await filmstrip(tester, 'shopart_opening_${mode.name}', const [
        ...[0, 60, 120, 180, 240, 300, 360, 420, 480, 560],
        ...[640, 760, 900, 1100, 1400],
      ], columns: 5);
      open.value = 0;
      await tester.pump();
      await filmstrip(tester, 'shopart_closing_${mode.name}', const [
        ...[0, 80, 160, 240, 320, 380, 420, 460, 500, 560],
        ...[640, 720, 800, 900, 1050, 1200, 1400, 1600, 1800, 2200],
      ], columns: 5);
    }
  });

  testWidgets('shop shutter', (tester) async {
    usePhone(tester, size: const Size(760, 560), scale: 1.6);
    for (final (role, mode) in [
      (Role.shopkeeper, Brightness.light),
      (Role.shopkeeper, Brightness.dark),
      (Role.admin, Brightness.light),
    ]) {
      await tester.pumpWidget(
        host(
          role: role,
          mode: mode,
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 30,
              runSpacing: 10,
              children: [
                for (final open in [false, true])
                  SizedBox(
                    width: 350,
                    child: ShopShutter(open: open, name: 'Asha Medicals', onChanged: (_) async {}),
                  ),
                SizedBox(
                  width: 350,
                  child: ShopShutter(
                    key: const ValueKey('busy'),
                    open: false,
                    name: 'Asha Medicals',
                    onChanged: (_) => Completer<void>().future,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final busy = tester.getRect(find.byKey(const ValueKey('busy')));
      await tester.tapAt(busy.bottomCenter - const Offset(0, 34));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 1000));
      await shot(tester, 'shopart_shutter_${role.name}_${mode.name}');
    }
  });

  testWidgets('shutter dragged', (tester) async {
    usePhone(tester, size: const Size(350, 260), scale: 1.2);
    await tester.pumpWidget(
      host(
        role: Role.shopkeeper,
        Center(
          child: ShopShutter(
            open: false,
            name: 'Asha Medicals',
            onChanged: (_) => Completer<void>().future,
          ),
        ),
      ),
    );
    // Moves on its own clock, so the strip shows the finger pulling.
    final finger = TestPointer();
    var at = const Offset(175, 200);
    tester.binding.handlePointerEvent(finger.down(at));
    final hand = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      at = at.translate(0, -5);
      if (timer.tick < 26) return tester.binding.handlePointerEvent(finger.move(at));
      timer.cancel();
      tester.binding.handlePointerEvent(finger.up());
    });
    addTearDown(hand.cancel);
    await filmstrip(tester, 'shopart_drag', const [
      ...[0, 80, 160, 240, 320, 400, 460, 540, 640, 760],
      ...[900, 1100, 1300, 1500, 1700],
    ], columns: 5);
  });

  final banners = [
    ...demoPromos(),
    const Promo(
      id: 'capsule',
      title: 'Never miss a dose',
      body: 'Set a reminder and we will nudge you on time.',
      cta: 'Set a reminder',
      art: 'capsule',
      colorA: 0xFF0B6E80,
      colorB: 0xFFFF9F8F,
    ),
    const Promo(
      id: 'device',
      title: 'Check your pressure',
      body: 'A monitor with big numbers.',
      art: 'device',
      colorA: 0xFFFFD45E,
      colorB: 0xFF087F5B,
    ),
  ];

  testWidgets('promo art', (tester) async {
    usePhone(tester, size: const Size(960, 180), scale: 1.8);
    for (final mode in Brightness.values) {
      await tester.pumpWidget(
        host(
          mode: mode,
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Row(
              children: [
                for (final (i, key) in PromoArt.keys.indexed)
                  Padding(
                    padding: const EdgeInsets.all(5),
                    child: PromoArt(
                      key,
                      size: 150,
                      a: Color(banners[i % banners.length].colorA),
                      b: Color(banners[i % banners.length].colorB),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await shot(tester, 'shopart_promo_art_${mode.name}');
    }
  });

  testWidgets('promo art moving', (tester) async {
    usePhone(tester, size: const Size(728, 130), scale: 1.25);
    await tester.pumpWidget(
      host(
        Row(
          children: [
            for (final (i, key) in PromoArt.keys.indexed)
              Padding(
                padding: const EdgeInsets.all(2),
                child: PromoArt(
                  key,
                  size: 116,
                  a: Color(banners[i % banners.length].colorA),
                  b: Color(banners[i % banners.length].colorB),
                ),
              ),
          ],
        ),
      ),
    );
    await filmstrip(tester, 'shopart_promo_moving', [
      for (var i = 0; i < 18; i++) i * 280,
    ], columns: 2);
  });

  testWidgets('promo cards', (tester) async {
    for (final (mode, text, width) in [
      (Brightness.light, 1.0, 350.0),
      (Brightness.dark, 1.0, 350.0),
      (Brightness.light, 2.0, 280.0),
      (Brightness.light, 1.15, 310.0),
      (Brightness.dark, 1.3, 330.0),
    ]) {
      usePhone(tester, size: Size(width * 2 + 60, text > 1.5 ? 1360 : 640), scale: 1.5, text: text);
      await tester.pumpWidget(
        host(
          mode: mode,
          Padding(
            padding: const EdgeInsets.all(20),
            child: Wrap(
              spacing: 20,
              runSpacing: 12,
              children: [
                for (final promo in banners)
                  SizedBox(
                    width: width,
                    child: PromoCard(promo: promo, onTap: () {}),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await shot(tester, 'shopart_promo_${mode.name}_$text');
    }
  });

  testWidgets('promo carousel', (tester) async {
    usePhone(tester, size: const Size(390, 230), scale: 1.2);
    final pages = PageController(viewportFraction: 0.92);
    addTearDown(pages.dispose);
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Align(
            child: SizedBox(
              height: PromoCard.heightFor(context, 390 * 0.92 - 10, banners),
              child: PageView.builder(
                controller: pages,
                itemCount: banners.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: ListenableBuilder(
                    listenable: pages,
                    builder: (context, _) => PromoCard(
                      promo: banners[i],
                      shift: PromoCard.shiftOf(pages, i),
                      onTap: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(
      pages.animateToPage(1, duration: const Duration(milliseconds: 700), curve: Curves.easeInOut),
    );
    await filmstrip(tester, 'shopart_promo_carousel', const [
      ...[0, 120, 200, 280, 350, 420, 500, 600, 720],
    ], columns: 3);
  });

  testWidgets('receipt', (tester) async {
    for (final (mode, text) in [
      (Brightness.light, 1.0),
      (Brightness.dark, 1.0),
      (Brightness.light, 2.0),
    ]) {
      usePhone(
        tester,
        size: Size(text > 1 ? 680 : 760, text > 1 ? 1000 : 420),
        scale: 1.5,
        text: text,
      );
      await tester.pumpWidget(
        host(
          mode: mode,
          role: Role.shopkeeper,
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 20,
              children: [
                for (final receipt in const [
                  ReceiptPaper(child: Bill()),
                  ReceiptPrinter(child: Bill()),
                ])
                  Expanded(child: receipt),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await shot(tester, 'shopart_receipt_${mode.name}_$text');
    }
  });

  testWidgets('receipt printing', (tester) async {
    usePhone(tester, size: const Size(340, 420), scale: 1.1);
    for (final mode in Brightness.values) {
      await tester.pumpWidget(
        host(
          mode: mode,
          const Padding(
            padding: EdgeInsets.all(20),
            child: Align(
              alignment: Alignment.topCenter,
              child: ReceiptPrinter(child: Bill()),
            ),
          ),
        ),
      );
      await filmstrip(tester, 'shopart_printing_${mode.name}', const [
        ...[20, 60, 100, 180, 260, 340, 420, 520, 640, 760],
        ...[880, 960, 1040, 1120, 1240, 1360, 1500, 1700],
      ], columns: 6);
    }
  });
}
