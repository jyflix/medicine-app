import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/promo_art.dart';
import 'package:pharmacy/core/art/receipt.dart';
import 'package:pharmacy/core/art/role_emblem.dart';
import 'package:pharmacy/core/art/shop_front.dart';
import 'package:pharmacy/core/art/spot_art.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show AppFault, Promo, Role;
// ignore: implementation_imports, the banners the app starts with are not public.
import 'package:pharmacy_core/src/seed/catalogue.dart' show demoPromos;

import '../support/shots.dart';

Widget host(
  Widget child, {
  bool still = false,
  Role role = Role.shopkeeper,
  Brightness mode = Brightness.light,
}) => MaterialApp(
  theme: buildTheme(role, mode),
  themeAnimationDuration: Duration.zero,
  builder: (context, page) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: page!,
  ),
  home: Scaffold(body: child),
);

/// Every buzz of the phone from now on.
List<String> feel(WidgetTester tester) {
  final felt = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add('${call.arguments}'.split('.').last);
      return null;
    });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return felt;
}

const _tap = 'lightImpact',
    _tick = 'selectionClick',
    _snap = 'mediumImpact',
    _error = 'errorNotification';

/// What is inside the boundary with the key 'art', dot by dot.
Future<List<int>> pixels(WidgetTester tester) async {
  final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('art')));
  final data = await tester.runAsync(() async {
    final image = await box.toImage();
    return image.toByteData(format: ui.ImageByteFormat.rawRgba);
  });
  return data!.buffer.asUint8List();
}

double contrast(Color a, Color b) {
  final (p, q) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(p, q) + 0.05) / (math.min(p, q) + 0.05);
}

/// A shop whose switch stores what it is told, like a screen would.
class Shop extends StatefulWidget {
  const Shop({super.key, this.open = false, this.store});

  final bool open;

  /// Runs before the new state is kept. Throw to refuse.
  final Future<void> Function(bool open)? store;

  @override
  State<Shop> createState() => ShopState();
}

class ShopState extends State<Shop> {
  late bool open = widget.open;
  final asked = <bool>[];

  void change(bool to) => setState(() => open = to);

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      ShopShutter(
        open: open,
        name: 'Asha Medicals',
        onChanged: (to) async {
          asked.add(to);
          await widget.store?.call(to);
          change(to);
        },
      ),
      const SizedBox(height: 1200),
    ],
  );
}

