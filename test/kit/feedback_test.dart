import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/scooter.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/avatar.dart';
import 'package:pharmacy/core/widgets/capsule.dart';
import 'package:pharmacy/core/widgets/capsule_button.dart';
import 'package:pharmacy/core/widgets/confetti.dart';
import 'package:pharmacy/core/widgets/countdown.dart';
import 'package:pharmacy/core/widgets/empty.dart';
import 'package:pharmacy/core/widgets/fly_to_cart.dart';
import 'package:pharmacy/core/widgets/numbers.dart';
import 'package:pharmacy/core/widgets/page.dart';
import 'package:pharmacy/core/widgets/panel.dart';
import 'package:pharmacy/core/widgets/sheet.dart';
import 'package:pharmacy/core/widgets/skeleton.dart';
import 'package:pharmacy/core/widgets/timeline.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';

/// Something on the page to open things from.
late BuildContext page;

/// Puts [child] on a phone in the app's own theme. [still] asks for less movement.
Future<void> show(
  WidgetTester tester,
  Widget child, {
  Size size = phone,
  double text = 1,
  bool still = false,
}) async {
  usePhone(tester, size: size, text: text);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Role.customer, Brightness.light),
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: page!,
      ),
      home: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Builder(
          builder: (context) {
            page = context;
            return child;
          },
        ),
      ),
    ),
  );
}

/// Lets [ms] go by in small steps, the way a phone draws them.
Future<void> pass(WidgetTester tester, [int ms = 900]) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// What a question was answered with, once it has been.
final class Answer<T> {
  Answer(Future<T> asked) {
    unawaited(
      asked.then((v) {
        given = true;
        value = v;
      }),
    );
  }

  bool given = false;
  T? value;
}

/// Pulls slowly, so letting go does not throw.
Future<void> pull(WidgetTester tester, Finder at, double dy, {bool letGo = true}) async {
  final hand = await tester.startGesture(tester.getCenter(at));
  for (var i = 0; i < 20; i++) {
    await hand.moveBy(Offset(0, dy / 20));
    await tester.pump(const Duration(milliseconds: 16));
  }
  // Resting for a moment takes the speed away.
  for (var i = 0; i < 20; i++) {
    await hand.moveBy(Offset.zero);
    await tester.pump(const Duration(milliseconds: 16));
  }
  if (letGo) await hand.up();
}

const asha = Contact(id: 'asha', name: 'Asha Menon', phone: '5550111223');
const imran = Contact(id: 'imran', name: 'Imran Sheikh', phone: '5550199887');

/// Five in the afternoon on a day of its own, whatever day the tests run.
final five = DateTime(2026, 11, 3, 17);

const toTheDoor = [
  OrderStatus.placed,
  OrderStatus.accepted,
  OrderStatus.packed,
  OrderStatus.pickedUp,
  OrderStatus.arrived,
  OrderStatus.delivered,
];

/// An order that went through [path], ten minutes a step.
Order orderOf(
  List<OrderStatus> path, {
  String id = 'o1',
  Map<OrderStatus, String> notes = const {},
  Money refunded = Money.zero,
  DeliverySlot? slot,
  OrderChannel channel = OrderChannel.app,
}) => Order(
  id: id,
  number: 'P-1042',
  channel: channel,
  customer: asha,
  lines: const [],
  bill: const Bill(mrpTotal: Money.zero, subtotal: Money.zero, total: Money.zero),
  payMethod: PayMethod.upi,
  status: path.last,
  rider: path.contains(OrderStatus.pickedUp) ? imran : null,
  slot: slot,
  refunded: refunded,
  refunds: [
    if (refunded.isPositive)
      Refund(
        at: five,
        amount: refunded,
        how: channel == OrderChannel.counter ? RefundWay.upi : RefundWay.wallet,
      ),
  ],
  eta: five.add(const Duration(minutes: 55)),
  events: [
    for (final (i, s) in path.indexed)
      OrderEvent(
        status: s,
        at: five.add(Duration(minutes: 10 * i)),
        note: notes[s] ?? '',
        byUserId: switch (s) {
          OrderStatus.placed || OrderStatus.cancelled => 'asha',
          OrderStatus.accepted || OrderStatus.packed => 'ravi',
          _ => 'imran',
        },
      ),
  ],
  createdAt: five,
  updatedAt: five,
);

