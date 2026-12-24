import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/charts/bar_chart.dart';
import 'package:pillion/core/charts/line_chart.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion/core/widgets/panel.dart';
import 'package:pillion_core/pillion_core.dart' show Role;

import '../support/shots.dart';

Widget host(
  Widget child, {
  Role role = Role.customer,
  Brightness mode = Brightness.light,
  double text = 1,
  bool still = false,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: buildTheme(role, mode),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(text), disableAnimations: still),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(padding: const EdgeInsets.all(20), child: child),
  ),
);

const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const app = [620000, 480000, 755000, 690000, 910000, 1240000, 842000];
const counter = [210000, 260000, 180000, 305000, 240000, 390000, 160000];

List<ChartPoint> week({bool two = false}) => [
  for (var i = 0; i < 7; i++)
    ChartPoint(days[i], app[i], second: two ? counter[i] : 0, name: names[i]),
];

List<ChartPoint> month() => [
  for (var i = 0; i < 30; i++)
    ChartPoint(
      '${i + 1}',
      300000 + ((i * 7919) % 11) * 90000 + (i % 7 == 5 ? 400000 : 0),
      name: '${i + 1} June',
    ),
];

Widget card(String title, Widget child) => Panel(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Builder(builder: (context) => Text(title, style: context.text.titleMedium)),
      const SizedBox(height: 8),
      child,
    ],
  ),
);

Widget gallery(List<Widget> children) => Column(spacing: 14, children: children);

void main() {
  setUpAll(loadFonts);

  Widget bars() => gallery([
    card(
      'Sales this week',
      BarChart(
        label: 'Sales for the last 7 days',
        points: week(),
        format: ChartFormat.money,
        highlight: 5,
      ),
    ),
    card(
      'App and counter',
      BarChart(
        label: 'Sales for the last 7 days',
        points: week(two: true),
        series: ('App', 'Counter'),
        format: ChartFormat.money,
      ),
    ),
    card('June', BarChart(label: 'Sales in June', points: month(), format: ChartFormat.money)),
  ]);

  Future<void> strip(
    WidgetTester tester,
    String name,
    List<int> at, {
    int columns = 4,
    Rect? crop,
  }) => filmstrip(tester, name, at, columns: columns, crop: crop);

  testWidgets('bar motion', (tester) async {
    usePhone(tester, size: const Size(350, 290), scale: 1.5);
    final points = ValueNotifier(week());
    await tester.pumpWidget(
      host(
        ValueListenableBuilder(
          valueListenable: points,
          builder: (context, now, _) => card(
            'Sales',
            BarChart(
              label: 'Sales',
              points: now,
              format: ChartFormat.money,
              highlight: now.length == 7 ? 6 : null,
            ),
          ),
        ),
      ),
    );
    await strip(tester, 'charts_bar_arrive', [0, 48, 96, 160, 240, 340, 460, 600]);
    points.value = month();
    await tester.pump();
    await strip(tester, 'charts_bar_split', [0, 32, 64, 112, 176, 256, 380, 600]);
    points.value = week();
    await tester.pump();
    await strip(tester, 'charts_bar_join', [0, 32, 64, 112, 176, 256, 380, 600]);
    final hand = await tester.startGesture(const Offset(110, 200));
    await tester.pump(const Duration(milliseconds: 230));
    await strip(tester, 'charts_bar_touch', [0, 32, 64, 112, 176, 256, 380, 600]);
    final frames = <int>[0, 32, 64, 96, 128, 176, 240, 400];
    await hand.moveTo(const Offset(240, 190));
    await tester.pump();
    await strip(tester, 'charts_bar_scrub', frames);
    await hand.up();
    await tester.pump();
    await strip(tester, 'charts_bar_release', [0, 48, 96, 160, 240, 400]);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await strip(tester, 'charts_bar_leave', [0, 48, 96, 160, 240, 400]);
  });

  const orders = [18, 14, 22, 19, 27, 41, 30];
  const lastWeek = [15, 17, 16, 21, 24, 33, 26];
  List<ChartPoint> counts(List<int> of) => [
    for (final (i, n) in of.indexed) ChartPoint(days[i], n, name: names[i]),
  ];
  List<ChartPoint> long() => [
    for (var i = 0; i < 30; i++)
      ChartPoint('${i + 1}', 12 + ((i * 7919) % 11) + (i % 7 == 5 ? 14 : 0), name: '${i + 1} June'),
  ];

  Widget lines() => gallery([
    card('Orders this week', LineChart(label: 'Orders this week', points: counts(orders))),
    card(
      'Compared',
      LineChart(
        label: 'Orders this week',
        points: counts(orders),
        before: lastWeek,
        series: ('This week', 'Last week'),
      ),
    ),
    card('June', LineChart(label: 'Orders in June', points: long())),
  ]);

  testWidgets('lines', (tester) async {
    for (final (role, mode) in [
      (Role.customer, Brightness.light),
      (Role.shopkeeper, Brightness.dark),
      (Role.rider, Brightness.light),
      (Role.support, Brightness.dark),
    ]) {
      usePhone(tester, size: const Size(390, 860), scale: 2);
      await tester.pumpWidget(host(lines(), role: role, mode: mode));
      await tester.pumpAndSettle();
      await shot(tester, 'charts_lines_${role.name}_${mode.name}');
    }
  });

  testWidgets('line motion', (tester) async {
    usePhone(tester, size: const Size(350, 290), scale: 1.5);
    final points = ValueNotifier(counts(orders));
    await tester.pumpWidget(
      host(
        ValueListenableBuilder(
          valueListenable: points,
          builder: (context, now, _) => card(
            'Orders',
            LineChart(
              label: 'Orders',
              points: now,
              before: now.length == 7 ? lastWeek : null,
              series: now.length == 7 ? ('This week', 'Last week') : null,
            ),
          ),
        ),
      ),
    );
    await strip(tester, 'charts_line_arrive', [0, 48, 96, 160, 240, 340, 460, 600]);
    points.value = long();
    await tester.pump();
    await strip(tester, 'charts_line_melt', [0, 32, 64, 112, 176, 256, 380, 600]);
    points.value = counts(orders);
    await tester.pump();
    await strip(tester, 'charts_line_melt_back', [0, 32, 64, 112, 176, 256, 380, 600]);
    final hand = await tester.startGesture(const Offset(110, 200));
    await tester.pump(const Duration(milliseconds: 230));
    await strip(tester, 'charts_line_touch', [0, 32, 64, 112, 176, 256, 380, 600]);
    await hand.moveTo(const Offset(290, 190));
    await tester.pump();
    await strip(tester, 'charts_line_scrub', [0, 32, 64, 96, 128, 176, 240, 400]);
    await hand.up();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('bars', (tester) async {
    for (final (role, mode) in [
      (Role.customer, Brightness.light),
      (Role.shopkeeper, Brightness.dark),
      (Role.rider, Brightness.light),
      (Role.admin, Brightness.light),
    ]) {
      usePhone(tester, size: const Size(390, 900), scale: 2);
      await tester.pumpWidget(host(bars(), role: role, mode: mode));
      await tester.pumpAndSettle();
      await shot(tester, 'charts_bars_${role.name}_${mode.name}');
    }
  });
}
