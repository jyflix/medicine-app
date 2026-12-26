import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/charts/bar_chart.dart';
import 'package:pharmacy/core/charts/dose_ring.dart';
import 'package:pharmacy/core/charts/heat_grid.dart';
import 'package:pharmacy/core/charts/line_chart.dart';
import 'package:pharmacy/core/charts/ring_chart.dart';
import 'package:pharmacy/core/charts/stat_tile.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/numbers.dart';
import 'package:pharmacy/core/widgets/panel.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money, Role;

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

  Widget tiles() => gallery([
    IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Expanded(
            child: StatTile(
              label: 'Sales today',
              value: '₹12,400',
              change: 0.12,
              icon: Icons.payments_rounded,
              trend: app,
              onTap: () {},
            ),
          ),
          const Expanded(
            child: StatTile(
              label: 'Returns',
              value: '3',
              change: 0.5,
              upIsGood: false,
              note: '2 last week',
              icon: Icons.keyboard_return_rounded,
              trend: [1, 0, 2, 1, 1, 2, 3],
            ),
          ),
        ],
      ),
    ),
    const IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Expanded(
            child: StatTile(label: 'Orders waiting', value: '7'),
          ),
          Expanded(
            child: StatTile(label: 'On time', value: '96%', change: 0),
          ),
        ],
      ),
    ),
    const StatTile(
      label: 'Earned this month, after shop fees and fuel',
      value: '₹1,28,400.50',
      change: -0.034,
      note: 'Paid out on Friday 26 June',
      icon: Icons.account_balance_wallet_rounded,
      trend: [4, 4, 4, 4, 4],
    ),
    const StatTile(label: 'New shop', value: '0', trend: []),
  ]);

  Widget rings() => gallery([
    card(
      'How people paid',
      const RingChart(
        label: 'How people paid',
        format: ChartFormat.money,
        slices: [RingSlice('UPI', 684000), RingSlice('Cash', 412000), RingSlice('Card', 144000)],
      ),
    ),
    card(
      'What sells',
      const RingChart(
        label: 'Orders by category',
        slices: [
          RingSlice('Fever and pain', 124),
          RingSlice('Vitamins', 82),
          RingSlice('Diabetes', 61),
          RingSlice('Skin', 33),
          RingSlice('Baby care', 14),
          RingSlice('First aid', 3),
        ],
      ),
    ),
  ]);

  const june = [4, 4, 2, 0, 1, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 0, 4, 3, 3, 4, 4, 4, 2];
  List<DayDoses> history({int today = 3}) => [
    for (final (i, taken) in june.indexed)
      DayDoses(
        DateTime(2026, 6, i + 1),
        taken: i == june.length - 1 ? today : taken,
        total: i == 16 ? 0 : 4,
        skipped: taken == 2 ? 1 : 0,
      ),
    for (var d = june.length + 1; d <= 30; d++) DayDoses(DateTime(2026, 6, d), taken: 0, total: 4),
  ];
  List<List<num>> hours({int seed = 3}) => [
    for (var d = 0; d < 7; d++)
      [
        for (var h = 0; h < 14; h++)
          (h == 0 && d == 6)
              ? 0
              : ((h - 3).abs() < 2 ? 12 : 0) +
                    ((h - 10).abs() < 3 ? 16 - (h - 10).abs() * 4 : 0) +
                    (d == 5 ? 9 : 0) +
                    (d * seed * 7 + h * 5) % 6,
      ],
  ];

  Widget grids() => gallery([
    card('Busy hours', HeatGrid.week(label: 'Orders by hour', values: hours(), firstHour: 8)),
    card(
      'June',
      HeatGrid.month(
        label: 'Medicines in June',
        month: DateTime(2026, 6),
        days: history(),
        today: DateTime(2026, 6, 24),
        selected: DateTime(2026, 6, 24),
        onPick: (_) {},
      ),
    ),
  ]);

  List<DayDoses> thisWeek({int today = 2}) => [
    for (final (i, taken) in [4, 4, 3, today, 0, 0, 0].indexed)
      DayDoses(DateTime(2026, 6, 22 + i), taken: taken, total: i == 5 ? 0 : 4),
  ];

  const updown = [420000, -180000, 250000, 0, -90000, 610000, 130000];
  List<ChartPoint> profit() => [
    for (final (i, v) in updown.indexed) ChartPoint(days[i], v, name: names[i]),
  ];
  Widget odd() => gallery([
    card('No bars', const BarChart(label: 'Sales', points: [], height: 150)),
    card(
      'All zero',
      BarChart(label: 'Sales', points: [for (final d in days) ChartPoint(d, 0)], height: 150),
    ),
    card('No line', const LineChart(label: 'Orders', points: [], height: 150)),
    card(
      'One of each',
      const Row(
        spacing: 16,
        children: [
          Expanded(
            child: BarChart(label: 'Sales', points: [ChartPoint('Mon', 12)], height: 150),
          ),
          Expanded(
            child: LineChart(label: 'Sales', points: [ChartPoint('Mon', 12)], height: 150),
          ),
        ],
      ),
    ),
    card(
      'Up and down',
      BarChart(
        label: 'Profit',
        points: profit(),
        format: ChartFormat.money,
        highlight: 5,
        height: 180,
      ),
    ),
    card(
      'Up and down',
      LineChart(label: 'Profit', points: profit(), format: ChartFormat.money, height: 180),
    ),
    card('No parts', const RingChart(label: 'Payments', slices: [], size: 150)),
    card(
      'One part',
      const RingChart(label: 'Payments', slices: [RingSlice('Cash', 12)], size: 150),
    ),
    card(
      'No hours',
      HeatGrid.week(
        label: 'Orders',
        values: [for (final _ in days) List.filled(12, 0)],
        firstHour: 9,
      ),
    ),
  ]);

  Widget doses({int taken = 2}) => gallery([
    card('Today', Center(child: DoseRing(taken: taken, skipped: 0, total: 4))),
    Panel(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: WeekStrip(
        days: thisWeek(today: taken),
        selected: DateTime(2026, 6, 25),
        today: DateTime(2026, 6, 25),
        onPick: (_) {},
      ),
    ),
    const Panel(
      child: Wrap(
        spacing: 14,
        runSpacing: 14,
        alignment: WrapAlignment.center,
        children: [
          DoseRing(taken: 1, skipped: 1, total: 3, size: 96),
          DoseRing(taken: 1, skipped: 0, total: 1, size: 96),
          DoseRing(taken: 3, skipped: 0, total: 3, size: 96),
          DoseRing(taken: 0, skipped: 0, total: 0, size: 96),
          DoseRing(taken: 7, skipped: 2, total: 12, size: 96),
          DoseRing(taken: 1, skipped: 0, total: 2, size: 96),
        ],
      ),
    ),
  ]);

  testWidgets('galleries', (tester) async {
    for (final (name, build, height) in [
      ('tiles', tiles, 860.0),
      ('rings', rings, 1160.0),
      ('grids', grids, 860.0),
      ('doses', doses, 810.0),
      ('odd', odd, 2300.0),
    ]) {
      for (final (role, mode) in [
        (Role.customer, Brightness.light),
        (Role.shopkeeper, Brightness.dark),
        (Role.rider, Brightness.light),
        (Role.admin, Brightness.dark),
      ]) {
        usePhone(tester, size: Size(390, height), scale: 2);
        await tester.pumpWidget(host(build(), role: role, mode: mode));
        await tester.pumpAndSettle();
        await shot(tester, 'charts_${name}_${role.name}_${mode.name}');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('large text', (tester) async {
    for (final (name, build, height) in [
      ('bars', bars, 1240.0),
      ('lines', lines, 1240.0),
      ('tiles', tiles, 1500.0),
      ('rings', rings, 1500.0),
      ('grids', grids, 1260.0),
      ('doses', doses, 860.0),
      ('odd', odd, 2900.0),
    ]) {
      for (final (role, mode, width) in [
        (Role.customer, Brightness.light, 390.0),
        (Role.support, Brightness.dark, 320.0),
      ]) {
        usePhone(tester, size: Size(width, height), scale: 1.5);
        await tester.pumpWidget(host(build(), role: role, mode: mode, text: 2));
        await tester.pumpAndSettle();
        await shot(tester, 'charts_large_${name}_${mode.name}');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('large text, being read', (tester) async {
    for (final (mode, width) in [(Brightness.light, 390.0), (Brightness.dark, 320.0)]) {
      for (final (name, chart, spot) in [
        (
          'bars',
          BarChart(
            label: 'Sales',
            points: week(two: true),
            series: ('App', 'Counter'),
            format: ChartFormat.money,
          ),
          const Offset(250, 220),
        ),
        (
          'line',
          LineChart(
            label: 'Orders',
            points: counts(orders),
            before: lastWeek,
            series: ('This week', 'Last week'),
          ),
          const Offset(280, 220),
        ),
        (
          'heat',
          HeatGrid.week(label: 'Orders', values: hours(), firstHour: 8),
          const Offset(260, 220),
        ),
        (
          'ring',
          const RingChart(
            label: 'Payments',
            format: ChartFormat.money,
            slices: [
              RingSlice('UPI', 684000),
              RingSlice('Cash', 412000),
              RingSlice('Card', 144000),
            ],
          ),
          Offset(width / 2 + 68, 140),
        ),
      ]) {
        usePhone(tester, size: Size(width, name == 'ring' ? 560 : 420), scale: 1.5);
        await tester.pumpWidget(host(card('Read', chart), mode: mode, role: Role.admin, text: 2));
        await tester.pumpAndSettle();
        await tester.tapAt(spot);
        await tester.pumpAndSettle();
        await shot(tester, 'charts_large_read_${name}_${mode.name}');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  /// Shows [build] for each of [values] in turn, with a strip after every change.
  Future<void> film<T>(
    WidgetTester tester,
    List<(String, T, List<int>)> takes,
    Widget Function(T value) build, {
    required Size size,
    double scale = 1.5,
    int columns = 5,
    Role role = Role.customer,
    Brightness mode = Brightness.light,
  }) async {
    usePhone(tester, size: size, scale: scale);
    for (final (name, value, at) in takes) {
      await tester.pumpWidget(host(build(value), role: role, mode: mode));
      await strip(tester, name, at, columns: columns);
      await tester.pump(const Duration(seconds: 2));
    }
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('wide', (tester) async {
    usePhone(tester, size: const Size(760, 960), scale: 1.25);
    await tester.pumpWidget(
      host(gallery([bars(), rings(), grids()].map((g) => (g as Column).children[0]).toList())),
    );
    await tester.pumpAndSettle();
    await shot(tester, 'charts_wide');
    await tester.pumpWidget(host(gallery([(grids() as Column).children[1], doses()])));
    await tester.pumpAndSettle();
    await shot(tester, 'charts_wide_month');
  });

  testWidgets('tile motion', (tester) async {
    Widget tile(({int sales, double change, List<int> trend}) v) => StatTile(
      label: 'Sales today',
      figure: RollingMoney(value: Money(v.sales), style: StatTile.figureStyle),
      change: v.change,
      icon: Icons.payments_rounded,
      trend: v.trend,
    );
    await film<({int sales, double change, List<int> trend})>(
      tester,
      [
        (
          'charts_tile_arrive',
          (sales: 842000, change: -0.04, trend: app),
          [0, 48, 96, 160, 240, 340, 460, 600],
        ),
        (
          'charts_tile_change',
          (sales: 1284000, change: 0.12, trend: [...app.skip(1), 1284000]),
          [0, 48, 96, 160, 240, 340, 460, 700],
        ),
      ],
      tile,
      size: const Size(220, 230),
      columns: 8,
    );
  });

  testWidgets('ring motion', (tester) async {
    const at = [0, 48, 96, 160, 224, 304, 400, 600];
    await film<List<num>>(
      tester,
      [
        ('charts_ring_arrive', [68, 41, 14], at),
        ('charts_ring_change', [30, 62, 31], at),
      ],
      (v) => RingChart(
        label: 'Payments',
        slices: [
          for (final (i, name) in ['UPI', 'Cash', 'Card'].indexed) RingSlice(name, v[i]),
        ],
      ),
      size: const Size(300, 370),
      columns: 8,
      scale: 1,
    );
    usePhone(tester, size: const Size(300, 370));
    await tester.pumpWidget(
      host(
        const RingChart(
          label: 'Payments',
          slices: [RingSlice('UPI', 68), RingSlice('Cash', 41), RingSlice('Card', 14)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash'));
    await tester.pump();
    await strip(tester, 'charts_ring_lift', [0, 32, 64, 112, 176, 256, 380, 600], columns: 8);
    await tester.tap(find.text('Card').last);
    await tester.pump();
    await strip(tester, 'charts_ring_move', [0, 32, 64, 112, 176, 256, 380, 600], columns: 8);
  });

  testWidgets('grid motion', (tester) async {
    const at = [0, 64, 128, 192, 256, 352, 448, 640];
    await film<int>(
      tester,
      [('charts_heat_arrive', 3, at), ('charts_heat_change', 5, at)],
      (seed) => HeatGrid.week(
        label: 'Orders',
        values: hours(seed: seed),
        firstHour: 8,
      ),
      size: const Size(350, 280),
      columns: 4,
    );
    await film<(int, int)>(
      tester,
      [
        ('charts_month_arrive', (2, 24), at),
        ('charts_month_join', (4, 24), at),
        ('charts_month_glide', (4, 11), at),
      ],
      (v) => HeatGrid.month(
        label: 'Medicines in June',
        month: DateTime(2026, 6),
        days: history(today: v.$1),
        today: DateTime(2026, 6, 24),
        selected: DateTime(2026, 6, v.$2),
        onPick: (_) {},
      ),
      size: const Size(350, 380),
      columns: 4,
    );
    usePhone(tester, size: const Size(350, 280), scale: 1.5);
    await tester.pumpWidget(host(HeatGrid.week(label: 'Orders', values: hours(), firstHour: 8)));
    await tester.pumpAndSettle();
    final hand = await tester.startGesture(const Offset(150, 180));
    await tester.pump(const Duration(milliseconds: 230));
    await strip(tester, 'charts_heat_touch', [0, 32, 64, 112, 176, 256, 380, 600]);
    await hand.moveTo(const Offset(280, 120));
    await tester.pump();
    await strip(tester, 'charts_heat_scrub', [0, 32, 64, 96, 128, 176, 240, 400]);
    await hand.up();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('dose motion', (tester) async {
    const at = [0, 80, 160, 224, 288, 352, 416, 480, 544, 592, 640, 688, 736, 800, 880, 1100];
    await film<(int, int)>(
      tester,
      [
        ('charts_dose_arrive', (2, 0), [0, 48, 96, 160, 224, 304, 400, 600]),
        ('charts_dose_take', (3, 0), at),
        ('charts_dose_all', (4, 0), at),
        ('charts_dose_undo', (3, 0), [0, 48, 96, 160, 224, 304, 400, 600]),
        ('charts_dose_skip', (3, 1), [0, 48, 96, 160, 224, 304, 400, 600]),
      ],
      (v) => Center(
        child: DoseRing(taken: v.$1, skipped: v.$2, total: 4),
      ),
      size: const Size(230, 230),
      columns: 8,
    );
    await film<(int, int)>(
      tester,
      [
        ('charts_week_arrive', (3, 25), [0, 64, 128, 192, 256, 352, 448, 640]),
        ('charts_week_full', (4, 25), [0, 128, 224, 304, 352, 400, 480, 640]),
        ('charts_week_pick', (4, 22), [0, 48, 96, 144, 192, 256, 352, 480]),
      ],
      (v) => WeekStrip(
        days: thisWeek(today: v.$1),
        selected: DateTime(2026, 6, v.$2),
        today: DateTime(2026, 6, 25),
        onPick: (_) {},
      ),
      size: const Size(350, 160),
      columns: 4,
    );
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
