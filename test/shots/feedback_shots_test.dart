import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/avatar.dart';
import 'package:pharmacy/core/widgets/capsule_button.dart';
import 'package:pharmacy/core/widgets/confetti.dart';
import 'package:pharmacy/core/widgets/countdown.dart';
import 'package:pharmacy/core/widgets/empty.dart';
import 'package:pharmacy/core/widgets/fly_to_cart.dart';
import 'package:pharmacy/core/widgets/motion.dart';
import 'package:pharmacy/core/widgets/page.dart';
import 'package:pharmacy/core/widgets/panel.dart';
import 'package:pharmacy/core/widgets/sheet.dart';
import 'package:pharmacy/core/widgets/skeleton.dart';
import 'package:pharmacy/core/widgets/timeline.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';

/// One phone in a picture.
typedef Look = ({Role role, Brightness mode, double text});

const Look day = (role: Role.customer, mode: Brightness.light, text: 1);
const Look night = (role: Role.customer, mode: Brightness.dark, text: 1);
const Look dayLarge = (role: Role.customer, mode: Brightness.light, text: 2);
const Look nightLarge = (role: Role.customer, mode: Brightness.dark, text: 2);
const four = [day, night, dayLarge, nightLarge];

Look of(Role role, [Brightness mode = Brightness.light]) => (role: role, mode: mode, text: 1);

/// The same screen in several looks side by side.
Future<void> phones(
  WidgetTester tester,
  List<Look> looks,
  Widget Function(Look look) screen, {
  Size size = phone,
  double scale = 1,
  bool still = false,
  double keyboard = 0,
}) => shelf(
  tester,
  [for (final look in looks) (look, screen(look))],
  size: size,
  scale: scale,
  still: still,
  keyboard: keyboard,
);

