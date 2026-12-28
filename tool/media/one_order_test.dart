import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/cart.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/unsent.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../test/support/app_harness.dart';
import 'camera.dart';
import 'film.dart';
import 'phone.dart';

/// What happens to the order, and how many milliseconds after the start.
enum _Cue {
  placed(1700),
  accepted(4300),
  firstIn(5500),
  secondIn(6200),
  taken(6900),
  packed(7100),
  atCounter(8300),
  collected(9900),
  arrived(14500),
  delivered(17500);

  const _Cue(this.at);
  final int at;
}

/// One order on three phones at the same time: the customer's, the shop's and the rider's.
///
/// Each phone is filmed on its own. What its owner does is done with a finger. What the other two
/// do comes from the engine at the same moment, so the three films fit together to the frame.
void main() {
  const fps = int.fromEnvironment('FPS', defaultValue: 25);
  const wide = 300.0; // How many pixels each phone's screen has across.
  final scale = wide / phone.width;
  const customer = 'usr_ananya', shop = 'usr_ravi', rider = 'usr_santhosh';
  const basket = {'paracetamol-650': 1, 'ors-orange': 4};
  const pickupCode = '4821', deliveryCode = '7316';

  Finder button(String label) => find.widgetWithText(CapsuleButton, label);

  /// The order of this story, with the same codes on every phone.
  Order? storyIn(TestApp app) {
    final o = app.all
        .all(Col.orders)
        .where((o) => o.customer.id == customer && o.status.isOpen)
        .firstOrNull;
    if (o == null || o.deliveryCode == deliveryCode) return o;
    final same = Order.fromJson({
      ...o.toJson(),
      'pickupCode': pickupCode,
      'deliveryCode': deliveryCode,
    });
    app.all.put(Col.orders, same);
    return same;
  }

  /// Opens the app as [role] on [path], and has everybody else do their part.
  Future<(TestApp, Camera)> open(WidgetTester tester, Role role, String path, String name) async {
    final app = await startApp(
      tester,
      role: role,
      path: path,
      scale: scale,
      // Nobody else's order is in the way.
      prepare: (db) {
        for (final o in db.all(Col.orders).where((o) => o.status.isOpen || o.comingBack).toList()) {
          db.remove(Col.orders, o.id);
        }
      },
    );
    final film = Camera(tester, name, fps: fps, clock: app.container.read(clockProvider));
    void play(_Cue cue, String who, void Function(String id) work) {
      if (who != app.me.id) film.at(cue.at, () => work(storyIn(app)?.id ?? ''));
    }

    play(_Cue.placed, customer, (_) {
      final now = app.container.read(clockProvider)();
      final draft = OrderDraft(
        items: [for (final e in basket.entries) CartItem(productId: e.key, qty: e.value)],
        addressId: 'adr_home',
        slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
        payMethod: PayMethod.cash,
      );
      app.as(customer, 'placeOrder', draft.toJson());
      storyIn(app);
    });
    play(_Cue.accepted, shop, (id) => app.as(shop, 'acceptOrder', {'id': id}));
    play(_Cue.taken, rider, (id) => app.as(rider, 'takeJob', {'id': id}));
    for (final (cue, product) in [
      (_Cue.firstIn, basket.keys.first),
      (_Cue.secondIn, basket.keys.last),
    ]) {
      play(
        cue,
        shop,
        (id) => app.as(shop, 'setLinePacked', {'id': id, 'productId': product, 'packed': true}),
      );
    }
    play(_Cue.packed, shop, (id) => app.as(shop, 'packOrder', {'id': id}));
    play(_Cue.atCounter, rider, (id) => app.as(rider, 'atCounter'));
    play(_Cue.collected, rider, (id) => app.as(rider, 'pickUp', {'id': id, 'code': pickupCode}));
    // The ride takes a minute. The film shows it in a few seconds.
    const quiet = 750, times = 20;
    final ride = (_Cue.collected.at + quiet, _Cue.arrived.at - quiet);
    film.hurry(ride.$1, ride.$2, times: times);
    for (var ms = ride.$1; ms < ride.$2; ms += 2000 ~/ times) {
      if (app.me.id == rider) continue;
      film.at(ms, () {
        final road = storyIn(app)!.path;
        final spot = pointAlong(road, (ms - ride.$1) / (ride.$2 - ride.$1));
        app.as(rider, 'moveRider', {'at': spot.at.toJson(), 'heading': spot.heading});
      });
    }
    play(_Cue.arrived, rider, (id) => app.as(rider, 'arrive', {'id': id}));
    play(
      _Cue.delivered,
      rider,
      (id) => app.as(rider, 'deliver', {'id': id, 'code': deliveryCode, 'paidBy': 'cash'}),
    );
    return (app, film);
  }

  /// Slides the capsule across so that it arrives at [ms].
  Future<void> swipe(Camera film, WidgetTester tester, Finder what, int ms) async {
    const slide = 600;
    await film.until(ms - slide - Camera.reach);
    final track = tester.getRect(what);
    await film.drag(
      track.centerLeft + const Offset(40, 0),
      Offset(track.width - 80, 0),
      ms: slide,
      then: 0,
    );
  }

  /// Taps so that the finger comes up at [ms].
  Future<void> tap(Camera film, Finder what, int ms) async {
    await film.until(ms - Camera.hold - Camera.reach);
    await film.tap(what, then: 0);
  }

  /// Types [code] so that its last digit is there at [ms].
  Future<void> typeCode(Camera film, WidgetTester tester, String code, int ms) async {
    const beat = 150;
    await film.until(ms - beat * (code.length - 1));
    for (var i = 1; i <= code.length; i++) {
      await tester.enterText(find.byType(EditableText).last, code.substring(0, i));
      if (i < code.length) await film.roll(beat);
    }
  }

  /// What can still be undone only goes out after a few seconds. The others hear of it at once here.
  Future<void> settle(TestApp app) async {
    for (final send in app.container.read(unsentProvider).toList()) {
      await send();
    }
  }

  const end = 20500;

  testWidgets('the customer', (tester) async {
    final (app, film) = await open(tester, Role.customer, Paths.customerHome, 'order-customer');
    app.container.read(cartProvider.notifier).change((Cart c) => c.copyWith(items: basket));
    await app.push(Paths.checkout);
    await film.start();
    await swipe(film, tester, find.byType(SwipeToConfirm).last, _Cue.placed.at);
    await film.until(_Cue.placed.at + 60);
    expect(storyIn(app), isNotNull, reason: 'Ordered later than on the other phones');
    await tap(film, find.text('Follow your order'), 5300);
    await film.until(end);
    await film.stop();
  });

  testWidgets('the shop', (tester) async {
    final (app, film) = await open(tester, Role.shopkeeper, Paths.shopOrders, 'order-shop');
    await film.start();
    await tap(film, button('Accept').first, _Cue.accepted.at);
    await settle(app);
    await film.until(4800);
    app.router.push<void>(Paths.shopOrder(storyIn(app)!.id)).ignore();
    final lines = storyIn(app)!.lines;
    await tap(film, find.textContaining(lines.first.name).last, _Cue.firstIn.at);
    await tap(film, find.textContaining(lines.last.name).last, _Cue.secondIn.at);
    await tap(film, button('Packed').first, _Cue.packed.at);
    await settle(app);
    await film.until(end);
    await film.stop();
  });

  testWidgets('the rider', (tester) async {
    final (app, film) = await open(tester, Role.rider, Paths.riderHome, 'order-rider');
    await film.start();
    await swipe(film, tester, find.byType(SwipeToConfirm).first, _Cue.taken.at);
    await tap(film, find.text('I am at the counter'), _Cue.atCounter.at);
    await typeCode(film, tester, pickupCode, _Cue.collected.at);
    await swipe(film, tester, find.byType(SwipeToConfirm).last, _Cue.arrived.at);
    await tap(film, find.text('I have the cash'), 16300);
    await typeCode(film, tester, deliveryCode, _Cue.delivered.at);
    await film.until(end);
    await film.stop();
  });

  testWidgets('together', (tester) async {
    // The picture is made 10/11 of this size, so that the edges lie on whole pixels there as well.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(3 * 396 + 2 * 11, 847);
    addTearDown(tester.view.reset);
    final films = (await tester.runAsync(
      () => Future.wait([
        for (final part in _Part.values)
          Film.open('order-${part.name}', pixels: Camera.pixels(phone * scale)),
      ]),
    ))!;
    final screens = List<ui.Image?>.filled(films.length, null);
    late StateSetter refresh;
    late final Camera film;
    film = Camera(
      tester,
      'one-order',
      fps: fps,
      before: () async {
        await tester.runAsync(() async {
          for (final (i, film) in films.indexed) {
            if (await film.next() case final next?) {
              screens[i]?.dispose();
              screens[i] = next;
            }
          }
        });
        refresh(() {});
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Role.customer, Brightness.light),
        home: StatefulBuilder(
          builder: (context, setState) {
            refresh = setState;
            return Material(
              type: MaterialType.transparency,
              child: Row(
                spacing: 11,
                children: [
                  for (final part in _Part.values)
                    Expanded(
                      child: _Column(part, screens[part.index], width: wide, now: film.now),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
    await film.start();
    await film.until(end);
    await film.stop();
    for (final film in films) {
      film.close();
    }
    await animate(tester, 'one-order', width: 1100, still: const Duration(seconds: 12));
  });
}

/// Who holds each of the three phones, and what they do and when.
enum _Part {
  customer(Role.customer, 'Customer', [
    (0, 'Orders with a swipe'),
    (3700, 'Order placed'),
    (5300, 'Watches it being packed'),
    (9900, 'Follows the scooter'),
    (14500, 'Gives the code at the door'),
    (17500, 'Has the medicines'),
  ]),
  shop(Role.shopkeeper, 'Shop', [
    (0, 'Open for orders'),
    (1700, 'A new order rings'),
    (4300, 'Accepts and packs it'),
    (7100, 'Ready to collect'),
    (8300, 'Reads out the code'),
    (9900, 'Sees where it is'),
    (17500, 'Delivered'),
  ]),
  rider(Role.rider, 'Rider', [
    (0, 'Online'),
    (4300, 'Gets the offer'),
    (6900, 'Takes the job'),
    (8300, 'Collects it with a code'),
    (9900, 'Rides there'),
    (14500, 'Is at the door'),
    (15800, 'Takes the cash'),
    (16700, 'Enters the code'),
    (17500, 'Earned ₹41'),
  ]);

  const _Part(this.role, this.label, this.says);

  final Role role;
  final String label;

  /// From how many milliseconds on, and what.
  final List<(int, String)> says;
}

/// One of the three phones in front of its wall, with a line about what happens on it.
class _Column extends StatelessWidget {
  const _Column(this.part, this.screen, {required this.width, required this.now});

  final _Part part;
  final ui.Image? screen;
  final double width;
  final int now;

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(part.role, Brightness.light);
    final says = part.says.lastWhere((line) => now >= line.$1).$2;
    return RoleWall(
      part.role,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(part.label, style: numberStyle(30, color: pal.onPrimary)),
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.accent),
            child: AnimatedSize(
              duration: Motion.base,
              curve: Motion.out,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                child: Swap(
                  waits: true,
                  child: Text(
                    says,
                    key: ValueKey(says),
                    style: context.text.titleMedium!.copyWith(fontSize: 18, color: pal.onAccent),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          PhoneBody(width: width, screen: screen),
        ],
      ),
    );
  }
}
