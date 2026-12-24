import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion/core/widgets/avatar.dart';
import 'package:pillion/core/widgets/capsule_button.dart';
import 'package:pillion/core/widgets/confetti.dart';
import 'package:pillion/core/widgets/countdown.dart';
import 'package:pillion/core/widgets/empty.dart';
import 'package:pillion/core/widgets/fly_to_cart.dart';
import 'package:pillion/core/widgets/page.dart';
import 'package:pillion/core/widgets/panel.dart';
import 'package:pillion/core/widgets/sheet.dart';
import 'package:pillion/core/widgets/skeleton.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/shots.dart';

/// One phone in a picture.
typedef Look = ({Role role, Brightness mode, double text});

const Look day = (role: Role.customer, mode: Brightness.light, text: 1);
const Look night = (role: Role.customer, mode: Brightness.dark, text: 1);
const Look dayLarge = (role: Role.customer, mode: Brightness.light, text: 2);
const Look nightLarge = (role: Role.customer, mode: Brightness.dark, text: 2);
const four = [day, night, dayLarge, nightLarge];

Look of(Role role, [Brightness mode = Brightness.light]) => (role: role, mode: mode, text: 1);

/// Puts several phones side by side, each with its own app, so one picture shows every look.
Future<void> phones(
  WidgetTester tester,
  List<Look> looks,
  Widget Function(Look look) screen, {
  Size size = phone,
  double scale = 1,
  bool still = false,
  double keyboard = 0,
}) async {
  const gap = 12.0;
  usePhone(tester, size: Size(looks.length * (size.width + gap) - gap, size.height), scale: scale);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF8A9490),
        child: Row(
          spacing: gap,
          children: [
            for (final (i, look) in looks.indexed)
              SizedBox.fromSize(
                key: ValueKey(i),
                size: size,
                child: ClipRect(
                  child: MediaQuery(
                    data: MediaQueryData(
                      size: size,
                      padding: EdgeInsets.only(top: 47, bottom: keyboard > 0 ? 0 : 28),
                      viewPadding: const EdgeInsets.only(top: 47, bottom: 28),
                      viewInsets: EdgeInsets.only(bottom: keyboard),
                      textScaler: TextScaler.linear(look.text),
                      disableAnimations: still,
                    ),
                    child: MaterialApp(
                      debugShowCheckedModeBanner: false,
                      theme: buildTheme(look.role, look.mode),
                      home: Scaffold(resizeToAvoidBottomInset: false, body: screen(look)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Calls [then] with a context below the navigator, once the first frame is up.
class Opener extends StatefulWidget {
  const Opener(this.then, {super.key, this.child = const SizedBox.expand()});

  final void Function(BuildContext context) then;
  final Widget child;

  @override
  State<Opener> createState() => _OpenerState();
}

class _OpenerState extends State<Opener> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.then(context));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A page with something on it, to see what a sheet covers.
class Backdrop extends StatelessWidget {
  const Backdrop({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 70, 20, 0),
    child: Column(
      spacing: 14,
      children: [
        for (final name in ['Paracetamol 650', 'ORS sachet', 'Cetirizine 10', 'Vitamin D3'])
          Panel(child: Text(name, style: context.text.titleMedium)),
      ],
    ),
  );
}

void main() {
  setUpAll(loadFonts);

  group('sheet', () {
    testWidgets('ask first', (tester) async {
      await phones(
        tester,
        four,
        (_) => Opener(
          (context) => unawaited(
            askFirst(
              context,
              title: 'Cancel this order?',
              body: 'The shop has already started packing. Your money goes back to your wallet.',
              confirm: 'Cancel order',
              cancel: 'Keep order',
              danger: true,
            ),
          ),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await shot(tester, 'feedback_sheet_ask');
    });

    testWidgets('ask for words', (tester) async {
      await phones(
        tester,
        four,
        (_) => Opener(
          (context) => unawaited(
            askText(
              context,
              title: 'Why are you cancelling?',
              body: 'This helps the shop do better next time.',
              hint: 'Tell the shop why',
              confirm: 'Cancel order',
              danger: true,
              suggestions: const [
                'Ordered by mistake',
                'Taking too long',
                'Found it nearby',
                'Wrong address',
              ],
            ),
          ),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(find.text('Taking too long').first);
      await tester.tap(find.text('Taking too long').last);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'feedback_sheet_text');
    });

    testWidgets('springs in and falls away', (tester) async {
      await phones(
        tester,
        [day],
        (_) => Opener(
          (context) => unawaited(
            askFirst(
              context,
              title: 'Hand over the parcel?',
              body: 'Check the name on the bag first.',
              confirm: 'Hand over',
            ),
          ),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await filmstrip(tester, 'feedback_sheet_in', [
        0, 50, 100, 150, 200, 260, 320, 400, 500, 700, //
      ], columns: 5);
      await tester.tapAt(const Offset(200, 120));
      await tester.pump();
      await filmstrip(tester, 'feedback_sheet_out', [
        0,
        40,
        80,
        120,
        160,
        200,
        240,
        280,
      ], columns: 8);
    });

    testWidgets('pulled down', (tester) async {
      await phones(
        tester,
        [day, night],
        (_) => Opener(
          (context) => unawaited(
            showAppSheet<void>(
              context,
              title: 'Choose a time',
              builder: (context) => PanelGroup(
                children: [
                  for (final t in ['Today, 6 to 8 PM', 'Today, 8 to 10 PM', 'Tomorrow, 9 to 11 AM'])
                    PanelRow(title: t, icon: Icons.schedule_rounded, onTap: () {}),
                ],
              ),
            ),
          ),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      final hand = await tester.startGesture(const Offset(195, 560));
      await tester.pump(const Duration(milliseconds: 16));
      for (var i = 0; i < 22; i++) {
        await hand.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final other = await tester.startGesture(const Offset(195 + 402, 560));
      for (var i = 0; i < 6; i++) {
        await other.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 500));
      await shot(tester, 'feedback_sheet_pulled');
      await other.up();
      await hand.up();
      await filmstrip(tester, 'feedback_sheet_let_go', [0, 60, 120, 200, 300, 420], columns: 3);
    });

    testWidgets('tall', (tester) async {
      await phones(
        tester,
        four,
        (_) => Opener(
          (context) => unawaited(
            showAppSheet<void>(
              context,
              title: 'Add an item',
              tall: true,
              builder: (context) => Column(
                children: [
                  const TextField(decoration: InputDecoration(hintText: 'Search medicines')),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.builder(
                      itemCount: 30,
                      itemBuilder: (_, i) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Medicine ${i + 1}'),
                        subtitle: const Text('Strip of 10'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.drag(find.text('Medicine 4').first, const Offset(0, -160));
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, 'feedback_sheet_tall');
    });

    testWidgets('over the keyboard', (tester) async {
      await phones(
        tester,
        four,
        keyboard: 336,
        (_) => Opener(
          (context) => unawaited(
            askText(
              context,
              title: 'Add a note for the rider',
              hint: 'Ring twice, the bell is quiet',
              confirm: 'Save note',
              initial: 'Leave it with the guard at the gate if nobody opens, he knows us.',
              maxLength: 80,
            ),
          ),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await shot(tester, 'feedback_sheet_keyboard');
    });

    testWidgets('every role', (tester) async {
      await phones(
        tester,
        [
          for (final role in Role.values.skip(1)) of(role),
          of(Role.rider, Brightness.dark),
          of(Role.admin, Brightness.dark),
        ],
        (_) => Opener(
          (context) => unawaited(
            askFirst(
              context,
              title: 'Mark as packed?',
              body: 'The rider is told that the bag is ready to collect.',
              confirm: 'Mark as packed',
            ),
          ),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await shot(tester, 'feedback_sheet_roles');
    });

    testWidgets('tablet', (tester) async {
      await phones(
        tester,
        [day],
        size: const Size(1024, 700),
        (_) => Opener(
          (context) => unawaited(
            askFirst(
              context,
              title: 'Cancel this order?',
              body: 'Your money goes back to your wallet.',
              confirm: 'Cancel order',
              danger: true,
            ),
          ),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await shot(tester, 'feedback_sheet_tablet');
    });

    testWidgets('less movement', (tester) async {
      await phones(
        tester,
        [day],
        still: true,
        (_) => Opener(
          (context) =>
              unawaited(askFirst(context, title: 'Hand over the parcel?', confirm: 'Hand over')),
          child: const Backdrop(),
        ),
      );
      await tester.pump();
      await filmstrip(tester, 'feedback_sheet_still', [0, 60, 120, 200], columns: 4);
    });
  });

  testWidgets('avatar', (tester) async {
    const names = [
      'Asha Menon', 'Ravi Kumar', 'Meera', 'Joseph Thomas', //
      'Lakshmi Iyer', 'Imran Sheikh', 'Divya Nair', 'Omar',
    ];
    await phones(
      tester,
      [day, night],
      size: const Size(420, 560),
      scale: 2,
      (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 18,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final (i, name) in names.indexed)
                  Avatar(name: name, tint: i, size: 56, online: i.isEven),
              ],
            ),
            Panel(
              child: Row(
                spacing: 12,
                children: [
                  for (final (i, name) in names.take(5).indexed)
                    Avatar(name: name, tint: i, online: i < 2 ? i == 0 : null),
                ],
              ),
            ),
            Row(
              spacing: 16,
              children: [
                AvatarStack(
                  people: [for (final (i, n) in names.take(3).indexed) (name: n, tint: i)],
                ),
                AvatarStack(people: [for (final (i, n) in names.indexed) (name: n, tint: i)]),
                const AvatarStack(people: [(name: 'Asha', tint: 4)]),
              ],
            ),
            Panel(
              child: Row(
                spacing: 12,
                children: [
                  AvatarStack(
                    size: 48,
                    people: [for (final (i, n) in names.indexed) (name: n, tint: i + 3)],
                  ),
                  const Avatar(name: '', tint: 7),
                  const Avatar(name: 'à la carte', tint: 5, size: 28, online: true),
                ],
              ),
            ),
            Row(spacing: 12, children: [for (final role in Role.values) RoleIcon(role)]),
            Row(spacing: 12, children: [for (final role in Role.values) RoleIcon(role, size: 60)]),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'feedback_avatar');
  });

  testWidgets('avatar goes on duty', (tester) async {
    final on = ValueNotifier(false);
    addTearDown(on.dispose);
    await phones(
      tester,
      [day, night],
      size: const Size(90, 90),
      scale: 3,
      (_) => Center(
        child: ValueListenableBuilder(
          valueListenable: on,
          builder: (_, on, _) => Avatar(name: 'Ravi Kumar', tint: 1, size: 64, online: on),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    on.value = true;
    await tester.pump();
    await filmstrip(tester, 'feedback_avatar_on', [0, 60, 120, 180, 260, 400]);
  });

  testWidgets('skeleton', (tester) async {
    await phones(
      tester,
      four,
      size: const Size(390, 560),
      (_) => const Padding(padding: EdgeInsets.all(20), child: SkeletonList(4)),
    );
    await tester.pump(const Duration(milliseconds: 550));
    await shot(tester, 'feedback_skeleton');
  });

  testWidgets('skeleton sweep', (tester) async {
    await phones(
      tester,
      [day, night],
      size: const Size(390, 340),
      (_) => const Padding(padding: EdgeInsets.all(20), child: SkeletonList(3)),
    );
    await filmstrip(tester, 'feedback_skeleton_sweep', [
      0, 100, 200, 300, 450, 600, 750, 900, 1100, //
    ], columns: 3);
  });

  testWidgets('countdown', (tester) async {
    final now = DateTime.now();
    Widget ring(int left, {double size = 96, int total = 60}) => CountdownRing(
      clock: () => now,
      endsAt: now.add(Duration(seconds: left)),
      total: Duration(seconds: total),
      size: size,
      child: Countdown(
        clock: () => now,
        endsAt: now.add(Duration(seconds: left)),
        style: numberStyle(size * 0.23),
      ),
    );
    await phones(
      tester,
      four,
      size: const Size(360, 420),
      (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            ring(60),
            ring(47),
            ring(22),
            ring(9),
            ring(2),
            ring(0),
            ring(41, size: 56),
            ring(100, size: 140, total: 180),
            Countdown(clock: () => now, endsAt: now.add(const Duration(minutes: 62, seconds: 41))),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'feedback_countdown');
  });

  testWidgets('countdown runs out', (tester) async {
    final watch = tester.binding.clock.stopwatch()..start();
    final start = DateTime.now();
    DateTime clock() => start.add(watch.elapsed);
    final end = start.add(const Duration(milliseconds: 6500));
    await phones(
      tester,
      [day, night],
      size: const Size(130, 130),
      scale: 1.5,
      (_) => Center(
        child: CountdownRing(
          clock: clock,
          endsAt: end,
          total: const Duration(seconds: 30),
          child: Countdown(clock: clock, endsAt: end),
        ),
      ),
    );
    await filmstrip(tester, 'feedback_countdown_end', [
      0, 1000, 1500, 1540, 1580, 1640, 1700, 1800, 2000, 2400, //
      2500, 2560, 2620, 2700, 2900, 5500, 5560, 6300, 6500, 6700,
    ], columns: 5);
  });

  testWidgets('burst', (tester) async {
    await phones(
      tester,
      [day, night],
      (_) => Opener(
        (context) => PillBurst.play(context, from: const Offset(195, 420)),
        child: const Backdrop(),
      ),
    );
    await tester.pump();
    await filmstrip(tester, 'feedback_burst', [
      16, 60, 120, 200, 300, 450, 600, 800, 1000, 1200, 1400, 1600, //
    ]);
  });

  testWidgets('burst up close', (tester) async {
    await phones(
      tester,
      [day],
      scale: 3,
      size: const Size(390, 600),
      (_) => Opener((context) => PillBurst.play(context, from: const Offset(195, 420))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    for (var t = 0; t < 320; t += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await shot(tester, 'feedback_burst_close');
  });

  testWidgets('fly to the basket', (tester) async {
    late BuildContext from;
    await phones(
      tester,
      [day],
      (_) => Builder(
        builder: (context) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 50, 20, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Medicines', style: context.text.headlineMedium),
                  CartTarget(
                    child: RoundButton(
                      icon: Icons.shopping_bag_outlined,
                      label: 'Basket',
                      onTap: () {},
                      badge: 2,
                    ),
                  ),
                ],
              ),
            ),
            const Expanded(child: SingleChildScrollView(child: Backdrop())),
            Padding(
              padding: const EdgeInsets.all(40),
              child: Builder(
                builder: (context) {
                  from = context;
                  return CapsuleButton(label: 'Add', expand: false, onPressed: () {});
                },
              ),
            ),
          ],
        ),
      ),
    );
    unawaited(FlyToCart.send(from, a: const Color(0xFFE2574C), b: const Color(0xFFFFFFFF)));
    await tester.pump();
    await filmstrip(tester, 'feedback_fly', [
      0, 40, 80, 140, 220, 300, 400, 500, 600, 660, 720, 760, 800, 860, 940, 1100, //
    ], columns: 8);
  });

  testWidgets('empty', (tester) async {
    await phones(
      tester,
      four,
      (_) => EmptyState(
        title: 'No orders yet',
        body: 'Your orders and their progress will show up here.',
        action: 'Browse medicines',
        onAction: () {},
      ),
    );
    await tester.pump(const Duration(milliseconds: 1300));
    await shot(tester, 'feedback_empty');
  });

  testWidgets('error', (tester) async {
    await phones(
      tester,
      four,
      (_) => ErrorState(error: const AppFault('offline', 'You are offline.'), onRetry: () {}),
    );
    await tester.pump(const Duration(milliseconds: 1300));
    await shot(tester, 'feedback_error');
  });

  testWidgets('empty in every role', (tester) async {
    await phones(
      tester,
      [
        for (final role in Role.values) of(role),
        for (final role in Role.values) of(role, Brightness.dark),
      ],
      size: const Size(230, 330),
      (_) => const EmptyState(title: 'All clear'),
    );
    await tester.pump(const Duration(milliseconds: 1300));
    await shot(tester, 'feedback_empty_roles');
  });

  testWidgets('empty floats', (tester) async {
    await phones(
      tester,
      [day, night],
      size: const Size(260, 330),
      (_) => const EmptyState(title: 'No orders yet'),
    );
    await filmstrip(tester, 'feedback_empty_float', [
      0, 80, 160, 260, 400, 700, 1100, 1700, 2300, 2900, 3500, 4100, //
    ], columns: 4);
  });

  testWidgets('error knocks', (tester) async {
    await phones(
      tester,
      [day, night],
      size: const Size(260, 330),
      (_) => const ErrorState(error: 'x'),
    );
    await tester.pump(const Duration(milliseconds: 1900));
    await filmstrip(tester, 'feedback_error_knock', [
      0, 300, 350, 400, 450, 500, 550, 600, 700, 800, 1000, 1400, //
    ], columns: 4);
  });

  testWidgets('loading', (tester) async {
    await phones(tester, [day], size: const Size(200, 200), (_) => const LoadingState());
    await filmstrip(tester, 'feedback_loading', [
      0,
      240,
      300,
      400,
      550,
      750,
      1000,
      1300,
    ], columns: 8);
  });
}
