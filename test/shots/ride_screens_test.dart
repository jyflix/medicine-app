import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/ride/ride_tracker.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

const _looks = [
  ('light', Size(390, 844), 1.0, false),
  ('dark', Size(390, 844), 1.0, true),
  ('small', Size(320, 640), 1.0, false),
  ('large', Size(320, 640), 2.0, false),
  ('wide', Size(1024, 768), 1.0, false),
];

/// An Android phone that was told no twice. It asks no more.
final class _AsksNoMore extends GeolocatorPlatform {
  @override
  Future<LocationPermission> requestPermission() async => LocationPermission.deniedForever;
}

/// Pictures of every page of a rider, for looking at them.
void main() {
  setUpAll(loadFonts);

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('home, $look', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderHome, dark: dark);
      await app.settle(1500);
      await shot(tester, 'ride_home_offers_$look');
      for (final o in app.all.all(Col.orders).where((o) => o.isOpenJob).toList()) {
        app.as('usr_faizan', 'takeJob', {'id': o.id});
      }
      await app.settle(1500);
      await shot(tester, 'ride_home_waiting_$look');
      app.as(app.me.id, 'setOnline', {'online': false});
      await app.settle(3000);
      await shot(tester, 'ride_home_off_$look');
    });

    testWidgets('a whole delivery, $look', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderHome, dark: dark);
      await _deliver(app, look);
    });

    testWidgets('money and account, $look', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderEarnings, dark: dark);
      await app.settle(1500);
      await _pages(app, look);
    });
  }

  for (final (look, size, text, dark) in _looks) {
    testWidgets('before the phone asks where it is, $look', (tester) async {
      final app = await startApp(
        tester,
        role: Role.rider,
        path: Paths.riderHome,
        size: size,
        text: text,
        dark: dark,
      );
      await _beforeItAsks(app);
      await shot(tester, 'ride_job_3ask_${look}_${defaultTargetPlatform.name}');
    }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

    testWidgets('a phone that no longer asks, $look', (tester) async {
      final was = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _AsksNoMore();
      addTearDown(() => GeolocatorPlatform.instance = was);
      final app = await startApp(
        tester,
        role: Role.rider,
        path: Paths.riderHome,
        size: size,
        text: text,
        dark: dark,
      );
      await _beforeItAsks(app);
      await tester.tap(find.text('Continue'));
      await app.settle(700);
      await shot(tester, 'ride_job_3ask_${look}_blocked');
    });
  }

  testWidgets('with very large text on a small phone', (tester) async {
    final app = await startApp(
      tester,
      role: Role.rider,
      path: Paths.riderHome,
      size: const Size(320, 640),
      text: 2,
    );
    await app.settle(1500);
    await shot(tester, 'ride_home_offers_huge');
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -330));
    await app.settle();
    await shot(tester, 'ride_home_offer_huge');
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 900));
    await _deliver(app, 'huge');
    await app.go(Paths.riderEarnings);
    await app.settle(1500);
    await _pages(app, 'huge');
  });

  for (final (look, size) in const [('small', Size(320, 640)), ('tablet', Size(834, 1112))]) {
    testWidgets('on a $look device', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderHome, size: size);
      await app.settle(1500);
      await shot(tester, 'ride_home_offers_$look');
      await _deliver(app, look);
      await app.go(Paths.riderEarnings);
      await app.settle(1500);
      await _pages(app, look);
    });
  }

  testWidgets('going online', (tester) async {
    final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
    await tester.tap(find.bySemanticsLabel('Online'));
    await filmstrip(tester, 'ride_home_offline', const [
      0, 200, 500, 900, 1400, 1900, 2300, 2800, //
    ], columns: 4);
    await app.settle(1000);
    await tester.tap(find.bySemanticsLabel('Online'));
    await filmstrip(tester, 'ride_home_online', const [
      0, 60, 160, 260, 400, 600, 800, 1000, 1300, 1700, 2200, 2800, //
    ]);
  });

  testWidgets('taking an offer, and letting one go', (tester) async {
    final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
    await app.settle(1500);
    await tester.tap(find.text('Pass').first);
    await filmstrip(tester, 'ride_offer_pass', const [0, 80, 160, 260, 400, 700]);
    await app.settle(6000);
    await tester.drag(find.byType(SwipeToConfirm).first, const Offset(400, 0));
    await filmstrip(tester, 'ride_offer_take', const [
      0, 150, 300, 380, 440, 500, 560, 600, 640, 680, 720, 760, 800, 840, //
      880, 920, 960, 1000, 1040, 1080, 1120, 1200, 1400, 1800,
    ], columns: 8);
    await app.settle(1500);
  });

  testWidgets('taking a second job', (tester) async {
    final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
    app.start(until: OrderStatus.pickedUp);
    await filmstrip(tester, 'ride_offer_makes_room', const [
      0, 60, 120, 180, 240, 300, 360, 420, 500, 600, 800, 1200, //
    ]);
    await tester.drag(find.byType(SwipeToConfirm).first, const Offset(400, 0));
    await filmstrip(tester, 'ride_offer_take_second', const [
      0, 300, 400, 460, 500, 540, 580, 620, 660, 700, 740, 780, 820, 900, 1000, 1400, //
    ], columns: 8);
    await app.settle(1500);
  });

  testWidgets('a wrong code, and the right one from the chat', (tester) async {
    final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
    final order = app.start(until: OrderStatus.packed);
    await app.push(Paths.riderJob(order.id));
    await tester.tap(find.text('I am at the counter'));
    await filmstrip(tester, 'ride_step_on', const [0, 60, 120, 200, 300, 450]);
    await app.settle();
    await tester.enterText(find.byType(TextField), '0000');
    await filmstrip(tester, 'ride_code_wrong', const [0, 100, 200, 300, 450, 700]);
    await app.settle(4000);
    app.write(app.person(Role.shopkeeper).id, order.id, 'The pickup code is ${order.pickupCode}.');
    await filmstrip(tester, 'ride_code_bubble', const [0, 80, 160, 280, 450, 800]);
    await tester.tap(find.text('Use ${order.pickupCode}'));
    await filmstrip(tester, 'ride_code_right', const [
      0, 240, 500, 700, 900, 1000, 1100, 1200, 1250, 1300, 1340, 1380, //
      1420, 1460, 1500, 1550, 1600, 1700, 1800, 2000, //
    ], columns: 7);
  });

  /// Two bags at one counter, and the way from the first to the second and on to the first door.
  testWidgets('two bags in one go', (tester) async {
    final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
    final first = app.start(until: OrderStatus.packed);
    final second = app.pack(app.startNext().id);
    await app.push(Paths.riderJob(first.id));
    await tester.tap(find.text('I am at the counter'));
    await app.settle(1500);
    await shot(tester, 'ride_two_first');
    await tester.enterText(find.byType(TextField), first.pickupCode!);
    await filmstrip(tester, 'ride_two_next', const [
      0, 500, 760, 800, 840, 880, 920, 960, 1000, 1060, 1120, 1300, //
    ], columns: 6);
    await shot(tester, 'ride_two_second');
    await tester.enterText(find.byType(TextField), second.pickupCode!);
    await filmstrip(tester, 'ride_two_off', const [
      0, 500, 760, 800, 840, 880, 920, 960, 1000, 1060, 1120, 1300, //
    ], columns: 6);
    await app.settle(1000);
    await shot(tester, 'ride_two_ride');
    app.as(app.me.id, 'arrive', {'id': first.id});
    await filmstrip(tester, 'ride_two_tag', const [
      0, 40, 80, 120, 160, 200, 240, 280, 320, 360, 420, 600, //
    ], columns: 6);
    await shot(tester, 'ride_two_pay');
    await tester.tap(find.text('I have the cash'));
    await app.settle();
    await shot(tester, 'ride_two_door');
  });

  /// The same on phones where there is little room for it, and a bag that has to come back.
  testWidgets('two bags, and one that is called back', (tester) async {
    for (final (name, size, text, dark) in [
      ('dark', const Size(390, 844), 1.0, true),
      ('small', const Size(320, 640), 1.0, false),
      ('large', const Size(320, 640), 2.0, false),
      ('wide', const Size(1024, 768), 1.0, false),
    ]) {
      final app = await startApp(
        tester,
        role: Role.rider,
        path: Paths.riderHome,
        size: size,
        text: text,
        dark: dark,
        scale: 1,
      );
      final first = app.start(until: OrderStatus.packed);
      final second = app.startNext();
      await app.push(Paths.riderJob(second.id));
      await tester.tap(find.text('I am at the counter'));
      await app.settle(1500);
      await shot(tester, 'ride_two_ready_$name');
      app
        ..as(app.me.id, 'pickUp', {'id': first.id, 'code': first.pickupCode})
        ..pack(second.id);
      await app.settle();
      await shot(tester, 'ride_two_second_$name');
      app.as(app.me.id, 'pickUp', {
        'id': second.id,
        'code': app.all.get(Col.orders, second.id).pickupCode,
      });
      await app.go(Paths.riderHome);
      app.as(app.me.id, 'arrive', {'id': first.id});
      await app.push(Paths.riderJob(first.id));
      await shot(tester, 'ride_two_pay_$name');
      final line = first.lines.first;
      app.as(app.person(Role.shopkeeper).id, 'recallBatch', {
        'id': line.productId,
        'batchNo': line.batches.first.batchNo,
        'reason': 'The maker found cracked tablets.',
      });
      await app.settle(1000);
      await shot(tester, 'ride_called_back_$name');
    }
  });

  testWidgets('the money lands', (tester) async {
    final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
    final order = app.start(until: OrderStatus.arrived);
    await app.push(Paths.riderJob(order.id));
    await tester.tap(find.text('I have the cash'));
    await app.settle();
    await tester.enterText(find.byType(TextField), order.deliveryCode!);
    await filmstrip(tester, 'ride_done', const [
      0, 400, 900, 1100, 1200, 1250, 1300, 1350, 1400, 1450, 1500, 1550, 1600, 1650, 1700, 1800, //
      2000, 2300, 2700, 3000, 3200, 3400, 3600, 3900, 4300, 5000, //
    ], columns: 9);
  });

  /// A note that is too large, and nobody who has change for it.
  testWidgets('change into the wallet', (tester) async {
    for (final (name, size, text, dark) in _looks) {
      final app = await startApp(
        tester,
        role: Role.rider,
        path: Paths.riderHome,
        size: size,
        text: text,
        dark: dark,
        scale: 1,
      );
      final order = app.start(until: OrderStatus.packed);
      Future<void> press(String words) async {
        Scrollable.ensureVisible(tester.element(find.text(words)), alignment: 0.5).ignore();
        await app.settle(300);
        await tester.tap(find.text(words));
        await app.settle();
      }

      await app.push(Paths.riderJob(order.id));
      await shot(tester, 'ride_change_shop_$name');
      await tester.tap(find.text('I am at the counter'));
      await app.settle();
      await shot(tester, 'ride_change_counter_$name');
      app
        ..as(app.me.id, 'pickUp', {'id': order.id, 'code': order.pickupCode})
        ..as(app.me.id, 'arrive', {'id': order.id});
      await app.settle();
      await shot(tester, 'ride_change_door_$name');
      await press('₹500');
      await shot(tester, 'ride_change_back_$name');
      await press(text > 1.5 ? 'Into their wallet' : 'No change? Into their wallet');
      await shot(tester, 'ride_change_wallet_$name');
      await tester.tap(find.text('I have the cash'));
      await app.settle();
      await shot(tester, 'ride_change_code_$name');
    }
  });

  testWidgets('it goes back', (tester) async {
    for (final (name, size, text, dark) in _looks) {
      final app = await startApp(
        tester,
        role: Role.rider,
        path: Paths.riderHome,
        size: size,
        text: text,
        dark: dark,
        scale: 1,
      );
      final order = app.start(until: OrderStatus.arrived);
      Future<void> press(String words) async {
        await tester.ensureVisible(find.text(words));
        await app.settle(400);
        await tester.tap(find.text(words));
        await app.settle();
      }

      await app.push(Paths.riderJob(order.id));
      await press('Cannot deliver');
      await shot(tester, 'ride_job_cannot_$name');
      await press('Nobody opens the door');
      await press('Bring it back');
      await app.settle(5000);
      await shot(tester, 'ride_job_returned_$name');
      await app.go(Paths.riderHome);
      await shot(tester, 'ride_home_back_$name');
      await app.push(Paths.riderJob(order.id));
      app.as(app.person(Role.shopkeeper).id, 'bagIsBack', {'id': order.id, 'waste': <String>[]});
      if (name == 'light') {
        await filmstrip(tester, 'ride_back_thanks', const [
          0, 80, 160, 240, 320, 440, 600, 900, 1400, //
        ], columns: 9);
      }
      await app.settle(5000);
      await shot(tester, 'ride_job_thanks_$name');
    }
  });

  testWidgets('the first day', (tester) async {
    final app = await startApp(
      tester,
      role: Role.rider,
      path: Paths.riderHome,
      prepare: (db) {
        final me = db.all(Col.users).firstWhere((u) => u.role == Role.rider).id;
        for (final o in db.all(Col.orders).where((o) => o.rider?.id == me).toList()) {
          db.remove(Col.orders, o.id);
        }
        for (final e in db.all(Col.ledger).where((e) => e.userId == me).toList()) {
          db.remove(Col.ledger, e.id);
        }
        db.put(
          Col.users,
          db
              .get(Col.users, me)
              .copyWith(rider: () => const RiderInfo(vehicle: VehicleType.motorbike)),
        );
      },
    );
    await app.settle(1500);
    await shot(tester, 'ride_first_home');
    for (final (path, name) in [
      (Paths.riderEarnings, 'earnings'),
      (Paths.riderTrips, 'trips'),
      (Paths.riderAccount, 'account'),
    ]) {
      await app.go(path);
      await app.settle(1000);
      await shot(tester, 'ride_first_$name');
    }
  });
}

