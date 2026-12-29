import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/mine.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/ride/ride_tracker.dart';
import 'package:pharmacy/features/ride/rides.dart';
import 'package:pharmacy/features/ride/widgets/bag_tag.dart';
import 'package:pharmacy/features/ride/widgets/job_card.dart';
import 'package:pharmacy/features/ride/widgets/job_strip.dart';
import 'package:pharmacy/features/ride/widgets/offer_card.dart';
import 'package:pharmacy/features/ride/widgets/rider_street.dart';
import 'package:pharmacy/features/ride/widgets/trip_row.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';
import '../support/words.dart';

const _shop = 'usr_ravi', _me = 'usr_santhosh', _other = 'usr_faizan', _ananya = 'usr_ananya';

/// The demo pharmacy, looking like one on a server. Remembers where the rider was.
final class _Server extends PharmacyServer {
  _Server(super.inner);

  /// Every position that was sent, whether it got through or not.
  final moves = <GeoPoint>[];
  bool offline = false;

  /// Does what it is told, but the answer gets lost on the way back.
  bool mute = false;

  /// How long an answer takes.
  Duration pause = Duration.zero;

  /// Runs a command as somebody else.
  void as(String userId, String method, [Json args = const {}]) =>
      inner.engine.run(userId, method, args);

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    if (method == 'moveRider') moves.add(args.obj('at', GeoPoint.fromJson));
    if (pause > Duration.zero) await Future<void>.delayed(pause);
    if (offline) throw const AppFault.offline();
    final answer = await inner.call(method, args);
    if (mute) throw const AppFault('no-answer', 'The pharmacy did not answer.');
    return answer;
  }
}

/// A phone whose position and answers can be chosen.
final class _Phone extends GeolocatorPlatform {
  bool on = true;
  LocationPermission allowed = LocationPermission.whileInUse;
  LocationPermission afterAsking = LocationPermission.whileInUse;

  /// An iPhone that is locked while it asks takes its question back and never gives an answer.
  bool answers = true;
  int asked = 0;
  final opened = <String>[];

  /// One for each time somebody started to listen.
  final streams = <StreamController<Position>>[];
  final settings = <LocationSettings?>[];

  bool get listening => streams.isNotEmpty && streams.last.hasListener;

  void move(GeoPoint at, {double accuracy = 8, double speed = 7, double heading = 90}) =>
      streams.last.add(
        Position(
          latitude: at.lat,
          longitude: at.lng,
          timestamp: DateTime(2026),
          accuracy: accuracy,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: heading,
          headingAccuracy: 0,
          speed: speed,
          speedAccuracy: 0,
        ),
      );

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    settings.add(locationSettings);
    streams.add(StreamController());
    return streams.last.stream;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => on;

  /// Only the answer to its question says on Android that it was the last one.
  @override
  Future<LocationPermission> checkPermission() async =>
      allowed == LocationPermission.deniedForever && defaultTargetPlatform == TargetPlatform.android
      ? LocationPermission.denied
      : allowed;

  @override
  Future<LocationPermission> requestPermission() async {
    asked++;
    if (!answers) await Completer<void>().future;
    return allowed = afterAsking;
  }

  @override
  Future<bool> openLocationSettings() async {
    opened.add('location');
    return on = true;
  }

  @override
  Future<bool> openAppSettings() async {
    opened.add('app');
    return true;
  }
}

/// A round button, by what it says to a screen reader.
Finder round(String label) =>
    find.byWidgetPredicate((w) => w is RoundButton && w.label == label, description: label);

/// The same for the ones beside an address.
Finder beside(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is Tooltip && w.message == label, description: label),
  matching: find.byType(IconWell),
);

Finder row(String title) =>
    find.byWidgetPredicate((w) => w is PanelRow && w.title == title, description: title);

extension on TestApp {
  Order order(String id) => all.get(Col.orders, id);

  Order _only(OrderStatus status) =>
      all.all(Col.orders).firstWhere((o) => o.status == status && o.rider == null);

  /// ₹341 in cash, packed.
  Order get cashJob => _only(OrderStatus.packed);

  /// ₹1,077 by UPI, not packed yet.
  Order get upiJob => _only(OrderStatus.accepted);

  Money balance(LedgerKind kind) => Money(balanceOf(all, _me, kind));

  /// Everything on the screen as one text.
  String get words => [
    for (final e in find.byType(RichText).evaluate())
      (e.widget as RichText).text.toPlainText(includePlaceholders: false),
  ].join('\n');

  /// What the rider has done today so far.
  List<Order> get tripsToday => [
    for (final o in all.all(Col.orders))
      if (o.rider?.id == _me && o.isTrip && dayOf(o.endedAt) == DateTime(2026, 6, 18)) o,
  ];

  bool shows(String text) => find.text(text).evaluate().isNotEmpty;

  /// Scrolls until [what] is there, and to the middle of the page.
  Future<void> reveal(Finder what) async {
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    for (var i = 0; i < 14 && what.evaluate().isEmpty; i++) {
      // From below the map, which has its own use for a finger.
      await tester.dragFrom(Offset(size.width / 2, size.height * 0.72), const Offset(0, -240));
      await settle(300);
    }
    if (what.evaluate().isEmpty) fail('$what is not on this page:\n$words');
    final target = tester.element(what.first);
    if (Scrollable.maybeOf(target) != null) {
      Scrollable.ensureVisible(target, alignment: 0.5).ignore();
      await settle(200);
    }
  }

  /// Scrolls to [what] and taps it.
  Future<void> press(Finder what) async {
    await reveal(what);
    await tester.tap(what.first);
    await settle();
  }

  Future<void> say(String words) => press(find.text(words));

  /// Swipes the one that stands highest on the page, and looks away for [rest] milliseconds.
  Future<void> swipe({int rest = 2600}) async {
    final swipes = find.byType(SwipeToConfirm);
    final track = [for (var i = 0; i < swipes.evaluate().length; i++) tester.getRect(swipes.at(i))]
        .reduce((a, b) => a.top <= b.top ? a : b);
    await tester.dragFrom(track.centerLeft + const Offset(50, 0), Offset(track.width, 0));
    if (rest > 0) await settle(rest);
  }

  /// Whether the button with these [words] can be pressed.
  bool wakes(String words) =>
      tester.widget<CapsuleButton>(find.widgetWithText(CapsuleButton, words)).onPressed != null;

  Future<void> type(String code) async {
    await tester.enterText(find.byType(TextField), code);
    await settle(1800);
  }

  /// Calls back what is in the bag of an order. Says which medicine that is.
  String recall(String id) {
    final line = order(id).lines.first;
    as(_shop, 'recallBatch', {
      'id': line.productId,
      'batchNo': line.batches.first.batchNo,
      'reason': 'The maker found cracked tablets.',
    });
    return line.name;
  }

  /// Writes in the chat of an order.
  void write(String from, String orderId, String text) {
    final chat = as(from, 'orderChat', {'id': orderId})! as Json;
    as(from, 'sendMessage', {'id': chat['id'], 'text': text});
  }

  void pack(String id) {
    for (final line in order(id).lines) {
      as(_shop, 'setLinePacked', {'id': id, 'productId': line.productId, 'packed': true});
    }
    as(_shop, 'packOrder', {'id': id});
  }

  /// Takes a job without the screens, as far as [to].
  Order take(Order job, [OrderStatus to = OrderStatus.packed]) {
    as(_me, 'takeJob', {'id': job.id});
    if (order(job.id).status == OrderStatus.accepted) pack(job.id);
    if (to.index >= OrderStatus.pickedUp.index) {
      as(_me, 'pickUp', {'id': job.id, 'code': order(job.id).pickupCode});
    }
    if (to.index >= OrderStatus.arrived.index) as(_me, 'arrive', {'id': job.id});
    return order(job.id);
  }

  /// A new order from Ananya, accepted by the shop and offered to the riders.
  Order place({PayMethod pay = PayMethod.cash, int tip = 0, int? payWith, DeliverySlot? slot}) {
    final now = container.read(clockProvider)();
    final draft = OrderDraft(
      items: const [
        CartItem(productId: 'paracetamol-650', qty: 2),
        CartItem(productId: 'ors-orange', qty: 4),
      ],
      addressId: all.all(Col.addresses).firstWhere((a) => a.userId == _ananya).id,
      slot: slot ?? DeliverySlot(kind: SlotKind.express, start: now, end: now),
      payMethod: pay,
      payWith: payWith == null ? null : Money.of(payWith),
      tip: Money.of(tip),
    );
    final id = Order.fromJson(asJson(as(_ananya, 'placeOrder', draft.toJson()))).id;
    as(_shop, 'acceptOrder', {'id': id});
    return order(id);
  }

  /// Leaves the demo for a pharmacy on a server.
  Future<_Server> connect() => connectTo(_Server.new, Role.rider);

  RideShare get share => container.read(rideTrackerProvider);
}

Future<TestApp> _ride(
  WidgetTester tester, {
  String path = Paths.riderHome,
  void Function(Db db)? prepare,
  Size size = const Size(390, 844),
  double text = 1,
  bool dark = false,
}) => startApp(
  tester,
  role: Role.rider,
  path: path,
  prepare: prepare,
  size: size,
  text: text,
  dark: dark,
);

