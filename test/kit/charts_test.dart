import 'dart:math' as math;
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/charts/bar_chart.dart';
import 'package:pharmacy/core/charts/chart_base.dart';
import 'package:pharmacy/core/charts/dose_ring.dart';
import 'package:pharmacy/core/charts/heat_grid.dart';
import 'package:pharmacy/core/charts/line_chart.dart';
import 'package:pharmacy/core/charts/ring_chart.dart';
import 'package:pharmacy/core/charts/stat_tile.dart';
import 'package:pharmacy/core/format.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/numbers.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money, Role;

import '../support/shots.dart' show loadFonts, usePhone;

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _sales = [620000, 480000, 755000, 690000, 910000, 1240000, 842000];

List<ChartPoint> _week([List<num> of = _sales]) => [
  for (final (i, v) in of.indexed) ChartPoint(_days[i], v, name: _names[i]),
];

List<ChartPoint> _month([int seed = 1]) => [
  for (var i = 0, r = math.Random(seed); i < 30; i++)
    ChartPoint('${i + 1}', r.nextInt(900000), name: '${i + 1} June'),
];

final _today = DateTime(2026, 6, 24);

List<DayDoses> _june({int today = 2}) => [
  for (var d = 1; d <= 30; d++)
    DayDoses(DateTime(2026, 6, d), taken: d < 24 ? 4 : (d == 24 ? today : 0), total: 4),
];

/// Kept, because the app would fade from one theme to the next even if they look the same.
final _themes = <Role, ThemeData>{};

Widget _app(Widget child, {bool still = false, double text = 1, Role role = Role.customer}) =>
    MaterialApp(
      theme: _themes[role] ??= buildTheme(role, Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: still, textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(children: [child, const SizedBox(height: 900)]),
        ),
      ),
    );

/// Every vibration since now, by name: "selectionClick", "mediumImpact".
List<String> _feel(WidgetTester tester) {
  final felt = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
    call,
  ) async {
    if (call.method == 'HapticFeedback.vibrate') {
      felt.add('${call.arguments}'.split('.').last);
    }
    return null;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return felt;
}

SemanticsData _heard(WidgetTester tester, Pattern label) =>
    tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData();

Finder get _callout => find.byType(Callout);

