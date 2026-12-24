import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion/core/widgets/page.dart';
import 'package:pillion_core/pillion_core.dart' show Role;

import '../support/shots.dart';

void main() {
  setUpAll(loadFonts);

  /// The title of a page on a small phone, once at the top and once in the bar.
  Future<void> show(WidgetTester tester, String title, {double text = 1}) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Role.customer, Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(320, 640), textScaler: TextScaler.linear(text)),
          child: AppPage(title: title, children: const [SizedBox(height: 2000)]),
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

  testWidgets('a title that is far too long ends in dots, not in tiny letters', (tester) async {
    const endless = 'A title that somebody made much too long for any phone to show in one line';
    await show(tester, endless);
    expect(isCut(tester, endless), isTrue);
    expect(tester.getRect(find.text(endless)).height, greaterThan(20));
  });
}
