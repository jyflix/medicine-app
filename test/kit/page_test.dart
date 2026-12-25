import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion/core/widgets/nav_bar.dart';
import 'package:pillion/core/widgets/page.dart';
import 'package:pillion_core/pillion_core.dart' show Role;

import '../support/shots.dart';

void main() {
  setUpAll(loadFonts);

  /// The title of a page on a small phone, once at the top and once in the bar.
  Future<void> show(
    WidgetTester tester,
    String title, {
    double text = 1,
    String? subtitle,
    double tall = 2000,
    ScrollController? controller,
    VoidCallback? onBack,
  }) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Role.customer, Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(320, 640), textScaler: TextScaler.linear(text)),
          child: AppPage(
            title: title,
            subtitle: subtitle,
            controller: controller,
            onBack: onBack,
            children: [SizedBox(height: tall)],
          ),
        ),
      ),
    );
  }

  bool isCut(WidgetTester tester, String title) => tester
      .renderObject<RenderParagraph>(
        find.descendant(of: find.text(title), matching: find.byType(RichText)),
      )
      .didExceedMaxLines;

  testWidgets('a long title gets smaller before it loses letters', (tester) async {
    await show(tester, 'Orders');
    final tall = tester.getRect(find.text('Orders')).height;
    const long = 'Account blocked';
    await show(tester, long, text: 2);
    for (final drag in [0.0, -20.0, -300.0]) {
      await tester.drag(find.byType(CustomScrollView), Offset(0, drag));
      await tester.pump();
      expect(isCut(tester, long), isFalse, reason: 'scrolled by $drag');
      expect(tester.getRect(find.text(long)).right, lessThanOrEqualTo(320 - Gap.page + 1));
    }
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    await show(tester, 'Orders');
    expect(tester.getRect(find.text('Orders')).height, tall, reason: 'short ones stay as they are');
  });

  testWidgets('a title let go halfway goes on to the nearer end', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final page = find.byType(CustomScrollView);
    for (final (tall, why) in [(2000.0, 'long'), (560.0, 'only just too long')]) {
      await show(tester, 'Basket', controller: scroll, tall: tall, onBack: () {});
      final back = tester.getRect(find.byType(RoundButton));
      final open = tester.getRect(find.text('Basket'));
      expect(scroll.position.maxScrollExtent, greaterThan(40), reason: why);

      await tester.drag(page, const Offset(0, -12));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0, reason: why);
      expect(tester.getRect(find.text('Basket')), open);

      await tester.drag(page, const Offset(0, -32));
      await tester.pumpAndSettle();
      final tucked = tester.getRect(find.text('Basket'));
      expect(tucked.overlaps(back), isFalse, reason: why);
      expect(tucked.center.dy, closeTo(back.center.dy, 4), reason: why);
      await tester.drag(page, const Offset(0, 400));
      await tester.pumpAndSettle();
    }

    // Whoever scrolls from code gets exactly what they asked for.
    scroll.animateTo(20, duration: Motion.quick, curve: Motion.out).ignore();
    await tester.pumpAndSettle();
    expect(scroll.offset, 20);
  });

  testWidgets('the names of five tabs can all be read on a small phone', (tester) async {
    usePhone(tester, size: const Size(320, 640), text: 2);
    const names = ['Overview', 'Orders', 'Prescriptions', 'People', 'More'];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Role.admin, Brightness.light),
        home: Scaffold(
          bottomNavigationBar: CapsuleNavBar(
            index: 0,
            onTap: (_) {},
            items: [for (final n in names) NavItem(Icons.star_border, Icons.star, n)],
          ),
        ),
      ),
    );
    for (final (i, name) in names.indexed) {
      expect(isCut(tester, name), isFalse, reason: name);
      final spot = tester.getRect(find.text(name));
      expect(spot.width, lessThanOrEqualTo((320 - 32 - 20) / 5), reason: name);
      if (i > 0) expect(spot.left, greaterThan(tester.getRect(find.text(names[i - 1])).right));
    }
  });

  testWidgets('a long subtitle takes a second line', (tester) async {
    const words = 'We send you a message as soon as the pharmacist has checked it';
    final content = find.byWidgetPredicate((w) => w is SizedBox && w.height == 2000);
    double below(String subtitle) =>
        tester.getRect(content).top - tester.getRect(find.text(subtitle)).bottom;
    for (final text in [1.0, 1.5]) {
      await show(tester, 'Thank you', subtitle: 'Received', text: text);
      final line = tester.getRect(find.text('Received')).height, rest = below('Received');
      await show(tester, 'Thank you', subtitle: words, text: text);
      expect(tester.getRect(find.text(words)).height, closeTo(line * 2, 1), reason: 'at $text');
      expect(isCut(tester, words), text > 1, reason: 'at $text');
      expect(below(words), closeTo(rest, 1), reason: 'at $text');
    }
  });

  testWidgets('a title that is far too long ends in dots, not in tiny letters', (tester) async {
    const endless = 'A title that somebody made much too long for any phone to show in one line';
    await show(tester, endless);
    expect(isCut(tester, endless), isTrue);
    expect(tester.getRect(find.text(endless)).height, greaterThan(20));
  });
}
