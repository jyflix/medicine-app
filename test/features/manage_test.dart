import 'dart:async' show TimeoutException;
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart' show CustomSemanticsAction, SemanticsAction, SemanticsNode;
import 'package:flutter_map/flutter_map.dart' show FlutterMap;
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/format.dart' show weekdayLabel;
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/features/admin/admin_paths.dart';
import 'package:pharmacy/features/admin/manage/audience.dart';
import 'package:pharmacy/features/admin/manage/audit_reads.dart';
import 'package:pharmacy/features/admin/manage/audit_words.dart';
import 'package:pharmacy/features/admin/manage/banner_list.dart';
import 'package:pharmacy/features/admin/manage/banner_paint.dart';
import 'package:pharmacy/features/admin/manage/capsule_slider.dart';
import 'package:pharmacy/features/admin/manage/coupon_card.dart';
import 'package:pharmacy/features/admin/manage/delivery_area.dart';
import 'package:pharmacy/features/admin/manage/live_ticket.dart';
import 'package:pharmacy/features/admin/manage/message_card.dart';
import 'package:pharmacy/features/admin/manage/money_card.dart';
import 'package:pharmacy/features/admin/manage/phones.dart';
import 'package:pharmacy/features/admin/manage/pin_map.dart';
import 'package:pharmacy/features/admin/manage/places.dart';
import 'package:pharmacy/features/admin/manage/review_facts.dart';
import 'package:pharmacy/features/admin/manage/settings_draft.dart';
import 'package:pharmacy/features/admin/manage/shop_card.dart';
import 'package:pharmacy/features/admin/manage/ticket_printer.dart';
import 'package:pharmacy/features/staff/coupon_words.dart';
import 'package:pharmacy/features/staff/desk.dart' show ticketsByStatusProvider;
import 'package:pharmacy/features/staff/review_card.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

const _shop = 'usr_ravi';

/// A moment in June 2026. The 18th, a Thursday, is today.
DateTime _at(int day, [int hour = 0, int minute = 0]) => DateTime(2026, 6, day, hour, minute);

/// Turns the demo into a shop that has just been set up on a server of its own.
void _firstDay(Db db) {
  for (final col in Col.values) {
    if (col == Col.categories) continue;
    for (final row in db.all(col).toList()) {
      if (row is AppUser && row.role == Role.admin) continue;
      db.remove(col, row.id);
    }
  }
  db.put(
    Col.settings,
    ShopSettings(
      id: 'shop',
      name: 'Corner Pharmacy',
      phone: '9876543210',
      addressLine: '',
      at: const GeoPoint(0, 0),
      open: false,
      deliveryFee: Money.of(30),
      freeDeliveryAbove: Money.of(500),
      riderBase: Money.of(25),
      riderPerKm: Money.of(8),
      updatedAt: _at(18, 9),
    ),
  );
}

/// Something that can be pressed, by what it says to a screen reader.
Finder named(String label) => find.byWidgetPredicate(
  (w) => (w is Pressable && w.label == label) || (w is CapsuleSwitch && w.label == label),
  description: 'the button "$label"',
);

/// The main action of a page or a question.
Finder button(String label) => find.widgetWithText(CapsuleButton, label);

/// Whether a button is waiting or says that it worked. A capsule or a tick stands where its
/// [words] were.
bool _ticked(WidgetTester tester, Finder words) =>
    tester.widget<Opacity>(find.ancestor(of: words, matching: find.byType(Opacity)).first).opacity <
    0.5;

/// What a screen reader stops at without having anything to say about it.
final _nameless = find.semantics.byPredicate((SemanticsNode node) {
  if (node.isMergedIntoParent) return false;
  final data = node.getSemanticsData();
  final control =
      data.hasAction(SemanticsAction.tap) ||
      data.hasAction(SemanticsAction.increase) ||
      data.flagsCollection.isExpanded != Tristate.none ||
      (data.customSemanticsActionIds?.isNotEmpty ?? false);
  return control && data.label.isEmpty;
}, describeMatch: (_) => 'controls without a name');

/// The phone of an owner who stands in the shop, with a will of its own about location.
final class _OwnersPhone extends GeolocatorPlatform {
  static const shop = GeoPoint(12.9352, 77.6245);

  bool on = true;
  LocationPermission allowed = LocationPermission.denied;
  LocationPermission afterAsking = LocationPermission.whileInUse;
  double accuracy = 9;
  bool lost = false;
  final opened = <String>[];

  @override
  Future<bool> isLocationServiceEnabled() async => on;

  @override
  Future<LocationPermission> checkPermission() async => allowed;

  @override
  Future<LocationPermission> requestPermission() async => allowed = afterAsking;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async => lost
      ? throw TimeoutException('No satellites in here')
      : Position(
          latitude: shop.lat,
          longitude: shop.lng,
          timestamp: _at(18),
          accuracy: accuracy,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );

  @override
  Future<bool> openLocationSettings() async {
    opened.add('location');
    return true;
  }

  @override
  Future<bool> openAppSettings() async {
    opened.add('app');
    return true;
  }
}

/// How many banners customers can swipe through at the moment.
int _showing(WidgetTester tester) =>
    tester.widget<BannerCarousel>(find.byType(BannerCarousel)).promos.length;