/// On the road, where a rider at a real pharmacy reads what happens to their location. The demo
/// makes up the ride and needs no permission, so it is told to show this.
Future<void> _beforeItAsks(TestApp app) async {
  final order = app.start();
  app.container
          .read(rideTrackerProvider.notifier)
          // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
          .state =
      RideShare.ask;
  await app.push(Paths.riderJob(order.id));
}

/// From the counter to the door, with a picture of every step.
Future<void> _deliver(TestApp app, String look) async {
  final tester = app.tester;
  final order = app.start(until: OrderStatus.packed);
  Order now() => app.all.get(Col.orders, order.id);
  await app.settle(1500);
  await shot(tester, 'ride_home_job_$look');
  await app.push(Paths.riderJob(order.id));
  await app.settle(1500);
  await shot(tester, 'ride_job_1shop_$look');

  app.write(
    app.person(Role.shopkeeper).id,
    order.id,
    'It is ready at the counter. The pickup code is ${now().pickupCode}.',
  );
  await tester.tap(find.text('I am at the counter'));
  await app.settle();
  await shot(tester, 'ride_job_2code_$look');
  await tester.tap(find.text('Use ${now().pickupCode}'));
  await app.settle(20000);
  await shot(tester, 'ride_job_3ride_$look');
  await app.settle(47000);
  await shot(tester, 'ride_job_4near_$look');
  await tester.drag(
    find.byType(SwipeToConfirm),
    Offset(tester.getSize(find.byType(SwipeToConfirm)).width, 0),
  );
  await app.settle(3000);
  await shot(tester, 'ride_job_5cash_$look');
  Future<void> press(Finder what) async {
    Scrollable.ensureVisible(tester.element(what), alignment: 0.5).ignore();
    await app.settle(300);
    await tester.tap(what);
    await app.settle();
  }

  await press(find.text('₹400'));
  await shot(tester, 'ride_job_5change_$look');
  await press(find.text('UPI').first);
  await shot(tester, 'ride_job_5upi_$look');
  await press(find.text('Card').first);
  await shot(tester, 'ride_job_5card_$look');
  await press(find.text('Cash').first);
  await tester.tap(find.text('I have the cash'));
  await app.settle();
  app.write(order.customer.id, order.id, 'Coming to the door. My code is ${now().deliveryCode}.');
  await app.settle();
  await shot(tester, 'ride_job_6door_$look');
  await press(find.text('Use ${now().deliveryCode}'));
  await app.settle(6500);
  await shot(tester, 'ride_job_7done_$look');
}

