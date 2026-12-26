import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/capsule_button.dart';
import 'package:pharmacy/core/widgets/page.dart';
import 'package:pharmacy/core/widgets/panel.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show OrderStatus, Role;

import '../kit/services_test.dart' show sampleOrder;
import '../support/shots.dart';

void main() {
  setUpAll(loadFonts);

  Widget screen() => AppPage(
    title: 'Order 4821',
    subtitle: 'Placed today at 9:41 am',
    actions: [
      RoundButton(icon: Icons.chat_bubble_outline_rounded, label: 'Chat', badge: 3, onTap: () {}),
      RoundButton(icon: Icons.share_outlined, label: 'Share', onTap: () {}),
    ],
    bottom: CapsuleButton(label: 'Track delivery', onPressed: () {}),
    children: [
      Panel(
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final s in OrderStatus.values) StatusTag(sampleOrder(status: s))],
        ),
      ),
      SectionTitle('In this order', action: 'See all', onAction: () {}),
      PanelGroup(
        children: [
          PanelRow(
            title: 'Address',
            subtitle: 'Flat 12, Palm Court, 4th Cross, Indiranagar',
            icon: Icons.home_outlined,
            onTap: () {},
          ),
          const PanelRow(title: 'Paid from wallet', icon: Icons.wallet_outlined, value: '₹482'),
          PanelRow(
            title: 'Leave at the door',
            subtitle: 'The rider will not ring',
            icon: Icons.doorbell_outlined,
            trailing: Switch(value: true, onChanged: (_) {}),
          ),
          PanelRow(title: 'Cancel order', icon: Icons.close_rounded, tone: Tone.bad, onTap: () {}),
        ],
      ),
      const SectionTitle('Bill'),
      const PanelGroup(
        children: [
          PanelRow(title: 'Items', value: '₹455'),
          PanelRow(title: 'Delivery', value: '₹25'),
          PanelRow(title: 'Rider tip', value: '₹20'),
          PanelRow(title: 'Total', value: '₹500'),
        ],
      ),
    ],
  );

  Future<void> open(WidgetTester tester, Role role, Brightness mode) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(role, mode),
        home: const AppPage(title: 'Good morning, Asha', subtitle: 'Delivering to Home'),
      ),
    );
    key.currentState!.push(MaterialPageRoute<void>(builder: (_) => screen())).ignore();
    await tester.pumpAndSettle();
  }

  for (final (name, role, mode, text) in [
    ('light', Role.customer, Brightness.light, 1.0),
    ('dark', Role.shopkeeper, Brightness.dark, 1.0),
    ('large', Role.rider, Brightness.light, 1.6),
  ]) {
    testWidgets('page, $name', (tester) async {
      usePhone(tester, text: text);
      await open(tester, role, mode);
      await shot(tester, 'page_$name');
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -46));
      await tester.pump();
      await shot(tester, 'page_${name}_mid');
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      await shot(tester, 'page_${name}_end');
      expect(tester.takeException(), isNull);
    });
  }
}
