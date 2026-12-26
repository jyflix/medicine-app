import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/capsule_button.dart';
import 'package:pharmacy/core/widgets/countdown.dart';
import 'package:pharmacy/core/widgets/fields.dart';
import 'package:pharmacy/core/widgets/motion.dart';
import 'package:pharmacy/core/widgets/nav_bar.dart';
import 'package:pharmacy/core/widgets/page.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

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
    await tester.pumpAndSettle();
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

  /// A page of [children] with a main action below them.
  Future<void> open(WidgetTester tester, List<Widget> children, {Widget? bottom}) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Role.customer, Brightness.light),
        home: AppPage(title: 'Address', bottom: bottom, children: children),
      ),
    );
  }

  testWidgets('a loop or a countdown on it leaves the rest of the page at rest', (tester) async {
    var turns = 0;
    final watch = tester.binding.clock.stopwatch()..start();
    final start = DateTime(2026);
    await open(tester, [
      RepaintBoundary(
        child: Ambient(
          builder: (_, seconds, child) {
            turns++;
            return Transform.rotate(angle: seconds, child: child);
          },
          child: const Icon(Icons.star),
        ),
      ),
      CountdownRing(
        clock: () => start.add(watch.elapsed),
        endsAt: start.add(const Duration(minutes: 1)),
        total: const Duration(minutes: 1),
        child: const Text('Decide'),
      ),
    ]);
    await tester.pump(const Duration(seconds: 1));
    final before = turns;
    var painted = 0;
    debugOnProfilePaint = (object) => painted += object is RenderSliver ? 1 : 0;
    try {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnProfilePaint = null;
    }
    expect(turns - before, 20, reason: 'The loop goes on');
    expect(painted, 0);
  });

  testWidgets('a keyboard goes through all of the page before its button', (tester) async {
    final names = [for (var i = 1; i <= 14; i++) 'Field $i'];
    await open(tester, [
      for (final name in names) SizedBox(height: 90, child: AppField(label: name)),
    ], bottom: CapsuleButton(label: 'Save address', onPressed: () {}));
    final visited = <String>[];
    for (var i = 0; i <= names.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 300));
      final at = primaryFocus!.context!;
      visited.add(
        at.findAncestorWidgetOfExactType<AppField>()?.label ??
            at.findAncestorWidgetOfExactType<CapsuleButton>()!.label,
      );
    }
    expect(visited, [...names, 'Save address']);

    // And back the other way from the top, where the last fields are out of sight.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(primaryFocus!.context!.findAncestorWidgetOfExactType<CapsuleButton>(), isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(primaryFocus!.context!.findAncestorWidgetOfExactType<AppField>()?.label, 'Field 14');
  });

  testWidgets('a screen reader hears the words of a page where they stand', (tester) async {
    await open(tester, [
      Column(
        children: [
          const Text('Who is it for?'),
          CapsuleButton(label: 'Find a customer', onPressed: () {}),
          const Text('What will they pay with?'),
          CapsuleButton(label: 'Cash', onPressed: () {}),
          Semantics(liveRegion: true, child: const Text('Total 233')),
        ],
      ),
    ]);
    await tester.pumpAndSettle();
    final heard = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal()) node.label,
    ];
    expect(heard, [
      'Address',
      'Who is it for?',
      'Find a customer',
      'What will they pay with?',
      'Cash',
      'Total 233',
    ]);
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

  group('while a page is open', () {
    const button = ValueKey('action');
    Widget action(String label, {Key key = button, VoidCallback? onPressed}) =>
        CapsuleButton(key: key, label: label, onPressed: onPressed ?? () {});

    Future<void> turn(
      WidgetTester tester, {
      String title = 'Trip',
      Widget? bottom,
      bool still = false,
    }) async {
      usePhone(tester, size: const Size(320, 640));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Role.rider, Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: AppPage(
            title: title,
            bottom: bottom,
            onBack: () {},
            children: const [SizedBox(height: 900)],
          ),
        ),
      );
    }

    /// How far the page scrolls, which includes the room below the content.
    double length(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position.maxScrollExtent;

    testWidgets('its action rises from the edge and sinks back below it', (tester) async {
      var pressed = 0;
      await turn(tester);
      final bare = length(tester);
      double top() => tester.getRect(find.byKey(button)).top;

      await turn(tester, bottom: action('Go', onPressed: () => pressed++));
      await tester.pump(const Duration(milliseconds: 20));
      final start = top();
      await tester.pump(const Duration(milliseconds: 60));
      expect(top(), inExclusiveRange(500, start), reason: 'on its way up');
      await tester.pumpAndSettle();
      final rest = top();
      expect(rest, lessThan(start - 30));
      expect(length(tester), greaterThan(bare + 50), reason: 'nothing stays hidden behind it');
      await tester.tap(find.byKey(button));
      expect(pressed, 1);

      await turn(tester);
      await tester.pump(const Duration(milliseconds: 150));
      expect(top(), greaterThan(rest), reason: 'on its way down');
      await tester.tap(find.byKey(button), warnIfMissed: false);
      expect(pressed, 1, reason: 'too late');
      await tester.pumpAndSettle();
      expect(find.byKey(button), findsNothing);
      expect(length(tester), bare);
    });

    testWidgets('another action waits until the one before it is gone', (tester) async {
      await turn(tester, bottom: action('First', key: const ValueKey(1)));
      expect(find.text('First'), findsOneWidget, reason: 'what is there from the start is there');
      await turn(tester, bottom: action('Second', key: const ValueKey(2)));
      var both = 0;
      for (var ms = 0; ms < 700; ms += 20) {
        await tester.pump(const Duration(milliseconds: 20));
        final shown = find.text('First').evaluate().length + find.text('Second').evaluate().length;
        if (shown > 1) both++;
      }
      expect(both, 0);
      expect(find.text('Second').hitTestable(), findsOneWidget);
    });

    testWidgets('an action that changes its mind halfway comes back', (tester) async {
      await turn(tester, bottom: action('Go'));
      final rest = tester.getRect(find.byKey(button));
      await turn(tester);
      await tester.pump(const Duration(milliseconds: 150));
      await turn(tester, bottom: action('Go'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(button)), rest);
    });

    testWidgets('a new title pushes the old one out, and only one can be read', (tester) async {
      double seen(String title) {
        final fades = find.ancestor(of: find.text(title), matching: find.byType(Opacity));
        if (fades.evaluate().isEmpty) return 0;
        return tester.widgetList<Opacity>(fades).fold(1, (through, fade) => through * fade.opacity);
      }

      await turn(tester, title: 'Go to the pharmacy');
      final at = tester.getRect(find.text('Go to the pharmacy')).left;
      await turn(tester, title: 'Ride to Anjali');
      expect(find.bySemanticsLabel('Go to the pharmacy'), findsNothing);
      expect(find.bySemanticsLabel('Ride to Anjali'), findsOneWidget);
      for (var ms = 0; ms < 340; ms += 20) {
        final old = seen('Go to the pharmacy'), next = seen('Ride to Anjali');
        expect(old == 0 || next == 0, isTrue, reason: '$old and $next after $ms ms');
        if (next > 0 && next < 1) {
          expect(tester.getRect(find.text('Ride to Anjali')).left, greaterThan(at));
        }
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text('Go to the pharmacy'), findsNothing);
      expect(seen('Ride to Anjali'), 1);
      expect(tester.getRect(find.text('Ride to Anjali')).left, closeTo(at, 0.5));
    });

    testWidgets('everything is in place at once with less movement', (tester) async {
      await turn(tester, title: 'One', still: true);
      await turn(tester, title: 'Two', bottom: action('Go'), still: true);
      expect(find.text('One'), findsNothing);
      expect(find.text('Go').hitTestable(), findsOneWidget);
      await turn(tester, title: 'Two', still: true);
      await tester.pump();
      expect(find.text('Go'), findsNothing);
    });
  });
}