/// The pages about money and the rider. Starts on the earnings.
Future<void> _pages(TestApp app, String look) async {
  final tester = app.tester;
  final page = find.byType(CustomScrollView);
  Finder row(String title) => find.byWidgetPredicate((w) => w is PanelRow && w.title == title);
  Future<void> open(Finder what) async {
    for (var i = 0; i < 12 && what.evaluate().isEmpty; i++) {
      await tester.drag(page.last, const Offset(0, -200));
      await app.settle(200);
    }
    Scrollable.ensureVisible(tester.element(what.first), alignment: 0.5).ignore();
    await app.settle(300);
    await tester.tap(what.first);
    await app.settle();
  }

  Future<void> close() async {
    await tester.tapAt(const Offset(20, 20));
    await app.settle();
  }

  await shot(tester, 'ride_earnings_$look');
  await tester.drag(page.last, const Offset(0, -900));
  await app.settle();
  await shot(tester, 'ride_earnings_more_$look');
  await tester.drag(page.last, const Offset(0, 1800));
  await app.settle();
  await open(find.byIcon(Icons.chevron_left_rounded));
  await shot(tester, 'ride_earnings_before_$look');
  await open(find.byIcon(Icons.chevron_right_rounded));
  await open(row('Today'));
  await shot(tester, 'ride_earnings_day_$look');
  await close();

  await app.go(Paths.riderTrips);
  await app.settle(1000);
  await shot(tester, 'ride_trips_$look');
  await open(find.text('Ejipura'));
  await shot(tester, 'ride_trips_one_$look');
  await close();

  await app.go(Paths.riderAccount);
  await app.settle(1000);
  await shot(tester, 'ride_account_$look');
  await tester.drag(page.last, const Offset(0, -900));
  await app.settle();
  await shot(tester, 'ride_account_more_$look');
  await open(row('Papers to carry'));
  await shot(tester, 'ride_account_papers_$look');
  await close();
  await open(row('Help'));
  await shot(tester, 'ride_account_help_$look');
  await tester.tap(find.text('Write to the pharmacy'));
  await app.settle(1500);
  await shot(tester, 'ride_account_write_$look');
}