/// Every link that was opened outside the app.
List<Uri> _watchLinks() {
  final opened = <Uri>[], was = Launch.opener;
  Launch.opener = (uri, _) async {
    opened.add(uri);
    return true;
  };
  addTearDown(() => Launch.opener = was);
  return opened;
}

void main() {
  // Whether something fits on the screen depends on the letters.
  setUpAll(loadFonts);

  group('going online', () {
    testWidgets('wakes the street and brings in the offers', (tester) async {
      final app = await _ride(tester);
      RiderStreet street() => tester.widget(find.byType(RiderStreet));
      expect(app.shows('You are online'), isTrue);
      expect(find.byType(OfferCard), findsNWidgets(2));

      await tester.tap(find.byType(CapsuleSwitch));
      await app.settle(3000);
      expect(app.me.rider!.online, isFalse);
      expect(app.shows('You are offline'), isTrue);
      expect(app.shows('Go online to get jobs.'), isTrue);
      expect(find.byType(OfferCard), findsNothing);
      expect(street().online, isFalse);

      await tester.tap(find.byType(CapsuleSwitch));
      await app.settle(600);
      expect(app.me.rider!.online, isTrue);
      expect(street().online, isTrue);
      expect(find.byType(OfferCard), findsNothing, reason: 'the street comes first');
      await app.settle(1500);
      expect(find.byType(OfferCard), findsNWidgets(2));
      expect(app.shows('2 offers for you'), isTrue);
    });

    testWidgets('says that it waits when there is nothing to take', (tester) async {
      final app = await _ride(tester);
      for (final job in [app.cashJob, app.upiJob]) {
        app.as(_other, 'takeJob', {'id': job.id});
      }
      await app.settle();
      expect(find.byType(OfferCard), findsNothing);
      expect(app.shows('Offers appear here.'), isTrue);
    });

    testWidgets('cannot go offline with a job to collect', (tester) async {
      final app = await _ride(tester);
      app.take(app.cashJob);
      await app.settle();
      await tester.tap(find.byType(CapsuleSwitch));
      await app.settle();
      expect(app.me.rider!.online, isTrue);
      expect(app.shows('You are online'), isTrue);
      expect(tester.widget<CapsuleSwitch>(find.byType(CapsuleSwitch)).value, isTrue);
      expect(find.textContaining('You still have a delivery to collect.'), findsOneWidget);
      await app.settle(4000);
    });

    testWidgets('asks once whether the phone may tell about new work', (tester) async {
      final app = await _ride(tester);
      app.alerts.answer = AlertAccess.denied;
      Future<void> flip() async {
        await tester.tap(find.byType(CapsuleSwitch));
        await app.settle(3500);
      }

      await flip();
      expect(app.shows('Hear about new work'), isFalse);
      await flip();
      expect(app.shows('Hear about new work'), isTrue);
      await tester.tapAt(const Offset(200, 60));
      await app.settle();
      await flip();
      await flip();
      expect(app.shows('Hear about new work'), isFalse);
    });
  });

  group('offers', () {
    testWidgets('say what counts, and nothing about medicines or people', (tester) async {
      final app = await _ride(tester);
      final job = app.cashJob;
      for (final words in [
        '${job.riderPay}',
        '3.1 km',
        'Halasuru',
        '${job.units} packs',
        'Collect ₹341 in cash',
      ]) {
        expect(app.shows(words), isTrue, reason: words);
      }
      final page = app.words;
      for (final line in job.lines) {
        expect(page, isNot(contains(line.name)));
      }
      expect(page, isNot(contains(job.customer.name.split(' ').first)));
      expect(page, isNot(contains(job.address!.line1)));
    });

    testWidgets('are taken with a swipe, which opens the job', (tester) async {
      final app = await _ride(tester);
      final job = app.cashJob;
      await app.swipe();
      expect(app.order(job.id).rider!.id, _me);
      expect(app.path, Paths.riderJob(job.id));
      expect(app.shows('Go to the pharmacy'), isTrue);
    });

    testWidgets('turn into the job where they lie, and only once the answer was seen', (
      tester,
    ) async {
      final app = await _ride(tester);
      final job = app.cashJob;
      final offer = find.byWidgetPredicate((w) => w is OfferCard && w.order.id == job.id);
      final lies = tester.getRect(offer);

      await app.swipe(rest: 0);
      await app.settle(300);
      expect(app.order(job.id).rider!.id, _me);
      expect(tester.getRect(offer), lies, reason: 'nothing moves under the thumb');
      expect(find.byType(JobCard), findsNothing);

      await app.settle(300);
      expect(find.byType(JobCard), findsOneWidget);
      expect(tester.getTopLeft(find.byType(JobCard)), lies.topLeft, reason: 'the same card');
      expect(app.path, Paths.riderHome);
      await app.settle(350);
      expect(app.path, Paths.riderJob(job.id), reason: 'the page is there before a second is over');
      await app.settle(1500);
    });

    testWidgets('taken on a delivery wait below it, and the page stays', (tester) async {
      final app = await _ride(tester);
      final first = app.take(app.cashJob, OrderStatus.pickedUp), second = app.upiJob;
      await app.settle(5000);
      expect(find.byType(JobCard), findsOneWidget);
      expect(app.shows('Collect ${second.number}'), isFalse);
      await app.swipe(rest: 5000);
      expect(app.order(second.id).rider!.id, _me);
      expect(app.path, Paths.riderHome, reason: 'they are on their way to ${first.number}');
      expect(find.byType(OfferCard), findsNothing);
      expect(row('Collect ${second.number}'), findsOneWidget);
      expect(app.shows('${second.areaName}, being packed'), isTrue);
      app.pack(second.id);
      await app.settle();
      expect(app.shows('${second.areaName}, ready to collect'), isTrue);
      expect(
        tester.getTopLeft(find.byType(JobCard)).dy,
        lessThan(tester.getTopLeft(row('Collect ${second.number}')).dy),
      );
    });

    testWidgets('and the work stand above the bar', (tester) async {
      final app = await _ride(tester);
      final bar = tester.getTopLeft(find.byType(CapsuleNavBar)).dy;
      void fits(Finder what, String when) =>
          expect(tester.getBottomLeft(what).dy, lessThanOrEqualTo(bar), reason: when);
      fits(find.byType(SwipeToConfirm).last, 'the first of two offers');
      app.take(app.cashJob, OrderStatus.pickedUp);
      await app.settle(3000);
      fits(find.byType(SwipeToConfirm), 'an offer below the job');
      app.take(app.upiJob);
      app.place();
      await app.settle(3000);
      expect(find.byType(OfferCard), findsOneWidget);
      fits(find.byType(OfferCard), 'an offer below two jobs');
    });

    for (final (place, tip, text) in const [
      ('Indiranagar', 0, 1.0),
      ('Malleshwaram', 30, 1.0),
      ('Basavanagudi', 100, 1.15),
      ('Kumaraswamy Layout', 30, 1.3),
    ]) {
      testWidgets('keep $place in one piece on a small phone', (tester) async {
        final app = await _ride(
          tester,
          size: const Size(360, 780),
          text: text,
          prepare: (db) {
            for (final a in db.all(Col.addresses).toList()) {
              db.put(Col.addresses, a.copyWith(line2: place));
            }
          },
        );
        app.as(_other, 'takeJob', {'id': app.upiJob.id});
        final job = app.place(tip: tip);
        await app.settle(3000);
        final card = find.byWidgetPredicate((w) => w is OfferCard && w.order.id == job.id);
        Set<String> torn() => tornWords(tester, card);
        await app.reveal(card);
        expect(find.descendant(of: card, matching: find.text(place)), findsOneWidget);
        expect(torn(), isEmpty, reason: 'at the end of its road');
        app.take(app.cashJob, OrderStatus.pickedUp);
        await app.settle(3000);
        await app.reveal(card);
        expect(find.descendant(of: card, matching: find.textContaining(place)), findsOneWidget);
        expect(torn(), isEmpty, reason: 'beside the pay, or below it');
      });
    }

    testWidgets('come in while the page is open, tip and slot included', (tester) async {
      final app = await _ride(tester);
      for (final job in [app.cashJob, app.upiJob]) {
        app.as(_other, 'takeJob', {'id': job.id});
      }
      await app.settle();
      final four = DateTime(2026, 6, 18, 16);
      final job = app.place(
        tip: 30,
        slot: DeliverySlot(
          start: four,
          end: four.add(const Duration(hours: 2)),
          kind: SlotKind.scheduled,
        ),
      );
      app.pack(job.id);
      await app.settle();
      expect(find.byType(OfferCard), findsOneWidget);
      expect(app.shows('${job.riderPay + Money.of(30)}'), isTrue);
      expect(app.shows('with ₹30 tip'), isTrue);
      expect(app.shows('Today, 4 pm to 6 pm'), isTrue);
    });

    testWidgets('passing hides a job at once, and can be taken back', (tester) async {
      final app = await _ride(tester);
      final job = app.cashJob;
      Finder pass() => find.descendant(
        of: find.byWidgetPredicate((w) => w is OfferCard && w.order.id == job.id),
        matching: find.text('Pass'),
      );
      await tester.tap(pass());
      await app.settle(800);
      expect(find.byType(OfferCard), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await app.settle(6000);
      expect(find.byType(OfferCard), findsNWidgets(2));
      expect(app.order(job.id).declinedBy, isEmpty, reason: 'nobody was told');

      await app.press(pass());
      await app.settle(5000);
      expect(app.order(job.id).declinedBy, [_me]);
      expect(find.byType(OfferCard), findsOneWidget);
    });

    testWidgets('fold away when their time is up, but are not lost', (tester) async {
      final app = await _ride(tester);
      final job = app.cashJob;
      await app.settle(61000);
      expect(find.byType(OfferCard), findsNothing);
      expect(app.order(job.id).declinedBy, isEmpty);
      expect(app.shows('2 offers ran out'), isTrue);
      await app.say('2 offers ran out');
      expect(find.byType(OfferCard), findsNWidgets(2));
      expect(app.shows('2 offers ran out'), isFalse);
    });

    testWidgets('are refused with the reason when three are on the way', (tester) async {
      final app = await _ride(tester);
      app
        ..take(app.cashJob)
        ..take(app.upiJob)
        ..take(app.place());
      final fourth = app.place();
      await app.settle();
      await app.press(find.byType(OfferCard));
      await app.swipe();
      expect(app.order(fourth.id).rider, isNull);
      expect(find.text('You can carry up to 3 orders at a time.'), findsOneWidget);
      expect(find.byType(OfferCard), findsOneWidget);
      await app.settle(4000);
    });

    testWidgets('opened from a message can be taken on their own page', (tester) async {
      final app = await _ride(tester);
      final job = app.cashJob;
      app.as(_me, 'setOnline', {'online': false});
      await app.push(Paths.riderJob(job.id));
      expect(app.shows('Job on offer'), isTrue);
      await app.say('Go online to take it');
      await app.swipe();
      expect(app.order(job.id).rider!.id, _me);
      expect(app.shows('Go to the pharmacy'), isTrue);
    });
  });

  group('a delivery', () {
    testWidgets('from the counter to the door, paid in cash', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob), earned = app.balance(LedgerKind.earning);
      final cash = app.balance(LedgerKind.cash);
      final before = Money.sum([for (final o in app.tripsToday) o.earned]);
      await app.settle();
      expect(app.shows('Collect ${job.number}'), isTrue);
      await app.say('Collect ${job.number}');
      expect(app.path, Paths.riderJob(job.id));

      expect(app.shows('Ready at the counter'), isTrue);
      await app.say('I am at the counter');
      expect(app.shows('Enter the pickup code'), isTrue);
      await app.type(job.pickupCode == '1111' ? '2222' : '1111');
      expect(app.order(job.id).status, OrderStatus.packed);
      expect(find.textContaining('That code does not match.'), findsOneWidget);
      await app.type(job.pickupCode!);
      expect(app.order(job.id).status, OrderStatus.pickedUp);

      expect(app.shows('Ride to Meenakshi'), isTrue);
      expect(app.shows('9, Yellamma Koil Street'), isTrue);
      expect(app.shows('Behind the temple'), isTrue);
      await app.say('I am already there');
      await app.swipe();
      expect(app.order(job.id).status, OrderStatus.arrived);

      expect(app.shows('Collect ₹341'), isTrue);
      await app.say('₹500');
      expect(app.shows('Give back'), isTrue);
      expect(tester.widget<RollingMoney>(find.byType(RollingMoney)).value, Money.of(159));
      await app.say('I have the cash');
      expect(app.shows('Enter the door code'), isTrue);
      expect(app.shows('₹341 in cash'), isTrue);
      await app.type(job.deliveryCode == '1111' ? '2222' : '1111');
      expect(app.order(job.id).status, OrderStatus.arrived);
      await app.type(job.deliveryCode!);
      await app.settle(5000);

      final done = app.order(job.id);
      expect(done.status, OrderStatus.delivered);
      expect((done.payMethod, done.payStatus), (PayMethod.cash, PayStatus.paid));
      expect(app.balance(LedgerKind.cash), cash + job.bill.payable);
      expect(app.balance(LedgerKind.earning), earned + job.riderPay);
      expect(find.byType(ArrivalScene), findsOneWidget);
      expect(
        tester.widget<RollingMoney>(find.byType(RollingMoney)).value,
        before + job.riderPay,
        reason: 'the total of the day after the money has landed',
      );
      await app.say('Done');
      expect(app.path, Paths.riderHome);
    });

    testWidgets('paid by UPI with a code for the exact amount', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.upiJob, OrderStatus.arrived), cash = app.balance(LedgerKind.cash);
      await app.push(Paths.riderJob(job.id));
      final uri = tester.widget<UpiQr>(find.byType(UpiQr)).uri;
      expect(uri.queryParameters['am'], '1077.00');
      expect(uri.queryParameters['pa'], app.all.shop.upiId);
      expect(uri.queryParameters['tn'], contains(job.number));
      await app.say('They paid by UPI');
      await app.type(job.deliveryCode!);
      await app.settle(5000);
      final done = app.order(job.id);
      expect((done.status, done.payMethod), (OrderStatus.delivered, PayMethod.upi));
      expect(app.balance(LedgerKind.cash), cash);
    });

    testWidgets('the customer changes their mind about how to pay', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob, OrderStatus.arrived), cash = app.balance(LedgerKind.cash);
      await app.push(Paths.riderJob(job.id));
      await app.say('I have the cash');
      await app.say('Edit');
      expect(app.shows('What do they give you?'), isTrue);
      await app.press(find.text('Card'));
      expect(app.shows('Type into the card machine'), isTrue);
      await app.say('They paid by card');
      await app.type(job.deliveryCode!);
      await app.settle(5000);
      expect(app.order(job.id).payMethod, PayMethod.card);
      expect(app.balance(LedgerKind.cash), cash);
    });

    testWidgets('with a note that is too large', (tester) async {
      final app = await _ride(tester);
      final order = app.place(payWith: 500), change = Money.of(500) - order.bill.payable;
      app.take(order);
      final cash = app.balance(LedgerKind.cash);
      final wallet = balanceOf(app.all, _ananya, LedgerKind.wallet);
      await app.push(Paths.riderJob(order.id));
      final words = 'Take $change change with you. They pay with ₹500.';
      expect(app.shows(words), isTrue);
      await app.say('I am at the counter');
      expect(app.shows(words), isTrue, reason: 'there is change to be had at the counter');
      await app.type(app.order(order.id).pickupCode!);
      app.as(_me, 'arrive', {'id': order.id});
      await app.settle();

      // They said what they would pay with, so nobody has to choose it again.
      expect(app.shows('Give back'), isTrue);
      expect(tester.widget<RollingMoney>(find.byType(RollingMoney)).value, change);
      await app.say('No change? Into their wallet');
      expect(app.shows("Goes into Ananya's wallet"), isTrue);
      await app.say('I can give it back');
      expect(app.shows('Give back'), isTrue);
      await app.say('No change? Into their wallet');
      await app.say('I have the cash');
      expect(app.shows('₹500 in cash'), isTrue);
      expect(app.shows('$change of it goes into their wallet'), isTrue);
      await app.say('Edit');
      expect(app.shows("Goes into Ananya's wallet"), isTrue, reason: 'nothing was forgotten');
      await app.say('I have the cash');
      await app.type(app.order(order.id).deliveryCode!);
      await app.settle(5000);
      expect(app.order(order.id).status, OrderStatus.delivered);
      expect(balanceOf(app.all, _ananya, LedgerKind.wallet), wallet + change.minor);
      expect(app.balance(LedgerKind.cash), cash + Money.of(500));
    });

    testWidgets('by phone, for somebody without an account', (tester) async {
      final app = await _ride(tester);
      final now = app.container.read(clockProvider)();
      final home = app.all.all(Col.addresses).firstWhere((a) => a.userId == _ananya);
      final sold = app.as(_shop, 'phoneOrder', {
        'items': [const CartItem(productId: 'paracetamol-650', qty: 2).toJson()],
        'payMethod': PayMethod.cash.name,
        'payWith': Money.of(500).minor,
        'slot': DeliverySlot(kind: SlotKind.express, start: now, end: now).toJson(),
        'address': {...home.toJson(), 'recipient': 'Joseph Mathew', 'phone': '55501 23456'},
        'packed': true,
      });
      final job = app.take(app.order(Order.fromJson(asJson(sold)).id), OrderStatus.arrived);
      await app.push(Paths.riderJob(job.id));
      expect(app.shows('Call'), isTrue);
      expect(app.shows('Chat'), isFalse, reason: 'there is nobody to read it');
      expect(app.shows('Give back'), isTrue);
      expect(app.shows('No change? Into their wallet'), isFalse, reason: 'they have none');
      await app.say('I have the cash');
      expect(find.textContaining('they got on the phone'), findsOneWidget);
      await app.type(app.order(job.id).deliveryCode!);
      await app.settle(5000);
      expect(app.order(job.id).status, OrderStatus.delivered);
    });

    testWidgets('that is paid already goes straight to the code', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob, OrderStatus.arrived), cash = app.balance(LedgerKind.cash);
      await app.push(Paths.riderJob(job.id));
      expect(tester.widget<JobStrip>(find.byType(JobStrip)).steps, hasLength(5));
      // The customer paid the shop while the rider stood at the door.
      app.as(_shop, 'markPaid', {'id': job.id, 'method': 'upi'});
      await app.settle();
      expect(tester.widget<JobStrip>(find.byType(JobStrip)).steps, hasLength(4));
      expect(app.shows('Enter the door code'), isTrue);
      expect(app.shows('There is nothing to collect'), isTrue);
      await app.type(job.deliveryCode!);
      await app.settle(5000);
      expect(app.order(job.id).status, OrderStatus.delivered);
      expect(app.balance(LedgerKind.cash), cash);
    });

    testWidgets('a code from the chat goes in with one tap', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob);
      await app.push(Paths.riderJob(job.id));
      app
        ..write(_shop, job.id, 'Flat 1204 has two entrances.')
        ..write(_shop, job.id, 'It is ready. The pickup code is ${job.pickupCode}.');
      await app.say('I am at the counter');
      expect(app.shows('It is ready. The pickup code is ${job.pickupCode}.'), isTrue);
      await app.say('Use ${job.pickupCode}');
      await app.settle(1800);
      expect(app.order(job.id).status, OrderStatus.pickedUp);

      app.as(_me, 'arrive', {'id': job.id});
      await app.settle();
      await app.say('I have the cash');
      expect(find.textContaining('Use '), findsNothing, reason: 'the customer has not written');
      app.write(job.customer.id, job.id, 'Coming to the door. My code is ${job.deliveryCode}.');
      await app.settle();
      await app.say('Use ${job.deliveryCode}');
      await app.settle(6000);
      expect(app.order(job.id).status, OrderStatus.delivered);
    });

    testWidgets('a step that is done leaves whole, and nobody waits for it', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob);
      await app.push(Paths.riderJob(job.id));
      await app.say('I am at the counter');
      final code = find.byType(CodeInput);
      final pills = tester.state(code);

      Future<void> enter(String digits) async {
        await tester.enterText(find.byType(TextField), digits);
        await app.settle(700);
      }

      await enter(job.pickupCode!);
      expect(app.shows('Directions'), isFalse, reason: 'the pills close first');
      await app.settle(150);
      expect(app.shows('Directions'), isTrue);
      expect(tester.state(code), same(pills), reason: 'the closed pills are what goes away');
      await app.settle(600);
      expect(code, findsNothing);

      app.as(_me, 'arrive', {'id': job.id});
      await app.settle();
      await app.say('I have the cash');
      await enter(job.deliveryCode!);
      await app.settle(300);
      expect(app.shows('Delivered'), isTrue);
      await app.settle(5000);
    });

    testWidgets('the steps ride along from the first page to the job', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob);
      await app.settle(3000);
      final strip = find.byType(JobStrip);
      final before = tester.getRect(strip);
      await tester.tap(find.byType(JobCard));
      await tester.pump();
      await app.settle(120);
      final way = tester.getRect(strip);
      expect(way.top, inExclusiveRange(0, before.top), reason: 'one strip, on its way up');
      await app.settle();
      expect(app.path, Paths.riderJob(job.id));
      expect(tester.getRect(strip).top, lessThan(way.top));
    });

    testWidgets('ends well even when the answer gets lost', (tester) async {
      final app = await _ride(tester);
      final server = await app.connect(), job = app.cashJob;
      for (final (method, args) in [
        ('takeJob', <String, Object?>{}),
        ('pickUp', {'code': app.order(job.id).pickupCode}),
        ('arrive', <String, Object?>{}),
      ]) {
        await server.call(method, {'id': job.id, ...args});
      }
      await app.push(Paths.riderJob(job.id));
      await app.say('I have the cash');
      server.offline = true;
      await app.type(job.deliveryCode!);
      expect(app.order(job.id).status, OrderStatus.arrived);
      expect(find.textContaining('No connection.'), findsOneWidget);
      server
        ..offline = false
        ..mute = true;
      await app.settle(4000);
      await app.type(job.deliveryCode!);
      await app.settle(5000);
      expect(app.order(job.id).status, OrderStatus.delivered);
      expect(app.shows('Earned today'), isTrue);
    });

    testWidgets('may be left while the pharmacy still answers', (tester) async {
      final app = await _ride(tester);
      final server = await app.connect(), job = app.cashJob;
      await server.call('takeJob', {'id': job.id});
      await app.push(Paths.riderJob(job.id));
      await app.say('I am at the counter');
      server.pause = const Duration(seconds: 3);
      await app.type(app.order(job.id).pickupCode!);
      expect(app.order(job.id).status, OrderStatus.packed);
      app.router.pop();
      await app.settle(5000);
      expect(app.order(job.id).status, OrderStatus.pickedUp);
      expect(app.shows('Ride to Meenakshi'), isTrue, reason: 'the card on the first page knows');
    });

    testWidgets('waits at the counter while the shop packs', (tester) async {
      final app = await _ride(tester);
      final job = app.upiJob;
      app.as(_me, 'takeJob', {'id': job.id});
      await app.push(Paths.riderJob(job.id));
      expect(app.shows('Being packed, ${job.packedCount} of ${job.lines.length} done'), isTrue);
      await app.say('I am at the counter');
      expect(app.shows('Nearly ready'), isTrue);
      expect(find.byType(CodeInput), findsNothing);
      app.pack(job.id);
      await app.settle();
      expect(app.shows('Enter the pickup code'), isTrue);
      expect(find.byType(CodeInput), findsOneWidget);
      await app.settle(4000);
    });

    testWidgets('can be given back until it is collected', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob);
      await app.push(Paths.riderJob(job.id));
      await app.say('Give this job back');
      await app.say('Go back');
      expect(app.order(job.id).rider!.id, _me);
      await app.say('Give this job back');
      await app.say('Give it back');
      final given = app.order(job.id);
      expect(given.rider, isNull);
      expect(given.declinedBy, [_me]);
      expect(app.path, Paths.riderHome);
      await app.settle(4000);
    });

    testWidgets('when nobody opens the bag goes back, and the trip is paid', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.place(tip: 20), OrderStatus.arrived);
      final earned = app.balance(LedgerKind.earning);
      final links = _watchLinks();
      await app.push(Paths.riderJob(job.id));
      await app.say('Cannot deliver');
      expect(find.textContaining('still paid ${job.riderPay} for the trip'), findsOneWidget);
      await app.say('Nobody opens the door');
      await app.say('Bring it back');
      final back = app.order(job.id);
      expect((back.status, back.cancelReason), (OrderStatus.returned, 'Nobody opens the door'));
      expect(app.balance(LedgerKind.earning), earned + job.riderPay, reason: 'without the tip');
      expect(app.shows('You are paid ${job.riderPay} for the trip'), isTrue);
      await app.say('Directions to the pharmacy');
      expect(links, hasLength(1));
      await app.settle(4000);
    });

    testWidgets('that came back stays on the first page until it is unpacked', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob, OrderStatus.arrived);
      app.as(_me, 'failDelivery', {'id': job.id, 'reason': 'Nobody opens the door'});
      await app.settle();
      final words = 'Bring ${job.number} back to the shop';
      await app.say(words);
      expect(app.shows('Give the closed bag to the shopkeeper'), isTrue);
      app.as(_shop, 'bagIsBack', {'id': job.id, 'waste': <String>[]});
      await app.settle();
      expect(app.shows('Thank you, all here'), isTrue);
      await app.say('Done');
      expect(app.path, Paths.riderHome);
      expect(app.shows(words), isFalse);
      await app.settle(4000);
    });

    testWidgets('that the shop cancels says so', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob);
      await app.push(Paths.riderJob(job.id));
      app.as(_shop, 'cancelOrder', {'id': job.id, 'reason': 'Customer asked'});
      await app.settle();
      expect(app.shows('This order was cancelled'), isTrue);
      await app.settle(4000);
      await app.say('Back to Drive');
      expect(app.path, Paths.riderHome);
    });

    testWidgets('that goes to another rider is no longer here', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob);
      await app.push(Paths.riderJob(job.id));
      app.as(_shop, 'assignRider', {'id': job.id, 'riderId': _other});
      await app.settle();
      expect(app.shows('This job is no longer yours'), isTrue);
      await app.push(Paths.riderJob('ord_nothing'));
      expect(app.shows('This job is no longer yours'), isTrue);
      await app.settle(4000);
    });

    testWidgets('calls, chats and directions are one tap away', (tester) async {
      final app = await _ride(tester, prepare: _realPhones);
      final job = app.take(app.cashJob, OrderStatus.pickedUp), links = _watchLinks();
      await app.push(Paths.riderJob(job.id));
      // On the road nobody wants to look for them, so all three are there without scrolling.
      await tester.tap(find.widgetWithText(CapsuleButton, 'Directions').hitTestable());
      await app.settle();
      expect('${links.single}', contains('${job.address!.at.lat}'));
      await tester.tap(beside('Call Meenakshi Iyer').hitTestable());
      await app.settle();
      expect(links.last.scheme, 'tel');
      await tester.tap(beside('Chat about ${job.number}').hitTestable());
      await app.settle();
      expect(app.path, startsWith('/chat/'));

      // And when nobody opens the door.
      app.router.pop();
      app.as(_me, 'arrive', {'id': job.id});
      await app.settle();
      await app.say('Call');
      expect(links.where((l) => l.scheme == 'tel'), hasLength(2));
    });

    testWidgets('works out the change for any amount', (tester) async {
      final app = await _ride(tester, size: const Size(320, 640));
      final job = app.take(app.cashJob, OrderStatus.arrived);
      await app.push(Paths.riderJob(job.id));
      Money change() => tester.widget<RollingMoney>(find.byType(RollingMoney)).value;
      await app.say('₹400');
      expect(change(), Money.of(59));
      // On a phone this small it would unfold behind the button.
      final button = tester.getRect(find.widgetWithText(CapsuleButton, 'I have the cash'));
      expect(tester.getRect(find.byType(RollingMoney)).bottom, lessThan(button.top));

      await app.say('Other');
      expect(find.byType(RollingMoney), findsNothing);
      await tester.enterText(find.byType(TextField), '300');
      await app.settle();
      expect(app.shows('Still missing'), isTrue);
      expect(change(), Money.of(41));
      await tester.enterText(find.byType(TextField), '345');
      await app.settle();
      expect(app.shows('Give back'), isTrue);
      expect(change(), Money.of(4));
    });

    testWidgets('fits a small phone with very large letters', (tester) async {
      final app = await _ride(tester, size: const Size(320, 640), text: 2);
      final job = app.take(app.cashJob);
      app.write(_shop, job.id, 'It is ready. The pickup code is ${job.pickupCode}.');
      await app.push(Paths.riderJob(job.id));
      // One below the other, and the count of new messages still has room.
      await app.reveal(find.widgetWithText(CapsuleButton, 'Chat'));
      expect(app.shows('1'), isTrue);
      expect(
        tester.getRect(find.widgetWithText(CapsuleButton, 'Call')).bottom,
        lessThan(tester.getRect(find.widgetWithText(CapsuleButton, 'Chat')).top),
      );
      await tester.tap(find.widgetWithText(CapsuleButton, 'I am at the counter'));
      await app.settle();
      await app.say('Use ${job.pickupCode}');
      await app.settle(1800);
      app.write(job.customer.id, job.id, 'Please ring twice.');
      await app.settle(4000);
      await app.say('I am already there');
      await app.swipe();
      await app.say('I have the cash');
      await app.type(job.deliveryCode!);
      await app.settle(6000);
      expect(app.order(job.id).status, OrderStatus.delivered);
      await app.say('Done');
      expect(app.path, Paths.riderHome);
    });

    testWidgets('two bags are collected in one go, and ridden to the first door', (tester) async {
      final app = await _ride(tester);
      final first = app.take(app.cashJob), second = app.take(app.upiJob);
      await app.push(Paths.riderJob(first.id));
      await app.say('I am at the counter');
      expect(app.order(first.id).riderHereAt, isNotNull);
      expect(app.order(second.id).riderHereAt, isNotNull, reason: 'they are there for both');
      expect(find.textContaining('They know you are here.'), findsOne);
      expect(find.textContaining(', bag 1 of 2'), findsOne);

      await app.type(first.pickupCode!);
      expect(app.path, Paths.riderJob(second.id));
      expect(app.shows('One more bag'), isTrue);
      expect(find.textContaining('${second.number}, '), findsWidgets);
      expect(find.textContaining(', bag 2 of 2'), findsOne);
      expect(find.byType(CodeInput), findsOneWidget);

      await app.type(second.pickupCode!);
      expect(app.path, Paths.riderJob(first.id));
      expect(app.shows('Ride to Meenakshi'), isTrue);
      expect(find.textContaining(', stop 1 of 2'), findsOne);
      expect(find.byType(BagTag), findsNothing);

      // Whoever carries two has to find the right one at the door.
      await app.say('I am already there');
      await app.swipe();
      Finder tag(String words) =>
          find.descendant(of: find.byType(BagTag), matching: find.text(words));
      expect(tag(first.number), findsOne);
      expect(tag('${first.units} packs'), findsOne);
      await app.say('I have the cash');
      expect(tag(first.number), findsOne);
      await app.type(first.deliveryCode!);
      await app.settle(5000);
      await app.say('Next: ride to ${second.customer.name.split(' ').first}');
      expect(app.path, Paths.riderJob(second.id));
      expect(find.textContaining('stop 1 of'), findsNothing, reason: 'it is the only one now');
      app.router.pop();
      await app.settle();
      expect(app.path, Paths.riderHome);
    });

    testWidgets('a bag that takes too long stays behind', (tester) async {
      final app = await _ride(tester);
      final first = app.take(app.cashJob), slow = app.upiJob;
      app.as(_me, 'takeJob', {'id': slow.id});
      await app.push(Paths.riderJob(slow.id));
      await app.say('I am at the counter');
      expect(app.shows('Nearly ready'), isTrue);
      // The other one is on the counter already.
      await app.say('Take ${first.number} first');
      expect(app.path, Paths.riderJob(first.id));
      await app.type(first.pickupCode!);
      expect(app.path, Paths.riderJob(slow.id));
      expect(app.shows('Nearly ready'), isTrue);
      await app.say('Ride without it');
      expect(app.path, Paths.riderJob(first.id));
      expect(app.shows('Ride to Meenakshi'), isTrue);
      expect(app.order(slow.id).rider!.id, _me);
    });

    testWidgets('that is for tonight does not come along this morning', (tester) async {
      final app = await _ride(tester);
      final now = app.container.read(clockProvider)();
      final evening = DateTime(now.year, now.month, now.day, 18);
      final job = app.take(app.cashJob);
      final late = app.place(
        slot: DeliverySlot(
          kind: SlotKind.scheduled,
          start: evening,
          end: evening.add(const Duration(hours: 2)),
        ),
      );
      app
        ..pack(late.id)
        ..take(app.order(late.id));
      await app.push(Paths.riderJob(job.id));
      await app.say('I am at the counter');
      expect(app.order(late.id).riderHereAt, isNotNull);
      expect(find.textContaining('bag 1 of'), findsNothing);
      await app.type(job.pickupCode!);
      expect(app.path, Paths.riderJob(job.id));
      expect(app.shows('Ride to Meenakshi'), isTrue);
    });

    testWidgets('with a recalled pack comes back, whatever is in the way', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob, OrderStatus.arrived);
      await app.push(Paths.riderJob(job.id));
      await app.say('I have the cash');
      final what = app.recall(job.id);
      await app.settle();
      expect(app.shows('Do not hand it over'), isTrue);
      expect(find.textContaining('The $what in it was recalled.'), findsOne);
      expect(find.byType(CodeInput), findsNothing);
      await app.say('Bring it back');
      final back = app.order(job.id);
      expect((back.status, back.cancelReason), (OrderStatus.returned, 'The shop called it back'));
      await app.settle(1000);
      expect(app.shows('Directions to the pharmacy'), isTrue);
    });

    testWidgets('with a recalled pack is not handed out before it is swapped', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob);
      await app.push(Paths.riderJob(job.id));
      app.recall(job.id);
      await app.say('I am at the counter');
      expect(app.shows('One pack is being changed'), isTrue);
      expect(find.byType(CodeInput), findsNothing);
      app.as(_shop, 'swapBatch', {'id': job.id, 'productId': job.lines.first.productId});
      await app.settle();
      expect(app.shows('Enter the pickup code'), isTrue);
      expect(find.byType(CodeInput), findsOneWidget);
    });

    testWidgets('is not paid while something is missing', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob, OrderStatus.arrived);
      await app.push(Paths.riderJob(job.id));
      expect(app.wakes('I have the cash'), isTrue);
      await app.say('Other');
      await tester.enterText(find.byType(TextField), '300');
      await app.settle();
      expect(app.shows('Still missing'), isTrue);
      expect(app.wakes('I have the cash'), isFalse);
      await tester.enterText(find.byType(TextField), '350');
      await app.settle();
      expect(app.wakes('I have the cash'), isTrue);
      await tester.enterText(find.byType(TextField), '300');
      await app.settle();
      await app.say('UPI');
      expect(app.wakes('They paid by UPI'), isTrue);
    });

    testWidgets('says when something belongs in the fridge', (tester) async {
      final app = await _ride(
        tester,
        prepare: (db) {
          final job = db
              .all(Col.orders)
              .firstWhere((o) => o.status == OrderStatus.packed && o.rider == null);
          final [first, ...rest] = job.lines;
          db.put(Col.orders, job.copyWith(lines: [first.copyWith(cold: true), ...rest]));
        },
      );
      final job = app.take(app.cashJob);
      await app.push(Paths.riderJob(job.id));
      expect(app.shows('Keep it cool'), isTrue);
      await app.reveal(find.textContaining(', from the fridge'));
      app.as(_me, 'pickUp', {'id': job.id, 'code': job.pickupCode});
      await app.settle();
      await app.reveal(find.text('Keep it cool'));
    });

    testWidgets('leads on to the next bag', (tester) async {
      final app = await _ride(tester);
      final first = app.take(app.cashJob, OrderStatus.arrived);
      final second = app.take(app.upiJob);
      await app.push(Paths.riderJob(first.id));
      await app.say('I have the cash');
      await app.type(first.deliveryCode!);
      await app.settle(5000);
      await app.say('Next: collect ${second.number}');
      expect(app.path, Paths.riderJob(second.id));
      expect(app.shows('Go to the pharmacy'), isTrue);
    });
  });

  group('the way to the door in the demo', () {
    testWidgets('rides by itself and offers to arrive at the door', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob, OrderStatus.pickedUp);
      await app.push(Paths.riderJob(job.id));
      expect(app.share, RideShare.demo);
      expect(app.shows('Demo ride'), isTrue);
      expect(find.byType(SwipeToConfirm), findsNothing);
      await app.settle(28000);
      final half = app.order(job.id).kmLeft;
      expect(half, inInclusiveRange(job.distanceKm * 0.35, job.distanceKm * 0.65));
      await app.settle(34000);
      expect(app.order(job.id).isNearDoor, isTrue);
      expect(app.shows('I have arrived'), isTrue);
      await app.swipe();
      expect(app.order(job.id).status, OrderStatus.arrived);
      expect(app.share, RideShare.off);
    });

    testWidgets('goes on where the app was opened somewhere else', (tester) async {
      final app = await _ride(tester, path: Paths.riderEarnings);
      final job = app.take(app.cashJob, OrderStatus.pickedUp);
      final before = app.order(job.id).riderAt;
      await app.settle(6000);
      expect(app.path, Paths.riderEarnings);
      expect(app.order(job.id).riderAt, isNot(before));
    });

    testWidgets('goes on behind other pages and rests with the app', (tester) async {
      final app = await _ride(tester);
      final job = app.take(app.cashJob, OrderStatus.pickedUp);
      GeoPoint at() => app.order(job.id).riderAt!;
      await app.settle(4000);
      await app.push(Paths.notices);
      var before = at();
      await app.settle(6000);
      expect(at(), isNot(before));

      void life(AppLifecycleState state) => tester.binding.handleAppLifecycleStateChanged(state);
      life(AppLifecycleState.inactive);
      life(AppLifecycleState.hidden);
      life(AppLifecycleState.paused);
      before = at();
      await tester.pump(const Duration(seconds: 10));
      expect(at(), before);
      life(AppLifecycleState.hidden);
      life(AppLifecycleState.inactive);
      life(AppLifecycleState.resumed);
      await app.settle(6000);
      expect(at(), isNot(before));
    });
  });

  group('the way to the door for real', () {
    late _Phone phone;
    setUp(() {
      final was = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = phone = _Phone();
      addTearDown(() => GeolocatorPlatform.instance = was);
    });

    /// On the road with a bag, at a pharmacy that has a server. The rider has been [told] on an
    /// earlier ride what happens to their location.
    Future<(TestApp, _Server, Order)> onTheRoad(WidgetTester tester, {bool told = true}) async {
      final app = await _ride(tester);
      final server = await app.connect();
      if (told) app.container.read(myStoreProvider).write('told-about-location', 'yes');
      final job = app.cashJob;
      for (final (method, args) in [
        ('takeJob', <String, Object?>{}),
        ('pickUp', {'code': app.order(job.id).pickupCode}),
      ]) {
        await server.call(method, {'id': job.id, ...args});
      }
      await app.push(Paths.riderJob(job.id));
      return (app, server, app.order(job.id));
    }

    /// Comes back to the app from the phone's settings, where the rider allowed it.
    Future<void> allowInSettings(TestApp app) async {
      phone.allowed = LocationPermission.whileInUse;
      app.tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await app.settle();
    }

    testWidgets('the customer sees every position, at most every 4 seconds', (tester) async {
      final (app, server, job) = await onTheRoad(tester);
      expect(app.share, RideShare.on);
      expect(app.shows('Demo ride'), isFalse);
      expect(phone.asked, 0, reason: 'already allowed');
      GeoPoint spot(int i) => job.address!.at.lerp(app.all.shop.at, 1 - i / 100);
      for (var i = 1; i <= 24; i++) {
        phone.move(spot(i));
        await app.settle(1000);
      }
      expect(server.moves.length, inInclusiveRange(5, 7));
      expect(app.order(job.id).riderAt!.kmTo(spot(24)), lessThan(0.1));
      // A guess that may be streets away helps nobody.
      final before = server.moves.length;
      phone.move(app.all.shop.at, accuracy: 600);
      await app.settle(5000);
      expect(server.moves.length, lessThanOrEqualTo(before + 1));
      expect(server.moves.last.kmTo(app.all.shop.at), greaterThan(0.1));
    });

    testWidgets('it stops the moment the rider is there', (tester) async {
      final (app, server, job) = await onTheRoad(tester);
      expect(phone.listening, isTrue);
      phone.move(job.address!.at);
      await app.settle();
      expect(app.shows('I have arrived'), isTrue);
      await app.swipe();
      expect(app.order(job.id).status, OrderStatus.arrived);
      expect(phone.listening, isFalse);
      expect(app.share, RideShare.off);
      final sent = server.moves.length;
      await app.settle(9000);
      expect(server.moves, hasLength(sent));
    });

    testWidgets('a position that cannot be sent is dropped', (tester) async {
      final (app, server, job) = await onTheRoad(tester);
      final shop = app.all.shop.at, door = job.address!.at;
      server.offline = true;
      for (var i = 1; i <= 4; i++) {
        phone.move(shop.lerp(door, i / 10));
        await app.settle(4100);
      }
      expect(server.moves, hasLength(4));
      server.offline = false;
      await app.settle(9000);
      expect(server.moves, hasLength(4), reason: 'old news is not sent later');
      phone.move(shop.lerp(door, 0.6));
      await app.settle(500);
      expect(app.order(job.id).riderAt!.kmTo(shop.lerp(door, 0.6)), lessThan(0.001));
    });

    testWidgets('it says what happens to the location before the phone asks', (tester) async {
      phone.allowed = LocationPermission.denied;
      final (app, _, job) = await onTheRoad(tester, told: false);
      expect(app.share, RideShare.ask);
      expect(phone.asked, 0);
      expect(app.shows('Let Meenakshi see you coming'), isTrue);
      expect(
        app.shows(
          'Upchaar collects your location and sends it to the pharmacy, so that Meenakshi can '
          'follow this delivery on the map, even when the app is closed or not in use. Only while '
          'you carry this order. It stops when you arrive.',
        ),
        isTrue,
      );
      expect(app.shows('Not now'), defaultTargetPlatform == TargetPlatform.android);
      await app.say('Continue');
      expect(phone.asked, 1);
      expect(phone.listening, isTrue);
      expect(app.shows('Let Meenakshi see you coming'), isFalse);
      expect(app.shows('Directions'), isTrue);
      expect(app.order(job.id).status, OrderStatus.pickedUp);
    }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

    testWidgets('a phone that was allowed for something else follows nobody who has not read it', (
      tester,
    ) async {
      final (app, server, job) = await onTheRoad(tester, told: false);
      expect(app.share, RideShare.ask);
      expect(phone.streams, isEmpty);
      await app.say('Continue');
      expect(app.share, RideShare.on);
      expect(phone.listening, isTrue);

      // Once is enough.
      server.as(_shop, 'failDelivery', {'id': job.id, 'reason': 'Customer called'});
      final next = app.upiJob;
      server.as(_me, 'takeJob', {'id': next.id});
      app.pack(next.id);
      server.as(_me, 'pickUp', {'id': next.id, 'code': app.order(next.id).pickupCode});
      await app.push(Paths.riderJob(next.id));
      expect(app.share, RideShare.on);
      expect(app.shows('Directions'), isTrue);
    });

    testWidgets('the question of an iPhone has told riders already', (tester) async {
      final (app, _, _) = await onTheRoad(tester, told: false);
      expect(app.share, RideShare.on);
      expect(app.shows('Continue'), isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the rider may keep it to themselves', (tester) async {
      phone.allowed = LocationPermission.denied;
      final (app, _, job) = await onTheRoad(tester);
      await app.say('Not now');
      expect(phone.asked, 0);
      expect(app.shows('Let Meenakshi see you coming'), isFalse);
      await app.say('I am already there');
      await app.swipe();
      expect(app.order(job.id).status, OrderStatus.arrived);
    });

    for (final (system, no) in const [
      (TargetPlatform.android, LocationPermission.denied),
      (TargetPlatform.iOS, LocationPermission.deniedForever),
    ]) {
      testWidgets('after a no to the phone they ride on as well', (tester) async {
        phone
          ..allowed = LocationPermission.denied
          ..afterAsking = no;
        final (app, server, job) = await onTheRoad(tester, told: false);
        await app.say('Continue');
        expect(phone.asked, 1);
        expect(app.shows('Let Meenakshi see you coming'), isFalse);
        expect(app.shows('Open settings'), isFalse);
        expect(app.shows('Location is blocked for this app.'), isFalse);
        expect(app.shows('Directions'), isTrue);
        await app.say('I am already there');
        await app.swipe();
        expect(app.order(job.id).status, OrderStatus.arrived);
        expect(phone.streams, isEmpty);
        expect(server.moves, isEmpty);
      }, variant: TargetPlatformVariant.only(system));
    }

    testWidgets('a question that never gets an answer holds nobody up', (tester) async {
      phone
        ..allowed = LocationPermission.denied
        ..answers = false;
      final (app, _, job) = await onTheRoad(tester, told: false);
      await app.say('Continue');
      expect(app.shows('Let Meenakshi see you coming'), isTrue);
      await app.say('Continue');
      expect(phone.asked, 1, reason: 'Android would lose the answer to the first question');
      expect(app.shows('Let Meenakshi see you coming'), isFalse);
      expect(app.shows('Directions'), isTrue);
      await app.say('I am already there');
      await app.swipe();
      expect(app.order(job.id).status, OrderStatus.arrived);
    }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

    testWidgets('at the door nobody is asked any more', (tester) async {
      final (app, server, job) = await onTheRoad(tester, told: false);
      expect(app.shows('Let Meenakshi see you coming'), isTrue);
      server.as(_me, 'moveRider', {'at': job.address!.at.toJson(), 'heading': 0});
      await app.settle();
      expect(app.shows('I have arrived'), isTrue);
      expect(app.shows('Let Meenakshi see you coming'), isFalse);
      expect(app.share, RideShare.ask, reason: 'the next ride can ask again');
    });

    testWidgets('a phone that no longer asks leads to its settings', (tester) async {
      phone
        ..allowed = LocationPermission.denied
        ..afterAsking = LocationPermission.deniedForever;
      final (app, _, _) = await onTheRoad(tester);
      await app.say('Continue');
      expect(app.shows('Directions'), isTrue, reason: 'nobody has to wait for it');
      expect(app.shows('Location is blocked for this app.'), isTrue);
      await tester.tap(find.text('Settings'));
      expect(phone.opened, ['app']);
      await allowInSettings(app);
      expect(app.share, RideShare.on);
      expect(phone.listening, isTrue);
    });

    testWidgets('an iPhone that was told no leads to its settings', (tester) async {
      phone.allowed = LocationPermission.deniedForever;
      final (app, _, _) = await onTheRoad(tester);
      expect(app.share, RideShare.blocked);
      expect(app.shows('Upchaar may not see your location'), isTrue);
      expect(app.shows('Not now'), isTrue);
      await app.say('Open settings');
      expect(phone.opened, ['app']);
      expect(phone.asked, 0);
      await allowInSettings(app);
      expect(app.share, RideShare.on);
      expect(phone.listening, isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('location that is turned off can be turned on', (tester) async {
      phone.on = false;
      final (app, _, _) = await onTheRoad(tester);
      expect(app.shows('Location is turned off'), isTrue);
      await app.say('Turn on location');
      expect(phone.opened, ['location']);
      expect(app.share, RideShare.on);
      // Turned off again on the way, and back on.
      phone.on = false;
      phone.streams.last.addError(const LocationServiceDisabledException());
      await app.settle();
      expect(app.share, RideShare.noLocation);
      phone.on = true;
      await app.settle(5500);
      expect(app.share, RideShare.on);
    });

    testWidgets('it goes on behind a maps app, but only starts in ours', (tester) async {
      final (app, server, job) = await onTheRoad(tester);
      void life(AppLifecycleState state) => tester.binding.handleAppLifecycleStateChanged(state);
      life(AppLifecycleState.inactive);
      life(AppLifecycleState.hidden);
      life(AppLifecycleState.paused);
      phone.move(job.address!.at);
      await tester.pump(const Duration(seconds: 1));
      expect(server.moves, hasLength(1));

      // The shop closes this one and hands over another while the app is out of sight.
      server.as(_shop, 'failDelivery', {'id': job.id, 'reason': 'Customer called'});
      await tester.pump(const Duration(seconds: 1));
      expect(phone.listening, isFalse);
      final next = app.upiJob;
      server.as(_shop, 'assignRider', {'id': next.id, 'riderId': _me});
      app.pack(next.id);
      server.as(_me, 'pickUp', {'id': next.id, 'code': app.order(next.id).pickupCode});
      await tester.pump(const Duration(seconds: 1));
      expect(phone.streams, hasLength(1));
      life(AppLifecycleState.hidden);
      life(AppLifecycleState.inactive);
      life(AppLifecycleState.resumed);
      await app.settle();
      expect(phone.streams, hasLength(2));
      await app.settle(4000);
    });

    test('the phone is told how to follow a ride', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final android = followSettings('P-1042') as AndroidSettings;
      final notice = android.foregroundNotificationConfig!;
      expect(android.accuracy, LocationAccuracy.bestForNavigation);
      expect((android.distanceFilter, android.intervalDuration), (25, const Duration(seconds: 4)));
      expect(notice.notificationTitle, 'Sharing your location for P-1042');
      expect(notice.notificationChannelName, 'Deliveries under way');
      expect(notice.notificationIcon.name, 'ic_notification');
      expect(notice.notificationIcon.defType, 'drawable');
      expect((notice.enableWakeLock, notice.setOngoing), (true, true));

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final ios = followSettings('P-1042') as AppleSettings;
      expect(ios.activityType, ActivityType.automotiveNavigation);
      expect(ios.allowBackgroundLocationUpdates, isTrue);
      expect(ios.showBackgroundLocationIndicator, isTrue);
      expect(ios.pauseLocationUpdatesAutomatically, isFalse);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('for gloves and sunlight', () {
    for (final dark in [false, true]) {
      testWidgets('everything is large, named and easy to read, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        // On a phone of this length no words lie halfway behind the tabs, where nobody reads them.
        const size = Size(390, 932);
        final app = await _ride(tester, prepare: _realPhones, dark: dark, size: size);
        Future<void> check(String where) async {
          for (final guideline in [
            androidTapTargetGuideline,
            labeledTapTargetGuideline,
            textContrastGuideline,
          ]) {
            await expectLater(tester, meetsGuideline(guideline), reason: where);
          }
        }

        await check('offers');
        for (final path in [Paths.riderEarnings, Paths.riderTrips, Paths.riderAccount]) {
          await app.go(path);
          await app.settle();
          await check(path);
        }
        final job = app.take(app.cashJob);
        await app.go(Paths.riderHome);
        await app.settle(5000);
        await check('the job on the first page');
        await app.push(Paths.riderJob(job.id));
        await check('to the pharmacy');
        app.write(_shop, job.id, 'The pickup code is ${job.pickupCode}.');
        await app.settle(5000);
        await app.say('I am at the counter');
        await check('the pickup code');
        await app.say('Use ${job.pickupCode}');
        await app.settle(1800);
        await check('on the road');
        await app.settle(62000);
        expect(app.shows('I have arrived'), isTrue);
        await check('nearly there');
        await app.swipe();
        await check('cash');
        // Without scrolling to it first, which would leave the title halfway into the bar.
        await tester.tap(find.text('₹400'));
        await app.settle();
        await check('the change');
        await app.press(find.text('UPI'));
        await check('UPI');
        await app.say('Cannot deliver');
        await check('reasons');
        await tester.tapAt(const Offset(195, 40));
        await app.settle();
        await app.say('They paid by UPI');
        await check('the door code');
        await app.type(job.deliveryCode!);
        await app.settle(6000);
        await check('done');
        await app.say('Done');
        app.as(_me, 'setOnline', {'online': false});
        await app.settle(4000);
        await check('offline');
        semantics.dispose();
      });
    }
  });

  group('earnings', () {
    testWidgets('show what is owed, week by week and day by day', (tester) async {
      final app = await _ride(tester, path: Paths.riderEarnings);
      final pay = app.balance(LedgerKind.earning), cash = app.balance(LedgerKind.cash);
      expect(find.bySemanticsLabel(RegExp('^You get $pay')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^You hand in $cash')), findsOneWidget);
      expect(app.shows('This week'), isTrue);
      Money total() =>
          tester.widgetList<RollingMoney>(find.byType(RollingMoney)).elementAt(2).value;
      Money inWeek(DateTime monday) => Money.sum([
        for (final o in app.all.all(Col.orders))
          if (o.rider?.id == _me && o.isTrip && mondayOf(o.endedAt) == monday) o.earned,
      ]);
      expect(total(), inWeek(DateTime(2026, 6, 15)));
      expect(tester.widget<BarChart>(find.byType(BarChart)).points, hasLength(7));

      await app.press(round('The week before'));
      expect(app.shows('Last week'), isTrue);
      expect(total(), inWeek(DateTime(2026, 6, 8)));
      await app.press(round('The week before'));
      expect(app.shows('1 Jun to 7 Jun'), isTrue);
      await app.press(round('The week after'));
      await app.press(round('The week after'));
      expect(tester.widget<RoundButton>(round('The week after')).onTap, isNull);

      final today = app.tripsToday;
      expect(today, isNotEmpty);
      await app.press(row('Today'));
      expect(find.byType(TripRow), findsNWidgets(today.length));
      expect(find.widgetWithText(TripRow, today.first.areaName), findsWidgets);
    });

    testWidgets('change while the page is open', (tester) async {
      final app = await _ride(tester, path: Paths.riderEarnings);
      final pay = app.balance(LedgerKind.earning), cash = app.balance(LedgerKind.cash);
      app
        ..as(_shop, 'payRider', {'riderId': _me, 'amount': pay.minor})
        ..as(_shop, 'settleCash', {'riderId': _me, 'amount': cash.minor - 2800});
      await app.settle();
      expect(find.bySemanticsLabel(RegExp('^You get ₹0. Everything is paid out')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^You hand in ₹28')), findsOneWidget);
      await app.press(find.textContaining('Show all'));
      expect(app.shows('$pay'), isTrue);
      expect(find.text('Handed to Ravi'), findsWidgets);
      await app.settle(4000);
    });

    testWidgets('explain themselves before the first trip', (tester) async {
      final app = await _ride(tester, path: Paths.riderEarnings, prepare: _firstDay);
      expect(app.shows('No trips'), isTrue);
      expect(round('The week before'), findsNothing);
      expect(find.textContaining('it is written down here'), findsOneWidget);
      await app.go(Paths.riderTrips);
      expect(app.shows('No trips yet'), isTrue);
      await app.say('See the offers');
      expect(app.path, Paths.riderHome);
      await app.go(Paths.riderAccount);
      expect(app.shows('New'), isTrue);
    });
  });

  group('trips', () {
    /// The newest one that a customer gave stars for.
    Order rated(TestApp app) => app.all
        .all(Col.orders)
        .where((o) => o.rider?.id == _me && o.rating != null)
        .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

    testWidgets('are kept by day, without who they were for', (tester) async {
      final app = await _ride(tester, path: Paths.riderTrips);
      final trip = rated(app);
      expect(app.shows('Today'), isTrue);
      expect(app.shows('Yesterday'), isTrue);
      await app.say(trip.areaName);
      expect(app.shows('Trip ${trip.number}'), isTrue);
      expect(find.byType(StarRating), findsOneWidget);
      final page = app.words;
      for (final secret in [
        trip.customer.name.split(' ').first,
        trip.address!.line1,
        for (final line in trip.lines) line.name,
      ]) {
        expect(page, isNot(contains(secret)));
      }
    });

    testWidgets('end with how far back they go', (tester) async {
      final app = await _ride(tester, path: Paths.riderTrips);
      final list = find.byType(CustomScrollView).last;
      for (var i = 0; i < 60; i++) {
        if (find.textContaining('last 100 days').evaluate().isNotEmpty) break;
        await tester.drag(list, const Offset(0, -700));
        await app.settle(100);
      }
      expect(find.text('These are your trips of the last 100 days.'), findsOneWidget);
    });

    testWidgets('open as a page from a message', (tester) async {
      final app = await _ride(tester);
      final trip = rated(app);
      await app.push(Paths.riderJob(trip.id));
      expect(app.shows('Trip ${trip.number}'), isTrue);
      expect(app.shows('${trip.riderPay}'), isTrue);
    });
  });

  group('account', () {
    testWidgets('leads everywhere', (tester) async {
      final app = await _ride(tester, path: Paths.riderAccount);
      expect(app.shows('4.5'), isTrue);
      expect(app.shows('KA 03 DEMO 1'), isTrue);
      for (final (title, path) in [
        ('Notifications', Paths.notices),
        ('Settings', Paths.settings),
      ]) {
        await app.press(row(title));
        expect(app.path, path);
        app.router.pop();
        await app.settle();
      }
      await app.press(find.text('Scooter'));
      expect(app.path, Paths.profile);
      app.router.pop();
      await app.settle();
      await app.press(row('Papers to carry'));
      expect(app.shows('Driving licence'), isTrue);
    });

    testWidgets('help calls the pharmacy, and writes about the job', (tester) async {
      final app = await _ride(tester, path: Paths.riderAccount, prepare: _realPhones);
      final job = app.take(app.cashJob), links = _watchLinks();
      await app.settle();
      await app.press(row('Help'));
      await app.say('Call the pharmacy');
      expect(links.single.scheme, 'tel');
      await app.say('Write to the pharmacy');
      await app.say('Send');
      expect(app.shows('Write a few words about what happened.'), isTrue);
      await tester.enterText(find.byType(TextField), 'The gate is locked. Nobody answers.');
      await app.settle();
      await app.say('Send');
      final ticket = app.all.all(Col.threads).last;
      expect(ticket.kind, ThreadKind.support);
      expect((ticket.subject, ticket.topic), ('The gate is locked', 'Delivery'));
      expect(ticket.orderId, job.id);
      expect(app.path, Paths.chat(ticket.id));
      app.router.pop();
      await app.settle();
      await app.press(row('Help'));
      expect(app.shows('The gate is locked'), isTrue);
    });

    testWidgets('a message to the pharmacy needs no real sentence', (tester) async {
      final app = await _ride(tester, path: Paths.riderAccount, prepare: _realPhones);
      for (final (words, subject) in [
        ('?', '?'),
        ('Rs. 50 is missing. Who has it?', 'Rs. 50 is missing'),
        ('Help! My scooter broke down.\nI am at the lake.', 'Help! My scooter broke down'),
        ('No petrol', 'No petrol'),
      ]) {
        await app.press(row('Help'));
        await app.say('Write to the pharmacy');
        await tester.enterText(find.byType(TextField), words);
        await app.settle();
        await app.say('Send');
        final ticket = app.all.all(Col.threads).last;
        expect((ticket.subject, ticket.messages.single.text), (subject, words));
        app.router.pop();
        await app.settle();
      }
    });

    testWidgets('nobody signs out with a bag on the scooter', (tester) async {
      final app = await _ride(tester, path: Paths.riderAccount);
      final job = app.take(app.cashJob, OrderStatus.pickedUp);
      await app.settle();
      await app.reveal(row('You can sign out later'));
      expect(find.text('You carry ${job.number}. Deliver it first.'), findsOneWidget);
      expect(app.shows('Sign out'), isFalse);
      await app.say('You can sign out later');
      expect(app.path, Paths.riderJob(job.id));
    });

    testWidgets('a job that waits is worth a question', (tester) async {
      final app = await _ride(tester, path: Paths.riderAccount);
      final job = app.take(app.cashJob);
      await app.settle();
      await app.say('Sign out');
      expect(find.textContaining('${job.number} is still waiting for you'), findsOneWidget);
      await app.say('Stay');
      expect(app.container.read(sessionProvider), isNotNull);
      app.as(_me, 'passJob', {'id': job.id});
      await app.settle();
      await app.say('Sign out');
      await app.settle(2000);
      expect(app.container.read(sessionProvider), isNull);
      expect(app.all.get(Col.users, _me).rider!.online, isFalse, reason: 'nobody counts on them');
    });
  });

  group('the sums', () {
    test('the time to a door, also for somebody who is late', () {
      final now = DateTime(2026, 6, 18, 11, 20), db = buildDemoWorld(now).db;
      final job = db.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
      int left(int planned, GeoPoint at) => job
          .copyWith(
            status: OrderStatus.pickedUp,
            eta: () => now.add(Duration(minutes: planned)),
            riderAt: () => at,
          )
          .minutesLeft(now);
      final road = (rideTime(job.distanceKm).inSeconds / 60).round();
      expect(road, 12);
      expect(left(road, db.shop.at), road);
      expect(left(road + 15, db.shop.at), road + 15, reason: 'another door comes first');
      expect(left(-40, db.shop.at), road - 1, reason: 'the road is no shorter for it');
      expect(left(-40, job.address!.at), 1);
    });

    test('weeks to look back on', () {
      final thursday = DateTime(2026, 6, 18, 11);
      expect(mondayOf(thursday), DateTime(2026, 6, 15));
      expect(weeksBack(const [], thursday), 0);
      expect(weeksBack([DateTime(2026, 6, 15)], thursday), 0);
      expect(weeksBack([DateTime(2026, 6, 14), DateTime(2026, 6, 16)], thursday), 1);
      expect(weeksBack([DateTime(2026, 5, 31)], thursday), 3);
    });
  });
}

/// Numbers that a phone would dial. Those of the demo belong to nobody.
void _realPhones(Db db) {
  db.put(Col.settings, db.shop.copyWith(phone: '080 2345 6789'));
  for (final o in db.all(Col.orders).toList()) {
    db.put(Col.orders, o.copyWith(address: () => o.address?.copyWith(phone: '55501 12345')));
  }
}

/// A rider who starts today.
void _firstDay(Db db) {
  for (final o in db.all(Col.orders).toList()) {
    if (o.rider?.id == _me) db.remove(Col.orders, o.id);
  }
  for (final e in db.all(Col.ledger).toList()) {
    if (e.userId == _me) db.remove(Col.ledger, e.id);
  }
  final me = db.get(Col.users, _me);
  db.put(
    Col.users,
    me.copyWith(rider: () => const RiderInfo(vehicle: VehicleType.scooter, online: true)),
  );
}
