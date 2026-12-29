import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/staff/day_bar.dart';
import 'package:pharmacy/features/staff/day_calendar.dart';
import 'package:pharmacy/features/staff/sales_parts.dart';
import 'package:pharmacy/features/staff/step_bar.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

/// Every size of letters that people can choose, and what comes out when their phone has larger ones
/// as well.
const _letters = [0.92, 1.0, 1.1, 1.2, 1.3, 1.4];

/// Kept, because the app would fade from one theme to the next even if they look the same.
final _themes = <(Role, Brightness), ThemeData>{};

Widget _page(
  Widget child, {
  double text = 1,
  Role role = Role.admin,
  Brightness mode = Brightness.light,
}) => MaterialApp(
  theme: _themes[(role, mode)] ??= buildTheme(role, mode),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(padding: const EdgeInsets.all(20), child: child),
  ),
);

/// June 2026 up to the 18th in a pharmacy that opened on the 3rd. More is sold every day, and
/// nothing on Sundays.
SalesMonth _june({ValueChanged<DateTime>? onPick, bool known = true}) => SalesMonth(
  month: DateTime(2026, 6),
  sales: known
      ? [
          for (var day = 1; day <= 30; day++)
            day < 3 || day > 18 || DateTime(2026, 6, day).weekday == DateTime.sunday
                ? Money.zero
                : Money.of(100 * day),
        ]
      : null,
  first: DateTime(2026, 6, 3),
  today: DateTime(2026, 6, 18),
  selected: DateTime(2026, 6, 10),
  onPick: onPick ?? (_) {},
);

Finder _day(int day) => find.ancestor(of: find.text('$day'), matching: find.byType(Pressable));

/// What lies below the number of a day. Null when nothing was sold.
Color? _tint(WidgetTester tester, int day) {
  final tints = find.descendant(
    of: _day(day),
    matching: find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is ShapeDecoration),
  );
  if (tints.evaluate().isEmpty) return null;
  return (tester.widget<DecoratedBox>(tints).decoration as ShapeDecoration).color;
}