void main() {
  setUpAll(loadFonts);

  group('numbers', () {
    test('are written the way people read them', () {
      expect(ChartFormat.count(12400), '12,400');
      expect(ChartFormat.count(-1200), '-1,200');
      expect(ChartFormat.count(4.5), '4.5');
      expect(ChartFormat.count(23.333), '23.3');
      expect(ChartFormat.count(0.25), '0.25');
      expect(ChartFormat.count(0.025), '0.025');
      expect(ChartFormat.count(12.96), '13');
      expect(ChartFormat.count(-0.00001), '0');
      expect(ChartFormat.short(999), '999');
      expect(ChartFormat.short(12400), '12.4K');
      expect(ChartFormat.money(1240000), '₹12,400');
      expect(ChartFormat.moneyShort(1240000), '₹12.4K');
      expect(ChartFormat.percent(0.5), '50%');
      expect(ChartFormat.percent(0.004), '<1%');
      expect(ChartFormat.percent(0), '0%');
    });

    test('that are not numbers count as zero', () {
      for (final odd in [double.nan, double.infinity, double.negativeInfinity]) {
        expect(ChartFormat.count(odd), '0');
        expect(ChartFormat.short(odd), '0');
        expect(ChartFormat.money(odd), '₹0');
        expect(ChartFormat.moneyShort(odd), '₹0');
        expect(ChartPoint('Mon', odd, second: odd).total, 0);
      }
    });

    test('are spoken in words', () {
      expect(spoken('₹12,400'), '12,400 rupees');
      expect(spoken('-₹12.4K'), 'minus 12.4 thousand rupees');
      expect(spoken('₹1.2L'), '1.2 lakh rupees');
      expect(spoken('62%'), '62 percent');
      expect(spoken('<1%'), 'less than 1 percent');
      expect(spoken('999%+'), '999 percent or more');
      expect(spoken('18'), '18');
      expect(spoken('25 min'), '25 min');
      expect(spoken('No data'), 'No data');
    });
  });

  group('scale', () {
    test('steps in round numbers and covers everything', () {
      final r = math.Random(4);
      for (var round = 0; round < 3000; round++) {
        final size = math.pow(10, r.nextInt(9) - 3).toDouble(), lines = 1 + r.nextInt(4);
        final whole = r.nextBool(), below = r.nextInt(3) == 0;
        final values = [
          for (var i = 0; i < 1 + r.nextInt(12); i++)
            () {
              final v = (r.nextDouble() - (below ? 0.4 : 0)) * size;
              return whole ? v.roundToDouble() : v;
            }(),
        ];
        final scale = AxisScale.fit(values, lines: lines);
        if (values.every((v) => v == 0)) {
          expect(scale, AxisScale.flat);
          continue;
        }
        final low = values.fold(0.0, math.min), high = values.fold(0.0, math.max);
        expect(scale.low, lessThanOrEqualTo(low + size * 1e-6), reason: '$values');
        expect(scale.high, greaterThanOrEqualTo(high - size * 1e-6), reason: '$values');
        expect(scale.ticks.length, lessThanOrEqualTo(lines + 2), reason: '$values');
        expect(scale.ticks.any((t) => t.abs() < size * 1e-6), isTrue, reason: '$values');
        if (whole) expect(scale.step, scale.step.roundToDouble(), reason: '$values');
      }
    });

    test('is a bare baseline when there is nothing to measure', () {
      expect(AxisScale.fit(const []), AxisScale.flat);
      expect(AxisScale.fit(const [0, 0, 0]), AxisScale.flat);
      expect(AxisScale.fit(const [double.nan, 0]), AxisScale.flat);
      expect(AxisScale.flat.ticks, [0]);
    });
  });

  test('the curve never swings past the values it joins', () {
    final r = math.Random(9);
    for (var round = 0; round < 400; round++) {
      final values = [for (var i = 0; i < 1 + r.nextInt(12); i++) r.nextDouble() * 100 - 20];
      final curve = SmoothCurve(values);
      for (var i = 0; i < values.length; i++) {
        expect(curve.at(i.toDouble()), closeTo(values[i], 1e-6));
      }
      for (var i = 0; i < values.length - 1; i++) {
        final low = math.min(values[i], values[i + 1]), high = math.max(values[i], values[i + 1]);
        for (var t = 0.0; t <= 1; t += 0.05) {
          expect(curve.at(i + t), inInclusiveRange(low - 1e-6, high + 1e-6), reason: '$values');
        }
      }
    }
  });

  group('axis', () {
    final style = numberStyle(11.5);

    test('labels never touch each other or leave the chart', () {
      for (final text in [0.85, 1.0, 1.3, 2.0]) {
        for (final width in [120.0, 260.0, 350.0, 700.0]) {
          for (final points in [_week(), _month()]) {
            final scaler = TextScaler.linear(text), size = Size(width, 200 * math.max(1, text));
            final axis = ChartAxis.fit(
              size: size,
              names: [for (final p in points) p.label],
              values: [for (final p in points) p.value],
              format: ChartFormat.moneyShort,
              style: style,
              scaler: scaler,
              lane: 50 * text,
              legend: 0,
              slotted: true,
            );
            Rect box(AxisLabel label) => label.at & measureText(label.text, style, scaler);
            for (final labels in [axis.names, axis.values]) {
              expect(labels, isNotEmpty);
              for (final (i, label) in labels.indexed) {
                expect(box(label).left, greaterThanOrEqualTo(-0.01));
                expect(box(label).right, lessThanOrEqualTo(width + 0.01));
                expect(box(label).top, greaterThanOrEqualTo(-0.01));
                expect(box(label).bottom, lessThanOrEqualTo(size.height + 0.01));
                if (i > 0) {
                  expect(box(label).overlaps(box(labels[i - 1])), isFalse, reason: '$text $width');
                }
              }
            }
          }
        }
      }
    });

    test('puts values and fingers where they belong', () {
      for (final slotted in [true, false]) {
        final axis = ChartAxis.fit(
          size: const Size(350, 200),
          names: _days,
          values: const [0, 40, -10],
          format: ChartFormat.short,
          style: style,
          scaler: TextScaler.noScaling,
          lane: 50,
          legend: 24,
          slotted: slotted,
        );
        expect(axis.yAt(axis.scale.low), closeTo(axis.plot.bottom, 0.01));
        expect(axis.yAt(axis.scale.high), closeTo(axis.plot.top, 0.01));
        expect(axis.plot.top, greaterThanOrEqualTo(24));
        expect(axis.yAt(40), greaterThanOrEqualTo(49.9), reason: 'the callout needs its lane');
        for (var i = 0; i < 7; i++) {
          expect(axis.indexAt(Offset(axis.xAt(i), 80)), i);
        }
        expect(axis.indexAt(const Offset(-500, 0)), 0);
        expect(axis.indexAt(const Offset(5000, 0)), 6);
      }
    });
  });

  group('touch', () {
    for (final (name, chart) in [
      ('bars', BarChart(label: 'Sales', points: _week(), format: ChartFormat.money)),
      ('line', LineChart(label: 'Sales', points: _week(), format: ChartFormat.money)),
    ]) {
      testWidgets('$name: a drag ticks once per point and the callout stays inside', (
        tester,
      ) async {
        usePhone(tester);
        final felt = _feel(tester);
        await tester.pumpWidget(_app(chart));
        await tester.pumpAndSettle();
        final box = tester.getRect(find.byType(Scrubber));
        final hand = await tester.startGesture(Offset(box.left + 46, box.center.dy));
        for (var x = box.left + 46; x < box.right + 30; x += 5) {
          await hand.moveTo(Offset(x, box.center.dy));
          await tester.pump(const Duration(milliseconds: 16));
          if (_callout.evaluate().isEmpty) continue;
          final callout = tester.getRect(_callout);
          expect(callout.left, greaterThanOrEqualTo(box.left - 0.5));
          expect(callout.right, lessThanOrEqualTo(box.right + 0.5));
          expect(callout.top, greaterThanOrEqualTo(box.top - 0.5));
          expect(callout.bottom, lessThanOrEqualTo(box.bottom + 0.5));
        }
        await hand.up();
        await tester.pumpAndSettle();
        expect(felt, List.filled(7, 'selectionClick'));
        expect(find.text('Sunday'), findsOneWidget);
        expect(find.text('₹8,420'), findsOneWidget);
      });
    }

    testWidgets('what a bar is made of stands on one line of the callout', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          BarChart(
            label: 'Sales',
            points: [
              for (final p in _week()) ChartPoint(p.label, p.value, second: 120000, name: p.name),
            ],
            series: ('App', 'Counter'),
            format: ChartFormat.money,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byType(BarChart)));
      await tester.pumpAndSettle();
      Rect word(String text) =>
          tester.getRect(find.descendant(of: _callout, matching: find.text(text)));
      expect(word('App').top, word('Counter').top);
      expect(word('App').right, lessThan(word('Counter').left));
      expect(word('App').top, greaterThan(word('Thursday').bottom));
    });

    testWidgets('a tap picks, a second tap or one elsewhere lets go', (tester) async {
      usePhone(tester);
      final felt = _feel(tester);
      await tester.pumpWidget(_app(BarChart(label: 'Sales', points: _week())));
      await tester.pumpAndSettle();
      final chart = tester.state<State<BarChart>>(find.byType(BarChart)) as Scrubs;
      final box = tester.getRect(find.byType(Scrubber));

      await tester.tapAt(box.bottomRight - const Offset(10, 60));
      expect(chart.picked.value, 6);
      await tester.pumpAndSettle();
      await tester.tapAt(box.bottomRight - const Offset(10, 60));
      expect(chart.picked.value, null);
      await tester.tapAt(box.bottomRight - const Offset(10, 60));
      await tester.tapAt(box.bottomCenter + const Offset(0, 200));
      expect(chart.picked.value, null);
      await tester.pumpAndSettle();
      expect(chart.shown.value, 0);
      expect(felt, hasLength(3));
    });

    testWidgets('a chart with nothing to show does not answer', (tester) async {
      usePhone(tester);
      final felt = _feel(tester);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              BarChart(label: 'Sales', points: _week(const [0, 0, 0]), series: ('App', 'Counter')),
              LineChart(label: 'Orders', points: _week(const [0, 0, 0])),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BarChart));
      await tester.drag(find.byType(LineChart), const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(_callout, findsNothing);
      expect(felt, isEmpty);
    });

    testWidgets('the page still scrolls under a finger, unless it was held', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(LineChart(label: 'Orders', points: _week())));
      await tester.pumpAndSettle();
      final chart = tester.state<State<LineChart>>(find.byType(LineChart)) as Scrubs;
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first).position;

      await tester.drag(find.byType(LineChart), const Offset(0, -90));
      await tester.pumpAndSettle();
      expect(page.pixels, greaterThan(60));
      expect(chart.picked.value, null);

      page.jumpTo(0);
      await tester.pump();
      final box = tester.getRect(find.byType(LineChart));
      final hand = await tester.startGesture(box.center);
      await tester.pump(const Duration(milliseconds: 240));
      expect(chart.picked.value, 3);
      await hand.moveBy(const Offset(120, -90));
      await tester.pump(const Duration(milliseconds: 16));
      expect(chart.picked.value, greaterThan(3));
      expect(page.pixels, 0);
      await hand.up();
      await tester.pumpAndSettle();
    });

    testWidgets('arrow keys walk along the points', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(BarChart(label: 'Sales', points: _week(), highlight: 2)));
      await tester.pumpAndSettle();
      final chart = tester.state<State<BarChart>>(find.byType(BarChart)) as Scrubs;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      for (final (key, at) in [
        (LogicalKeyboardKey.arrowRight, 2),
        (LogicalKeyboardKey.arrowRight, 3),
        (LogicalKeyboardKey.arrowLeft, 2),
        (LogicalKeyboardKey.escape, null),
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
        expect(chart.picked.value, at);
      }
      await tester.pumpAndSettle();
    });
  });

  group('words', () {
    testWidgets('a bar chart sums itself up and steps through its bars', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          BarChart(label: 'Sales for the last 7 days', points: _week(), format: ChartFormat.money),
        ),
      );
      await tester.pumpAndSettle();
      const words = 'Sales for the last 7 days: highest Saturday, 12,400 rupees';
      var heard = _heard(tester, words);
      expect(heard.value, 'Sunday, 8,420 rupees');
      expect(heard.decreasedValue, 'Saturday, 12,400 rupees');
      expect(heard.hasAction(SemanticsAction.increase), isFalse);
      tester.semantics.decrease(find.semantics.byLabel(words));
      await tester.pumpAndSettle();
      heard = _heard(tester, words);
      expect(heard.value, 'Saturday, 12,400 rupees');
      expect(heard.increasedValue, 'Sunday, 8,420 rupees');
      expect(heard.hasAction(SemanticsAction.increase), isTrue);
      sounds.dispose();
    });

    testWidgets('both series and the period before are named', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              const BarChart(
                label: 'Sales',
                points: [ChartPoint('Mon', 30, second: 12, name: 'Monday')],
                series: ('App', 'Counter'),
              ),
              LineChart(
                label: 'Orders',
                points: _week(const [3, 4, 5]),
                before: const [1, 2],
                series: ('This week', 'Last week'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_heard(tester, 'Sales').value, 'Monday, 42, App 30, Counter 12');
      final orders = _heard(tester, RegExp('^Orders'));
      expect(orders.label, 'Orders: highest Wednesday, 5');
      expect(orders.value, 'Wednesday, 5');
      expect(orders.decreasedValue, 'Tuesday, 4, Last week 2');
      sounds.dispose();
    });

    testWidgets('the period before is named once it has arrived', (tester) async {
      usePhone(tester);
      for (final before in [
        null,
        const [1, 2],
      ]) {
        await tester.pumpWidget(
          _app(
            LineChart(
              label: 'Orders',
              points: _week(const [3, 4, 5]),
              before: before,
              series: ('This week', 'Last week'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Last week'), before == null ? findsNothing : findsOne);
      }
    });

    testWidgets('empty charts say so', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              const BarChart(label: 'Sales', points: [], empty: 'No sales yet'),
              LineChart(label: 'Orders', points: _week(const [0, 0, 0])),
              const RingChart(label: 'Payments', slices: []),
              const HeatGrid.week(
                label: 'Busy hours',
                values: [
                  [0, 0],
                  [0, 0],
                ],
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_heard(tester, RegExp('^Sales')).label, 'Sales: No sales yet');
      expect(_heard(tester, RegExp('^Orders')).label, 'Orders: Nothing to show yet');
      expect(_heard(tester, RegExp('^Payments')).label, 'Payments: Nothing to show yet');
      expect(_heard(tester, RegExp('^Busy')).label, 'Busy hours: Nothing to show yet');
      sounds.dispose();
    });
  });

  testWidgets('odd numbers never break a chart', (tester) async {
    const odd = <String, List<num>>{
      'empty': [],
      'one': [12],
      'one zero': [0],
      'zeros': [0, 0, 0],
      'below zero': [-4, -90, -1],
      'both ways': [5, -3, 0, 8],
      'not numbers': [double.nan, 3, double.infinity],
      'huge': [9e14, 1, 2e15],
      'tiny': [0.0004, 0.0001],
    };
    for (final MapEntry(:key, value: values) in odd.entries) {
      for (final width in [390.0, 230.0]) {
        usePhone(tester, size: Size(width, 2400));
        final points = [for (final (i, v) in values.indexed) ChartPoint('$i', v)];
        await tester.pumpWidget(
          _app(
            Column(
              key: ValueKey((key, width)),
              spacing: 12,
              children: [
                BarChart(label: 'Bars', points: points, highlight: 0),
                BarChart(label: 'Today not found', points: points, highlight: -1),
                BarChart(label: 'Today too late', points: points, highlight: values.length),
                BarChart(
                  label: 'Pairs',
                  points: [for (final p in points) ChartPoint(p.label, p.value, second: 2)],
                  series: ('App', 'Counter'),
                  format: ChartFormat.money,
                ),
                LineChart(
                  label: 'Line',
                  points: points,
                  before: values.reversed.toList(),
                  series: ('Now', 'Before'),
                ),
                RingChart(
                  label: 'Ring',
                  slices: [for (final p in points) RingSlice(p.label, p.value)],
                ),
                HeatGrid.week(label: 'Week', values: [values, values, const []]),
                StatTile(
                  label: 'Tile',
                  value: '0',
                  trend: values,
                  change: values.firstOrNull?.toDouble(),
                ),
                Sparkline(values: values),
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 90));
        await tester.pumpAndSettle();
        for (final chart in find.byType(Scrubber).evaluate().toList()) {
          final box = tester.getRect(find.byElementPredicate((e) => e == chart));
          await tester.tapAt(box.center);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: '$key at $width');
      }
    }
  });

  testWidgets('numbers can change at any moment', (tester) async {
    usePhone(tester, size: const Size(390, 1500));
    final r = math.Random(3);
    final sets = [
      _week(),
      _month(),
      const <ChartPoint>[],
      _week(const [3]),
      _month(2),
      _week(),
    ];
    Widget build(List<ChartPoint> points) => _app(
      Column(
        children: [
          BarChart(
            label: 'Bars',
            points: points,
            highlight: points.isEmpty ? null : points.length - 1,
          ),
          LineChart(
            label: 'Line',
            points: points,
            before: [for (final p in points.skip(1)) p.value ~/ 2],
            series: ('Now', 'Before'),
          ),
          RingChart(
            label: 'Ring',
            slices: [for (final p in points.take(9)) RingSlice(p.label, p.value)],
          ),
          Sparkline(values: [for (final p in points) p.value]),
        ],
      ),
    );
    await tester.pumpWidget(build(sets.first));
    for (var round = 0; round < 40; round++) {
      await tester.pumpWidget(build(sets[round % sets.length]));
      await tester.pump(Duration(milliseconds: r.nextInt(260)));
      final bars = tester.getRect(find.byType(BarChart));
      await tester.tapAt(bars.topLeft + Offset(50 + r.nextInt(280).toDouble(), 120));
      await tester.pump(Duration(milliseconds: r.nextInt(90)));
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the same numbers again move nothing', (tester) async {
    usePhone(tester);
    Widget build() => _app(
      Column(
        children: [
          BarChart(label: 'Bars', points: _week([double.nan, 2, 3])),
          LineChart(
            label: 'Line',
            points: _week([double.nan, 2, 3]),
            before: [double.nan, 1],
            series: ('Now', 'Before'),
          ),
          // Not const, or there would be nothing to compare.
          // ignore: prefer_const_literals_to_create_immutables, prefer_const_constructors
          RingChart(label: 'Ring', slices: [RingSlice('a', double.nan), RingSlice('b', 3)]),
          HeatGrid.week(
            label: 'Week',
            values: [
              [double.nan, 1],
            ],
          ),
          Sparkline(values: [double.nan, 1, 3]),
          DoseRing(taken: 1, skipped: 0, total: _days.length),
        ],
      ),
    );
    await tester.pumpWidget(build());
    await tester.pumpAndSettle();
    await tester.pumpWidget(build());
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a point that goes away is no longer read', (tester) async {
    usePhone(tester);
    Widget build(int count) =>
        _app(BarChart(label: 'Sales', points: _week().take(count).toList(growable: false)));
    await tester.pumpWidget(build(7));
    await tester.pumpAndSettle();
    final chart = tester.state<State<BarChart>>(find.byType(BarChart)) as Scrubs;
    chart.pick(6);
    await tester.pumpAndSettle();
    await tester.pumpWidget(build(3));
    expect(chart.picked.value, null);
    await tester.pumpAndSettle();
  });

  group('with less motion everything is in place at once:', () {
    for (final (name, build) in <(String, Widget Function(int))>[
      ('bars', (n) => BarChart(label: 'Bars', points: _month(n))),
      ('line', (n) => LineChart(label: 'Line', points: _month(n))),
      (
        'ring',
        (n) => RingChart(label: 'Ring', slices: [RingSlice('a', n), const RingSlice('b', 3)]),
      ),
      (
        'week',
        (n) => HeatGrid.week(
          label: 'Week',
          values: [
            [n, 4, 9],
            [2, 1, n * 3],
          ],
        ),
      ),
      (
        'month',
        (n) => HeatGrid.month(
          label: 'June',
          month: _today,
          days: _june(today: n),
          today: _today,
          selected: DateTime(2026, 6, n),
          onPick: (_) {},
        ),
      ),
      ('dose ring', (n) => DoseRing(taken: n, skipped: 0, total: 4)),
      (
        'week strip',
        (n) => WeekStrip(
          days: _june(today: n).sublist(21, 28),
          selected: DateTime(2026, 6, 21 + n),
          today: _today,
          onPick: (_) {},
        ),
      ),
      ('sparkline', (n) => Sparkline(values: [n, 4, 1])),
      ('tile', (n) => StatTile(label: 'Orders', value: '$n', change: n / 10, trend: [n, 4, 1])),
    ]) {
      testWidgets(name, (tester) async {
        usePhone(tester);
        await tester.pumpWidget(_app(still: true, build(1)));
        await tester.pump();
        expect(tester.hasRunningAnimations, isFalse);
        await tester.pumpWidget(_app(still: true, build(2)));
        // Words may cross-fade. Nothing moves.
        await tester.pump(Motion.base);
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.hasRunningAnimations, isFalse);
      });
    }
  });

  group('ring', () {
    const slices = [RingSlice('UPI', 68), RingSlice('Cash', 41), RingSlice('Card', 14)];

    testWidgets('a slice and its row in the list lift the same part', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      final felt = _feel(tester);
      await tester.pumpWidget(_app(const RingChart(label: 'Payments', slices: slices)));
      await tester.pumpAndSettle();
      expect(find.text('Total'), findsOneWidget);
      expect(_heard(tester, RegExp('^Payments')).label, 'Payments: most is UPI, 68, 55 percent');

      final ring = tester.getRect(find.byType(Scrubber));
      await tester.tapAt(ring.center + const Offset(66, 0));
      await tester.pumpAndSettle();
      expect(find.text('55%'), findsNWidgets(2));
      expect(find.text('Total'), findsNothing);
      expect(_heard(tester, 'UPI, 68, 55 percent').flagsCollection.isSelected, Tristate.isTrue);

      await tester.tap(find.text('Cash'));
      await tester.pumpAndSettle();
      expect(find.text('33%'), findsNWidgets(2));
      await tester.tap(find.text('Cash').last);
      await tester.pumpAndSettle();
      expect(find.text('Total'), findsOneWidget);
      expect(felt, List.filled(3, 'selectionClick'));

      // The hole and the corners belong to nobody.
      await tester.tapAt(ring.center);
      await tester.tapAt(ring.topLeft + const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('Total'), findsOneWidget);
      expect(felt, hasLength(3));
      sounds.dispose();
    });

    testWidgets('past six parts the smallest become Other', (tester) async {
      usePhone(tester, size: const Size(390, 1000));
      await tester.pumpWidget(
        _app(
          RingChart(
            label: 'Sold',
            slices: [
              for (final (i, n) in [50, 3, 40, 30, 2, 20, 10, 5].indexed) RingSlice('Kind $i', n),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Kind'), findsNWidgets(5));
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Kind 1'), findsNothing);
      expect(find.text('10'), findsNWidgets(2), reason: 'Kind 6, and 3 + 2 + 5 for the rest');
      expect(find.text('160'), findsOneWidget);
    });

    testWidgets('shows its own middle while nothing is lifted', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        _app(const RingChart(label: 'Payments', slices: slices, center: Text('June'))),
      );
      await tester.pumpAndSettle();
      expect(find.text('June'), findsOneWidget);
      await tester.tap(find.text('Card'));
      await tester.pumpAndSettle();
      expect(find.text('June'), findsNothing);
    });
  });

  group('heat grid', () {
    testWidgets('tells each day in a sentence and each hour on touch', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          HeatGrid.week(
            label: 'Orders by hour',
            firstHour: 10,
            values: [
              const [2, 9, 4],
              const [0, 0, 0],
              for (var i = 0; i < 5; i++) const [1, 1, 1],
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        _heard(tester, RegExp('^Orders')).label,
        'Orders by hour: busiest Monday, 11 am to 12 pm, 9',
      );
      expect(find.bySemanticsLabel('Monday, 15 in all, most 11 am to 12 pm with 9'), findsOne);
      expect(find.bySemanticsLabel('Tuesday, nothing'), findsOne);

      final box = tester.getRect(find.byType(Scrubber));
      await tester.tapAt(box.bottomRight - const Offset(12, 40));
      await tester.pumpAndSettle();
      expect(find.text('Sunday, 12 to 1 pm'), findsOne);
      sounds.dispose();
    });

    testWidgets('hours are written the way the phone writes them', (tester) async {
      addTearDown(() => use24HourClock = false);
      use24HourClock = true;
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          const HeatGrid.week(
            label: 'Orders by hour',
            firstHour: 22,
            values: [
              [2, 9],
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        _heard(tester, RegExp('^Orders')).label,
        'Orders by hour: busiest Monday, 23:00 to 00:00, 9',
      );
      sounds.dispose();
    });

    testWidgets('a month is a calendar to pick from', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      DateTime? picked;
      await tester.pumpWidget(
        _app(
          HeatGrid.month(
            label: 'Medicines in June',
            month: _today,
            days: [
              ..._june().where((d) => d.day.day != 17),
              // Another month does not count.
              DayDoses(DateTime(2026, 5, 3), taken: 0, total: 9),
            ],
            today: _today,
            selected: _today,
            onPick: (day) => picked = day,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        _heard(tester, RegExp('^Medicines')).label,
        'Medicines in June: everything taken on 22 days',
      );
      expect(find.bySemanticsLabel('Tuesday 23 June, 4 of 4 taken'), findsOne);
      expect(find.bySemanticsLabel('Wednesday 17 June, nothing due'), findsOne);
      expect(find.bySemanticsLabel('Friday 26 June, 4 due'), findsOne);
      final today = _heard(tester, 'Wednesday 24 June, 2 of 4 taken');
      expect(today.flagsCollection.isSelected, Tristate.isTrue);
      expect(today.flagsCollection.isButton, isTrue);

      await tester.tap(find.text('9'));
      expect(picked, DateTime(2026, 6, 9));
      for (final day in ['1', '30']) {
        final cell = tester.getSize(
          find.ancestor(of: find.text(day), matching: find.byType(Expanded)).first,
        );
        expect(cell.shortestSide, greaterThanOrEqualTo(48));
      }
      await tester.pumpAndSettle();
      sounds.dispose();
    });

    testWidgets('without onPick the calendar is only for looking at', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      await tester.pumpWidget(
        _app(HeatGrid.month(label: 'June', month: _today, days: _june(), today: _today)),
      );
      await tester.pumpAndSettle();
      final day = _heard(tester, 'Tuesday 23 June, 4 of 4 taken');
      expect(day.flagsCollection.isButton, isFalse);
      sounds.dispose();
    });

    testWidgets('fits every month, whatever day it starts on', (tester) async {
      usePhone(tester);
      for (var month = 1; month <= 14; month++) {
        await tester.pumpWidget(
          _app(
            HeatGrid.month(
              label: 'Month',
              month: DateTime(2026, month),
              days: const [],
              today: _today,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 40));
        final last = DateTime(2026, month + 1, 0).day;
        expect(find.text('$last'), findsOne);
        expect(find.text('${last + 1}'), findsNothing);
      }
      await tester.pumpAndSettle();
    });
  });

  group('dose ring', () {
    Widget ring(int taken, {int skipped = 0, int total = 4}) =>
        _app(DoseRing(taken: taken, skipped: skipped, total: total));

    testWidgets('counts, and clicks, as the capsule fills', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      final felt = _feel(tester);
      await tester.pumpWidget(ring(1));
      await tester.pumpAndSettle();
      expect(felt, isEmpty, reason: 'nobody did anything yet');
      expect(find.bySemanticsLabel('1 of 4 doses taken'), findsOne);

      await tester.pumpWidget(ring(2));
      expect(find.bySemanticsLabel('2 of 4 doses taken'), findsOne);
      await tester.pump(const Duration(milliseconds: 200));
      expect(felt, isEmpty);
      expect(find.text('2'), findsNothing);
      for (var ms = 0; ms < 320; ms += 16) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(felt, ['mediumImpact']);
      expect(find.text('2'), findsOne);
      await tester.pumpAndSettle();

      await tester.pumpWidget(ring(4));
      await tester.pumpAndSettle();
      expect(felt, ['mediumImpact', 'successNotification']);
      expect(find.text('All taken'), findsOne);

      // Taking one back is quiet and counts at once.
      await tester.pumpWidget(ring(3));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('3'), findsOne);
      await tester.pumpWidget(ring(3, skipped: 1));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('3 of 4 doses taken, 1 skipped'), findsOne);
      expect(felt, hasLength(2));
      sounds.dispose();
    });

    testWidgets('keeps up with quick changes', (tester) async {
      usePhone(tester);
      final felt = _feel(tester);
      await tester.pumpWidget(ring(0));
      for (final taken in [1, 2, 3, 2, 3, 4]) {
        await tester.pumpWidget(ring(taken));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pumpAndSettle();
      expect(find.text('All taken'), findsOne);
      expect(felt.last, 'successNotification');
    });

    testWidgets('copes with none, one and too many', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      await tester.pumpWidget(ring(0, total: 0));
      await tester.pumpAndSettle();
      expect(find.text('Nothing due'), findsOne);
      expect(find.bySemanticsLabel('No doses due'), findsOne);
      await tester.pumpWidget(ring(1, total: 1));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('1 of 1 dose taken'), findsOne);
      await tester.pumpWidget(ring(6));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('6 of 6 doses taken'), findsOne);
      await tester.pumpWidget(ring(3, skipped: 4, total: 24));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      sounds.dispose();
    });
  });

  testWidgets('week strip picks a day and says how each one went', (tester) async {
    final sounds = tester.ensureSemantics();
    usePhone(tester);
    final felt = _feel(tester);
    DateTime? picked;
    Widget strip(DateTime selected) => _app(
      WeekStrip(
        days: [
          for (final day in _june().sublist(21, 28))
            day.day.day == 27 ? DayDoses(day.day, taken: 0, total: 0) : day,
        ],
        selected: selected,
        today: _today,
        onPick: (day) => picked = day,
      ),
    );
    await tester.pumpWidget(strip(_today));
    await tester.pumpAndSettle();
    final today = _heard(tester, 'Wednesday 24 June, 2 of 4 taken');
    expect(today.flagsCollection.isSelected, Tristate.isTrue);
    expect(find.bySemanticsLabel('Friday 26 June, 4 due'), findsOne);
    expect(find.bySemanticsLabel('Saturday 27 June, nothing due'), findsOne);

    await tester.tap(find.text('24'));
    expect(felt, isEmpty, reason: 'already there');
    await tester.tap(find.text('22'));
    expect(picked, DateTime(2026, 6, 22));
    expect(felt, ['selectionClick']);
    await tester.pumpWidget(strip(picked!));
    await tester.pumpAndSettle();
    expect(
      _heard(tester, 'Monday 22 June, 4 of 4 taken').flagsCollection.isSelected,
      Tristate.isTrue,
    );
    // Another week has nothing selected.
    await tester.pumpWidget(strip(DateTime(2026, 7, 2)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    sounds.dispose();
  });

  group('stat tile', () {
    testWidgets('reads as one sentence', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      var taps = 0;
      for (final (change, words) in [
        (0.12, 'up 12 percent'),
        (-0.034, 'down 3 percent'),
        (0.002, 'up less than 1 percent'),
        (0.0, 'no change'),
        (42.0, 'up 999 percent or more'),
      ]) {
        await tester.pumpWidget(
          _app(
            StatTile(
              label: 'Sales today',
              value: '₹12,400',
              change: change,
              note: 'Yesterday ₹11,070',
              trend: const [1, 2, 3],
              onTap: () => taps++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final heard = _heard(tester, RegExp('^Sales today'));
        expect(heard.label, 'Sales today, 12,400 rupees, $words, Yesterday ₹11,070');
        expect(heard.flagsCollection.isButton, isTrue);
      }
      await tester.tap(find.text('₹12,400'));
      expect(taps, 1);
      await tester.pumpAndSettle();
      sounds.dispose();
    });

    testWidgets('has no tag for a change that cannot be worked out', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        _app(const StatTile(label: 'Orders', value: '7', change: double.nan)),
      );
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('neighbours share a height, and a figure can roll', (tester) async {
      final sounds = tester.ensureSemantics();
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: StatTile(
                    label: 'Sales today',
                    figure: RollingMoney(value: const Money(842000), style: StatTile.figureStyle),
                    change: 0.1,
                    icon: Icons.payments_rounded,
                    trend: const [1, 3, 2],
                  ),
                ),
                const Expanded(
                  child: StatTile(label: 'Returns', value: '3', note: 'Two fewer than last week'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tiles = find.byType(StatTile);
      expect(tester.getSize(tiles.first).height, tester.getSize(tiles.last).height);
      expect(
        _heard(tester, RegExp('Sales today')).label,
        allOf(contains('₹8,420'), contains('up 10 percent')),
      );
      sounds.dispose();
    });

    testWidgets('keeps its arrangement at every size of letters', (tester) async {
      for (final width in const [320.0, 360.0, 390.0]) {
        usePhone(tester, size: Size(width, 844));
        for (final text in const [0.92, 1.0, 1.1, 1.2, 1.3, 1.4]) {
          await tester.pumpWidget(
            _app(
              text: text,
              const Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: StatTile(
                      label: 'Average order',
                      value: '₹3,084',
                      change: -0.31,
                      note: 'vs ₹298',
                      icon: Icons.shopping_basket_rounded,
                    ),
                  ),
                  Expanded(
                    child: StatTile(label: 'Orders', value: '7'),
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();
          final reason = '$width wide, letters x$text';
          expect(tester.takeException(), isNull, reason: reason);
          final icon = tester.getRect(find.byIcon(Icons.shopping_basket_rounded));
          final change = tester.getRect(find.text('31%'));
          // The mark and the change share the first line, everything else has one of its own.
          expect(change.center.dy, moreOrLessEquals(icon.center.dy, epsilon: 3), reason: reason);
          expect(change.left, greaterThan(icon.right + 8), reason: reason);
          var above = icon.bottom;
          for (final words in ['₹3,084', 'Average order', 'vs ₹298']) {
            final line = tester.getRect(find.text(words));
            expect(line.top, greaterThanOrEqualTo(above - 6), reason: '$words, $reason');
            expect(line.left, moreOrLessEquals(36, epsilon: 2), reason: '$words, $reason');
            above = line.bottom;
          }
        }
      }
    });
  });

  testWidgets('nothing overflows with large text on a small phone', (tester) async {
    for (final text in [1.3, 2.0]) {
      usePhone(tester, size: const Size(320, 5200));
      await tester.pumpWidget(
        _app(
          text: text,
          Column(
            key: ValueKey(text),
            spacing: 12,
            children: [
              BarChart(
                label: 'Sales',
                points: [
                  for (final p in _week())
                    ChartPoint(p.label, p.value, second: 9900000, name: '${p.name} 14 September'),
                ],
                series: ('Ordered in the app', 'Sold at the counter'),
                format: ChartFormat.money,
              ),
              LineChart(
                label: 'Orders',
                points: _month(),
                before: [for (final p in _month(5)) p.value],
                series: ('This financial year', 'The financial year before'),
              ),
              const RingChart(
                label: 'Sold',
                format: ChartFormat.money,
                slices: [
                  RingSlice('Cough, cold and breathing', 124000000),
                  RingSlice('Ayurveda', 82000050),
                ],
              ),
              HeatGrid.week(
                label: 'Hours',
                values: [for (var d = 0; d < 7; d++) List.generate(24, (h) => h * d)],
              ),
              HeatGrid.month(
                label: 'June',
                month: _today,
                days: _june(),
                today: _today,
                selected: _today,
                onPick: (_) {},
              ),
              const DoseRing(taken: 3, skipped: 1, total: 12),
              const DoseRing(taken: 3, skipped: 1, total: 12, size: 72),
              WeekStrip(
                days: _june().sublist(21, 28),
                selected: _today,
                today: _today,
                onPick: (_) {},
              ),
              const Row(
                children: [
                  Expanded(
                    child: StatTile(
                      label: 'Outstanding with distributors',
                      value: '₹12,28,400.50',
                      change: 42,
                      icon: Icons.payments_rounded,
                      trend: [1, 2],
                    ),
                  ),
                  Expanded(
                    child: StatTile(label: 'On time', value: '96%', change: -0.5, note: 'Of 1,200'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final chart in find.byType(Scrubber).evaluate().toList()) {
        final box = tester.getRect(find.byElementPredicate((e) => e == chart));
        await tester.tapAt(box.center + const Offset(60, 20));
        await tester.pumpAndSettle();
        if (_callout.evaluate().isEmpty) continue;
        for (final callout in _callout.evaluate().toList()) {
          final rect = tester.getRect(find.byElementPredicate((e) => e == callout));
          expect(rect.left, greaterThanOrEqualTo(19.5));
          expect(rect.right, lessThanOrEqualTo(300.5));
        }
      }
      expect(tester.takeException(), isNull);
    }
  });

  test('words stay readable on every chart colour', () {
    double light(Color c) => c.computeLuminance();
    double contrast(Color a, Color b) {
      final x = light(a), y = light(b);
      return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
    }

    for (final role in Role.values) {
      for (final mode in Brightness.values) {
        final pal = Pal.of(role, mode), at = '${role.name} ${mode.name}';
        for (final (what, ink, back) in [
          ('axis labels', pal.muted, pal.surface),
          ('callout title', Color.lerp(pal.bg, pal.ink, 0.24)!, pal.ink),
          ('some taken', pal.ink, pal.heat(0.35)),
          ('missed', pal.muted, pal.line),
          ('all taken', pal.onPrimary, pal.primary),
          ('perfect week', pal.onAccent, pal.accent),
          ('empty', pal.onSoft, pal.soft),
        ]) {
          expect(contrast(ink, back), greaterThanOrEqualTo(4.5), reason: '$what in $at');
        }
        final ramp = [for (var i = 0; i <= 4; i++) contrast(pal.heat(i / 4), pal.surface)];
        for (var i = 1; i < ramp.length; i++) {
          expect(ramp[i], greaterThan(ramp[i - 1] * 1.1), reason: 'step $i in $at');
        }
      }
    }
  });
}
