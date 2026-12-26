import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Notice, NoticeKind, Role;

void main() {
  late BuildContext page;

  Future<void> start(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Role.customer, Brightness.light),
      home: Builder(
        builder: (context) {
          page = context;
          return const SizedBox.expand();
        },
      ),
    ),
  );

  /// Lets [time] go by in frames, as on a phone.
  Future<void> wait(WidgetTester tester, Duration time) async {
    for (var gone = Duration.zero; gone < time; gone += const Duration(milliseconds: 50)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('every message stays its own time', (tester) async {
    await start(tester);
    Toast.show(page, 'First');
    await wait(tester, const Duration(seconds: 3));
    Toast.show(page, 'Second');
    await wait(tester, const Duration(milliseconds: 900));
    expect(find.text('First'), findsNothing);
    await wait(tester, const Duration(milliseconds: 1900));
    expect(find.text('Second'), findsOneWidget);
    await wait(tester, const Duration(milliseconds: 1500));
    expect(find.text('Second'), findsNothing);
  });

  testWidgets('with a screen reader there is time to find the button', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final semantics = tester.ensureSemantics();
    await start(tester);
    Toast.show(page, 'Saved');
    await wait(tester, const Duration(seconds: 5));
    expect(find.text('Saved'), findsNothing, reason: 'There is nothing to do about it');
    for (final leaves in ['by itself', 'when it is sent away']) {
      Toast.show(page, 'Removed', action: 'Undo');
      await wait(tester, const Duration(seconds: 25));
      expect(find.text('Undo'), findsOneWidget);
      if (leaves == 'by itself') {
        await wait(tester, const Duration(seconds: 7));
      } else {
        tester.semantics.dismiss(find.semantics.byAction(SemanticsAction.dismiss));
        await wait(tester, const Duration(seconds: 1));
      }
      expect(find.text('Undo'), findsNothing, reason: leaves);
    }
    semantics.dispose();
  });

  testWidgets('a message shown by the button of another one stays', (tester) async {
    await start(tester);
    Toast.show(
      page,
      'Removed',
      action: 'Undo',
      onAction: () => Toast.show(page, 'It is back', tone: Tone.good),
    );
    await wait(tester, const Duration(milliseconds: 600));
    await tester.tap(find.text('Undo'));
    await wait(tester, const Duration(seconds: 2));
    expect(find.text('Removed'), findsNothing);
    expect(find.text('It is back'), findsOneWidget);
    await wait(tester, const Duration(seconds: 3));
    expect(find.text('It is back'), findsNothing);
  });

  testWidgets('the same words again stay up longer instead of dropping in twice', (tester) async {
    await start(tester);
    Toast.show(page, 'Only 3 left');
    await wait(tester, const Duration(seconds: 2));
    final at = tester.getTopLeft(find.text('Only 3 left'));
    Toast.show(page, 'Only 3 left');
    await tester.pump();
    expect(find.text('Only 3 left'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Only 3 left')), at);
    await wait(tester, const Duration(milliseconds: 2500));
    expect(find.text('Only 3 left'), findsOneWidget, reason: 'Counted from the second time');
    await wait(tester, const Duration(seconds: 2));
    expect(find.text('Only 3 left'), findsNothing);
  });

  group('news', () {
    void news(String words, {Object? about}) =>
        Toast.show(page, words, action: 'View', about: about, waits: true);

    testWidgets('waits while something can be undone, and then only the last is told', (
      tester,
    ) async {
      await start(tester);
      Toast.show(page, 'Removed', action: 'Undo', onAction: () {});
      await wait(tester, const Duration(milliseconds: 600));
      news('Your bag is packed');
      await wait(tester, const Duration(milliseconds: 600));
      news('Your bag is on its way');
      await wait(tester, const Duration(milliseconds: 600));
      expect(find.text('Undo'), findsOneWidget);
      expect(find.text('View'), findsNothing);
      await wait(tester, const Duration(milliseconds: 2600));
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Your bag is packed'), findsNothing);
      expect(find.text('Your bag is on its way'), findsOneWidget);

      news('Your rider is at the door');
      await wait(tester, const Duration(milliseconds: 900));
      expect(find.text('Your bag is on its way'), findsNothing, reason: 'Older news can go');
      expect(find.text('Your rider is at the door'), findsOneWidget);
      await wait(tester, const Duration(seconds: 5));
      expect(find.text('View'), findsNothing);
    });

    testWidgets('that was seen while it waited is not told any more', (tester) async {
      await start(tester);
      Toast.show(page, 'Removed', action: 'Undo', onAction: () {});
      await wait(tester, const Duration(milliseconds: 600));
      news('Your bag is packed', about: '/order/1');
      Toast.settled('/order/1');
      expect(find.text('Undo'), findsOneWidget);
      await wait(tester, const Duration(seconds: 4));
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Your bag is packed'), findsNothing);
    });

    testWidgets('is left to the page that tells it, for as long as that is in sight', (
      tester,
    ) async {
      final chat = Notice(
        id: 'ntc_1',
        userId: 'usr_1',
        kind: NoticeKind.chat,
        title: 'Copperpod Pharmacy',
        at: DateTime(2026),
      );
      final offer = chat.copyWith(kind: NoticeKind.offer);
      await start(tester);
      final pages = Navigator.of(page);
      pages
          .push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  TellsNews((n) => n.kind == NoticeKind.chat, child: const Text('Chat')),
            ),
          )
          .ignore();
      await wait(tester, const Duration(milliseconds: 600));
      expect(TellsNews.of(chat), isTrue);
      expect(TellsNews.of(offer), isFalse);
      pages.push(MaterialPageRoute<void>(builder: (_) => const Text('Above'))).ignore();
      await wait(tester, const Duration(milliseconds: 600));
      expect(TellsNews.of(chat), isFalse);
      pages
        ..pop()
        ..pop();
      await wait(tester, const Duration(milliseconds: 600));
      expect(TellsNews.of(chat), isFalse);
    });
  });

  group('a page with a way back', () {
    double top(WidgetTester tester, String words) => tester
        .getTopLeft(find.ancestor(of: find.text(words), matching: find.byType(DecoratedBox)).first)
        .dy;

    /// Opens one over the page that is there.
    Future<void> open(WidgetTester tester, {String title = '', VoidCallback? onTap}) async {
      Navigator.of(page)
          .push(
            MaterialPageRoute<void>(
              builder: (context) => AppPage(
                title: title,
                children: [
                  for (var i = 0; i < 6; i++)
                    SizedBox(
                      height: 60,
                      child: CapsuleButton(label: 'Row $i', onPressed: onTap ?? () {}),
                    ),
                ],
              ),
            ),
          )
          .ignore();
      await wait(tester, const Duration(milliseconds: 700));
    }

    testWidgets('can be left while news is on', (tester) async {
      await start(tester);
      Toast.show(page, 'Meena has a question', action: 'View', waits: true);
      await wait(tester, const Duration(milliseconds: 600));
      final edge = top(tester, 'Meena has a question');
      await open(tester, title: 'Order P-1442');
      expect(top(tester, 'Meena has a question'), greaterThan(edge + 40), reason: 'It makes room');
      Toast.show(page, 'Your bag is packed', action: 'View', waits: true);
      await wait(tester, const Duration(milliseconds: 900));
      final back = tester.getRect(find.byIcon(Icons.arrow_back_rounded));
      expect(top(tester, 'Your bag is packed'), greaterThan(back.bottom));
      await tester.tapAt(back.center);
      await wait(tester, const Duration(milliseconds: 900));
      expect(find.text('Order P-1442'), findsNothing);
      expect(find.text('Your bag is packed'), findsOneWidget);
      expect(top(tester, 'Your bag is packed'), closeTo(edge, 1), reason: 'Nothing is up there');
      await wait(tester, const Duration(seconds: 4));
    });

    testWidgets('is not covered by news in the moment of a tap', (tester) async {
      var viewed = 0, tapped = 0;
      await start(tester);
      await open(tester, onTap: () => tapped++);
      Toast.show(page, 'Packed', action: 'View', onAction: () => viewed++, waits: true);
      await wait(tester, const Duration(milliseconds: 300));
      final at = tester.getCenter(find.text('View'));
      final row = tester.getRect(find.widgetWithText(CapsuleButton, 'Row 0'));
      expect(row.contains(at), isTrue, reason: 'News lies on top of something to tap');
      await tester.tapAt(at);
      expect((viewed, tapped), (0, 1));
      await wait(tester, const Duration(milliseconds: 300));
      await tester.tapAt(at);
      expect((viewed, tapped), (1, 1));
      await wait(tester, const Duration(seconds: 1));
    });

    testWidgets('has its answer to a tap in reach at once', (tester) async {
      var undone = 0;
      await start(tester);
      await open(tester);
      Toast.show(page, 'Removed', action: 'Undo', onAction: () => undone++);
      await wait(tester, const Duration(milliseconds: 300));
      await tester.tap(find.text('Undo'));
      expect(undone, 1);
      await wait(tester, const Duration(seconds: 1));
    });
  });

  testWidgets('whatever else lives at the top knows how far a message reaches', (tester) async {
    await start(tester);
    expect(Toast.room.value, 0);
    Toast.show(page, 'First');
    await wait(tester, const Duration(milliseconds: 600));
    final one = Toast.room.value;
    expect(one, greaterThan(40));
    Toast.show(page, 'A second one with so many words that they need another line on this phone');
    await wait(tester, const Duration(milliseconds: 600));
    expect(Toast.room.value, greaterThan(one));
    await wait(tester, const Duration(seconds: 4));
    expect(Toast.room.value, 0);
  });

  testWidgets('a message leaves once the person sees for themselves', (tester) async {
    await start(tester);
    Toast.show(page, 'Your bag is packed', about: '/order/1');
    await wait(tester, const Duration(milliseconds: 600));
    Toast.settled('/order/2');
    await wait(tester, const Duration(milliseconds: 600));
    expect(find.text('Your bag is packed'), findsOneWidget);
    Toast.settled('/order/1');
    await wait(tester, const Duration(milliseconds: 600));
    expect(find.text('Your bag is packed'), findsNothing);
  });

  for (final look in Brightness.values) {
    testWidgets('long words and a button fit on a small phone, ${look.name}', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Role.support, look),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Builder(
            builder: (context) {
              page = context;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      final words = List.filled(20, 'The rider was here and nobody opened').join(' ');
      Toast.show(page, words, icon: Icons.chat_bubble_rounded, action: 'View', onAction: () {});
      await wait(tester, const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.text(words)).height, lessThan(200));
      final button = tester.getSize(
        find.ancestor(of: find.text('View'), matching: find.byType(Pressable)),
      );
      expect(button.height, greaterThanOrEqualTo(48));
      expect(button.width, greaterThanOrEqualTo(48));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      Toast.hide();
      await wait(tester, const Duration(seconds: 1));
    });
  }

  testWidgets('two in the same moment leave only the last one', (tester) async {
    await start(tester);
    Toast.show(page, 'One');
    Toast.show(page, 'Two');
    await wait(tester, const Duration(milliseconds: 600));
    expect(find.text('One'), findsNothing);
    expect(find.text('Two'), findsOneWidget);
    Toast.hide();
    await wait(tester, const Duration(seconds: 1));
    expect(find.text('Two'), findsNothing);
  });
}