extension on TestApp {
  /// The rider's own job, as far as [until].
  Order start({OrderStatus until = OrderStatus.pickedUp}) {
    final id = all
        .all(Col.orders)
        .firstWhere((o) => o.status == OrderStatus.packed && o.rider == null)
        .id;
    final code = all.get(Col.orders, id).pickupCode;
    as(me.id, 'takeJob', {'id': id});
    if (until.index >= OrderStatus.pickedUp.index) as(me.id, 'pickUp', {'id': id, 'code': code});
    if (until.index >= OrderStatus.arrived.index) as(me.id, 'arrive', {'id': id});
    return all.get(Col.orders, id);
  }

  /// Another job of theirs, which the shop is still packing.
  Order startNext() {
    final id = all
        .all(Col.orders)
        .firstWhere((o) => o.status == OrderStatus.accepted && o.rider == null)
        .id;
    as(me.id, 'takeJob', {'id': id});
    return all.get(Col.orders, id);
  }

  /// Fills the bag of an order and closes it.
  Order pack(String id) {
    final shop = person(Role.shopkeeper).id;
    for (final line in all.get(Col.orders, id).lines) {
      as(shop, 'setLinePacked', {'id': id, 'productId': line.productId, 'packed': true});
    }
    as(shop, 'packOrder', {'id': id});
    return all.get(Col.orders, id);
  }

  /// Writes in the chat of an order.
  void write(String from, String orderId, String text) {
    final chat = as(from, 'orderChat', {'id': orderId})! as Json;
    as(from, 'sendMessage', {'id': chat['id'], 'text': text});
  }
}