extension on TestApp {
  /// Lets [ms] pass in larger steps than [settle], which is enough for anything but a picture.
  Future<void> rest([int ms = 1000]) async {
    for (var t = 0; t < ms; t += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Scrolls until [what] is in the middle of the screen.
  Future<void> reach(Finder what) async {
    for (var i = 0; i < 30 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(AppPage).last, const Offset(0, -260));
      await rest(200);
    }
    if (Scrollable.maybeOf(tester.element(what.first)) == null) return;
    Scrollable.ensureVisible(tester.element(what.first), alignment: 0.45).ignore();
    await rest(100);
  }

  Future<void> press(Finder what) async {
    await reach(what);
    await tester.tap(what.first);
    await rest();
  }

  Future<void> pressText(String words) => press(find.text(words));

  Future<void> type(String field, String words) async {
    final target = find.widgetWithText(AppField, field);
    await reach(target);
    await tester.enterText(
      find.descendant(of: target.first, matching: find.byType(EditableText)),
      words,
    );
    await rest(300);
  }

  /// What stands in a field.
  String written(String field) => tester
      .widget<EditableText>(
        find.descendant(
          of: find.widgetWithText(AppField, field).first,
          matching: find.byType(EditableText),
        ),
      )
      .controller
      .text;

  /// Whether [words] are on the page.
  bool page(String words) => find.textContaining(words).evaluate().isNotEmpty;

  Future<void> back() async {
    await tester.tap(named('Back').last);
    await rest();
  }

  Coupon? coupon(String code) => all.all(Col.coupons).where((c) => c.code == code).firstOrNull;

  List<AuditEntry> get log => all.all(Col.audit).toList()..sort((a, b) => b.at.compareTo(a.at));
}

Future<TestApp> _admin(
  WidgetTester tester,
  String path, {
  void Function(Db db)? prepare,
  Size size = phone,
  double text = 1,
  bool lessMotion = false,
}) async {
  final app = await startApp(
    tester,
    role: Role.admin,
    path: Paths.adminMore,
    prepare: prepare,
    size: size,
    text: text,
    lessMotion: lessMotion,
  );
  if (path != Paths.adminMore) await app.push(path);
  return app;
}

/// A phone so tall that a whole page is on it.
const tall = Size(390, 3600);

void main() {
  group('coupon words', () {
    final now = _at(18, 11, 20);
    Coupon make({
      CouponKind kind = CouponKind.percent,
      int value = 20,
      Money? maxOff,
      Money minOrder = Money.zero,
      int perUser = 1,
      bool firstOrderOnly = false,
      String title = '',
      DateTime? from,
      DateTime? to,
      bool active = true,
    }) => Coupon(
      id: 'c',
      code: 'X',
      title: title,
      kind: kind,
      value: value,
      maxOff: maxOff,
      minOrder: minOrder,
      perUser: perUser,
      firstOrderOnly: firstOrderOnly,
      active: active,
      startsAt: from ?? _at(1),
      endsAt: to ?? _at(30, 23, 59),
    );

    testWidgets('the words written for the demo coupons are the ones on them', (tester) async {
      final app = await startApp(tester);
      for (final c in app.all.all(Col.coupons)) {
        expect(smallPrint(c), c.details, reason: c.code);
      }
    });

    test('suggests a code from the name', () {
      expect(suggestCode(make(title: 'Welcome offer')), 'WELCOME20');
      expect(suggestCode(make(title: 'The monsoon deal', value: 15)), 'MONSOON15');
      expect(suggestCode(make(title: 'Onam', kind: CouponKind.flat, value: 7500)), 'ONAM75');
      expect(
        suggestCode(make(title: 'Welcome offer'), taken: {'WELCOME20', 'WELCOME20B'}),
        'WELCOME20C',
      );
      final long = suggestCode(make(title: 'Congratulations everybody'));
      expect(long.length, lessThanOrEqualTo(16));
      expect(codeProblem(long, taken: {}), isNull);
      expect(codeProblem('AB', taken: {}), isNotNull);
      expect(codeProblem('AB 12', taken: {}), isNotNull);
    });

    test('examples are worked out like at the checkout', () {
      final shop = buildDemoWorld(now).db.shop;
      final capped = make(maxOff: Money.of(100), minOrder: Money.of(199));
      expect(exampleOf(capped, Money.of(150), shop).short, Money.of(49));
      expect(exampleOf(capped, Money.of(500), shop).saves, Money.of(100));
      expect(exampleOf(capped, Money.of(2000), shop).saves, Money.of(100));
      // 20% off ₹350 leaves less than free delivery needs, so the fee comes back.
      final cut = exampleOf(make(), Money.of(350), shop);
      expect(cut.losesFreeDelivery, isTrue);
      expect(cut.saves, Money.of(70) - shop.deliveryFee);
      final free = make(kind: CouponKind.freeDelivery, value: 0);
      expect(exampleOf(free, Money.of(200), shop).saves, shop.deliveryFee);
      expect(exampleOf(free, Money.of(500), shop).idle, isTrue);
    });

    test('knows where a coupon is in its life', () {
      expect(make().stageOn(now), CouponStage.running);
      expect(make(from: _at(20)).stageOn(now), CouponStage.scheduled);
      expect(make(to: _at(17, 23, 59)).stageOn(now), CouponStage.ended);
      expect(make().datesOn(now), 'Until 30 Jun');
      expect(make(from: _at(20)).datesOn(now), 'Starts Saturday');
      expect(make(to: _at(17, 23, 59)).datesOn(now), startsWith('Ended'));
    });
  });

  group('coupons', () {
    testWidgets('running and ended ones, with how often they were used', (tester) async {
      final app = await _admin(tester, Paths.adminCoupons, size: tall);
      double top(String words) => tester.getTopLeft(find.text(words)).dy;
      expect(find.byType(CouponCard), findsNWidgets(5));
      expect(top('Running'), lessThan(top('WELCOME20')));
      expect(top('WELCOME20'), lessThan(top('Ended')));
      expect(top('Ended'), lessThan(top('FESTIVE25')));
      for (final c in app.all.all(Col.coupons)) {
        final card = find.ancestor(of: find.text(c.code), matching: find.byType(CouponCard));
        final used = find.text(c.used == 0 ? 'Not used yet' : 'Used ${timesWord(c.used)}');
        expect(
          find.descendant(of: card, matching: used),
          findsOneWidget,
          reason: c.code,
        );
      }
    });

    testWidgets('one is switched off and on again', (tester) async {
      final app = await _admin(tester, Paths.adminCoupons);
      await app.press(named('SAVE50 on'));
      expect(app.coupon('SAVE50')!.active, isFalse);
      expect(app.page('Switched off'), isTrue);
      await app.press(named('SAVE50 on'));
      expect(app.coupon('SAVE50')!.active, isTrue);
      expect(app.log.first.action, 'Changed a coupon');
    });

    testWidgets('a new one is made, with a code from its name', (tester) async {
      final app = await _admin(tester, Paths.adminCoupons);
      await app.press(button('New coupon'));
      expect(app.path, Paths.newCoupon);

      // Nothing is saved without a name.
      await app.press(button('Save'));
      expect(app.page('Enter a name.'), isTrue);

      await app.type('Name', 'Monsoon offer');
      expect(app.written('Code'), 'MONSOON10');
      await app.type('Percent off', '15');
      expect(app.written('Code'), 'MONSOON15');
      expect(tester.widget<TicketPrinter>(find.byType(TicketPrinter)).coupon.worth, '15% off');

      await app.type('Maximum discount', '80');
      await app.type('Minimum order', '300');
      await app.pressText('2');
      await app.pressText('7 days');
      await app.reach(find.text('Examples'));
      expect(app.page('₹80 off'), isTrue);

      await app.press(button('Save'));
      final saved = app.coupon('MONSOON15')!;
      expect(saved.title, 'Monsoon offer');
      expect(saved.value, 15);
      expect(saved.maxOff, Money.of(80));
      expect(saved.minOrder, Money.of(300));
      expect(saved.perUser, 2);
      expect(saved.startsAt, _at(18));
      expect(saved.endsAt, _at(24, 23, 59));
      expect(saved.details, smallPrint(saved));
      expect(app.path, Paths.adminCoupons);
      expect(app.page('MONSOON15'), isTrue);

      // It really works for a customer.
      final problem = couponProblem(
        saved,
        subtotal: Money.of(300),
        now: app.backend.engine.now,
        timesUsed: 0,
        firstOrder: false,
      );
      expect(problem, isNull);
    });

    for (final (what, size, text) in [
      ('on a small phone', const Size(320, 640), 1.0),
      ('with large words', phone, 2.0),
    ]) {
      testWidgets('a new one is made $what', (tester) async {
        final app = await _admin(tester, Paths.newCoupon, size: size, text: text);
        expect(find.byType(TicketPrinter), findsOneWidget);
        for (final kind in ['Percent', 'Amount', 'Free delivery']) {
          await app.press(named(kind));
          final tab = tester.getRect(named(kind));
          expect(tab.right, lessThanOrEqualTo(size.width - Gap.page), reason: '$kind is cut off');
          expect(tab.left, greaterThanOrEqualTo(Gap.page), reason: '$kind is cut off');
        }
        await app.type('Name', 'Rain offer');
        final code = app.written('Code');
        await tester.tap(button('Save'));
        await app.rest();
        expect(app.coupon(code)!.title, 'Rain offer');
        expect(app.path, isNot(Paths.newCoupon));
      });
    }

    testWidgets('an amount off, and free delivery', (tester) async {
      final app = await _admin(tester, Paths.newCoupon);
      await app.press(named('Amount'));
      await app.type('Amount off', '75');
      await app.type('Name', 'Onam');
      expect(app.written('Code'), 'ONAM75');
      await app.press(named('Free delivery'));
      expect(app.written('Code'), 'ONAM');
      // Going back finds the amount as it was.
      await app.press(named('Amount'));
      expect(app.written('Code'), 'ONAM75');
      await app.press(button('Save'));
      expect(app.coupon('ONAM75')!.kind, CouponKind.flat);
      expect(app.coupon('ONAM75')!.value, 7500);
      expect(app.coupon('ONAM75')!.maxOff, isNull);
    });

    testWidgets('own words and an own code are left alone', (tester) async {
      final app = await _admin(tester, Paths.newCoupon);
      await app.type('Code', 'mine-1');
      expect(app.written('Code'), 'MINE1');
      await app.type('Name', 'Monsoon offer');
      expect(app.written('Code'), 'MINE1');
      await app.press(named('Suggest a code'));
      expect(app.written('Code'), 'MONSOON10');

      expect(app.written('Terms'), '10% off any order.');
      expect(named('Suggest terms'), findsNothing);
      await app.type('Terms', 'Only this week');
      await app.pressText('First order only');
      expect(app.written('Terms'), 'Only this week');
      await app.press(named('Suggest terms'));
      expect(app.written('Terms'), '10% off your first order.');
    });

    testWidgets('values that make no sense are explained', (tester) async {
      final app = await _admin(tester, Paths.newCoupon);
      await app.type('Name', 'Too good');
      await app.type('Percent off', '150');
      await app.press(button('Save'));
      expect(app.page('Between 1 and 100.'), isTrue);
      await app.type('Percent off', '20');
      await app.type('Code', 'SAVE50');
      await app.press(button('Save'));
      expect(app.page('Another coupon has this code.'), isTrue);
      await app.press(named('Amount'));
      await app.type('Amount off', '0');
      await app.press(button('Save'));
      expect(app.page('Enter an amount.'), isTrue);
      expect(app.all.all(Col.coupons), hasLength(5));
    });

    testWidgets('a used one says how often, and keeps its code', (tester) async {
      final app = await _admin(tester, Paths.coupon('cpn_care15'));
      final week = app.all
          .all(Col.orders)
          .where(
            (o) =>
                o.bill.couponId == 'cpn_care15' &&
                !o.status.isFailed &&
                !o.createdAt.isBefore(_at(12)),
          )
          .length;
      String? figure(String label) => tester
          .widget<StatTile>(find.byWidgetPredicate((w) => w is StatTile && w.label == label))
          .value;
      expect(figure('Used'), '${app.coupon('CARE15')!.used}');
      expect(figure('This week'), '$week');
      expect(week, isPositive);

      await app.reach(find.widgetWithText(AppField, 'Code'));
      expect(app.page('Used already, so it stays'), isTrue);
      final code = tester.widget<AppField>(find.widgetWithText(AppField, 'Code'));
      expect(code.enabled, isFalse);
      await app.type('Percent off', '18');
      await app.press(button('Save'));
      expect(app.coupon('CARE15')!.value, 18);
      expect(app.coupon('CARE15')!.used, greaterThan(0));
    });

    testWidgets('is deleted after a question, with the banner that leads to it', (tester) async {
      final app = await _admin(tester, Paths.adminCoupons);
      await app.press(find.text('Free delivery'));
      expect(app.path, Paths.coupon('cpn_freeride'));
      await app.pressText('Delete coupon');
      expect(app.page('Its banner goes too.'), isTrue);
      await app.press(button('Keep it'));
      expect(app.coupon('FREERIDE'), isNotNull);
      await app.pressText('Delete coupon');
      await app.press(button('Delete'));
      expect(app.coupon('FREERIDE'), isNull);
      expect(app.all.get(Col.promos, 'prm_delivery').active, isFalse);
      expect(app.path, Paths.adminCoupons);
    });

    testWidgets('asks before changes are lost, and only then', (tester) async {
      final app = await _admin(tester, Paths.coupon('cpn_save50'));
      await app.back();
      expect(app.path, isNot(Paths.coupon('cpn_save50')));
      await app.push(Paths.coupon('cpn_save50'));
      await app.type('Name', 'Something else');
      await app.back();
      expect(app.page('Leave without saving?'), isTrue);
      await app.press(button('Keep editing'));
      expect(app.path, Paths.coupon('cpn_save50'));
      await app.back();
      await app.press(button('Leave'));
      expect(app.path, isNot(Paths.coupon('cpn_save50')));
      expect(app.coupon('SAVE50')!.title, isNot('Something else'));
    });

    testWidgets('one that somebody deleted meanwhile', (tester) async {
      final app = await _admin(tester, Paths.coupon('cpn_save50'));
      app.as(app.me.id, 'deleteCoupon', {'id': 'cpn_save50'});
      await app.rest();
      expect(app.page('is not here any more'), isTrue);
      await app.press(button('All coupons'));
      expect(app.path, isNot(Paths.coupon('cpn_save50')));
      await app.push(Paths.coupon('nothing'));
      expect(app.page('is not here any more'), isTrue);
    });

    testWidgets('scheduled ones, and none at all', (tester) async {
      final app = await _admin(
        tester,
        Paths.adminCoupons,
        prepare: (db) {
          final c = db.get(Col.coupons, 'cpn_save50');
          db.put(Col.coupons, c.copyWith(startsAt: _at(20), endsAt: _at(27, 23, 59)));
        },
      );
      expect(find.text('Scheduled'), findsOneWidget);
      expect(app.page('Starts Saturday'), isTrue);
      for (final c in app.all.all(Col.coupons).toList()) {
        app.as(app.me.id, 'deleteCoupon', {'id': c.id});
      }
      await app.rest();
      expect(find.byType(EmptyState), findsOneWidget);
    });
  });

  group('banners', () {
    List<String> order(TestApp app) => [
      for (final p in app.all.all(Col.promos).toList()..sort((a, b) => a.sort - b.sort)) p.id,
    ];

    testWidgets('are shown as customers see them, and all of them in a list', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      expect(find.byType(PromoCard), findsWidgets);
      expect(_showing(tester), 3);
      expect(find.byType(BannerCard), findsNWidgets(3));
      for (final p in app.all.all(Col.promos)) {
        expect(find.widgetWithText(BannerCard, p.title), findsOneWidget, reason: p.id);
      }
    });

    testWidgets('one is dragged to another place', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      expect(order(app).first, 'prm_delivery');
      final handles = find.byIcon(Icons.drag_indicator_rounded);
      final hand = await tester.startGesture(tester.getCenter(handles.at(1)));
      await tester.pump(const Duration(milliseconds: 60));
      for (var i = 0; i < 10; i++) {
        await hand.moveBy(const Offset(0, -14));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await app.rest(300);
      await hand.up();
      await app.rest(1500);
      expect(order(app), ['prm_vitamins', 'prm_delivery', 'prm_pressure']);
      expect([for (final p in app.all.all(Col.promos)) p.sort]..sort(), [1, 2, 3]);
      expect(tester.widgetList<BannerCard>(find.byType(BannerCard)).first.promo.id, 'prm_vitamins');
    });

    testWidgets('one is moved without dragging', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await _admin(tester, Paths.adminPromos);
      const up = CustomSemanticsAction(label: 'Move up');
      const down = CustomSemanticsAction(label: 'Move down');
      const start = CustomSemanticsAction(label: 'Move to the start');
      const end = CustomSemanticsAction(label: 'Move to the end');
      // The card is read as its title and where it leads.
      final card = find.semantics.byLabel('Vitamins for every day\nOpens Vitamins');
      Future<void> ask(CustomSemanticsAction what) async {
        await app.reach(find.widgetWithText(BannerCard, 'Vitamins for every day'));
        tester.semantics.customAction(card, what);
        await app.rest(1500);
      }

      await app.reach(find.widgetWithText(BannerCard, 'Vitamins for every day'));
      expect(
        card,
        isSemantics(isButton: true, hasTapAction: true, customActions: [start, up, down, end]),
      );
      await ask(up);
      expect(order(app), ['prm_vitamins', 'prm_delivery', 'prm_pressure']);
      expect(card, isSemantics(customActions: [down, end]));
      await ask(end);
      expect(order(app), ['prm_delivery', 'prm_pressure', 'prm_vitamins']);
      await ask(up);
      expect(order(app), ['prm_delivery', 'prm_vitamins', 'prm_pressure']);

      tester.semantics.tap(card);
      await app.rest();
      expect(find.byType(PaintedBanner), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a new one is made while it is painted', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      await app.press(button('New banner'));
      await tester.tap(button('Save'));
      await app.rest();
      expect(app.page('Write a title.'), isTrue);

      await app.type('Title', 'Monsoon care');
      await app.type('Text', 'Umbrellas are at the counter.');
      Promo shown() => tester.widget<PaintedBanner>(find.byType(PaintedBanner)).promo;
      expect(shown().title, 'Monsoon care');

      expect(app.written('Opens'), 'Offers');
      await app.press(find.widgetWithText(AppField, 'Opens'));
      await app.pressText('Category');
      final shelf = app.all.all(Col.categories).first;
      await app.pressText(shelf.name);
      expect(app.written('Opens'), shelf.name);
      await app.press(named('Heart'));
      expect(shown().art, 'heart');
      await app.press(named('Background: Blue'));
      expect(shown().colorA, 0xFF2358D6);
      await app.press(named('Accent: Mint'));

      await tester.tap(button('Save'));
      await app.rest();
      final saved = app.all.all(Col.promos).firstWhere((p) => p.title == 'Monsoon care');
      expect(saved.body, 'Umbrellas are at the counter.');
      expect(saved.target, 'category:${shelf.id}');
      expect((saved.art, saved.colorA, saved.colorB), ('heart', 0xFF2358D6, 0xFFB8F2D8));
      expect(saved.cta, 'Shop now');
      expect(saved.sort, 4);
      expect(_showing(tester), 4);
    });

    testWidgets('keeps its size while the brush goes over it', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      await app.pressText('Vitamins for every day');
      final cards = find.descendant(
        of: find.byType(PaintedBanner),
        matching: find.byType(PromoCard),
      );
      final before = tester.getSize(cards);
      await app.reach(named('Background: Pink'));
      await tester.tap(named('Background: Pink'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      // The old one and the new one, which is being painted over it.
      expect(cards, findsNWidgets(2));
      expect({for (final card in cards.evaluate()) card.size!.width}, hasLength(1));
      await app.rest();
      expect(cards, findsOneWidget);
      expect(tester.getSize(cards).aspectRatio, closeTo(before.aspectRatio, 0.01));
    });

    testWidgets('leads to a product that was picked, and is not shown when that is off sale', (
      tester,
    ) async {
      final app = await _admin(tester, Paths.adminPromos);
      await app.pressText('Vitamins for every day');
      expect(app.page('Edit banner'), isTrue);
      await app.press(find.widgetWithText(AppField, 'Opens'));
      await app.pressText('Product');
      await tester.enterText(find.byType(EditableText).last, 'crepe');
      await app.rest();
      await tester.tap(find.text('Crepe bandage').last);
      await app.rest();
      expect(app.written('Opens'), 'Crepe bandage');
      await tester.tap(button('Save'));
      await app.rest();
      final product = app.all.all(Col.products).firstWhere((p) => p.name == 'Crepe bandage');
      expect(app.all.get(Col.promos, 'prm_vitamins').target, 'product:${product.id}');

      app.as(_shop, 'setProductActive', {'id': product.id, 'active': false});
      await app.rest();
      expect(app.page('Not on sale'), isTrue);
      expect(_showing(tester), 2);
    });

    testWidgets('one is switched off, and another deleted', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      await app.pressText('Vitamins for every day');
      await app.press(find.text('Active'));
      await tester.tap(button('Save'));
      await app.rest();
      expect(app.all.get(Col.promos, 'prm_vitamins').active, isFalse);
      expect(_showing(tester), 2);
      expect(app.page('Switched off'), isTrue);

      await app.pressText('Vitamins for every day');
      await app.press(find.text('Delete banner'));
      await tester.tap(button('Delete'));
      await app.rest();
      expect(app.all.find(Col.promos, 'prm_vitamins'), isNull);
      expect(find.byType(BannerCard), findsNWidgets(2));
    });

    testWidgets('says why one is not shown, and what to do when there is none', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      final free = app.coupon('FREERIDE')!;
      app.as(app.me.id, 'saveCoupon', free.copyWith(active: false).toJson());
      await app.rest();
      expect(app.page('Coupon switched off'), isTrue);
      expect(_showing(tester), 2);
      for (final p in app.all.all(Col.promos).toList()) {
        app.as(app.me.id, 'deletePromo', {'id': p.id});
      }
      await app.rest();
      expect(app.page('No banners yet'), isTrue);
    });
  });

  group('shop settings', () {
    ShopSettings shop(TestApp app) => app.all.shop;

    testWidgets('groups say what is set, and nothing can be saved yet', (tester) async {
      final app = await _admin(tester, Paths.adminSettings);
      expect(app.page('Day and night'), isTrue);
      expect(app.page('Up to 8 km, ₹25, free from ₹299'), isTrue);
      expect(app.page('₹25 a trip and ₹7 for each km'), isTrue);
      expect(app.page('2 points for every ₹100, ₹50 for an invite'), isTrue);
      expect(button('Save changes'), findsNothing);
    });

    testWidgets('several changes are saved together and can be taken back', (tester) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Shop'));
      await app.type('Name', 'Corner Pharmacy');
      expect(app.page('Name changed'), isTrue);
      await app.press(find.text('Rider pay'));
      await app.type('For each trip', '30');
      expect(app.page('Name and rider pay changed'), isTrue);
      expect(app.page('₹30 a trip and ₹7 for each km'), isTrue);

      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).name, 'Corner Pharmacy');
      expect(shop(app).riderBase, Money.of(30));
      expect(app.page('Name and rider pay saved'), isTrue);
      expect(button('Save changes'), findsNothing);
      expect(app.log.first.action, 'Changed shop settings');

      // Meanwhile somebody else changes the fee; taking back mine leaves that alone.
      app.as(app.me.id, 'saveSettings', shop(app).copyWith(expressFee: Money.of(40)).toJson());
      await app.rest(300);
      await tester.tap(find.text('Undo'));
      await app.rest();
      expect(shop(app).name, isNot('Corner Pharmacy'));
      expect(shop(app).riderBase, Money.of(25));
      expect(shop(app).expressFee, Money.of(40));
    });

    testWidgets('changes made on another phone meanwhile are kept', (tester) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Delivery'));
      await app.type('Delivery', '35');
      app.as(
        app.me.id,
        'saveSettings',
        shop(app).copyWith(tagline: 'Written elsewhere', riderBase: Money.of(44)).toJson(),
      );
      await app.rest();
      expect(app.page('₹44 a trip'), isTrue);
      expect(app.page('Delivery fee changed'), isTrue);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).deliveryFee, Money.of(35));
      expect(shop(app).tagline, 'Written elsewhere');
      expect(shop(app).riderBase, Money.of(44));
    });

    testWidgets('all changes are forgotten at once', (tester) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Shop'));
      final before = app.written('Tagline');
      await app.type('Tagline', 'Something new');
      await tester.tap(named('Undo all changes'));
      await app.rest();
      expect(app.written('Tagline'), before);
      expect(button('Save changes'), findsNothing);
      await app.back();
      expect(app.path, Paths.adminMore);
    });

    testWidgets('what cannot be right is said next to the field, in a group that opens', (
      tester,
    ) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Shop'));
      await app.type('Email', 'nobody');
      await app.type('UPI ID', 'shop');
      await app.type('Privacy policy', 'ask us');
      await app.type('Name', '');
      // Closed again, and still found.
      await app.press(find.text('Shop'));
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(app.page('Give the shop a name.'), isTrue);
      expect(app.page('Check the email address, or leave it empty.'), isTrue);
      expect(app.page('It looks like name@bank.'), isTrue);
      expect(app.page('It looks like yourshop.com/privacy.'), isTrue);
      expect(shop(app).name, isNotEmpty);
      await app.type('Name', 'Corner Pharmacy');
      await app.type('Email', 'hello@corner.example');
      await app.type('UPI ID', 'corner@okbank');
      expect(find.byType(UpiQr), findsOneWidget);
      await app.type('Privacy policy', 'corner.example/privacy');
      await app.type('Tagline', ' Around the corner ');
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).upiId, 'corner@okbank');
      expect(shop(app).email, 'hello@corner.example');
      expect(shop(app).privacyUrl, 'https://corner.example/privacy');
      expect(app.log.first.details, 'UPI payments now go to corner@okbank');
      // The shop has tidied two of them, and nothing is left to save.
      expect(app.written('Privacy policy'), 'https://corner.example/privacy');
      expect(app.written('Tagline'), 'Around the corner');
      expect(button('Save changes'), findsNothing);
      await app.back();
      expect(app.path, Paths.adminMore);
    });

    testWidgets('the UPI ID can be tried with a test code', (tester) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Shop'));
      await app.reach(find.text('Try it with a test code'));
      expect(find.byType(UpiQr), findsNothing);
      await app.press(button('Try it with a test code'));
      final uri = tester.widget<UpiQr>(find.byType(UpiQr)).uri;
      expect(uri.queryParameters['pa'], shop(app).upiId);
      expect(uri.queryParameters['am'], '1.00');
    });

    testWidgets('hours are picked, all day is one switch, and closing works at once', (
      tester,
    ) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Hours'));
      await app.press(find.text('Open day and night'));
      expect(app.page('8 am to 10 pm'), isTrue);
      await app.press(find.text('Opens'));
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await app.rest();
      final fields = find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.at(0), '9');
      await tester.enterText(fields.at(1), '30');
      await tester.tap(find.text('OK'));
      await app.rest();
      expect(app.page('9:30 am to 10 pm'), isTrue);
      expect(app.page('Opening hours changed'), isTrue);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect((shop(app).opensAt, shop(app).closesAt), (9 * 60 + 30, 22 * 60));

      await app.press(find.text('Taking orders for right now'));
      expect(shop(app).open, isFalse);
      expect(button('Save changes'), findsNothing);
      expect(app.page('Closed for now'), isTrue);
      expect(app.log.first.action, 'Closed the shop');
    });

    testWidgets('days off are little shutters, and holidays are dates', (tester) async {
      late Order order;
      final app = await _admin(
        tester,
        Paths.adminSettings,
        size: tall,
        // Somebody was promised the Friday of next week.
        prepare: (db) {
          final slots = slotsFrom(db.shop, DateTime(2026, 6, 25, 9));
          order = db
              .all(Col.orders)
              .firstWhere((o) => o.status == OrderStatus.accepted)
              .copyWith(slot: () => slots.firstWhere((s) => s.start.day == 26));
          db.put(Col.orders, order);
        },
      );
      await app.press(find.text('Hours'));
      expect(app.page('Closed on'), isFalse);
      await app.press(find.bySemanticsLabel('Open on Sundays'));
      expect(app.page('Closed on Sundays.'), isTrue);
      expect(app.page('Days off changed'), isTrue);
      // Closed again, the group says it in one line.
      await app.press(find.text('Hours'));
      expect(app.page('Day and night, closed on Sundays'), isTrue);
      await app.press(find.text('Hours'));

      await app.press(find.text('Add a holiday'));
      await tester.tap(find.text('26'));
      await tester.tap(find.text('OK'));
      await app.rest();
      expect(find.text('Friday, 26 Jun'), findsOne);
      expect(app.page('Closed on Sundays and on 26 Jun.'), isTrue);
      expect(find.text('${order.number} is promised for Friday'), findsOne);
      // Nobody hears of a day before it is certain.
      expect(find.text('Tell customers'), findsNothing);

      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).closedWeekdays, [DateTime.sunday]);
      expect(shop(app).closedDates, [DateTime(2026, 6, 26)]);
      expect(shop(app).opensOnDay(DateTime(2026, 6, 21)), isFalse);

      await app.press(find.text('Tell customers'));
      expect(app.path, startsWith(Paths.adminBroadcast));
      expect(app.written('Title'), 'Closed on Fri, 26 Jun');
      expect(app.written('Message'), contains('a day early'));
      // Nobody wrote anything, so nothing is asked on the way back.
      await app.back();
      expect(app.path, startsWith(Paths.adminSettings));
      await app.press(named('Open on Friday, 26 Jun'));
      await app.press(find.bySemanticsLabel('Open on Sundays'));
      expect(app.page('Closed on'), isFalse);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect([...shop(app).closedWeekdays, ...shop(app).closedDates], isEmpty);
    });

    for (final width in const [360.0, 390.0, 412.0]) {
      testWidgets('every day of the week has room for a thumb on $width', (tester) async {
        final app = await _admin(tester, Paths.adminSettings, size: Size(width, 1800));
        await app.press(find.text('Hours'));
        for (var d = 1; d <= 7; d++) {
          final day = tester.getSize(find.bySemanticsLabel('Open on ${weekdayLabel(d)}s'));
          expect(day.shortestSide, greaterThanOrEqualTo(48));
        }
      });
    }

    testWidgets('a week needs one day on which the shop is open', (tester) async {
      final app = await _admin(tester, Paths.adminSettings, size: tall);
      await app.press(find.text('Hours'));
      for (var d = 1; d <= 7; d++) {
        await app.press(find.bySemanticsLabel('Open on ${weekdayLabel(d)}s'));
      }
      expect(app.page('The shop has to open on one day of the week.'), isTrue);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).closedWeekdays, isEmpty);
      await app.press(find.bySemanticsLabel('Open on Mondays'));
      expect(app.page('The shop has to open on one day of the week.'), isFalse);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).closedWeekdays, [2, 3, 4, 5, 6, 7]);
    });

    testWidgets('the delivery area and its cost follow the slider', (tester) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Delivery'));
      await app.reach(find.byType(CapsuleSlider));
      tester.widget<CapsuleSlider>(find.byType(CapsuleSlider)).onChanged(3);
      await app.rest();
      expect(app.page('2.5 km'), isTrue);
      expect(tester.widget<DeliveryArea>(find.byType(DeliveryArea)).radiusKm, 2.5);
      await app.type('Smallest order', '150');
      expect(app.page('Orders start at ₹150.'), isTrue);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).radiusKm, 2.5);
      expect(shop(app).minOrder, Money.of(150));
    });

    testWidgets('points that would be free money are refused', (tester) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Points and invites'));
      await app.type('Points per ₹100', '200');
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(app.page('worth more than what customers spend'), isTrue);
      await app.type('Points per ₹100', '5');
      expect(app.page('earns 25 points'), isTrue);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).pointsPer100, 5);
    });

    testWidgets('another currency shows everywhere', (tester) async {
      addTearDown(() => Money.symbol = '₹');
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Currency and rounding'));
      expect(app.page('Goods for ₹1,249.60 make a bill of ₹1,250.'), isTrue);
      expect(app.page('Only the sign changes'), isFalse);
      await app.press(find.text('€'));
      expect(app.page('Prices look like €1,249.60'), isTrue, reason: 'cents are paid there');
      expect(app.page('₹100 becomes €100'), isTrue);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).currency, '€');
      expect(app.page('Up to 8 km, €25, free from €299'), isTrue);
    });

    testWidgets('bills are rounded unless the shop does not want that', (tester) async {
      final app = await _admin(tester, Paths.adminSettings);
      await app.press(find.text('Currency and rounding'));
      expect(app.page('Round every bill to the nearest rupee'), isTrue);
      await app.press(find.text('Whole bills'));
      expect(app.page('Prices look like ₹1,249.60'), isTrue);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).wholeBills, isFalse);
      expect(app.page('Rounding saved'), isTrue);
    });

    test('a draft only carries what was touched', () {
      final live = buildDemoWorld(_at(18, 11, 20)).db.shop;
      final draft = SettingsDraft(live)..edit((s) => s.copyWith(name: 'New'));
      expect(draft.words, ['name']);
      draft.follow(live.copyWith(name: 'Other', deliveryFee: Money.of(9)));
      expect(draft.now.name, 'New');
      expect(draft.now.deliveryFee, Money.of(9));
      expect(draft.groups, {SettingsGroup.shop});
      // The same change made elsewhere leaves nothing to save.
      draft.follow(live.copyWith(name: 'New'));
      expect(draft.isEmpty, isTrue);
      draft
        ..edit((s) => s.copyWith(opensAt: 60, closesAt: 120))
        ..reset();
      expect(draft.isEmpty, isTrue);
    });
  });

  group('the place of the shop', () {
    late _OwnersPhone owner;
    setUp(() {
      final before = GeolocatorPlatform.instance;
      addTearDown(() => GeolocatorPlatform.instance = before);
      GeolocatorPlatform.instance = owner = _OwnersPhone();
    });

    ShopSettings shop(TestApp app) => app.all.shop;
    const here = 'The shop is here';

    /// The place under the tip of the pin.
    GeoPoint under(WidgetTester tester) {
      final map = find.descendant(of: find.byType(PinMap), matching: find.byType(FlutterMap));
      final middle = tester.widget<FlutterMap>(map).mapController!.camera.center;
      return GeoPoint(middle.latitude, middle.longitude);
    }

    bool landed(WidgetTester tester) => !tester.widget<ShopPin>(find.byType(ShopPin).last).up;

    Future<TestApp> moving(WidgetTester tester, {void Function(Db db)? prepare}) async {
      final app = await _admin(tester, Paths.adminSettings, prepare: prepare);
      if (prepare == null) await app.pressText('Delivery');
      await app.press(prepare == null ? named('Move the shop') : button('Put it on the map'));
      await app.rest(500);
      return app;
    }

    testWidgets('a new shop is put on the map on its first day', (tester) async {
      final app = await _admin(tester, Paths.adminMore, prepare: _firstDay);
      expect(app.page('Add location'), isTrue);
      await app.pressText('Shop settings');
      // Its group is open already, and says nothing about an area around nowhere.
      expect(app.page('Nobody can order until it is on the map.'), isTrue);
      expect(app.page('last 30 days'), isFalse);
      expect(button('Save changes'), findsNothing);

      await app.press(button('Put it on the map'));
      expect(button(here), findsNothing);
      await tester.tap(button('Use my location'));
      await app.rest(2500);
      expect(under(tester).kmTo(_OwnersPhone.shop), lessThan(0.001));
      expect(landed(tester), isTrue);
      await tester.tap(button(here));
      await app.rest(1500);
      expect(find.byType(NotOnMap), findsNothing);
      expect(
        tester.widget<DeliveryArea>(find.byType(DeliveryArea)).shop,
        isNot(const GeoPoint(0, 0)),
      );
      expect(app.page('Place on the map changed'), isTrue);

      // A shop needs an address too. The page goes there by itself.
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(app.page("Add the shop's address."), isTrue);
      expect(shop(app).onTheMap, isFalse);
      await app.type('Address', '4 Temple Road');
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).at.kmTo(_OwnersPhone.shop), lessThan(0.001));
      expect(shop(app).addressLine, '4 Temple Road');
      expect(app.page('Address and place on the map saved'), isTrue);
      expect(app.page('Up to 8 km'), isTrue);
      await app.back();
      expect(app.page('Not on the map yet'), isFalse);
    });

    testWidgets('it moves with the map, is saved and taken back', (tester) async {
      final app = await moving(tester);
      final before = shop(app).at;
      expect(under(tester).kmTo(before), lessThan(0.001));
      expect(landed(tester), isTrue);

      final finger = await tester.startGesture(tester.getCenter(find.byType(PinMap)));
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(const Offset(-14, 6));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await app.rest(300);
      expect(landed(tester), isFalse, reason: 'it hangs in the air as long as the finger is down');
      await finger.up();
      await app.rest(1500);
      expect(landed(tester), isTrue);
      final moved = under(tester);
      expect(moved.lng, greaterThan(before.lng));
      expect(moved.lat, greaterThan(before.lat));

      await tester.tap(button(here));
      await app.rest(1500);
      expect(shop(app).at, before);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).at.kmTo(moved), lessThan(0.001));
      expect(app.page('Place on the map saved'), isTrue);
      await tester.tap(find.text('Undo'));
      await app.rest();
      expect(shop(app).at.kmTo(before), lessThan(0.001));
    });

    testWidgets('stays where it was when nothing is chosen', (tester) async {
      final app = await moving(tester);
      await tester.drag(find.byType(PinMap), const Offset(120, 40));
      await app.rest(500);
      await tester.tap(named('Close').last);
      await app.rest();
      expect(find.byType(PinMap), findsNothing);
      expect(button('Save changes'), findsNothing);
      expect(tester.widget<DeliveryArea>(find.byType(DeliveryArea)).shop, shop(app).at);
    });

    testWidgets('the button does not say that it worked when nothing was chosen', (tester) async {
      final app = await moving(tester, prepare: _firstDay);
      await tester.tap(named('Close').last);
      await app.rest(600);
      expect(find.byType(NotOnMap), findsOneWidget);
      expect(_ticked(tester, find.text('Put it on the map')), isFalse);
    });

    testWidgets('a hurried owner gets the place, not one on the way to it', (tester) async {
      final app = await moving(tester);
      await tester.tap(named('Use my location'));
      await app.rest(400);
      expect(under(tester).kmTo(_OwnersPhone.shop), greaterThan(0.2), reason: 'still flying');
      await tester.tap(button(here));
      await app.rest(1500);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).at.kmTo(_OwnersPhone.shop), lessThan(0.001));
    });

    testWidgets('a touch catches the map on its way, and the pin stays there', (tester) async {
      final app = await moving(tester);
      final before = shop(app).at;
      await tester.tap(named('Use my location'));
      await app.rest(400);
      await tester.tapAt(tester.getCenter(find.byType(PinMap)) + const Offset(60, 60));
      await app.rest(1500);
      final caught = under(tester);
      expect(landed(tester), isTrue);
      expect(caught.kmTo(before), greaterThan(0.05));
      expect(caught.kmTo(_OwnersPhone.shop), greaterThan(0.05));
      await tester.tap(button(here));
      await app.rest(1500);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).at.kmTo(caught), lessThan(0.001));
    });

    testWidgets('it is moved without dragging', (tester) async {
      final app = await moving(tester);
      final before = shop(app).at, handle = tester.ensureSemantics();
      final map = find.semantics.byLabel('Map with the shop in the middle');
      tester.semantics.customAction(
        map,
        const CustomSemanticsAction(label: 'Move the shop 50 metres north'),
      );
      await app.rest(600);
      tester.semantics.customAction(
        map,
        const CustomSemanticsAction(label: 'Move the shop 50 metres east'),
      );
      await app.rest(600);
      final moved = MapPlane(before).at(under(tester));
      expect(moved.dx, closeTo(50, 0.5));
      expect(moved.dy, closeTo(-50, 0.5));
      expect(_nameless, findsNothing);
      handle.dispose();
    });

    group('from another map', () {
      Finder field() => find.descendant(
        of: find.widgetWithText(AppField, 'Coordinates'),
        matching: find.byType(EditableText),
      );

      Future<TestApp> copying(WidgetTester tester) async {
        final app = await moving(tester, prepare: _firstDay);
        await app.press(find.text('Not there? Take it from another map'));
        expect(tester.testTextInput.isVisible, isTrue);
        return app;
      }

      testWidgets('a pasted place is all it needs', (tester) async {
        final app = await copying(tester);
        await tester.enterText(field(), '12.9784, 77.6408');
        await app.rest(2500);
        expect(tester.testTextInput.isVisible, isFalse, reason: 'nothing more is coming');
        expect(under(tester).kmTo(const GeoPoint(12.9784, 77.6408)), lessThan(0.001));
        await tester.tap(button(here));
        await app.rest(1500);
        expect(app.page('Place on the map changed'), isTrue);
      });

      testWidgets('the map follows what is typed by hand', (tester) async {
        final app = await copying(tester);
        const words = '12.9784, 77.6408';
        for (var i = 1; i <= words.length; i++) {
          await tester.enterText(field(), words.substring(0, i));
          await app.rest(100);
          expect(tester.testTextInput.isVisible, isTrue);
          expect(button(here), i < 14 ? findsNothing : findsOneWidget, reason: 'letter $i');
        }
        await app.rest(1500);
        expect(under(tester).kmTo(const GeoPoint(12.9784, 77.6408)), lessThan(0.001));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await app.rest();
        expect(tester.testTextInput.isVisible, isFalse);
      });

      testWidgets('coordinates pasted over a link that hid them', (tester) async {
        final app = await copying(tester);
        await tester.enterText(field(), 'https://maps.example/x7Yq-and-more');
        await app.rest();
        expect(app.page('This link does not say where.'), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.enterText(field(), '12.9784, 77.6408');
        await app.rest(1500);
        expect(app.page('This link does not say where.'), isFalse);
        expect(tester.testTextInput.isVisible, isFalse, reason: 'nothing more is coming');
        // Putting a digit right by hand is no reason to take the keyboard away.
        await tester.enterText(field(), '12.9785, 77.6408');
        await app.rest(1500);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(under(tester).kmTo(const GeoPoint(12.9785, 77.6408)), lessThan(0.001));
      });

      testWidgets('somebody quick, before the map is there', (tester) async {
        final app = await copying(tester);
        // All of it without a single frame in between.
        await tester.showKeyboard(field());
        for (final text in ['12.9784, 77.64', '12.9784, 77.640', '12.9784, 77.6408']) {
          tester.testTextInput.enterText(text);
        }
        await app.rest(1500);
        expect(under(tester).kmTo(const GeoPoint(12.9784, 77.6408)), lessThan(0.001));
        expect(landed(tester), isTrue);
        await tester.tap(button(here));
        await app.rest(1500);
        await app.pressText('Shop');
        await app.type('Address', '4 Temple Road');
        await tester.tap(button('Save changes'));
        await app.rest();
        expect(shop(app).at, const GeoPoint(12.9784, 77.6408));
      });

      testWidgets('a link that hides the place is explained at once', (tester) async {
        final app = await copying(tester);
        await tester.enterText(field(), 'https://maps.example/x7Yq');
        await app.rest();
        expect(app.page('This link does not say where.'), isTrue);
        expect(button(here), findsNothing);
        await tester.enterText(field(), 'the corner');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await app.rest();
        expect(app.page('Two numbers say where it is'), isTrue);
        await tester.enterText(field(), '12.9784 77.6408');
        await app.rest(1500);
        expect(app.page('Two numbers say where it is'), isFalse);
        expect(button(here), findsOneWidget);
      });
    });

    testWidgets('a phone that cannot tell says why, and what to do', (tester) async {
      final app = await moving(tester, prepare: _firstDay);
      Future<void> look() async {
        await tester.tap(button('Use my location'));
        await app.rest();
      }

      owner.on = false;
      await look();
      expect(app.page('Location is turned off on this phone.'), isTrue);
      await tester.tap(find.text('Turn on'));
      await app.rest();
      expect(owner.opened, ['location']);

      owner
        ..on = true
        ..afterAsking = LocationPermission.denied;
      await look();
      expect(app.page('We need your permission to find you.'), isTrue);

      owner.allowed = LocationPermission.deniedForever;
      await look();
      await tester.tap(find.text('Settings'));
      await app.rest();
      expect(owner.opened, ['location', 'app']);

      owner
        ..allowed = LocationPermission.whileInUse
        ..lost = true;
      await look();
      expect(app.page('We could not find you.'), isTrue);
      expect(button(here), findsNothing);

      owner
        ..lost = false
        ..accuracy = 800;
      await look();
      expect(app.page('This is only roughly where you are.'), isTrue);
      expect(button(here), findsOneWidget);
    });

    test('is read out of what map apps copy and share', () {
      const place = GeoPoint(12.9716, 77.5946);
      for (final text in [
        '12.9716, 77.5946',
        '12.9716,77.5946',
        ' 12.9716 77.5946 ',
        '12.9716° N, 77.5946° E',
        'geo:12.9716,77.5946?z=17',
        'https://maps.example/?q=12.9716,77.5946',
        'https://maps.example/?ll=12.9716%2C77.5946&z=17',
        'https://maps.example/@12.9716,77.5946,17z',
        'https://maps.example/#map=17/12.9716/77.5946',
        // The first numbers are the middle of the screen, the last ones the marked place.
        'https://maps.example/place/X/@12.9,77.5,17z/data=!3m1!8m2!3d12.9716!4d77.5946',
      ]) {
        expect(placeIn(text), place, reason: text);
      }
      expect(placeIn('33.8688° S, 151.2093° E'), const GeoPoint(-33.8688, 151.2093));
      expect(placeIn('-33.8688, -70.6693'), const GeoPoint(-33.8688, -70.6693));
      for (final text in [
        '',
        '12.9716',
        'https://maps.example/x7Yq',
        '4 Temple Road, 560001',
        '98.12, 77.59',
        '12.97, 277.59',
        '0.00, 0.00',
        '112.9716, 77.5946',
      ]) {
        expect(placeIn(text), isNull, reason: text);
      }
    });

    test('is one more thing that a draft can carry', () {
      final live = buildDemoWorld(_at(18, 11, 20)).db.shop;
      final draft = SettingsDraft(live)..edit((s) => s.copyWith(at: _OwnersPhone.shop));
      expect(draft.words, ['place on the map']);
      expect(draft.groups, {SettingsGroup.delivery});
      draft.follow(live.copyWith(name: 'Other'));
      expect(draft.now.at, _OwnersPhone.shop);
      expect(draft.words, ['place on the map']);
      draft.edit((s) => s.copyWith(at: GeoPoint(live.at.lat, live.at.lng)));
      expect(draft.isEmpty, isTrue);
    });
  });

  group('send notification', () {
    List<Notice> about(TestApp app, String title) => [
      ...app.all.all(Col.notices).where((n) => n.title == title),
    ];

    /// How many people may use the app besides the one who writes, all of them or of one role.
    int people(TestApp app, [Role? role]) => app.all
        .all(Col.users)
        .where((u) => u.isActive && u.id != app.me.id && (role == null || u.role == role))
        .length;

    /// Presses the button of the page and says yes to the question.
    Future<void> send(TestApp app, [int ms = 1000]) async {
      await app.tester.tap(find.byType(CapsuleButton).last);
      await app.rest();
      await app.tester.tap(button('Send'));
      await app.rest(ms);
    }

    Set<Role> phones(WidgetTester tester) =>
        tester.widget<PhonesPreview>(find.byType(PhonesPreview)).roles;

    testWidgets('goes to everyone, after a question, and lands on every phone', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      final all = people(app);
      expect(phones(tester), {Role.customer, Role.shopkeeper, Role.rider, Role.support});
      await app.type('Title', 'Closed on Sunday');
      await app.type('Message', 'We stay at home.');
      final shown = tester.widget<PhonesPreview>(find.byType(PhonesPreview));
      expect((shown.title, shown.body), ('Closed on Sunday', 'We stay at home.'));

      await tester.tap(button('Send to $all people'));
      await app.rest();
      expect(app.page('Send to $all people?'), isTrue);
      await tester.tap(button('Not now'));
      await app.rest();
      expect(about(app, 'Closed on Sunday'), isEmpty);
      expect(app.written('Title'), 'Closed on Sunday');

      await send(app, 500);
      expect(app.page('Sent to $all people'), isTrue);
      final sent = about(app, 'Closed on Sunday');
      expect(sent, hasLength(all));
      expect(sent.every((n) => n.body == 'We stay at home.'), isTrue);

      // Then the page is empty and ready for the next one.
      await app.rest(2000);
      expect(app.written('Title'), isEmpty);
      expect(app.written('Message'), isEmpty);
      expect(app.page('Closed on Sunday'), isFalse);
    });

    testWidgets('what was sent has a list of its own', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      await tester.tap(named('Sent'));
      await app.rest();
      expect(app.page('Nothing sent yet'), isTrue);
      await tester.tap(named('Close'));
      await app.rest();

      await app.type('Title', 'Closed on Sunday');
      await send(app);
      expect(app.page('Everyone, just now'), isFalse, reason: 'it is not below the form');
      await tester.tap(find.text('View'));
      await app.rest();
      expect(app.page('Everyone, just now'), isTrue);
      await tester.tap(named('Close'));
      await app.rest();

      await app.press(find.text('Riders'));
      await app.type('Title', 'Rain is coming');
      await send(app, 3000);
      await tester.tap(named('Sent'));
      await app.rest();
      expect(app.page('Riders, just now'), isTrue);
      expect(
        tester.getTopLeft(find.text('Rain is coming')).dy,
        lessThan(tester.getTopLeft(find.text('Closed on Sunday')).dy),
        reason: 'the newest is on top',
      );
    });

    testWidgets('everyone, or only some of them', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast, size: tall);
      final all = people(app), customers = people(app, Role.customer);
      final riders = people(app, Role.rider);
      Set<String> chosen() => {
        for (final tile in tester.widgetList<Pressable>(
          find.byWidgetPredicate((w) => w is Pressable && (w.selected ?? false)),
        ))
          tile.label!.split(',').first,
      };
      double left(String name) => tester.getTopLeft(find.text(name)).dx;
      double top(String name) => tester.getTopLeft(find.text(name)).dy;

      // Everyone comes first.
      expect(chosen(), {'Everyone'});
      expect(top('Everyone'), top('Customers'));
      expect(left('Everyone'), lessThan(left('Customers')));
      for (final name in ['Shopkeepers', 'Riders', 'Support']) {
        expect(top(name), greaterThan(top('Everyone')), reason: name);
      }
      expect(left('Shopkeepers'), lessThan(left('Riders')));
      expect(left('Riders'), lessThan(left('Support')));

      // The first tap means only them, the next ones add to it.
      await app.pressText('Riders');
      expect(chosen(), {'Riders'});
      expect(phones(tester), {Role.rider});
      expect(button('Send to $riders people'), findsOneWidget);
      await app.pressText('Customers');
      expect(chosen(), {'Riders', 'Customers'});
      expect(button('Send to ${customers + riders} people'), findsOneWidget);

      // All of them are everyone, and one tap goes back to that.
      await app.pressText('Shopkeepers');
      await app.pressText('Support');
      expect(chosen(), {'Everyone'});
      await app.pressText('Support');
      expect(chosen(), {'Support'});
      expect(button('Send to 1 person'), findsOneWidget);
      await app.pressText('Everyone');
      expect(button('Send to $all people'), findsOneWidget);
    });

    testWidgets('the button only says that it worked when it did', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      final words = find.descendant(
        of: find.byType(CapsuleButton).last,
        matching: find.textContaining('Send to'),
      );
      bool ticked() => _ticked(tester, words);

      await tester.tap(words);
      await app.rest(400);
      expect(app.page('Write a title.'), isTrue);
      expect(ticked(), isFalse, reason: 'nothing was sent without a title');

      await app.type('Title', 'Closed on Sunday');
      await tester.tap(words);
      await app.rest();
      await tester.tap(button('Not now'));
      await app.rest(700);
      expect(ticked(), isFalse, reason: 'nothing was sent after "Not now"');

      await send(app, 700);
      expect(ticked(), isTrue, reason: 'it is out, together with the words that say so');
      expect(app.page('Sent to'), isTrue);
      await app.rest(1200);
      expect(ticked(), isFalse);

      await app.type('Title', 'Open again');
      await tester.tap(words);
      await app.rest();
      await tester.tap(button('Not now'));
      await app.rest(700);
      expect(ticked(), isFalse, reason: 'the second one was not sent');
    });

    testWidgets('the next one can be written at once', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      await app.type('Title', 'Closed on Sunday');
      await send(app, 700);
      expect(about(app, 'Closed on Sunday'), isNotEmpty);
      await app.type('Title', 'Open again');
      await app.rest(2000);
      expect(app.written('Title'), 'Open again');
      // That one is not sent, so it is not lost without a question.
      await app.back();
      expect(app.page('Leave without saving?'), isTrue);
    });

    testWidgets('nothing is lost by leaving as soon as it is sent', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      await app.type('Title', 'Closed on Sunday');
      await send(app, 700);
      await app.back();
      expect(app.path, isNot(Paths.adminBroadcast));
      // The page would have been cleared by now, and nothing goes wrong without it.
      await app.rest();
      expect(about(app, 'Closed on Sunday'), isNotEmpty);
    });

    testWidgets('only customers have a page to open', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast, size: tall);
      final opens = find.widgetWithText(AppField, 'Opens');
      expect(opens, findsOneWidget, reason: 'customers are part of everyone');
      await app.pressText('Riders');
      expect(opens, findsNothing);
      await app.pressText('Customers');
      expect(app.written('Opens'), 'Nothing');

      await app.press(opens);
      expect(find.text('Coupon'), findsNothing, reason: 'a notification cannot lead to one');
      await app.pressText('Offers');
      expect(app.written('Opens'), 'Offers');
      await app.type('Title', 'Rain is coming');
      await send(app);
      final sent = about(app, 'Rain is coming');
      expect(sent, hasLength(people(app, Role.customer) + people(app, Role.rider)));
      for (final n in sent) {
        final isCustomer = app.all.get(Col.users, n.userId).role == Role.customer;
        expect(n.route, isCustomer ? Paths.offers : '', reason: n.userId);
      }
      await app.rest(2000);
      expect(app.written('Opens'), 'Nothing', reason: 'the next one starts empty');
    });

    testWidgets('opens a category or a product that was picked', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast, size: tall);
      final opens = find.widgetWithText(AppField, 'Opens');
      final category = app.all.all(Col.categories).firstWhere((c) => c.name == 'Vitamins');
      await app.press(opens);
      await app.pressText('Category');
      await app.pressText('Vitamins');
      expect(app.written('Opens'), 'Vitamins');
      await app.type('Title', 'New vitamins');
      await send(app, 3000);
      expect(about(app, 'New vitamins').map((n) => n.route), contains(Paths.category(category.id)));

      final names = [for (final p in app.all.all(Col.products)) p.name];
      final product = app.all
          .all(Col.products)
          .firstWhere(
            (p) => p.active && p.mayPromote && names.where((n) => n == p.name).length == 1,
          );
      await app.press(opens);
      await app.pressText('Product');
      // Changing one's mind changes nothing.
      await tester.tap(named('Close').last);
      await app.rest();
      expect(app.written('Opens'), 'Nothing');
      await app.press(opens);
      await app.pressText('Product');
      await tester.enterText(find.byType(EditableText).last, product.name);
      await app.rest();
      await tester.tap(
        find.descendant(of: find.byType(PanelRow), matching: find.text(product.name)).last,
      );
      await app.rest();
      expect(app.written('Opens'), product.name);
      await app.type('Title', 'New on the shelf');
      await send(app, 3000);
      expect(
        about(app, 'New on the shelf').map((n) => n.route),
        contains(Paths.product(product.id)),
      );
    });

    testWidgets('needs a title and somebody to get it', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      await app.press(find.text('Customers'));
      await app.press(find.text('Customers'));
      await tester.tap(button('Send'));
      await app.rest();
      expect(app.page('Choose who gets it.'), isTrue);
      await app.press(find.text('Support'));
      expect(app.page('Choose who gets it.'), isFalse);
      await app.reach(find.widgetWithText(AppField, 'Title'));
      expect(app.page('Write a title.'), isTrue);
      await app.type('Title', 'Only for one');
      await tester.tap(button('Send to 1 person'));
      await app.rest();
      expect(app.page('Send to 1 person?'), isTrue);
      await tester.tap(button('Send'));
      await app.rest();
      expect(about(app, 'Only for one'), hasLength(1));
      await app.rest(2000);
    });

    testWidgets('waits for somebody to write to', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast, prepare: _firstDay);
      expect(app.page('Nobody to notify yet'), isTrue);
      expect(find.byType(AppField), findsNothing);
      await app.press(button('Add staff'));
      expect(app.path, Paths.newStaff);
      await app.back();
      // The first rider joins while the page is open.
      app.as(app.me.id, 'createStaff', {
        'name': 'Kiran Rao',
        'phone': '9876500000',
        'role': Role.rider.name,
        'password': 'first-day-2026',
      });
      await app.rest();
      expect(app.page('Nobody to notify yet'), isFalse);
      // There is nobody to choose between.
      expect(find.text('Everyone'), findsNothing);
      expect(find.text('Riders'), findsOneWidget);
      await app.type('Title', 'Welcome to the team');
      await tester.tap(button('Send to 1 person'));
      await app.rest();
      await tester.tap(button('Send'));
      await app.rest(2000);
      expect(app.all.all(Col.notices).map((n) => n.title), contains('Welcome to the team'));
    });

    testWidgets('somebody who is blocked meanwhile is not counted', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      final before = people(app);
      app.as(app.me.id, 'setUserStatus', {'id': 'usr_zoya', 'status': 'blocked'});
      await app.rest();
      expect(button('Send to ${before - 1} people'), findsOneWidget);
    });

    test('says who got it in plain words', () {
      expect(receivers('customer'), 'Customers');
      expect(receivers('customer, rider'), 'Customers and riders');
      expect(receivers('customer, shopkeeper, support'), 'Customers, shopkeepers and support');
      expect(receivers('something new'), 'Something new');
    });
  });

  group('reviews', () {
    testWidgets('one is hidden and shown again, and the average follows', (tester) async {
      final app = await _admin(tester, Paths.adminReviews);
      final before = reviewFactsOf(app.all.all(Col.reviews));
      expect(app.page('${before.shown} reviews'), isTrue);
      final first = tester.widgetList<ReviewCard>(find.byType(ReviewCard)).first.review;
      expect(first.hidden, isFalse);
      await app.press(button('Hide'));
      expect(app.all.get(Col.reviews, first.id).hidden, isTrue);
      expect(app.page('${before.shown - 1} reviews'), isTrue);
      expect(
        find.descendant(of: find.byType(ReviewCard).first, matching: find.text('Hidden')),
        findsOneWidget,
      );
      expect(app.log.first.action, 'Hid a review');

      await app.press(find.text('Hidden'));
      expect(find.byType(ReviewCard), findsNWidgets(before.hidden + 1));
      for (var left = before.hidden + 1; left > 0; left--) {
        await app.press(button('Show'));
      }
      expect(app.all.all(Col.reviews).where((r) => r.hidden), isEmpty);
      // Nothing is hidden any more, so everything is back.
      expect(find.text('Hidden'), findsNothing);
      expect(app.page('${before.shown + before.hidden} reviews'), isTrue);
    });

    testWidgets('are filtered by a tap on a bar', (tester) async {
      final app = await _admin(tester, Paths.adminReviews);
      final facts = reviewFactsOf(app.all.all(Col.reviews));
      await app.press(named('2 stars, ${facts.spread[1]} reviews'));
      final shown = tester.widgetList<ReviewCard>(find.byType(ReviewCard));
      expect(shown, isNotEmpty);
      expect(shown.every((c) => c.review.stars == 2), isTrue);
      // The only one with a single star is hidden. It does not count, but it can be found.
      await app.press(named('1 star, 0 reviews'));
      expect(tester.widget<ReviewCard>(find.byType(ReviewCard)).review.hidden, isTrue);
      await app.press(button('Show'));
      expect(named('1 star, 1 review'), findsOneWidget);
      await app.press(find.text('All'));
      expect(tester.widgetList<ReviewCard>(find.byType(ReviewCard)).length, greaterThan(1));
    });

    testWidgets('a bar with nothing behind it', (tester) async {
      final app = await _admin(
        tester,
        Paths.adminReviews,
        prepare: (db) {
          for (final r in db.all(Col.reviews).where((r) => r.stars == 1).toList()) {
            db.remove(Col.reviews, r.id);
          }
        },
      );
      await app.press(named('1 star, 0 reviews'));
      expect(app.page('No 1 star reviews'), isTrue);
      await app.press(named('1 star, 0 reviews'));
      expect(find.byType(ReviewCard), findsWidgets);
    });

    testWidgets('newest first, a new one drops in, and the product opens', (tester) async {
      final app = await _admin(tester, Paths.adminReviews);
      final rated = {
        for (final r in app.all.all(Col.reviews))
          if (r.userId == 'usr_ananya') r.productId,
      };
      final id = [
        for (final o in app.all.all(Col.orders))
          if (o.customer.id == 'usr_ananya' && o.status == OrderStatus.delivered)
            for (final line in o.lines) line.productId,
      ].firstWhere((id) => !rated.contains(id));
      app.as('usr_ananya', 'reviewProduct', {'id': id, 'stars': 1, 'text': 'Not for me.'});
      await app.rest();
      expect(find.text('Not for me.'), findsOneWidget);
      final first = tester.widgetList<ReviewCard>(find.byType(ReviewCard)).first.review;
      expect(first.text, 'Not for me.');
      await app.press(
        find.descendant(
          of: find.byType(ReviewCard).first,
          matching: find.text(app.all.get(Col.products, id).name),
        ),
      );
      expect(app.path, Paths.shopProduct(id));
    });

    testWidgets('none yet', (tester) async {
      final app = await _admin(
        tester,
        Paths.adminReviews,
        prepare: (db) {
          for (final r in db.all(Col.reviews).toList()) {
            db.remove(Col.reviews, r.id);
          }
        },
      );
      expect(app.page('No reviews yet'), isTrue);
    });
  });

  group('activity log', () {
    AuditEntry entry(String action, String details) => AuditEntry(
      id: 'a',
      actorId: _shop,
      actorName: 'Ravi Shenoy',
      actorRole: Role.shopkeeper,
      action: action,
      details: details,
      at: _at(18, 9),
    );

    test('says what happened in plain sentences', () {
      for (final (action, details, did, note) in [
        (
          'Changed a price',
          'Crepe bandage: ₹90 to ₹95',
          'changed the price of Crepe bandage to ₹95',
          'Was ₹90',
        ),
        (
          'Received cash',
          '₹1,795.80 from Faizan Ahmed',
          'received ₹1,795.80 from Faizan Ahmed',
          '',
        ),
        (
          'Refunded an order',
          '₹120 on PL-1042. Two were broken',
          'refunded ₹120 for PL-1042',
          'Two were broken',
        ),
        (
          'Confirmed a phone number',
          'Aditya Bose',
          'confirmed the phone number of Aditya Bose',
          '',
        ),
        (
          'Sent a message to customer, rider',
          'Closed on Sunday',
          'notified customers and riders',
          'Closed on Sunday',
        ),
        (
          'Took down a banner',
          'Free for all. The coupon was deleted',
          'took down banner "Free for all"',
          'The coupon was deleted',
        ),
        ('Blocked an account', 'Zoya Khan, customer', 'blocked Zoya Khan, customer', ''),
        ('Approved an account', 'Kiran Gowda, rider', 'approved Kiran Gowda, rider', ''),
        ('Opened a bag again', 'PL-1042', 'reopened the bag of PL-1042', ''),
        (
          'Recalled a batch',
          'Crocin 650, batch PC2611. Some strips have the wrong label',
          'recalled batch PC2611 of Crocin 650',
          'Some strips have the wrong label',
        ),
        (
          'Took back a recall',
          'Crocin 650, batch PC2611',
          'cancelled the recall of batch PC2611 of Crocin 650',
          '',
        ),
        (
          'Swapped a batch',
          '2 × Crocin 650, PL-1042: PC2611 for PC2702',
          'swapped 2 × Crocin 650 in PL-1042',
          'Batch PC2611 for PC2702',
        ),
        (
          'Unpacked a bag that came back',
          'PL-1042. Thrown away: 1 × Insulin 30/70',
          'unpacked the returned bag of PL-1042',
          'Thrown away: 1 × Insulin 30/70',
        ),
        ('Unpacked a bag that came back', 'PL-1042', 'unpacked the returned bag of PL-1042', ''),
        (
          'Unpacked new stock',
          'S-117 from S. K. Traders, 3 products, 130 packs. Not in the box: 12 × Diaper rash cream',
          'unpacked S-117 from S. K. Traders, 3 products, 130 packs',
          'Not in the box: 12 × Diaper rash cream',
        ),
        ('Unpacked new stock', '1 product, 1 pack', 'unpacked 1 product, 1 pack', ''),
        ('Counted the drawer', '₹4,320. It fits', 'counted ₹4,320 in the drawer', 'It fits'),
        (
          'Corrected what a pack cost',
          'Paracetamol 650, batch KVP9457: ₹20 to ₹22',
          'corrected the purchase price of Paracetamol 650 to ₹22',
          'Was ₹20. Batch KVP9457',
        ),
        (
          'Counted the drawer',
          '₹600.50. ₹20 short. Wrong change',
          'counted ₹600.50 in the drawer',
          '₹20 short. Wrong change',
        ),
        ('Paid a rider', '₹120 by UPI to Faizan Ahmed', 'paid ₹120 by UPI to Faizan Ahmed', ''),
        (
          'Credited a wallet',
          '₹50 to S. Kumar: Sorry. It came late',
          'gave S. Kumar ₹50 in the wallet',
          'Sorry. It came late',
        ),
        (
          'Settled up with a rider',
          'Faizan Ahmed: received ₹769, paid ₹542 in cash',
          'settled up with Faizan Ahmed',
          'received ₹769, paid ₹542 in cash',
        ),
        // Details that look different, and something nobody thought of, are still readable.
        ('Changed a price', 'Everything', 'changed a price', 'Everything'),
        ('Watered the plants', 'All three', 'watered the plants', 'All three'),
      ]) {
        final line = describe(entry(action, details));
        expect((line.did, line.note), (did, note), reason: action);
      }
    });

    testWidgets('is filtered by person, kind and words', (tester) async {
      final app = await _admin(tester, Paths.adminAudit);
      final all = app.log.length;
      int shown() => app.container
          .read(activityDaysProvider(wholeLog))
          .fold(0, (n, day) => n + day.entries.length);
      expect(shown(), all);
      await app.press(find.text('Money'));
      expect(app.page('Received ₹'), isTrue);
      expect(app.page('Corrected the stock'), isFalse);
      await app.press(find.text('All'));
      await tester.enterText(find.byType(EditableText), 'ors orange');
      await app.rest();
      expect(app.page('Corrected the stock of ORS orange'), isTrue);
      expect(app.page('Received ₹'), isFalse);
      await tester.enterText(find.byType(EditableText), 'no such thing');
      await app.rest();
      expect(app.page('No activity found'), isTrue);
      await app.press(find.text('Show all'));
      expect(app.page('Received ₹'), isTrue);
      expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, isEmpty);
    });

    testWidgets('new entries come in at the top, and lead to what they are about', (tester) async {
      final app = await _admin(tester, Paths.adminAudit);
      final product = app.all.all(Col.products).firstWhere((p) => p.name == 'Crepe bandage');
      app.as(_shop, 'setProductActive', {'id': product.id, 'active': false});
      await app.rest(1500);
      expect(app.page('Today'), isTrue);
      expect(app.page('Took Crepe bandage off sale'), isTrue);
      await app.press(find.textContaining('Took Crepe bandage off sale'));
      await app.press(button('Open product'));
      expect(app.path, Paths.shopProduct(product.id));
    });

    testWidgets('an entry tells the reason, and who it was', (tester) async {
      final app = await _admin(tester, Paths.adminAudit);
      app.as(app.me.id, 'creditWallet', {
        'userId': 'usr_harish',
        'amount': 5000,
        'reason': 'It came two days late',
      });
      await app.rest(1500);
      expect(app.page('It came two days late'), isFalse, reason: 'the list stays short');
      await app.press(find.textContaining('₹50 in the wallet'));
      for (final words in ['It came two days late', 'You']) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      await app.press(button('Open profile'));
      expect(app.path, Paths.adminPerson('usr_harish'));
    });

    testWidgets('one person can be picked, also me', (tester) async {
      final app = await _admin(tester, Paths.adminAudit);
      app.as(app.me.id, 'setShopOpen', {'open': false});
      await app.rest(1500);
      expect(app.page('You, '), isTrue);
      final ravi = app.log.firstWhere((e) => e.actorId == _shop).actorName;
      await app.press(named('Filter by person, everyone'));
      await app.press(find.text('You'));
      expect(app.page('Closed the shop'), isTrue);
      expect(app.page('Received ₹'), isFalse);
      await app.press(named('Filter by person, You'));
      await app.press(find.text(ravi).last);
      expect(app.page('Closed the shop'), isFalse);
      expect(app.page('Received ₹'), isTrue);
      await app.press(named('Filter by person, $ravi'));
      await app.press(find.text('Everyone'));
      expect(app.page('Closed the shop'), isTrue);
    });

    testWidgets('nothing has happened yet', (tester) async {
      final app = await _admin(
        tester,
        Paths.adminAudit,
        prepare: (db) {
          for (final e in db.all(Col.audit).toList()) {
            db.remove(Col.audit, e.id);
          }
        },
      );
      expect(app.page('No activity yet'), isTrue);
    });
  });

  group('with the keyboard open', () {
    for (final (what, size, keyboard) in [
      ('on a phone', phone, 336.0),
      ('on a common phone', const Size(360, 780), 300.0),
      ('on a small phone', const Size(320, 640), 260.0),
    ]) {
      /// Types into [field] like somebody with a phone in the hand, and checks that neither the
      /// preview above it nor the button below it covers what is typed.
      Future<void> typeInSight(TestApp app, String field, String words) async {
        final tester = app.tester;
        final text = find.descendant(
          of: find.widgetWithText(AppField, field).first,
          matching: find.byType(EditableText),
        );
        await tester.showKeyboard(text);
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard * tester.view.devicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        await app.rest(500);
        await tester.enterText(text, words);
        await app.rest();
        final where = '"$field" at ${tester.getRect(text)}';
        for (final at in const [Alignment(-0.9, -0.8), Alignment(-0.9, 0.8)]) {
          expect(text.hitTestable(at: at), findsOneWidget, reason: '$where is covered at $at');
        }
        expect(tester.getRect(text).bottom, lessThan(size.height - keyboard), reason: where);
      }

      testWidgets('what is typed into a message stays in sight $what', (tester) async {
        final app = await _admin(tester, Paths.adminBroadcast, size: size);
        await typeInSight(app, 'Title', 'Closed on Sunday');
        await typeInSight(app, 'Message', 'We are back on Monday at eight.');
      });

      testWidgets('what is typed into a coupon stays in sight $what', (tester) async {
        final app = await _admin(tester, Paths.newCoupon, size: size);
        await typeInSight(app, 'Percent off', '20');
        await typeInSight(app, 'Name', 'Monsoon offer');
        await typeInSight(app, 'Code', 'RAIN20');
        await typeInSight(app, 'Terms', 'Only this week');
        await typeInSight(app, 'Minimum order', '300');
      });

      testWidgets('what is typed into a banner stays in sight $what', (tester) async {
        final app = await _admin(tester, Paths.adminPromos, size: size);
        await app.press(button('New banner'));
        await typeInSight(app, 'Title', 'Monsoon care');
        await typeInSight(app, 'Button', 'Look inside');
      });

      testWidgets('what is typed into the settings stays in sight $what', (tester) async {
        final app = await _admin(tester, Paths.adminSettings, size: size);
        await app.pressText('Points and invites');
        // The button to save comes up with the first letter.
        await typeInSight(app, 'For an invite, each', '75');
        expect(button('Save changes').hitTestable(), findsOneWidget);
      });

      for (final text in [1.0, 2.0]) {
        testWidgets('the place of the shop can be typed $what, words $text', (tester) async {
          final app = await _admin(tester, Paths.adminSettings, size: size, text: text);
          await app.pressText('Delivery');
          await app.press(named('Move the shop'));
          await tester.tap(find.text('Not there? Take it from another map'));
          await app.rest(500);
          // Not a place yet, so the keyboard stays, and there is something to say about it.
          await typeInSight(app, 'Coordinates', '12.97 and so on');
          expect(tester.testTextInput.isVisible, isTrue);
          expect(button('The shop is here').hitTestable(), findsOneWidget);
          await tester.enterText(find.byType(EditableText).last, '12.9784, 77.6408');
          tester.view.resetViewInsets();
          await app.rest(1500);
          await tester.tap(button('The shop is here'));
          await app.rest(1500);
          expect(app.page('Place on the map changed'), isTrue);
        });
      }
    }
  });

  group('for a screen reader', () {
    for (final (page, path) in [
      ('manage', Paths.adminMore),
      ('coupons', Paths.adminCoupons),
      ('a new coupon', Paths.newCoupon),
      ('a coupon', Paths.coupon('cpn_save50')),
      ('banners', Paths.adminPromos),
      ('a banner', Paths.adminPromos),
      ('shop settings', Paths.adminSettings),
      ('a notification', Paths.adminBroadcast),
      ('reviews', Paths.adminReviews),
      ('the activity log', Paths.adminAudit),
    ]) {
      testWidgets('everything has a name: $page', (tester) async {
        final handle = tester.ensureSemantics();
        final app = await _admin(tester, path, size: tall);
        if (page == 'a banner') await app.pressText('Vitamins for every day');
        if (page == 'shop settings') {
          for (final group in [
            'Shop',
            'Hours',
            'Delivery',
            'Rider pay',
            'Points and invites',
            'Currency and rounding',
          ]) {
            await app.pressText(group);
          }
          expect(app.page('make a bill of'), isTrue, reason: 'all of them are open');
        }
        expect(_nameless, findsNothing);
        handle.dispose();
      });
    }

    testWidgets('a group of the settings is one button that says whether it is open', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final app = await _admin(tester, Paths.adminSettings, size: tall);
      final group = find.semantics.byLabel(RegExp('^Rider pay\n'));
      Matcher says({required bool open}) =>
          isSemantics(isButton: true, hasTapAction: true, hasExpandedState: true, isExpanded: open);
      expect(group, says(open: false));
      tester.semantics.tap(group);
      await app.rest();
      expect(group, says(open: true));
      expect(app.page('For each trip'), isTrue);
      handle.dispose();
    });

    testWidgets('the delivery area is a slider with a name', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await _admin(tester, Paths.adminSettings, size: tall);
      await app.pressText('Delivery');
      final area = find.semantics.byLabel('Delivery area');
      expect(area, isSemantics(isSlider: true, value: '8 km', hasDecreaseAction: true));
      tester.semantics.increase(area);
      await app.rest();
      expect(area, isSemantics(isSlider: true, value: '9 km'));
      expect(app.page('Delivery area changed'), isTrue);
      handle.dispose();
    });

    testWidgets('the words on a ticket are a field with a name', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await _admin(tester, Paths.newCoupon, size: tall);
      expect(
        find.semantics.byLabel('What customers should know'),
        isSemantics(isTextField: true, value: '10% off any order.'),
      );
      await app.rest(100);
      handle.dispose();
    });
  });

  group('with less motion', () {
    testWidgets('changes in the settings have their room at once', (tester) async {
      final app = await _admin(
        tester,
        Paths.adminSettings,
        size: const Size(390, 1800),
        lessMotion: true,
      );
      await app.pressText('Rider pay');
      await app.pressText('Points and invites');
      await app.type('For each km', '9');
      // The capsule around the words, not only the words.
      double wide() => tester
          .getSize(
            find
                .ancestor(
                  of: find.textContaining('changed').last,
                  matching: find.byType(DecoratedBox),
                )
                .first,
          )
          .width;
      expect(app.page('Rider pay changed'), isTrue);
      final before = wide();
      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(AppField, 'For an invite, each'),
          matching: find.byType(EditableText),
        ),
        '60',
      );
      await tester.pump();
      expect(app.page('Rider pay and invite reward changed'), isTrue);
      expect(wide(), greaterThan(before + 40));
      await app.rest(600);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('a ticket has room for more words at once', (tester) async {
      final app = await _admin(
        tester,
        Paths.newCoupon,
        size: const Size(390, 4000),
        text: 1.6,
        lessMotion: true,
      );
      double high() => tester.getSize(find.byType(LiveTicket)).height;
      final before = high();
      final field = find.descendant(
        of: find.widgetWithText(AppField, '10% off any order.'),
        matching: find.byType(EditableText),
      );
      await tester.enterText(
        field,
        '10% off everything on the shelves, for all who come in from the rain with a wet umbrella '
        'and a story about it.',
      );
      await tester.pump();
      expect(high(), greaterThan(before + 20));
      await app.rest(600);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('a message has room for more words at once', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast, lessMotion: true);
      await app.type('Title', 'Closed on Sunday');
      double high() => tester.getSize(find.byType(MessageCard).last).height;
      final before = high();
      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(AppField, 'Message'),
          matching: find.byType(EditableText),
        ),
        'We are back on Monday at eight. In an emergency, call the shop.',
      );
      await tester.pump();
      expect(high(), greaterThan(before + 10));
      await app.rest(600);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('every page stands still at once', (tester) async {
      final app = await _admin(tester, Paths.adminMore, lessMotion: true);
      await app.rest(400);
      expect(tester.hasRunningAnimations, isFalse, reason: 'the list of tools');
      for (final path in [
        Paths.adminCoupons,
        Paths.newCoupon,
        Paths.adminPromos,
        Paths.adminSettings,
        Paths.adminBroadcast,
        Paths.adminReviews,
        Paths.adminAudit,
      ]) {
        await app.push(path);
        await app.rest(400);
        expect(tester.hasRunningAnimations, isFalse, reason: path);
        await app.back();
      }
    });

    testWidgets('a ticket is there and gone without a show', (tester) async {
      final app = await _admin(tester, Paths.newCoupon, lessMotion: true);
      await app.type('Name', 'Rain offer');
      final code = app.written('Code');
      // The code is stamped on letter by letter, and all of it is there.
      final letters = find.descendant(of: find.byType(StampedCode), matching: find.byType(Text));
      expect(tester.widgetList<Text>(letters).map((t) => t.data).join(), code);
      await app.rest(300);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.tap(button('Save'));
      await app.rest(400);
      expect(app.coupon(code)!.title, 'Rain offer');
      expect(app.path, isNot(Paths.newCoupon));
    });

    testWidgets('a message is on the phone and sent', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast, lessMotion: true);
      await app.type('Title', 'Closed on Sunday');
      final card = find.descendant(
        of: find.byType(MessageCard),
        matching: find.text('Closed on Sunday'),
      );
      expect(card, findsWidgets);
      await app.rest(300);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.tap(find.byType(CapsuleButton).last);
      await app.rest();
      await tester.tap(button('Send'));
      await app.rest(2000);
      expect(app.all.all(Col.notices).where((n) => n.title == 'Closed on Sunday'), isNotEmpty);
      expect(app.written('Title'), isEmpty);
    });

    testWidgets('the shop is on the map without a flight', (tester) async {
      final before = GeolocatorPlatform.instance;
      addTearDown(() => GeolocatorPlatform.instance = before);
      GeolocatorPlatform.instance = _OwnersPhone();
      final app = await _admin(tester, Paths.adminSettings, prepare: _firstDay, lessMotion: true);
      await app.press(button('Put it on the map'));
      // A town is laid out a little with every frame.
      await app.settle(600);
      expect(tester.hasRunningAnimations, isFalse, reason: 'the pin does not sway');
      await tester.tap(button('Use my location'));
      await app.settle(600);
      expect(tester.hasRunningAnimations, isFalse, reason: 'the pin stands');
      expect(tester.widget<ShopPin>(find.byType(ShopPin).last).up, isFalse);
      await tester.tap(button('The shop is here'));
      await app.rest(600);
      expect(app.page('Place on the map changed'), isTrue);
    });

    testWidgets('a banner has its new colour, and the settings their button', (tester) async {
      final app = await _admin(tester, Paths.adminPromos, lessMotion: true);
      await app.pressText('Vitamins for every day');
      await app.reach(named('Background: Pink'));
      await tester.tap(named('Background: Pink'));
      await app.rest(300);
      final cards = find.descendant(
        of: find.byType(PaintedBanner),
        matching: find.byType(PromoCard),
      );
      expect(cards, findsOneWidget);
      await tester.tap(button('Save'));
      await app.rest();

      await app.push(Paths.adminSettings);
      await app.pressText('Rider pay');
      await app.type('For each trip', '30');
      expect(button('Save changes').hitTestable(), findsOneWidget);
      await tester.tap(button('Save changes'));
      await app.rest(500);
      expect(button('Save changes'), findsNothing);
      expect(app.all.shop.riderBase, Money.of(30));
    });
  });

  group('manage', () {
    testWidgets('a number only where something waits, live', (tester) async {
      final app = await _admin(tester, Paths.adminMore, size: tall);
      final low = app.all.all(Col.products).where((p) => p.isLow).length;
      final open = app.container.read(ticketsByStatusProvider)[TicketStatus.open]!;
      expect(low, isPositive);
      expect(named('Stock, $low running low'), findsOneWidget);
      expect(named('Tickets, ${open.length} to answer'), findsOneWidget);
      for (final quiet in ['Reports', 'Riders', 'Wallets', 'Reviews', 'Coupons', 'Banners']) {
        expect(named(quiet), findsOneWidget, reason: quiet);
      }
      expect(named('Shop settings, open'), findsOneWidget);
      expect(tester.widget<DoorSign>(find.byType(DoorSign)).open, isTrue);

      app
        ..as(app.me.id, 'updateTicket', {'id': open.first.id, 'status': 'resolved'})
        ..as(app.me.id, 'setShopOpen', {'open': false});
      await app.rest();
      expect(named('Tickets, ${open.length - 1} to answer'), findsOneWidget);
      expect(named('Shop settings, closed'), findsOneWidget);
      expect(tester.widget<ShopFront>(find.byType(ShopFront)).open, 0);
    });

    testWidgets('what there is to collect and to pay leads to whom', (tester) async {
      final app = await _admin(tester, Paths.adminMore);
      final sums = app.container.read(openSumsProvider)!;
      expect(named('To collect, ${sums.cash}'), findsOneWidget);
      await tester.tap(named('To pay, ${sums.earned + sums.wallets}'));
      await app.rest();
      expect(find.text('${sums.earned}'), findsOneWidget);
      await tester.tap(find.text('${sums.wallets}'));
      await app.rest();
      expect(app.path, AdminPaths.wallets);
      await app.back();
      await tester.tap(named('To collect, ${sums.cash}'));
      await app.rest();
      expect(app.path, Paths.shopRiders);
    });

    testWidgets('a shop on its first day says what is missing and what to do', (tester) async {
      final app = await _admin(tester, Paths.adminMore, prepare: _firstDay);
      expect(app.page('Add location'), isTrue);
      expect(app.page('To collect'), isFalse, reason: 'nobody can owe anything yet');
      for (final (tool, words) in [
        ('Shop settings, not on the map yet', 'Nobody can order until it is on the map.'),
        ('Wallets', 'Wallets are empty'),
        ('Tickets', 'Everybody has an answer'),
        ('Reviews', 'No reviews yet'),
        ('Coupons', 'No coupons yet'),
        ('Banners', 'No banners yet'),
        ('Send notification', 'Nobody to notify yet'),
        ('Activity log', 'No activity yet'),
      ]) {
        await app.press(named(tool));
        expect(app.page(words), isTrue, reason: tool);
        await app.back();
      }
    });

    testWidgets('every tool and every screen of the shop opens', (tester) async {
      final app = await _admin(tester, Paths.adminMore);
      for (final (title, path) in [
        ('Shop settings', Paths.adminSettings),
        ('Reports', Paths.shopReports),
        ('Riders', Paths.shopRiders),
        ('Wallets', AdminPaths.wallets),
        ('Tickets', AdminPaths.tickets),
        ('Reviews', Paths.adminReviews),
        ('Coupons', Paths.adminCoupons),
        ('Banners', Paths.adminPromos),
        ('Send notification', Paths.adminBroadcast),
        // The shop's own tabs would lead an owner out of their part of the app.
        ('Counter', '${Paths.adminMore}/counter'),
        ('Stock', '${Paths.adminMore}/stock'),
        ('Categories', Paths.shopCategories),
        ('Rx register', Paths.rxRegister),
        ('Activity log', Paths.adminAudit),
        (app.me.name, Paths.profile),
        ('Notifications', Paths.notices),
        ('Settings', Paths.settings),
      ]) {
        await app.press(find.text(title));
        expect(app.path, path, reason: title);
        app.router.pop();
        await app.rest();
        expect(app.path, Paths.adminMore, reason: title);
      }
    });

    testWidgets('signs out', (tester) async {
      final app = await _admin(tester, Paths.adminMore);
      await app.press(find.text('Sign out'));
      if (button('Sign out').evaluate().isNotEmpty) await tester.tap(button('Sign out'));
      await app.rest(2000);
      expect(app.container.read(sessionProvider), isNull);
      expect(app.path, isNot(Paths.adminMore));
    });
  });
}