void main() {
  setUpAll(loadFonts);

  group('the calendar', () {
    testWidgets('has a tap for every day with something to see, and only for those', (
      tester,
    ) async {
      final sounds = tester.ensureSemantics(), picked = <DateTime>[];
      usePhone(tester);
      await tester.pumpWidget(_page(_june(onPick: picked.add)));
      await tester.pumpAndSettle();
      for (var day = 1; day <= 30; day++) {
        expect(_day(day), day < 3 || day > 18 ? findsNothing : findsOne, reason: '$day June');
        await tester.tap(find.text('$day'), warnIfMissed: false);
        await tester.pumpAndSettle();
      }
      expect(picked, [for (var day = 3; day <= 18; day++) DateTime(2026, 6, day)]);
      expect(find.bySemanticsLabel('Wednesday 10 Jun 2026, 1,000 rupees'), findsOne);
      expect(find.bySemanticsLabel('Sunday 14 Jun 2026, no sales'), findsOne);
      expect(find.bySemanticsLabel(RegExp('19 Jun')), findsNothing);
      sounds.dispose();
    });

    testWidgets('is tinted by the sales, in steps', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_page(_june()));
      await tester.pumpAndSettle();
      final shades = [
        for (var day = 3; day <= 18; day++)
          if (_tint(tester, day) case final tint?) tint.computeLuminance(),
      ];
      expect(_tint(tester, 7), null, reason: 'nothing was sold on a Sunday');
      expect(shades, hasLength(14));
      for (var i = 1; i < shades.length; i++) {
        expect(shades[i], lessThanOrEqualTo(shades[i - 1]), reason: 'more was sold every day');
      }
      expect(shades.toSet(), hasLength(5));
    });

    testWidgets('can be read on every tint, by day and by night', (tester) async {
      double contrast(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
      }

      usePhone(tester);
      for (final role in const [Role.admin, Role.shopkeeper]) {
        for (final mode in Brightness.values) {
          await tester.pumpWidget(
            KeyedSubtree(
              key: ValueKey((role, mode)),
              child: _page(_june(), role: role, mode: mode),
            ),
          );
          await tester.pumpAndSettle();
          final page = Pal.of(role, mode).surface;
          for (var day = 3; day <= 18; day++) {
            final words = tester.widget<Text>(find.text('$day')).style!.color!;
            expect(
              contrast(words, _tint(tester, day) ?? page),
              greaterThanOrEqualTo(4.5),
              reason: '$day June for the ${role.name}, ${mode.name}',
            );
          }
        }
      }
    });

    testWidgets('is there before anybody knows what was sold', (tester) async {
      usePhone(tester);
      final picked = <DateTime>[];
      await tester.pumpWidget(_page(_june(known: false, onPick: picked.add)));
      await tester.pumpAndSettle();
      expect(_tint(tester, 12), null);
      await tester.tap(find.text('12'));
      expect(picked, [DateTime(2026, 6, 12)]);
      await tester.pumpWidget(_page(_june()));
      await tester.pumpAndSettle();
      expect(_tint(tester, 12), isNotNull);
    });

    testWidgets('keeps every day in its place, whatever the size of letters', (tester) async {
      for (final width in const [320.0, 360.0, 390.0]) {
        usePhone(tester, size: Size(width, 844));
        for (final text in _letters) {
          await tester.pumpWidget(_page(_june(), text: text));
          await tester.pumpAndSettle();
          expect(tester.takeException(), null, reason: '$width wide, letters x$text');
          final first = tester.getCenter(find.text('1')), eighth = tester.getCenter(find.text('8'));
          expect(eighth.dx, moreOrLessEquals(first.dx, epsilon: 3), reason: 'both are Mondays');
          expect(eighth.dy - first.dy, 46, reason: 'a week further down');
          expect(tester.getSize(_day(10)).width, greaterThanOrEqualTo(40));
        }
      }
    });
  });

  group('the bar with the day', () {
    test('has a short name for every day', () {
      final now = DateTime(2026, 6, 18, 11, 20);
      expect(
        [
          for (final day in [
            DateTime(2026, 6, 18),
            DateTime(2026, 6, 17),
            DateTime(2026, 6, 10),
            DateTime(2025, 6, 10),
          ])
            shortDay(day, now),
        ],
        ['Today', 'Yesterday', 'Wed, 10 Jun', '10 Jun 2025'],
      );
    });

    for (final width in const [360.0, 390.0]) {
      for (final text in _letters) {
        testWidgets('is one line, $width wide, letters x$text', (tester) async {
          final app = await startApp(
            tester,
            role: Role.admin,
            path: Paths.adminHome,
            size: Size(width, 844),
            text: text,
          );
          await tester.tap(find.bySemanticsLabel('Yesterday'));
          await app.settle();
          expect(tester.takeException(), null);
          final bar = tester.getRect(find.byType(StepBar));
          final arrows = find.descendant(
            of: find.byType(StepBar),
            matching: find.byType(RoundButton),
          );
          final before = tester.getRect(arrows.first), after = tester.getRect(arrows.last);
          final name = tester.getRect(find.text('Yesterday'));
          final back = tester.getRect(find.widgetWithText(CapsuleButton, 'Today'));
          expect(arrows, findsNWidgets(2));
          for (final part in [before, name, after, back]) {
            expect(part.center.dy, moreOrLessEquals(bar.center.dy, epsilon: 2));
          }
          // In this order, and nothing touches its neighbour.
          expect(name.left, greaterThan(before.right + 5));
          expect(name.right, lessThan(after.left - 5));
          expect(back.left, greaterThanOrEqualTo(bar.right + 7));
          expect(back.right, lessThanOrEqualTo(width - 19));
        });
      }
    }
  });

  group('the trend', () {
    Future<void> show(
      WidgetTester tester, {
      required int now,
      required int? before,
      double? share,
    }) async {
      usePhone(tester);
      await tester.pumpWidget(
        _page(
          SalesTrend(
            now: Money.of(now),
            before: before == null ? null : Money.of(before),
            share: share,
            then: 'last Thursday',
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('is a share, or the amount where a share would be a joke', (tester) async {
      final sounds = tester.ensureSemantics();
      await show(tester, now: 1500, before: 1000, share: 0.5);
      expect(find.text('50%'), findsOne);
      expect(find.text('vs last Thursday'), findsOne);
      expect(find.bySemanticsLabel('Up 50 percent from last Thursday'), findsOne);
      await show(tester, now: 200, before: 1000, share: -0.8);
      expect(find.bySemanticsLabel('Down 80 percent from last Thursday'), findsOne);
      await show(tester, now: 3228, before: 170);
      expect(find.text('₹3,058'), findsOne);
      expect(find.bySemanticsLabel('Up 3,058 rupees from last Thursday'), findsOne);
      sounds.dispose();
    });

    testWidgets('is quiet without a time before, and calm when nothing changed', (tester) async {
      await show(tester, now: 500, before: null);
      expect(find.byType(Text), findsNothing);
      await show(tester, now: 500, before: 500, share: 0);
      expect(find.text('Same'), findsOne);
      expect(find.bySemanticsLabel('As much as last Thursday'), findsOne);
    });
  });
}