/// Puts several phones side by side, each with its own app, so one picture shows them all.
Future<void> shelf(
  WidgetTester tester,
  List<(Look, Widget)> screens, {
  Size size = phone,
  double scale = 1,
  bool still = false,
  double keyboard = 0,
}) async {
  const gap = 12.0;
  usePhone(
    tester,
    size: Size(screens.length * (size.width + gap) - gap, size.height),
    scale: scale,
  );
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF8A9490),
        child: Row(
          spacing: gap,
          children: [
            for (final (i, (look, screen)) in screens.indexed)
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
                      home: Scaffold(resizeToAvoidBottomInset: false, body: screen),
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

/// Lets everything arrive, frame by frame.
Future<void> settle(WidgetTester tester, [int ms = 1200]) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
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

const asha = Contact(id: 'asha', name: 'Asha Menon', phone: '5550111223');
const imran = Contact(id: 'imran', name: 'Imran Sheikh', phone: '5550199887');

/// Nine minutes past five on a day of its own, whatever day the tests run.
final evening = DateTime(2026, 11, 3, 17, 9);

/// An order that has got as far as [status]. [until] is the last step before it ended early.
Order orderAt(
  OrderStatus status, {
  OrderStatus until = OrderStatus.accepted,
  Map<OrderStatus, String> notes = const {},
  Map<OrderStatus, DateTime> at = const {},
  DeliverySlot? slot,
  Money refunded = Money.zero,
}) {
  const minutes = [0, 3, 16, 28, 44, 47, 9, 58];
  const people = ['asha', 'ravi', 'ravi', 'imran', 'imran', 'imran', 'asha', 'imran'];
  final last = status.isFailed ? until : status;
  return Order(
    id: 'o1',
    number: 'P-1042',
    customer: asha,
    lines: const [],
    bill: const Bill(mrpTotal: Money.zero, subtotal: Money.zero, total: Money.zero),
    payMethod: PayMethod.upi,
    status: status,
    rider: last.index >= OrderStatus.packed.index ? imran : null,
    slot: slot,
    refunded: refunded,
    eta: evening.add(const Duration(minutes: 46)),
    events: [
      for (final s in OrderStatus.values)
        if (s.index <= last.index || s == status)
          OrderEvent(
            status: s,
            at: at[s] ?? evening.add(Duration(minutes: minutes[s.index])),
            byUserId: people[s.index],
            note: notes[s] ?? '',
          ),
    ],
    createdAt: evening,
    updatedAt: evening,
  );
}

/// The story of [order] on a card, as the order page shows it.
class StoryCard extends StatelessWidget {
  const StoryCard(this.order, {super.key, this.me});

  final Order order;
  final String? me;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(Gap.page),
    child: Panel(
      child: OrderTimeline(order: order, me: me, now: evening.add(const Duration(minutes: 30))),
    ),
  );
}

/// The track in both sizes for every one of [statuses].
class Tracks extends StatelessWidget {
  const Tracks({super.key, this.statuses = OrderStatus.values, this.ride = 0.45});

  final List<OrderStatus> statuses;
  final double ride;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(Gap.page),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        for (final status in statuses) OrderTrack(status: status, ride: ride),
        Panel(
          child: Column(
            spacing: 8,
            children: [
              for (final status in statuses) OrderTrack(status: status, ride: ride, compact: true),
            ],
          ),
        ),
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
      await settle(tester);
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
      await settle(tester);
      await tester.tap(find.text('Taking too long').first);
      await tester.tap(find.text('Taking too long').last);
      await settle(tester, 600);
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
      await settle(tester);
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
      await settle(tester);
      await tester.drag(find.text('Medicine 4').first, const Offset(0, -160));
      await settle(tester, 600);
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
      await settle(tester);
      await shot(tester, 'feedback_sheet_keyboard');
    });

    testWidgets('on a small phone', (tester) async {
      Widget ask(void Function(BuildContext context) then) => Opener(then, child: const Backdrop());
      final close = ask(
        (context) => unawaited(
          askText(
            context,
            title: 'Close your account?',
            body: 'Your orders and prescriptions are deleted. Type your password to go on.',
            hint: 'Password',
            confirm: 'Close account',
            danger: true,
            secret: true,
          ),
        ),
      );
      final why = ask(
        (context) => unawaited(
          askText(
            context,
            title: 'Why could you not deliver this order?',
            hint: 'Tell the customer why',
            confirm: 'Send back to the shop',
            suggestions: const ['Nobody opened the door', 'Wrong address', 'Phone switched off'],
          ),
        ),
      );
      final first = ask(
        (context) => unawaited(
          askFirst(
            context,
            title: 'Send the whole order back to the shop?',
            body: 'The customer is told, and the money goes back to the wallet.',
            confirm: 'Send back to the shop',
            cancel: 'Keep trying',
            danger: true,
          ),
        ),
      );
      const small = Size(320, 640);
      await shelf(tester, size: small, keyboard: 260, [
        (day, close),
        (nightLarge, close),
        (day, why),
        (dayLarge, why),
      ]);
      await settle(tester);
      await shot(tester, 'feedback_sheet_small_keyboard');
      await tester.pumpWidget(const SizedBox());
      await shelf(tester, size: small, [
        (day, close),
        (dayLarge, close),
        (night, why),
        (dayLarge, why),
        (day, first),
        (nightLarge, first),
      ]);
      await settle(tester);
      await shot(tester, 'feedback_sheet_small');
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
      await settle(tester);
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
      await settle(tester);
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

  testWidgets('burst in every role', (tester) async {
    await phones(
      tester,
      [
        for (final role in Role.values.skip(1)) of(role),
        for (final role in Role.values.skip(1)) of(role, Brightness.dark),
      ],
      size: const Size(300, 460),
      (_) => Opener((context) => PillBurst.play(context, from: const Offset(150, 330))),
    );
    await settle(tester, 360);
    await shot(tester, 'feedback_burst_roles');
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
      0, 40, 80, 120, 160, 200, 260, 320, 380, 440, 500, 560, 600, 640, 680, 720, //
    ], columns: 8);
    await filmstrip(
      tester,
      'feedback_fly_gulp',
      [0, 16, 32, 48, 64, 96, 128, 160, 200, 260, 340, 460],
      crop: const Rect.fromLTRB(290, 40, 390, 150),
      columns: 12,
    );
  });

  testWidgets('the first item brings the basket up', (tester) async {
    final full = ValueNotifier(false);
    addTearDown(full.dispose);
    late BuildContext from;
    await phones(
      tester,
      [day],
      (_) => Stack(
        children: [
          const Backdrop(),
          Positioned(
            right: 30,
            top: 300,
            child: Builder(
              builder: (context) {
                from = context;
                return CapsuleButton(label: 'Add', expand: false, small: true, onPressed: () {});
              },
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 40,
            child: ValueListenableBuilder(
              valueListenable: full,
              builder: (context, full, _) => !full
                  ? const SizedBox()
                  : Springy(
                      target: 0,
                      from: 1,
                      spring: Motion.bouncy,
                      builder: (_, t, child) =>
                          Transform.translate(offset: Offset(0, 130 * t), child: child),
                      child: CartTarget(
                        child: CapsuleButton(label: 'View basket', onPressed: () {}),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
    full.value = true;
    unawaited(FlyToCart.send(from, a: const Color(0xFF3E6FD8), b: const Color(0xFFFFD25E)));
    await tester.pump();
    await filmstrip(tester, 'feedback_fly_first', [
      0, 60, 120, 200, 300, 400, 480, 560, 600, 632, 664, 700, 760, 900, //
    ], columns: 7);
    await tester.pump(const Duration(seconds: 1));
    unawaited(FlyToCart.send(from, a: const Color(0xFF3E6FD8), b: const Color(0xFFFFD25E)));
    await settle(tester, 540);
    await filmstrip(
      tester,
      'feedback_fly_wide',
      [0, 32, 64, 80, 96, 112, 128, 160, 200, 260, 340, 460],
      crop: const Rect.fromLTRB(0, 700, 390, 844),
      columns: 4,
    );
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

  testWidgets('empty on a small phone', (tester) async {
    Widget state() => EmptyState(
      title: 'No prescriptions waiting',
      body: 'When a customer sends one, it shows up here with its picture.',
      action: 'See past prescriptions',
      onAction: () {},
    );
    // Below a heading, in what is left of the page.
    Widget page(Widget child) => Builder(
      builder: (context) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 60, 20, 0),
              child: Text(
                'Prescriptions',
                style: context.text.headlineLarge,
                textScaler: wholeWords(
                  context,
                  'Prescriptions',
                  style: context.text.headlineLarge!,
                  room: 280,
                ),
              ),
            ),
          ),
          SliverFillRemaining(hasScrollBody: false, child: child),
        ],
      ),
    );
    final fault = ErrorState(
      error: const AppFault('stock', 'Only 3 strips of Dolo 650 are left.'),
      onRetry: () {},
    );
    await shelf(tester, size: const Size(320, 640), [
      (day, state()),
      (dayLarge, state()),
      (night, page(state())),
      (nightLarge, page(state())),
      (day, page(fault)),
      (dayLarge, page(fault)),
    ]);
    await settle(tester);
    await shot(tester, 'feedback_empty_small');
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
    await settle(tester, 860);
    await filmstrip(tester, 'feedback_error_knock', [
      0, 80, 140, 180, 220, 260, 300, 360, 440, 540, 700, 1000, //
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

  group('less movement', () {
    testWidgets('a burst', (tester) async {
      await phones(
        tester,
        [day, night],
        still: true,
        size: const Size(300, 460),
        (_) => Opener((context) => PillBurst.play(context, from: const Offset(150, 330))),
      );
      await tester.pump();
      await filmstrip(tester, 'feedback_still_burst', [0, 60, 120, 240, 480, 700, 800, 900]);
    });

    testWidgets('everything that moves', (tester) async {
      final watch = tester.binding.clock.stopwatch()..start();
      final start = DateTime.now();
      DateTime clock() => start.add(watch.elapsed);
      final end = start.add(const Duration(milliseconds: 4200));
      final order = ValueNotifier(orderAt(OrderStatus.packed));
      addTearDown(order.dispose);
      await phones(
        tester,
        [day, night],
        still: true,
        size: const Size(330, 760),
        (_) => ValueListenableBuilder(
          valueListenable: order,
          builder: (_, order, _) => Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              spacing: 16,
              children: [
                Row(
                  spacing: 16,
                  children: [
                    CountdownRing(
                      clock: clock,
                      endsAt: end,
                      total: const Duration(seconds: 30),
                      child: Countdown(clock: clock, endsAt: end),
                    ),
                    Expanded(child: OrderTrack(status: order.status, ride: 0.4)),
                  ],
                ),
                const SkeletonList(1),
                Panel(
                  child: OrderTimeline(order: order, now: evening),
                ),
              ],
            ),
          ),
        ),
      );
      await settle(tester, 480);
      order.value = orderAt(OrderStatus.pickedUp);
      await tester.pump();
      await filmstrip(tester, 'feedback_still', [0, 60, 120, 200, 600, 1200], columns: 3);
    });
  });

  group('timeline', () {
    const failed = OrderStatus.cancelled;
    const back = OrderStatus.returned;
    final slot = DeliverySlot(
      kind: SlotKind.scheduled,
      start: DateTime(2026, 11, 4, 18),
      end: DateTime(2026, 11, 4, 20),
    );
    const refund = Money(41250);
    final endings = [
      orderAt(failed, notes: {failed: 'Ordered by mistake'}, refunded: refund),
      orderAt(failed, until: OrderStatus.placed, notes: {failed: 'Out of stock until Friday'}),
      orderAt(
        back,
        until: OrderStatus.arrived,
        notes: {back: 'Nobody opened the door and the phone was off.'},
        refunded: refund,
      ),
      orderAt(OrderStatus.placed, slot: slot),
      Order(
        id: 'o2',
        number: 'P-1043',
        channel: OrderChannel.counter,
        customer: const Contact(id: '', name: 'Walk-in', phone: ''),
        lines: const [],
        bill: const Bill(mrpTotal: Money.zero, subtotal: Money.zero, total: Money.zero),
        payMethod: PayMethod.cash,
        status: OrderStatus.delivered,
        events: [OrderEvent(status: OrderStatus.delivered, at: evening, byUserId: 'ravi')],
        createdAt: evening,
        updatedAt: evening,
      ),
      orderAt(
        OrderStatus.delivered,
        at: {
          OrderStatus.placed: DateTime(2026, 11, 1, 21, 40),
          OrderStatus.accepted: DateTime(2026, 11, 2, 9, 2),
        },
        notes: {OrderStatus.delivered: 'Handed to the guard at the gate, as asked.'},
      ),
    ];

    testWidgets('on the way', (tester) async {
      await phones(
        tester,
        four,
        (_) => StoryCard(
          orderAt(
            OrderStatus.pickedUp,
            notes: {OrderStatus.packed: 'One strip of Dolo 650 from a fresh batch.'},
          ),
          me: 'asha',
        ),
      );
      await settle(tester, 2000);
      await shot(tester, 'feedback_timeline');
    });

    for (final mode in Brightness.values) {
      testWidgets('every step, ${mode.name}', (tester) async {
        await shelf(tester, size: const Size(330, 500), [
          for (final status in OrderStatus.values.take(6))
            (of(Role.customer, mode), StoryCard(orderAt(status))),
        ]);
        await settle(tester, 2000);
        await shot(tester, 'feedback_timeline_steps_${mode.name}');
      });

      testWidgets('endings, ${mode.name}', (tester) async {
        await shelf(tester, size: const Size(330, 560), [
          for (final order in endings) (of(Role.customer, mode), StoryCard(order, me: 'asha')),
        ]);
        await settle(tester, 2000);
        await shot(tester, 'feedback_timeline_ends_${mode.name}');
      });
    }

    testWidgets('large words on a small phone', (tester) async {
      await shelf(tester, size: const Size(320, 1000), [
        for (final order in endings) (dayLarge, StoryCard(order)),
      ]);
      await settle(tester, 2000);
      await shot(tester, 'feedback_timeline_large');
    });

    testWidgets('fills up', (tester) async {
      await phones(
        tester,
        [day, night],
        size: const Size(300, 440),
        (_) => StoryCard(orderAt(OrderStatus.pickedUp)),
      );
      await filmstrip(tester, 'feedback_timeline_first', [
        0, 60, 120, 180, 240, 300, 400, 500, 650, 800, 1000, 1400, //
      ]);
    });

    testWidgets('moves on', (tester) async {
      final order = ValueNotifier(orderAt(OrderStatus.packed));
      addTearDown(order.dispose);
      await phones(
        tester,
        [day],
        size: const Size(300, 440),
        (_) => ValueListenableBuilder(
          valueListenable: order,
          builder: (_, order, _) => StoryCard(order),
        ),
      );
      await settle(tester, 1500);
      order.value = orderAt(OrderStatus.pickedUp);
      await tester.pump();
      await filmstrip(tester, 'feedback_timeline_next', [
        0, 50, 100, 150, 200, 250, 300, 400, 500, 650, 800, 1100, //
      ]);
      order.value = orderAt(OrderStatus.delivered);
      await tester.pump();
      await filmstrip(tester, 'feedback_timeline_done', [
        0, 50, 100, 150, 200, 250, 300, 400, 500, 650, 800, 1100, //
      ]);
    });

    testWidgets('is cancelled', (tester) async {
      final order = ValueNotifier(orderAt(OrderStatus.accepted));
      addTearDown(order.dispose);
      await phones(
        tester,
        [day],
        size: const Size(300, 440),
        (_) => ValueListenableBuilder(
          valueListenable: order,
          builder: (_, order, _) => StoryCard(order),
        ),
      );
      await settle(tester, 1500);
      order.value = endings.first;
      await tester.pump();
      await filmstrip(tester, 'feedback_timeline_cancel', [
        0, 50, 100, 150, 200, 250, 300, 400, 500, 650, 800, 1100, //
      ]);
    });

    testWidgets('every role', (tester) async {
      await phones(
        tester,
        [
          for (final role in Role.values) of(role),
          for (final role in Role.values) of(role, Brightness.dark),
        ],
        size: const Size(290, 440),
        (_) => StoryCard(orderAt(OrderStatus.pickedUp)),
      );
      await settle(tester, 2000);
      await shot(tester, 'feedback_timeline_roles');
    });

    testWidgets('up close', (tester) async {
      await shelf(tester, size: const Size(300, 440), scale: 3, [
        (day, StoryCard(orderAt(OrderStatus.pickedUp))),
        (night, StoryCard(endings[2])),
      ]);
      await settle(tester, 1500);
      await shot(tester, 'feedback_timeline_close');
    });
  });

  group('track', () {
    testWidgets('every step', (tester) async {
      await phones(tester, [day, night], size: const Size(390, 1040), (_) => const Tracks());
      await settle(tester, 2000);
      await shot(tester, 'feedback_track');
    });

    testWidgets('every role', (tester) async {
      await phones(
        tester,
        [
          for (final role in Role.values) of(role),
          for (final role in Role.values) of(role, Brightness.dark),
        ],
        size: const Size(260, 420),
        (_) => const Tracks(
          statuses: [OrderStatus.accepted, OrderStatus.pickedUp, OrderStatus.arrived],
        ),
      );
      await settle(tester, 2000);
      await shot(tester, 'feedback_track_roles');
    });

    testWidgets('up close', (tester) async {
      await phones(
        tester,
        [day, night],
        size: const Size(390, 520),
        scale: 3,
        (_) => const Tracks(
          statuses: [
            OrderStatus.packed,
            OrderStatus.pickedUp,
            OrderStatus.arrived,
            OrderStatus.returned,
          ],
        ),
      );
      await settle(tester, 2000);
      await shot(tester, 'feedback_track_close');
    });

    /// Films the track through [steps], one strip each.
    Future<void> film(WidgetTester tester, String name, List<(OrderStatus, double)> steps) async {
      final now = ValueNotifier(steps.first);
      addTearDown(now.dispose);
      await phones(
        tester,
        [day],
        size: const Size(390, 150),
        (_) => ValueListenableBuilder(
          valueListenable: now,
          builder: (_, now, _) => Padding(
            padding: const EdgeInsets.all(Gap.page),
            child: Column(
              spacing: 14,
              children: [
                OrderTrack(status: now.$1, ride: now.$2),
                OrderTrack(status: now.$1, ride: now.$2, compact: true),
              ],
            ),
          ),
        ),
      );
      await settle(tester, 1500);
      for (final step in steps.skip(1)) {
        now.value = step;
        await tester.pump();
        await filmstrip(tester, '${name}_${step.$1.name}${(step.$2 * 100).round()}', [
          0, 60, 120, 180, 240, 300, 400, 500, 650, 800, 1000, 1300, //
        ], columns: 4);
      }
    }

    testWidgets('moves along', (tester) async {
      await film(tester, 'feedback_track_film', [
        (OrderStatus.placed, 0),
        (OrderStatus.accepted, 0),
        (OrderStatus.packed, 0),
        (OrderStatus.pickedUp, 0),
        (OrderStatus.pickedUp, 0.4),
        (OrderStatus.pickedUp, 1),
        (OrderStatus.arrived, 1),
        (OrderStatus.delivered, 1),
      ]);
    });

    testWidgets('ends early', (tester) async {
      await film(tester, 'feedback_track_film', [
        (OrderStatus.accepted, 0),
        (OrderStatus.cancelled, 0),
      ]);
      await tester.pumpWidget(const SizedBox());
      await film(tester, 'feedback_track_film', [
        (OrderStatus.pickedUp, 0.7),
        (OrderStatus.returned, 0),
      ]);
    });

    testWidgets('fills up', (tester) async {
      await phones(
        tester,
        [day, night],
        size: const Size(390, 360),
        (_) => const Tracks(statuses: [OrderStatus.accepted, OrderStatus.pickedUp]),
      );
      await filmstrip(tester, 'feedback_track_first', [
        0, 60, 120, 180, 240, 320, 440, 600, 900, //
      ], columns: 3);
    });
  });
}