void main() {
  group('ShopFront', () {
    testWidgets('says its name and whether it is open', (tester) async {
      for (final (open, word) in [(0.0, 'closed'), (0.3, 'closed'), (1.0, 'open')]) {
        await tester.pumpWidget(
          host(
            Center(
              child: ShopFront(open: open, name: 'Asha Medicals'),
            ),
          ),
        );
        expect(find.bySemanticsLabel('Asha Medicals, $word'), findsOneWidget);
      }
      await tester.pumpAndSettle();
    });

    testWidgets('is a button when it can be tapped', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          Center(
            child: ShopFront(open: 1, name: 'Asha Medicals', onTap: () => taps++),
          ),
        ),
      );
      await tester.tap(find.byType(ShopFront));
      expect(taps, 1);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Asha Medicals, open')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('fits every width, with any name', (tester) async {
      for (final width in [120.0, 200.0, 350.0, 700.0]) {
        for (final name in ['', 'A', 'Sri Venkateshwara Medicals and General Stores']) {
          await tester.pumpWidget(
            host(
              Center(
                child: SizedBox(
                  width: width,
                  child: ShopFront(open: 0.5, name: name),
                ),
              ),
            ),
          );
          final shop = tester.getSize(find.byType(ShopFront));
          expect(shop.width, width);
          expect(shop.height, lessThanOrEqualTo(240));
        }
      }
    });

    testWidgets('ends up the same however it got there', (tester) async {
      Widget shop(double open, {Key? key, bool still = false}) => host(
        still: still,
        Center(
          child: RepaintBoundary(
            key: const ValueKey('art'),
            child: ShopFront(key: key, open: open, name: 'Asha Medicals'),
          ),
        ),
      );
      for (final (from, to) in [(0.0, 1.0), (1.0, 0.0)]) {
        await tester.pumpWidget(shop(to, key: UniqueKey()));
        final wanted = await pixels(tester);

        await tester.pumpWidget(shop(from));
        await tester.pumpWidget(shop(to));
        await tester.pump(const Duration(milliseconds: 100));
        expect(await pixels(tester), isNot(wanted));
        await tester.pumpAndSettle();
        expect(await pixels(tester), wanted, reason: 'rolled to $to');

        await tester.pumpWidget(shop(from, key: UniqueKey(), still: true));
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(shop(from, still: true));
        await tester.pumpWidget(shop(to, still: true));
        await tester.pump();
        expect(tester.hasRunningAnimations, isFalse);
        expect(await pixels(tester), wanted, reason: 'jumped to $to');
      }
    });
  });

  group('ShopShutter', () {
    ShopState shop(WidgetTester tester) => tester.state(find.byType(Shop));
    Finder shutter() => find.byType(ShopShutter);
    SemanticsNode node(WidgetTester tester) =>
        tester.getSemantics(find.bySemanticsLabel('Asha Medicals, open for orders'));

    testWidgets('a tap on the handle opens and closes it', (tester) async {
      final felt = feel(tester);
      await tester.pumpWidget(host(const Shop()));
      await tester.tapAt(tester.getCenter(shutter()) + const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(shop(tester).asked, [true]);
      expect(felt, [_tap, _snap]);

      felt.clear();
      await tester.tapAt(
        tester.getTopLeft(shutter()) + Offset(tester.getSize(shutter()).width / 2, 96),
      );
      // One thud, when it first hits the ground and not at the bounces after it.
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(felt, [_tap, _snap]);
      await tester.pumpAndSettle();
      expect(felt, [_tap, _snap]);
      expect(shop(tester).asked, [true, false]);
    });

    testWidgets('pulling it past the middle opens it, with a tick for every slat', (tester) async {
      final felt = feel(tester);
      await tester.pumpWidget(host(const Shop()));
      await tester.timedDragFrom(
        tester.getCenter(shutter()) + const Offset(0, 80),
        const Offset(0, -100),
        const Duration(seconds: 1),
      );
      expect(felt.where((f) => f == _tick).length, inInclusiveRange(5, 12));
      await tester.pumpAndSettle();
      expect(shop(tester).asked, [true]);
      expect(shop(tester).open, isTrue);
    });

    testWidgets('pulling it a little lets it fall shut again', (tester) async {
      await tester.pumpWidget(host(const Shop()));
      await tester.timedDragFrom(
        tester.getCenter(shutter()) + const Offset(0, 80),
        const Offset(0, -45),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(shop(tester).asked, isEmpty);
    });

    testWidgets('a quick flick is enough', (tester) async {
      await tester.pumpWidget(host(const Shop()));
      await tester.flingFrom(
        tester.getCenter(shutter()) + const Offset(0, 80),
        const Offset(0, -60),
        900,
      );
      await tester.pumpAndSettle();
      expect(shop(tester).asked, [true]);
    });

    testWidgets('an open shop scrolls with the page, except by its handle', (tester) async {
      await tester.pumpWidget(host(const Shop(open: true)));
      final top = tester.getTopLeft(shutter());
      await tester.dragFrom(top + const Offset(80, 200), const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(shop(tester).asked, isEmpty);
      expect(tester.getTopLeft(shutter()).dy, lessThan(top.dy - 20));

      await tester.dragFrom(
        tester.getTopLeft(shutter()) + Offset(tester.getSize(shutter()).width / 2, 96),
        const Offset(0, 130),
      );
      await tester.pumpAndSettle();
      expect(shop(tester).asked, [false]);
    });

    testWidgets('goes back and says why when it is refused', (tester) async {
      final felt = feel(tester);
      var refuse = true;
      await tester.pumpWidget(
        host(
          Shop(
            store: (_) async {
              await Future<void>.delayed(const Duration(milliseconds: 300));
              if (refuse) throw const AppFault('offline', 'You are offline.');
            },
          ),
        ),
      );
      await tester.tapAt(tester.getCenter(shutter()) + const Offset(0, 80));
      await tester.pump();
      expect(node(tester), isSemantics(isEnabled: false, isToggled: false));
      // Impatient taps while it is waiting do nothing.
      await tester.tapAt(tester.getCenter(shutter()) + const Offset(0, 80));
      await tester.pump(const Duration(milliseconds: 310));
      expect(shop(tester).asked, [true]);
      expect(felt, contains(_error));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('You are offline.'), findsOneWidget);
      expect(node(tester), isSemantics(isEnabled: true, isToggled: false));

      refuse = false;
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tapAt(tester.getCenter(shutter()) + const Offset(0, 80));
      await tester.pump(const Duration(milliseconds: 310));
      expect(shop(tester).asked, [true, true]);
      expect(shop(tester).open, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('is a switch to a screen reader and a keyboard', (tester) async {
      await tester.pumpWidget(host(const Shop()));
      expect(
        node(tester),
        isSemantics(hasToggledState: true, isToggled: false, isEnabled: true, hasTapAction: true),
      );
      tester.semantics.tap(find.semantics.byLabel('Asha Medicals, open for orders'));
      await tester.pumpAndSettle();
      expect(node(tester), isSemantics(isToggled: true));

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(shop(tester).asked, [true, false]);
    });

    testWidgets('follows a change made elsewhere without asking again', (tester) async {
      await tester.pumpWidget(host(const Shop()));
      shop(tester).change(true);
      await tester.pumpAndSettle();
      expect(node(tester), isSemantics(isToggled: true));
      expect(shop(tester).asked, isEmpty);
    });

    testWidgets('can leave while it is still waiting', (tester) async {
      final gate = Completer<void>();
      await tester.pumpWidget(host(Shop(store: (_) => gate.future)));
      await tester.tapAt(tester.getCenter(shutter()) + const Offset(0, 80));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(host(const SizedBox()));
      gate.completeError(const AppFault('offline', 'You are offline.'));
      await tester.pump();
      expect(find.text('You are offline.'), findsNothing);
    });

    testWidgets('moves nothing with reduced motion', (tester) async {
      await tester.pumpWidget(host(still: true, const Shop()));
      await tester.tapAt(tester.getCenter(shutter()) + const Offset(0, 80));
      await tester.pump();
      await tester.pump();
      expect(shop(tester).open, isTrue);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('Roles', () {
    testWidgets('every emblem draws at every moment', (tester) async {
      for (final mode in Brightness.values) {
        for (final t in [0.0, 0.1, 0.35, 0.6, 0.85, 1.0]) {
          await tester.pumpWidget(
            host(
              mode: mode,
              Row(children: [for (final role in Role.values) RoleEmblem(role, size: 46, t: t)]),
            ),
          );
          expect(tester.takeException(), isNull);
        }
      }
      expect(tester.getSize(find.byType(RoleEmblem).first), const Size.square(46));
    });

    testWidgets('a capsule is one button with both its lines', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          Center(
            child: RoleCapsule(
              role: Role.rider,
              title: 'Rider',
              subtitle: 'Deliver orders and get paid',
              onTap: () => taps++,
            ),
          ),
        ),
      );
      final label = find.bySemanticsLabel('Rider. Deliver orders and get paid');
      expect(tester.getSemantics(label), isSemantics(isButton: true, hasTapAction: true));
      await tester.tap(find.byType(RoleCapsule));
      expect(taps, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('capsules fit a small phone with very large text', (tester) async {
      usePhone(tester, size: const Size(320, 900), text: 2);
      await tester.pumpWidget(
        host(
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                for (final role in Role.values.take(3))
                  RoleCapsule(
                    role: role,
                    title: 'Delivery partner',
                    subtitle: 'Pick up orders and bring them to the door',
                    onTap: () {},
                  ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('Spot', () {
    testWidgets('every kind moves, and stops when asked to', (tester) async {
      for (final kind in SpotKind.values) {
        await tester.pumpWidget(host(Center(child: Spot(kind, size: 148))));
        await tester.pump(const Duration(milliseconds: 700));
        expect(tester.hasRunningAnimations, isTrue, reason: kind.name);
        expect(tester.getSize(find.byType(Spot)), const Size.square(148));

        await tester.pumpWidget(host(still: true, Center(child: Spot(kind))));
        await tester.pump();
        expect(tester.hasRunningAnimations, isFalse, reason: kind.name);
      }
    });
  });

  group('Promo', () {
    const promo = Promo(
      id: 'p',
      title: 'Never miss a dose',
      body: 'Set a reminder and we will nudge you on time.',
      cta: 'Set a reminder',
      art: 'capsule',
    );

    testWidgets('a card is one button that reads all its words', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          Center(
            child: PromoCard(promo: promo, onTap: () => taps++),
          ),
        ),
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(
            'Never miss a dose. Set a reminder and we will nudge you on time. Set a reminder',
          ),
        ),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tester.tap(find.text('Set a reminder'));
      expect(taps, 1);
    });

    testWidgets('heightFor leaves room for every word', (tester) async {
      for (final (width, text) in [(280.0, 1.0), (350.0, 1.0), (310.0, 1.15), (280.0, 2.0)]) {
        usePhone(tester, size: const Size(700, 1200), text: text);
        for (final promo in demoPromos()) {
          late double room;
          await tester.pumpWidget(
            host(
              Builder(
                builder: (context) {
                  room = PromoCard.heightFor(context, width, [promo]);
                  return Align(
                    child: SizedBox(
                      width: width,
                      child: PromoCard(promo: promo, onTap: () {}),
                    ),
                  );
                },
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          final needs = tester.getSize(find.byType(PromoCard)).height;
          expect(needs, inInclusiveRange(room - 5, room + 0.5), reason: '${promo.title} at $text');
        }
      }
    });

    testWidgets('words stay readable on any colours', (tester) async {
      for (final (a, b) in const [
        (0xFFFF9F43, 0xFFFFFFFF),
        (0xFFFFD45E, 0xFF087F5B),
        (0xFFEEEEEE, 0xFFDDDDDD),
        (0xFF888888, 0xFF999999),
        (0xFF000000, 0xFF111111),
        (0xFF20C997, 0xFFFF6B6B),
      ]) {
        final promo = Promo(id: 'p', title: 'Title', body: 'Body', cta: 'Go', colorA: a, colorB: b);
        await tester.pumpWidget(
          host(
            still: true,
            Center(
              child: RepaintBoundary(
                key: const ValueKey('art'),
                child: SizedBox(
                  width: 350,
                  child: PromoCard(promo: promo, onTap: () {}),
                ),
              ),
            ),
          ),
        );
        final box = tester.renderObject<RenderBox>(find.byKey(const ValueKey('art')));
        final dots = await pixels(tester);
        Color at(Offset spot) {
          final i = (spot.dy.round() * box.size.width.round() + spot.dx.round()) * 4;
          return Color.fromARGB(255, dots[i], dots[i + 1], dots[i + 2]);
        }

        for (final word in ['Title', 'Body', 'Go']) {
          final ink = tester.widget<Text>(find.text(word)).style!.color!;
          // Just left of the word is what it stands on.
          final spot = tester.getRect(find.text(word)).centerLeft.translate(-4, 0);
          final back = at(box.globalToLocal(spot));
          expect(contrast(ink, back), greaterThan(4.5), reason: '$word on $back');
        }
      }
    });

    testWidgets('a picture nobody knows becomes the capsule', (tester) async {
      await tester.pumpWidget(
        host(
          Row(
            children: [
              for (final art in [...PromoArt.keys, 'unicorn'])
                PromoArt(art, size: 60, a: const Color(0xFF087F5B), b: const Color(0xFFFFD76A)),
            ],
          ),
        ),
      );
      expect(PromoArt.keys, containsAll(demoPromos().map((promo) => promo.art)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card at the side holds still', (tester) async {
      for (final shift in [-1.0, 1.0]) {
        await tester.pumpWidget(host(PromoCard(promo: promo, shift: shift, onTap: () {})));
        await tester.pump();
        expect(tester.hasRunningAnimations, isFalse);
      }
    });

    testWidgets('shiftOf follows the pages', (tester) async {
      final pages = PageController(initialPage: 1);
      addTearDown(pages.dispose);
      expect(PromoCard.shiftOf(pages, 1), 0);
      expect(PromoCard.shiftOf(pages, 2), 1);
      await tester.pumpWidget(
        host(PageView(controller: pages, children: const [SizedBox(), SizedBox(), SizedBox()])),
      );
      pages.jumpToPage(2);
      await tester.pump();
      expect(PromoCard.shiftOf(pages, 1), -1);
    });
  });

  group('Receipt', () {
    const bill = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ReceiptLine('Dolvita 650, 2 strips', '₹60.00'),
        ReceiptLine('Delivery', '₹20.00'),
        ReceiptRule(),
        ReceiptLine('Total paid', '₹80.00', strong: true),
      ],
    );

    testWidgets('prints line by line, then says it is done, once', (tester) async {
      final felt = feel(tester);
      var done = 0;
      await tester.pumpWidget(
        host(
          Center(
            child: ReceiptPrinter(
              delay: const Duration(milliseconds: 400),
              onDone: () => done++,
              child: bill,
            ),
          ),
        ),
      );
      final room = tester.getSize(find.byType(ReceiptPrinter));
      await tester.pump(const Duration(milliseconds: 390));
      expect(felt, isEmpty);
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(done, 1);
      expect(felt.where((f) => f == _tick).length, inInclusiveRange(4, 13));
      expect(felt.last, _snap);
      await tester.pumpAndSettle();
      expect(done, 1);
      expect(tester.getSize(find.byType(ReceiptPrinter)), room);
    });

    testWidgets('can be read from the start but not tapped', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          Center(
            child: ReceiptPrinter(
              child: GestureDetector(onTap: () => taps++, child: bill),
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel(RegExp('Total paid')), findsOneWidget);
      await tester.tap(find.text('Total paid'), warnIfMissed: false);
      expect(taps, 0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Total paid'));
      expect(taps, 1);
    });

    testWidgets('is simply there with reduced motion', (tester) async {
      final felt = feel(tester);
      var done = 0;
      Widget printer({required bool still}) => host(
        still: still,
        Center(
          child: RepaintBoundary(
            key: const ValueKey('art'),
            child: ReceiptPrinter(
              key: ValueKey(still),
              delay: const Duration(milliseconds: 100),
              onDone: () => done++,
              child: bill,
            ),
          ),
        ),
      );
      await tester.pumpWidget(printer(still: true));
      await tester.pump();
      expect(done, 1);
      expect(felt, isEmpty);
      expect(tester.hasRunningAnimations, isFalse);
      final finished = await pixels(tester);

      // The printed one ends up looking the same.
      await tester.pumpWidget(printer(still: false));
      await tester.pump(const Duration(milliseconds: 500));
      expect(await pixels(tester), isNot(finished));
      await tester.pumpAndSettle();
      expect(done, 2);
      expect(await pixels(tester), finished);
    });

    testWidgets('can be torn off halfway', (tester) async {
      var done = 0;
      for (final wait in [100, 700]) {
        await tester.pumpWidget(
          host(
            ReceiptPrinter(
              delay: const Duration(milliseconds: 200),
              onDone: () => done++,
              child: bill,
            ),
          ),
        );
        await tester.pump(Duration(milliseconds: wait));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpWidget(host(const SizedBox()));
        await tester.pump(const Duration(seconds: 2));
      }
      expect(done, 0);
    });

    testWidgets('a line reads as one, and fits with very large text', (tester) async {
      usePhone(tester, size: const Size(320, 700), text: 2);
      await tester.pumpWidget(
        host(
          const Padding(
            padding: EdgeInsets.all(20),
            child: ReceiptPaper(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ReceiptLine('Delivery', '₹1,23,456.00', strong: true),
                  ReceiptLine('Deliver to', '14 Lake View Road, second floor'),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('Delivery\n₹1,23,456.00'), findsOneWidget);
    });
  });
}