void main() {
  setUpAll(loadFonts);

  group('sheet', () {
    testWidgets('says yes only when the person does', (tester) async {
      await show(tester, const SizedBox.expand());
      const title = 'Hand over the parcel?';
      final ways = {
        'the button': (true, () => tester.tap(find.text('Hand over'))),
        'the other button': (false, () => tester.tap(find.text('Not yet'))),
        'a tap outside': (false, () => tester.tapAt(const Offset(200, 80))),
        'the back button': (false, () => tester.binding.handlePopRoute()),
        'a throw': (false, () => tester.fling(find.text(title), const Offset(0, 260), 1400)),
        'a long pull': (false, () => pull(tester, find.text(title), 200)),
      };
      for (final MapEntry(key: way, value: (yes, act)) in ways.entries) {
        final answer = Answer(
          askFirst(page, title: title, confirm: 'Hand over', cancel: 'Not yet'),
        );
        await pass(tester);
        expect(answer.given, isFalse, reason: way);
        await act();
        await pass(tester);
        expect((answer.given, answer.value), (true, yes), reason: way);
        expect(find.text(title), findsNothing, reason: way);
      }
    });

    testWidgets('completes with what it was closed with', (tester) async {
      await show(tester, const SizedBox.expand());
      Future<String?> open() => showAppSheet<String>(
        page,
        title: 'Choose a time',
        builder: (context) =>
            CapsuleButton(label: 'Six to eight', onPressed: () => Navigator.pop(context, 'six')),
      );
      var answer = Answer(open());
      await pass(tester);
      await tester.tap(find.text('Six to eight'));
      await pass(tester);
      expect((answer.given, answer.value), (true, 'six'));

      answer = Answer(open());
      await pass(tester);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await pass(tester);
      expect((answer.given, answer.value), (true, null));
    });

    testWidgets('springs back when let go too early', (tester) async {
      await show(tester, const SizedBox.expand());
      final answer = Answer(askFirst(page, title: 'Mark as packed?', confirm: 'Packed'));
      await pass(tester);
      final title = find.text('Mark as packed?');
      final home = tester.getTopLeft(title).dy;
      final hand = await tester.startGesture(tester.getCenter(title));
      await hand.moveBy(const Offset(0, 30));
      await hand.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getTopLeft(title).dy, greaterThan(home + 30));
      await hand.up();
      await pass(tester);
      expect(tester.getTopLeft(title).dy, moreOrLessEquals(home, epsilon: 0.5));
      expect(answer.given, isFalse);
    });

    testWidgets('takes over the drag of a list that is at its top', (tester) async {
      await show(tester, const SizedBox.expand());
      final answer = Answer(
        showAppSheet<void>(
          page,
          title: 'Add an item',
          tall: true,
          builder: (_) => ListView(
            children: [for (var i = 1; i < 60; i++) SizedBox(height: 50, child: Text('Item $i'))],
          ),
        ),
      );
      await pass(tester);
      final title = find.text('Add an item');
      final home = tester.getTopLeft(title).dy;

      await tester.drag(find.text('Item 5'), const Offset(0, -300));
      await pass(tester);
      expect(find.text('Item 1').hitTestable(), findsNothing);
      expect(tester.getTopLeft(title).dy, moreOrLessEquals(home, epsilon: 0.5));

      // Down again: first the list goes back to its top, then the sheet follows the finger.
      await pull(tester, find.text('Item 9'), 420, letGo: false);
      expect(find.text('Item 1'), findsOneWidget);
      expect(tester.getTopLeft(title).dy, greaterThan(home + 40));
      await tester.pump();
      expect(answer.given, isFalse);
    });

    testWidgets('stays when something in it will not let go', (tester) async {
      await show(tester, const SizedBox.expand());
      var asked = 0;
      final answer = Answer(
        showAppSheet<void>(
          page,
          title: 'New address',
          builder: (_) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (_, _) => asked++,
            child: const SizedBox(height: 300),
          ),
        ),
      );
      await pass(tester);
      final title = find.text('New address');
      final home = tester.getTopLeft(title).dy;
      await tester.fling(title, const Offset(0, 260), 1400);
      await pass(tester);
      expect(asked, 1);
      expect(answer.given, isFalse);
      expect(tester.getTopLeft(title).dy, moreOrLessEquals(home, epsilon: 0.5));
    });

    testWidgets('keeps its width on a tablet', (tester) async {
      await show(tester, const SizedBox.expand(), size: const Size(1100, 800));
      unawaited(askFirst(page, title: 'Mark as packed?', confirm: 'Packed'));
      await pass(tester);
      final button = tester.getRect(find.byType(CapsuleButton).first);
      expect(button.width, kReadable - 2 * Gap.page);
      expect(button.center.dx, 550);
    });

    testWidgets('grows no taller than the screen and scrolls instead', (tester) async {
      await show(tester, const SizedBox.expand());
      unawaited(
        showAppSheet<void>(
          page,
          title: 'All of it',
          builder: (_) => Column(
            children: [for (var i = 1; i < 40; i++) SizedBox(height: 50, child: Text('Row $i'))],
          ),
        ),
      );
      await pass(tester);
      expect(tester.getTopLeft(find.text('All of it')).dy, greaterThan(47));
      expect(find.text('Row 39').hitTestable(), findsNothing);
      await tester.drag(find.text('Row 8'), const Offset(0, -2000));
      await pass(tester);
      expect(find.text('Row 39').hitTestable(), findsOneWidget);
    });

    testWidgets('fades in place when less movement is asked for', (tester) async {
      await show(tester, const SizedBox.expand(), still: true);
      unawaited(askFirst(page, title: 'Mark as packed?', confirm: 'Packed'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final early = tester.getTopLeft(find.text('Mark as packed?'));
      await pass(tester, 220);
      expect(tester.getTopLeft(find.text('Mark as packed?')), early);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('can be closed by a screen reader without a title', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester, const SizedBox.expand());
      final answer = Answer(showAppSheet<void>(page, builder: (_) => const Text('Only this')));
      await pass(tester);
      tester.semantics.tap(find.semantics.byLabel('Close').last);
      await pass(tester);
      expect(answer.given, isTrue);
      semantics.dispose();
    });
  });

  group('asking for words', () {
    late Answer<String?> answer;
    Future<void> ask(
      WidgetTester tester, {
      List<String> suggestions = const [],
      bool required = true,
      int maxLength = 200,
      String initial = '',
      bool secret = false,
    }) async {
      await show(tester, const SizedBox.expand());
      answer = Answer(
        askText(
          page,
          title: 'Why are you cancelling?',
          hint: 'Tell the shop why',
          confirm: 'Cancel order',
          suggestions: suggestions,
          required: required,
          maxLength: maxLength,
          initial: initial,
          secret: secret,
        ),
      );
      await pass(tester);
    }

    Future<void> send(WidgetTester tester) async {
      await tester.tap(find.text('Cancel order'));
      await pass(tester);
    }

    testWidgets('waits for something to send, and trims it', (tester) async {
      await ask(tester);
      await send(tester);
      expect(answer.given, isFalse);
      await tester.enterText(find.byType(EditableText), '   ');
      await tester.pump();
      await send(tester);
      expect(answer.given, isFalse);
      await tester.enterText(find.byType(EditableText), '  Too slow ');
      await tester.pump();
      await send(tester);
      expect((answer.given, answer.value), (true, 'Too slow'));
    });

    testWidgets('completes with null when it is put away', (tester) async {
      await ask(tester, initial: 'Too slow');
      await tester.tap(find.byIcon(Icons.close_rounded));
      await pass(tester);
      expect((answer.given, answer.value), (true, null));
    });

    testWidgets('takes one tap with a quick answer', (tester) async {
      const words = ['Ordered by mistake', 'Taking too long'];
      await ask(tester, suggestions: words);
      // The keyboard stays away until it is needed.
      expect(tester.testTextInput.isVisible, isFalse);
      final field = find.byType(EditableText);
      String typed() => tester.widget<EditableText>(field).controller.text;

      await tester.tap(find.text(words[0]));
      await tester.pump();
      expect(typed(), words[0]);
      await tester.tap(find.text(words[0]).first);
      await tester.pump();
      expect(typed(), '');
      await tester.tap(find.text(words[1]));
      await pass(tester, 300);
      await send(tester);
      expect(answer.value, words[1]);
    });

    testWidgets('accepts nothing at all when it is optional', (tester) async {
      await ask(tester, required: false);
      await send(tester);
      expect((answer.given, answer.value), (true, ''));
    });

    testWidgets('stops at the longest allowed', (tester) async {
      await ask(tester, maxLength: 5);
      await tester.enterText(find.byType(EditableText), 'Too slow');
      await tester.pump();
      await send(tester);
      expect(answer.value, 'Too s');
    });

    testWidgets('hides a password and leaves it as it was typed', (tester) async {
      await ask(tester, secret: true);
      final field = find.byType(EditableText);
      expect(tester.widget<EditableText>(field).obscureText, isTrue);
      await tester.enterText(field, ' pass word ');
      await tester.pump();
      await send(tester);
      expect(answer.value, ' pass word ');
    });

    testWidgets('keeps the button above the keyboard', (tester) async {
      await ask(tester);
      expect(tester.testTextInput.isVisible, isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await pass(tester, 300);
      final button = tester.getRect(find.byType(CapsuleButton));
      expect(button.bottom, lessThanOrEqualTo(844 - 336));
      expect(find.text('Cancel order').hitTestable(), findsOneWidget);
      expect(find.byType(EditableText).hitTestable(), findsOneWidget);
    });
  });

  group('empty', () {
    testWidgets('offers a way on only when there is one', (tester) async {
      var taps = 0;
      await show(
        tester,
        EmptyState(
          title: 'No orders yet',
          body: 'They show up here.',
          action: 'Browse',
          onAction: () => taps++,
        ),
      );
      await pass(tester);
      await tester.tap(find.text('Browse'));
      await pass(tester, 300);
      expect(taps, 1);

      await show(tester, const EmptyState(title: 'No orders yet', action: 'Browse'));
      await pass(tester);
      expect(find.byType(CapsuleButton), findsNothing);
    });

    testWidgets('fits below a heading on a small phone set to large text', (tester) async {
      var taps = 0;
      await show(
        tester,
        size: const Size(320, 640),
        text: 2,
        CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                title: 'No prescriptions waiting',
                body: 'When a customer sends one, it shows up here with its picture.',
                action: 'See past ones',
                onAction: () => taps++,
              ),
            ),
          ],
        ),
      );
      await pass(tester);
      await tester.drag(find.byType(EmptyState), const Offset(0, -900));
      await pass(tester, 300);
      await tester.tap(find.text('See past ones'));
      await pass(tester, 300);
      expect(taps, 1);
    });

    testWidgets('sizes itself in a list and in a sheet', (tester) async {
      const state = EmptyState(title: 'No orders yet', body: 'They show up here.');
      await show(
        tester,
        ListView(
          children: const [
            state,
            ErrorState(error: 'x'),
          ],
        ),
      );
      await pass(tester);
      expect(tester.getSize(find.byType(EmptyState)).height, lessThan(400));

      await show(tester, const SizedBox.expand());
      unawaited(showAppSheet<void>(page, title: 'Orders', builder: (_) => state));
      await pass(tester);
      expect(find.text('No orders yet').hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.text('Orders')).dy, greaterThan(300));
    });

    testWidgets('never breaks a word of a heading in two', (tester) async {
      late BuildContext at;
      await show(
        tester,
        text: 2,
        Builder(builder: (context) => (at = context, const SizedBox()).$2),
      );
      const style = TextStyle(fontFamily: 'Lexend', fontSize: 23);
      double scale(String words, double room) =>
          wholeWords(at, words, style: style, room: room).scale(10) / 10;
      expect(scale('All clear', 260), 1.6);
      final tight = scale('Prescriptions', 180);
      expect(tight, lessThan(1.6));
      final painter = TextPainter(
        text: const TextSpan(text: 'Prescriptions', style: style),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.linear(tight),
      )..layout(maxWidth: 180);
      expect(painter.computeLineMetrics(), hasLength(1));
      painter.dispose();
    });

    testWidgets('puts a fault in plain words', (tester) async {
      const faults = <(Object, String, String)>[
        (AppFault('offline', 'x'), 'No connection', 'Check your internet and try again.'),
        (
          AppFault('not-found', 'This order was removed.'),
          'Not here any more',
          'This order was removed.',
        ),
        (AppFault('stock', 'Only 3 are left.'), 'That did not work', 'Only 3 are left.'),
        ('StateError: null', 'Something went wrong', 'Please try again in a moment.'),
      ];
      var tries = 0;
      for (final (fault, title, body) in faults) {
        await show(tester, ErrorState(error: fault, onRetry: () => tries++));
        await pass(tester);
        expect(find.text(title), findsOneWidget);
        expect(find.text(body), findsOneWidget);
        await tester.tap(find.text('Try again'));
        await pass(tester, 300);
      }
      expect(tries, faults.length);
      expect(find.textContaining('StateError'), findsNothing);
    });

    testWidgets('loading waits a moment before it shows', (tester) async {
      await show(tester, const LoadingState());
      await tester.pump(const Duration(milliseconds: 240));
      expect(find.byType(CapsuleLoader), findsNothing);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byType(CapsuleLoader), findsOneWidget);
    });
  });

  group('skeleton', () {
    testWidgets('shares one ticker and is read out once', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester, const SingleChildScrollView(child: SkeletonList(6)));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(Skeleton), findsNWidgets(24));
      expect(tester.binding.transientCallbackCount, 1);
      expect(find.semantics.byLabel('Loading'), findsOne);
      semantics.dispose();
    });

    testWidgets('makes its own group when it is alone', (tester) async {
      await show(tester, const Center(child: Skeleton(width: 80, height: 20)));
      expect(find.byType(SkeletonGroup), findsOneWidget);
      expect(tester.getSize(find.byType(SkeletonGroup)), const Size(80, 20));
    });

    testWidgets('stands still when less movement is asked for', (tester) async {
      await show(tester, const SingleChildScrollView(child: SkeletonList(3)), still: true);
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('burst', () {
    for (final still in [false, true]) {
      testWidgets('lets touches through and clears up, still: $still', (tester) async {
        var taps = 0;
        await show(
          tester,
          still: still,
          Center(
            child: TextButton(onPressed: () => taps++, child: const Text('Under it')),
          ),
        );
        final before = tester.widgetList(find.byType(CustomPaint)).length;
        PillBurst.play(page);
        await tester.pump();
        await pass(tester, 200);
        expect(tester.widgetList(find.byType(CustomPaint)).length, before + 1);
        await tester.tap(find.text('Under it'));
        expect(taps, 1);
        await pass(tester, 1800);
        expect(tester.widgetList(find.byType(CustomPaint)).length, before);
        expect(tester.hasRunningAnimations, isFalse);
      });
    }
  });

  group('countdown', () {
    testWidgets('writes the time left', (tester) async {
      for (final (left, words) in [
        (const Duration(seconds: 161), '2:41'),
        (const Duration(seconds: 9), '0:09'),
        (const Duration(milliseconds: 1), '0:01'),
        (Duration.zero, '0:00'),
        (const Duration(seconds: -5), '0:00'),
        (const Duration(hours: 1, minutes: 2, seconds: 41), '1:02:41'),
      ]) {
        await show(tester, Countdown(clock: () => five, endsAt: five.add(left)));
        final numbers = tester.widgetList<RollingNumber>(find.byType(RollingNumber));
        expect([for (final n in numbers) '${n.value}'.padLeft(n.minDigits, '0')].join(':'), words);
      }
    });

    /// A clock that goes along with the time in the test.
    DateTime Function() clockOf(WidgetTester tester) {
      final watch = tester.binding.clock.stopwatch()..start();
      return () => five.add(watch.elapsed);
    }

    testWidgets('counts every second and then says so once', (tester) async {
      final semantics = tester.ensureSemantics();
      final clock = clockOf(tester);
      var done = 0;
      Widget count(int seconds) => Countdown(
        clock: clock,
        endsAt: five.add(Duration(seconds: seconds)),
        onDone: () => done++,
      );
      await show(tester, count(62));
      expect(find.bySemanticsLabel('1 minute 2 seconds left'), findsOneWidget);
      await pass(tester, 3100);
      expect(find.bySemanticsLabel('59 seconds left'), findsOneWidget);
      expect(done, 0);
      await tester.pump(const Duration(seconds: 60));
      await tester.pump();
      expect(find.bySemanticsLabel('0 seconds left'), findsOneWidget);
      expect(done, 1);
      await pass(tester, 3000);
      expect(done, 1);

      // Another wait starts it again.
      await show(tester, count(70));
      await pass(tester, 5000);
      expect(done, 2);
      semantics.dispose();
    });

    testWidgets('says so at once when the time was up already', (tester) async {
      var done = 0;
      final late = five.subtract(const Duration(seconds: 1));
      await show(
        tester,
        CountdownRing(
          clock: () => five,
          endsAt: late,
          total: const Duration(seconds: 30),
          onDone: () => done++,
          child: Countdown(clock: () => five, endsAt: late, onDone: () => done++),
        ),
      );
      await tester.pump();
      expect(done, 2);
      expect(tester.hasRunningAnimations, isFalse);
    });

    for (final (name, still, covered) in [
      ('in sight', false, false),
      ('with less movement', true, false),
      ('under another page', false, true),
    ]) {
      testWidgets('the ring ends on time $name', (tester) async {
        final clock = clockOf(tester);
        var done = 0;
        await show(
          tester,
          still: still,
          TickerMode(
            enabled: !covered,
            child: CountdownRing(
              clock: clock,
              endsAt: five.add(const Duration(seconds: 3)),
              total: const Duration(seconds: 30),
              onDone: () => done++,
              child: const Text('x'),
            ),
          ),
        );
        await pass(tester, 2900);
        expect(done, 0);
        await pass(tester, 1200);
        expect(done, 1);
        await pass(tester, 2000);
        expect(done, 1);
        expect(tester.hasRunningAnimations, isFalse);
      });
    }

    testWidgets('large text stays inside the ring', (tester) async {
      await show(
        tester,
        text: 2,
        Center(
          child: CountdownRing(
            clock: () => five,
            endsAt: five.add(const Duration(minutes: 12)),
            total: const Duration(minutes: 15),
            child: Countdown(clock: () => five, endsAt: five.add(const Duration(minutes: 12))),
          ),
        ),
      );
      final ring = tester.getRect(find.byType(CountdownRing));
      final words = tester.getRect(find.byType(Countdown));
      expect(ring.size, const Size.square(96));
      expect(words.width, lessThan(96 * 0.7));
    });
  });

  group('timeline', () {
    /// What a screen reader hears, from top to bottom.
    List<String> heard() => [
      for (final node in find.semantics.byPredicate((n) => n.label.isNotEmpty).evaluate())
        node.label.replaceAll('\u00A0', ' '),
    ];

    Future<List<String>> tell(
      WidgetTester tester,
      Order order, {
      String? me,
      DateTime? now,
      Map<String, String> names = const {},
    }) async {
      final semantics = tester.ensureSemantics();
      await show(
        tester,
        SingleChildScrollView(
          child: OrderTimeline(
            order: order,
            me: me,
            now: now ?? five,
            nameOf: names.isEmpty ? null : (id) => names[id],
          ),
        ),
      );
      await pass(tester, 1500);
      final words = heard();
      semantics.dispose();
      return words;
    }

    testWidgets('tells what happened, what is going on and what is to come', (tester) async {
      final order = orderOf(
        toTheDoor.take(4).toList(),
        notes: {OrderStatus.packed: 'One strip from a fresh batch.'},
      );
      // Who it was says nothing to the customer.
      expect(await tell(tester, order, me: 'asha'), [
        'Order placed, 5 pm',
        'Accepted, 5:10 pm',
        'Packed, 5:20 pm, One strip from a fresh batch.',
        'On the way, now, 5:30 pm',
        'At your door, still to come',
        'Delivered, still to come, by 5:55 pm',
      ]);
      // The rider reads the same story from the other side.
      expect(await tell(tester, order, me: 'imran'), [
        'Order placed, 5 pm, Asha Menon',
        'Accepted, 5:10 pm, The pharmacy',
        'Packed, 5:20 pm, The pharmacy, One strip from a fresh batch.',
        'On the way, now, 5:30 pm, You',
        'At the door, still to come',
        'Delivered, still to come, by 5:55 pm',
      ]);
    });

    testWidgets('can say who in the shop it was', (tester) async {
      final order = orderOf(toTheDoor.take(3).toList());
      final words = await tell(tester, order, me: 'boss', names: {'ravi': 'Ravi Kumar'});
      expect(words[0], 'Order placed, 5 pm, Asha Menon');
      expect(words[1], 'Accepted, 5:10 pm, Ravi Kumar');
      expect(
        (await tell(tester, order, me: 'boss', names: {'x': 'X'}))[1],
        endsWith('The pharmacy'),
      );
    });

    testWidgets('drops a promise that has passed', (tester) async {
      final late = five.add(const Duration(hours: 2));
      final words = await tell(tester, orderOf(toTheDoor.take(4).toList()), now: late);
      expect(words.last, 'Delivered, still to come');
    });

    testWidgets('names the day when it was not today', (tester) async {
      final tomorrow = five.add(const Duration(days: 1));
      final words = await tell(tester, orderOf(toTheDoor), now: tomorrow);
      expect(words.first, 'Order placed, Yesterday, 5 pm, Asha Menon');
      expect(words.last, 'Delivered, 5:50 pm, Imran Sheikh');
    });

    testWidgets('gives the window of a booked delivery', (tester) async {
      final booked = orderOf(
        [OrderStatus.placed],
        slot: DeliverySlot(
          kind: SlotKind.scheduled,
          start: five.add(const Duration(days: 1, hours: 1)),
          end: five.add(const Duration(days: 1, hours: 3)),
        ),
      );
      final words = await tell(tester, booked);
      expect(words.last, 'Delivered, still to come, Tomorrow, 6 pm to 8 pm');
    });

    testWidgets('ends with why and where the money went', (tester) async {
      final words = await tell(
        tester,
        orderOf(
          [OrderStatus.placed, OrderStatus.accepted, OrderStatus.cancelled],
          notes: {OrderStatus.cancelled: 'Ordered by mistake'},
          refunded: const Money(41250),
        ),
        me: 'asha',
      );
      expect(words, hasLength(3));
      expect(words.last, startsWith('Cancelled, 5:20 pm, Ordered by mistake'));
      expect(words.last, endsWith('412.50 refunded to wallet'));
    });

    testWidgets('has one line for a sale at the counter, and another if it is undone', (
      tester,
    ) async {
      final sold = orderOf([OrderStatus.delivered], channel: OrderChannel.counter);
      expect(await tell(tester, sold, me: 'ravi'), [startsWith('Sold at the counter, 5 pm')]);
      expect(await tell(tester, sold, me: 'asha'), [startsWith('Bought in store, 5 pm')]);
      final undone = orderOf(
        [OrderStatus.delivered, OrderStatus.cancelled],
        channel: OrderChannel.counter,
        refunded: const Money(41250),
      );
      expect(await tell(tester, undone, me: 'ravi'), [
        startsWith('Sold at the counter'),
        allOf(startsWith('Sale undone'), endsWith('412.50 refunded by UPI')),
      ]);
    });

    test('says how the money went back', () {
      String words(List<RefundWay> ways) =>
          orderOf([OrderStatus.delivered], refunded: Money(4000 * ways.length))
              .copyWith(
                refunds: [
                  for (final how in ways) Refund(at: five, amount: const Money(4000), how: how),
                ],
              )
              .moneyBack;
      expect(words([]), isEmpty);
      expect(words([RefundWay.wallet]), '₹40 refunded to wallet');
      expect(words([RefundWay.cash]), '₹40 refunded in cash');
      expect(words([RefundWay.upi, RefundWay.upi]), '₹80 refunded by UPI');
      // More than one way is for the list of all refunds to tell.
      expect(words([RefundWay.cash, RefundWay.wallet]), '₹80 refunded');
    });

    for (final still in [false, true]) {
      testWidgets('moves on to every step while someone watches, still: $still', (tester) async {
        final order = ValueNotifier(orderOf([OrderStatus.placed]));
        addTearDown(order.dispose);
        final semantics = tester.ensureSemantics();
        await show(
          tester,
          still: still,
          SingleChildScrollView(
            child: ValueListenableBuilder(
              valueListenable: order,
              builder: (_, order, _) => OrderTimeline(order: order, me: 'asha', now: five),
            ),
          ),
        );
        await pass(tester, 1200);
        for (var i = 2; i <= toTheDoor.length; i++) {
          order.value = orderOf(toTheDoor.take(i).toList());
          await pass(tester, 1200);
          final words = heard();
          expect(words, hasLength(toTheDoor.length));
          expect(words[i - 1], startsWith(toTheDoor[i - 1].label));
          expect(words[i - 1], isNot(contains('still to come')));
        }
        order.value = orderOf([OrderStatus.placed, OrderStatus.cancelled], id: 'o2');
        await pass(tester, 1200);
        expect(heard(), ['Order placed, 5 pm', 'Cancelled, 5:10 pm']);
        semantics.dispose();
      });
    }

    testWidgets('rests once the story is over', (tester) async {
      await show(
        tester,
        SingleChildScrollView(
          child: OrderTimeline(order: orderOf(toTheDoor), now: five),
        ),
      );
      await pass(tester, 2500);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('track', () {
    testWidgets('says how far it is', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> at(OrderStatus status, [double ride = 0]) async {
        await show(tester, OrderTrack(status: status, ride: ride));
        await pass(tester, 300);
      }

      await at(OrderStatus.packed);
      expect(find.bySemanticsLabel('Packed'), findsOneWidget);
      await at(OrderStatus.pickedUp, 0.4);
      expect(find.bySemanticsLabel('On the way, 40 percent there'), findsOneWidget);
      // A phone that has lost its way must not push the scooter off the road.
      await at(OrderStatus.pickedUp, 3);
      expect(find.bySemanticsLabel('On the way, 100 percent there'), findsOneWidget);
      await at(OrderStatus.delivered, 1);
      expect(find.bySemanticsLabel('Delivered'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('moves only while the scooter does', (tester) async {
      for (final status in OrderStatus.values) {
        await tester.pumpWidget(const SizedBox());
        await show(tester, OrderTrack(status: status, ride: 0.5));
        await pass(tester, 2500);
        expect(tester.hasRunningAnimations, status == OrderStatus.pickedUp, reason: status.label);
      }
    });

    testWidgets('is where it was when the page before showed it already', (tester) async {
      double scooter() => tester.getCenter(find.byType(ScooterMark).first).dx;
      Widget track(double ride, {bool startsHere = false}) =>
          OrderTrack(status: OrderStatus.pickedUp, ride: ride, startsHere: startsHere);
      final scenes = <double>[];
      for (final startsHere in [true, false]) {
        await show(tester, track(0.6, startsHere: startsHere));
        scenes.add(scooter());
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        scenes.add(scooter());
        await tester.pumpWidget(const SizedBox());
      }
      final [here, stays, shop, arrives] = scenes;
      expect(here, closeTo(stays, 0.5));
      expect(shop, lessThan(here - 40));
      expect(arrives, closeTo(here, 1));

      await show(tester, track(0.2, startsHere: true));
      final before = scooter();
      await show(tester, track(0.8, startsHere: true));
      expect(scooter(), closeTo(before, 0.5));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(scooter(), greaterThan(before + 20), reason: 'news still moves it');
    });

    for (final still in [false, true]) {
      testWidgets('goes along from its card to the page, still: $still', (tester) async {
        Widget track(Alignment at, {bool compact = false}) => Align(
          alignment: at,
          child: OrderTrack(
            status: OrderStatus.pickedUp,
            ride: 0.5,
            compact: compact,
            startsHere: true,
            heroTag: 'o1',
          ),
        );
        // Once in each of the three colours of one track.
        final scooters = find.byType(ScooterMark);
        Rect scooter() => tester.getRect(scooters.first);
        await show(tester, track(Alignment.topCenter, compact: true), still: still);
        await pass(tester);
        final small = scooter();

        final way = MaterialPageRoute<void>(builder: (_) => track(Alignment.bottomCenter));
        Navigator.push(page, way).ignore();
        await pass(tester, 160);
        final going = scooter();
        expect(scooters, still ? findsAtLeast(3) : findsNWidgets(3), reason: 'one track');
        await pass(tester);
        final large = scooter();
        expect(scooters, findsNWidgets(3));
        expect(large.height, greaterThan(small.height + 8));
        if (still) return;
        expect(going.height, inExclusiveRange(small.height, large.height));
        expect(going.top, inExclusiveRange(small.top, large.top));
        // The way back is the same.
        Navigator.pop(page);
        await pass(tester, 120);
        expect(scooters, findsNWidgets(3));
        expect(scooter().top, inExclusiveRange(small.top, large.top));
        await pass(tester);
        expect(scooter(), rectMoreOrLessEquals(small, epsilon: 0.5));
      });
    }

    testWidgets('fits any width in both sizes', (tester) async {
      for (final width in [120.0, 280.0, 700.0]) {
        await show(
          tester,
          size: const Size(800, 600),
          Center(
            child: SizedBox(
              width: width,
              child: const Column(
                children: [
                  OrderTrack(status: OrderStatus.pickedUp, ride: 0.5),
                  OrderTrack(status: OrderStatus.pickedUp, ride: 0.5, compact: true),
                ],
              ),
            ),
          ),
        );
        await pass(tester, 300);
        final [large, small] = tester.widgetList(find.byType(OrderTrack)).toList();
        expect(tester.getSize(find.byWidget(large)), Size(width, 56));
        expect(tester.getSize(find.byWidget(small)), Size(width, 36));
      }
    });
  });

  group('avatar', () {
    testWidgets('shows the first letters of the first and last name', (tester) async {
      const names = {
        'Asha Menon': 'AM',
        '  meera ': 'M',
        'Joseph van der Berg': 'JB',
        'élodie duran': 'ÉD',
        '': '?',
      };
      for (final MapEntry(key: name, value: letters) in names.entries) {
        await show(tester, Avatar(name: name, tint: 9));
        expect(find.text(letters), findsOneWidget, reason: name);
      }
    });

    testWidgets('says who it is and whether they are on duty', (tester) async {
      final semantics = tester.ensureSemantics();
      for (final (online, label) in [
        (null, 'Asha Menon'),
        (true, 'Asha Menon, online'),
        (false, 'Asha Menon, offline'),
      ]) {
        await show(tester, Avatar(name: 'Asha Menon', online: online));
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      await show(tester, Column(children: [for (final role in Role.values) RoleIcon(role)]));
      for (final role in Role.values) {
        expect(find.bySemanticsLabel(role.label), findsOneWidget);
      }
      semantics.dispose();
    });

    testWidgets('counts the people that do not fit', (tester) async {
      final semantics = tester.ensureSemantics();
      final people = [
        for (final (i, name) in ['Asha', 'Ravi', 'Meera', 'Omar', 'Divya'].indexed)
          (name: name, tint: i),
      ];
      await show(tester, AvatarStack(people: people));
      expect(find.text('+2'), findsOneWidget);
      expect(find.bySemanticsLabel('Asha, Ravi, Meera, 2 more'), findsOneWidget);
      await show(tester, AvatarStack(people: people.take(4).toList()));
      expect(find.textContaining('+'), findsNothing);
      await show(tester, const AvatarStack(people: []));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  });

  group('fly to the basket', () {
    final flying = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is CapsulePainter);
    Future<void> send() =>
        FlyToCart.send(page, a: const Color(0xFFE2574C), b: const Color(0xFFFFFFFF));

    /// A basket of its own size, so a gulp can be told from it.
    Widget basket(String name) =>
        CartTarget(child: SizedBox(key: ValueKey(name), width: 48, height: 48));
    double width(WidgetTester tester, String name) =>
        tester.getRect(find.byKey(ValueKey(name))).width;

    /// The widest each basket gets in the next [ms].
    Future<Map<String, double>> gulps(WidgetTester tester, List<String> names, int ms) async {
      final widest = {for (final name in names) name: 0.0};
      for (var t = 0; t < ms; t += 16) {
        await tester.pump(const Duration(milliseconds: 16));
        for (final name in names) {
          widest.update(name, (w) => w > width(tester, name) ? w : width(tester, name));
        }
      }
      return widest;
    }

    testWidgets('does nothing without a basket', (tester) async {
      await show(tester, const SizedBox.expand());
      final landed = Answer(send());
      await tester.pump();
      await tester.pump();
      expect(flying, findsNothing);
      expect(landed.given, isTrue);
    });

    testWidgets('does nothing when less movement is asked for', (tester) async {
      await show(tester, Align(alignment: Alignment.topRight, child: basket('one')), still: true);
      final landed = Answer(send());
      await tester.pump();
      expect(flying, findsNothing);
      expect(landed.given, isTrue);
    });

    testWidgets('lands in the nearest one, which gulps', (tester) async {
      await show(
        tester,
        Stack(
          children: [
            const SizedBox.expand(),
            Positioned(right: 20, top: 700, child: basket('near')),
            Positioned(left: 20, top: 40, child: basket('far')),
          ],
        ),
      );
      final landed = Answer(send());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(flying, findsOneWidget);
      expect(landed.given, isFalse);
      final widest = await gulps(tester, ['near', 'far'], 1400);
      expect(landed.given, isTrue);
      expect(flying, findsNothing);
      expect(widest['near'], greaterThan(51));
      expect(widest['far'], 48);
      // And it is itself again.
      expect(width(tester, 'near'), moreOrLessEquals(48, epsilon: 0.01));
    });

    testWidgets('carries as many as are sent', (tester) async {
      await show(tester, Align(alignment: Alignment.bottomCenter, child: basket('one')));
      final landed = <Answer<void>>[];
      for (var i = 0; i < 3; i++) {
        landed.add(Answer(send()));
        await pass(tester, 96);
      }
      expect(flying, findsNWidgets(3));
      await pass(tester, 1500);
      expect(flying, findsNothing);
      expect(landed.every((l) => l.given), isTrue);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('waits for a basket that this very item brings up', (tester) async {
      final full = ValueNotifier(false);
      addTearDown(full.dispose);
      await show(
        tester,
        Align(
          alignment: Alignment.bottomCenter,
          child: ValueListenableBuilder(
            valueListenable: full,
            builder: (_, full, _) => full ? basket('new') : const SizedBox(),
          ),
        ),
      );
      full.value = true;
      final landed = Answer(send());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(flying, findsOneWidget);
      await pass(tester, 1200);
      expect(landed.given, isTrue);
    });

    testWidgets('ignores a basket on a page that is covered', (tester) async {
      await show(tester, Center(child: basket('below')));
      unawaited(
        Navigator.push(
          page,
          PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => Scaffold(
              body: Builder(
                builder: (context) {
                  page = context;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );
      await pass(tester, 100);
      final landed = Answer(send());
      await pass(tester, 100);
      expect(flying, findsNothing);
      expect(landed.given, isTrue);
    });

    testWidgets('gulps while the basket itself is growing', (tester) async {
      final wide = ValueNotifier(false);
      addTearDown(wide.dispose);
      await show(
        tester,
        Align(
          alignment: Alignment.bottomCenter,
          child: CartTarget(
            child: ValueListenableBuilder(
              valueListenable: wide,
              builder: (_, wide, _) => AnimatedSize(
                duration: const Duration(seconds: 2),
                child: SizedBox(width: wide ? 200 : 60, height: 48),
              ),
            ),
          ),
        ),
      );
      final landed = Answer(send());
      wide.value = true;
      await pass(tester, 1200);
      expect(landed.given, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('swells a wide bar no more than a button', (tester) async {
      await show(
        tester,
        const Align(
          alignment: Alignment.bottomCenter,
          child: CartTarget(child: SizedBox(key: ValueKey('bar'), width: 358, height: 56)),
        ),
      );
      unawaited(send());
      final widest = await gulps(tester, ['bar'], 1400);
      expect(widest['bar'], inInclusiveRange(360, 372));
    });
  });
}
