import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/capsule.dart';
import 'package:pharmacy/core/widgets/capsule_button.dart';
import 'package:pharmacy/core/widgets/nav_bar.dart';
import 'package:pharmacy/core/widgets/swipe_to_confirm.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show AppFault, Role;

import '../support/shots.dart';

Widget host(Widget child, {Role role = Role.customer, Brightness mode = Brightness.light}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(role, mode),
      home: Scaffold(body: child),
    );

void main() {
  setUpAll(loadFonts);

  testWidgets('buttons', (tester) async {
    usePhone(tester, size: const Size(390, 640));
    await tester.pumpWidget(
      host(
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              const Row(
                spacing: 14,
                children: [
                  CapsuleMark(size: 76),
                  CapsuleMark(size: 76, split: 0.5),
                  CapsuleMark(size: 76, split: 1),
                ],
              ),
              CapsuleButton(label: 'Accept order', onPressed: () {}),
              CapsuleButton(label: 'View basket', trailing: '₹240', onPressed: () {}),
              CapsuleButton(
                label: 'Add to basket',
                icon: Icons.add_rounded,
                tone: ButtonTone.soft,
                onPressed: () {},
              ),
              const CapsuleButton(label: 'Not ready', onPressed: null),
              Row(
                spacing: 10,
                children: [
                  CapsuleButton(label: 'Reorder', expand: false, small: true, onPressed: () {}),
                  CapsuleButton(
                    label: 'Cancel',
                    expand: false,
                    small: true,
                    tone: ButtonTone.danger,
                    onPressed: () {},
                  ),
                ],
              ),
              SwipeToConfirm(label: 'Swipe to place order', onConfirmed: () async {}),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await shot(tester, 'kit_buttons');
  });

  testWidgets('button working', (tester) async {
    usePhone(tester, size: const Size(390, 90));
    final work = Completer<void>();
    await tester.pumpWidget(
      host(
        Padding(
          padding: const EdgeInsets.all(17),
          child: CapsuleButton(label: 'Accept order', onPressed: () => work.future),
        ),
      ),
    );
    await tester.tap(find.text('Accept order'));
    await filmstrip(tester, 'kit_button_wait', [
      0,
      120,
      180,
      240,
      320,
      420,
      560,
      700,
      850,
      1000,
      1150,
      1300,
    ], columns: 3);
    work.complete();
    await filmstrip(tester, 'kit_button_done', [
      0,
      60,
      120,
      200,
      300,
      420,
      700,
      900,
      1100,
    ], columns: 3);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('swipe', (tester) async {
    usePhone(tester, size: const Size(390, 104));
    await tester.pumpWidget(
      host(
        Padding(
          padding: const EdgeInsets.all(18),
          child: SwipeToConfirm(
            label: 'Swipe to place order',
            done: 'Order placed',
            onConfirmed: () => Future<void>.delayed(const Duration(milliseconds: 900)),
          ),
        ),
      ),
    );
    final hand = await tester.startGesture(const Offset(80, 52));
    final frames = <int>[];
    for (var i = 0; i < 12; i++) {
      await hand.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await shot(tester, 'kit_swipe_mid');
    for (var i = 0; i < 12; i++) {
      await hand.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await hand.up();
    expect(frames, isEmpty);
    await filmstrip(tester, 'kit_swipe', [0, 80, 160, 300, 500, 700, 950, 1050, 1200], columns: 3);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('tabs', (tester) async {
    usePhone(tester, size: const Size(390, 130));
    final index = ValueNotifier(0);
    for (final (role, mode) in [
      (Role.customer, Brightness.light),
      (Role.rider, Brightness.light),
      (Role.shopkeeper, Brightness.dark),
    ]) {
      index.value = 0;
      await tester.pumpWidget(
        host(
          role: role,
          mode: mode,
          Align(
            alignment: Alignment.bottomCenter,
            child: ValueListenableBuilder(
              valueListenable: index,
              builder: (context, at, _) => CapsuleNavBar(
                index: at,
                onTap: (i) => index.value = i,
                items: const [
                  NavItem(Icons.home_outlined, Icons.home_rounded, 'Home'),
                  NavItem(Icons.receipt_long_outlined, Icons.receipt_long, 'Orders', badge: 3),
                  NavItem(Icons.medication_outlined, Icons.medication_rounded, 'Care'),
                  NavItem(Icons.person_outline, Icons.person, 'Account'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      index.value = 2;
      await tester.pump();
      await filmstrip(tester, 'kit_tabs_${role.name}_${mode.name}', [
        0,
        60,
        110,
        160,
        230,
        320,
        440,
        800,
      ], columns: 2);
    }
  });

  testWidgets('a refused action shakes and explains', (tester) async {
    usePhone(tester, size: const Size(390, 260));
    await tester.pumpWidget(
      host(
        Align(
          alignment: const Alignment(0, 0.8),
          child: CapsuleButton(
            label: 'Pack order',
            onPressed: () async => throw const AppFault('x', 'Only 2 of Paracetamol 650 left.'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pack order'));
    await filmstrip(tester, 'kit_refused', [0, 60, 120, 200, 300, 500], columns: 3);
    expect(find.text('Only 2 of Paracetamol 650 left.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Only 2 of Paracetamol 650 left.'), findsNothing);
  });
}
