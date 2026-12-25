import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/kit.dart';
import 'package:pillion/core/state/reads.dart';
import 'package:pillion/features/admin/manage/audience.dart';
import 'package:pillion/features/admin/manage/audit_reads.dart';
import 'package:pillion/features/admin/manage/audit_words.dart';
import 'package:pillion/features/admin/manage/banner_list.dart';
import 'package:pillion/features/admin/manage/banner_paint.dart';
import 'package:pillion/features/admin/manage/capsule_slider.dart';
import 'package:pillion/features/admin/manage/coupon_card.dart';
import 'package:pillion/features/admin/manage/coupon_words.dart';
import 'package:pillion/features/admin/manage/delivery_area.dart';
import 'package:pillion/features/admin/manage/live_ticket.dart';
import 'package:pillion/features/admin/manage/message_card.dart';
import 'package:pillion/features/admin/manage/phones.dart';
import 'package:pillion/features/admin/manage/review_facts.dart';
import 'package:pillion/features/admin/manage/review_views.dart';
import 'package:pillion/features/admin/manage/settings_draft.dart';
import 'package:pillion/features/admin/manage/ticket_printer.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

const _shop = 'usr_ravi';

/// A moment in June 2026. The 18th, a Thursday, is today.
DateTime _at(int day, [int hour = 0, int minute = 0]) => DateTime(2026, 6, day, hour, minute);

/// Something that can be pressed, by what it says to a screen reader.
Finder named(String label) => find.byWidgetPredicate(
  (w) => (w is Pressable && w.label == label) || (w is CapsuleSwitch && w.label == label),
  description: 'the button "$label"',
);

/// The main action of a page or a question.
Finder button(String label) => find.widgetWithText(CapsuleButton, label);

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
      expect(exampleOf(free, Money.of(500), shop).freeAnyway, isTrue);
    });

    test('knows where a coupon is in its life', () {
      expect(make().stageOn(now), CouponStage.running);
      expect(make(from: _at(20)).stageOn(now), CouponStage.scheduled);
      expect(make(to: _at(17, 23, 59)).stageOn(now), CouponStage.ended);
      expect(make(from: _at(20)).datesOn(now), contains('From'));
      expect(make(to: _at(17, 23, 59)).datesOn(now), startsWith('Ended'));
    });

    test('says who can use it', () {
      expect(whoCanUse(make(firstOrderOnly: true, minOrder: Money.of(199)), now), contains('₹199'));
      expect(whoCanUse(make(perUser: 0), now), isNot(contains('once')));
    });
  });

  group('coupons', () {
    testWidgets('running and ended ones, with how often they were used', (tester) async {
      final app = await _admin(tester, Paths.adminCoupons);
      expect(app.page('4 running'), isTrue);
      expect(find.text('WELCOME20'), findsOneWidget);
      await app.reach(find.text('FESTIVE25'));
      expect(app.page('Ended'), isTrue);
    });

    testWidgets('one is switched off and on again', (tester) async {
      final app = await _admin(tester, Paths.adminCoupons);
      await app.press(named('SAVE50 on'));
      expect(app.coupon('SAVE50')!.active, isFalse);
      expect(app.page('3 running'), isTrue);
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
      await app.press(button('Save coupon'));
      expect(app.page('Give it a name.'), isTrue);

      await app.type('Name', 'Monsoon offer');
      expect(app.written('Code'), 'MONSOON10');
      await app.type('Percent off', '15');
      expect(app.written('Code'), 'MONSOON15');
      expect(tester.widget<TicketPrinter>(find.byType(TicketPrinter)).coupon.worth, '15% off');

      await app.type('At most, if you like', '80');
      await app.type('Smallest basket', '300');
      await app.pressText('Twice');
      await app.pressText('1 week');
      await app.reach(find.textContaining('In short'));
      expect(app.page('₹80 off'), isTrue);

      await app.press(button('Save coupon'));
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
      expect(app.page('5 running'), isTrue);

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
        for (final kind in CouponKind.values) {
          final right = tester.getRect(find.text(kind.label).first).right;
          expect(right, lessThan(size.width - Gap.page), reason: '${kind.label} is cut off');
        }
        await app.type('Name', 'Rain offer');
        final code = app.written('Code');
        await tester.tap(button('Save coupon'));
        await app.rest();
        expect(app.coupon(code)!.title, 'Rain offer');
        expect(app.path, isNot(Paths.newCoupon));
      });
    }

    testWidgets('an amount off, and free delivery', (tester) async {
      final app = await _admin(tester, Paths.newCoupon);
      await app.pressText('Amount off');
      await app.type('Amount off', '75');
      await app.type('Name', 'Onam');
      expect(app.written('Code'), 'ONAM75');
      await app.pressText('Free delivery');
      expect(app.written('Code'), 'ONAM');
      // Going back finds the amount as it was.
      await app.pressText('Amount off');
      expect(app.written('Code'), 'ONAM75');
      await app.press(button('Save coupon'));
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

      await app.reach(find.text('Words on the ticket'));
      final words = find.widgetWithText(AppField, '10% off any order.');
      await tester.enterText(
        find.descendant(of: words, matching: find.byType(EditableText)),
        'Only this week',
      );
      await app.rest();
      await app.pressText('First order only');
      expect(find.text('Only this week'), findsWidgets);
      await app.press(button('Write it for me'));
      expect(find.text('Only this week'), findsNothing);
    });

    testWidgets('values that make no sense are explained', (tester) async {
      final app = await _admin(tester, Paths.newCoupon);
      await app.type('Name', 'Too good');
      await app.type('Percent off', '150');
      await app.press(button('Save coupon'));
      expect(app.page('Between 1 and 100.'), isTrue);
      await app.type('Percent off', '20');
      await app.type('Code', 'SAVE50');
      await app.press(button('Save coupon'));
      expect(app.page('There is already a coupon called SAVE50.'), isTrue);
      await app.pressText('Amount off');
      await app.type('Amount off', '0');
      await app.press(button('Save coupon'));
      expect(app.page('Enter how much comes off.'), isTrue);
      expect(app.all.all(Col.coupons), hasLength(5));
    });

    testWidgets('a used one keeps its code', (tester) async {
      final app = await _admin(tester, Paths.coupon('cpn_care15'));
      expect(app.page('its code has to stay'), isTrue);
      final code = tester.widget<AppField>(find.widgetWithText(AppField, 'Code'));
      expect(code.enabled, isFalse);
      await app.type('Percent off', '18');
      await app.press(button('Save coupon'));
      expect(app.coupon('CARE15')!.value, 18);
      expect(app.coupon('CARE15')!.used, greaterThan(0));
    });

    testWidgets('is deleted after a question, with the banner that leads to it', (tester) async {
      final app = await _admin(tester, Paths.adminCoupons);
      await app.press(find.text('Free delivery'));
      expect(app.path, Paths.coupon('cpn_freeride'));
      await app.pressText('Delete coupon');
      expect(app.page('Banners that lead to it are taken down.'), isTrue);
      await app.press(button('Keep it'));
      expect(app.coupon('FREERIDE'), isNotNull);
      await app.pressText('Delete coupon');
      await app.press(button('Delete coupon'));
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
      await app.press(button('See all coupons'));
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
      expect(app.page('3 running, 1 to come'), isTrue);
      expect(find.byType(CouponCard), findsWidgets);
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
      expect(app.page('4 showing'), isTrue);
      expect(find.byType(PromoCard), findsWidgets);
      expect(find.byType(BannerCard), findsNWidgets(4));
      expect(app.page('Shows the coupon FREERIDE'), isTrue);
      expect(app.page('Opens the prescription upload'), isTrue);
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
      expect(order(app), ['prm_prescription', 'prm_delivery', 'prm_vitamins', 'prm_pressure']);
      expect([for (final p in app.all.all(Col.promos)) p.sort]..sort(), [1, 2, 3, 4]);
      expect(
        tester.widgetList<BannerCard>(find.byType(BannerCard)).first.promo.id,
        'prm_prescription',
      );
    });

    testWidgets('one is moved without dragging', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      final handle = tester.ensureSemantics();
      final card = tester.widgetList<BannerCard>(find.byType(BannerCard)).first;
      card.onMove(0, 1);
      await app.rest();
      expect(order(app).take(2), ['prm_prescription', 'prm_delivery']);
      final actions = tester
          .widgetList<Semantics>(
            find.descendant(of: find.byType(BannerCard).first, matching: find.byType(Semantics)),
          )
          .expand(
            (s) =>
                s.properties.customSemanticsActions?.keys ??
                const Iterable<CustomSemanticsAction>.empty(),
          )
          .map((a) => a.label);
      expect(actions, ['Move down']);
      handle.dispose();
    });

    testWidgets('a new one is made while it is painted', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      await app.press(button('New banner'));
      await tester.tap(button('Save banner'));
      await app.rest();
      expect(app.page('Give the banner a title.'), isTrue);

      await app.type('Title', 'Monsoon care');
      await app.type('Words under it', 'Umbrellas are at the counter.');
      Promo shown() => tester.widget<PaintedBanner>(find.byType(PaintedBanner)).promo;
      expect(shown().title, 'Monsoon care');

      await app.press(find.text('Category'));
      await tester.tap(button('Save banner'));
      await app.rest();
      expect(app.page('Choose which category.'), isTrue);
      final shelf = app.all.all(Col.categories).first;
      await app.press(find.text(shelf.name));
      await app.press(named('Heart'));
      expect(shown().art, 'heart');
      await app.press(named('Background: Blue'));
      expect(shown().colorA, 0xFF2358D6);
      await app.press(named('Button and details: Mint'));

      await tester.tap(button('Save banner'));
      await app.rest();
      final saved = app.all.all(Col.promos).firstWhere((p) => p.title == 'Monsoon care');
      expect(saved.body, 'Umbrellas are at the counter.');
      expect(saved.target, 'category:${shelf.id}');
      expect((saved.art, saved.colorA, saved.colorB), ('heart', 0xFF2358D6, 0xFFB8F2D8));
      expect(saved.cta, 'Shop now');
      expect(saved.sort, 5);
      expect(app.page('5 showing'), isTrue);
    });

    testWidgets('keeps its size while the brush goes over it', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      await app.pressText('Send us your prescription');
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
      await app.press(find.text('Product'));
      expect(app.page('Which product?'), isTrue);
      await tester.enterText(find.byType(EditableText).last, 'crepe');
      await app.rest();
      await tester.tap(find.text('Crepe bandage').last);
      await app.rest();
      await tester.tap(button('Save banner'));
      await app.rest();
      final product = app.all.all(Col.products).firstWhere((p) => p.name == 'Crepe bandage');
      expect(app.all.get(Col.promos, 'prm_vitamins').target, 'product:${product.id}');

      app.as(_shop, 'setProductActive', {'id': product.id, 'active': false});
      await app.rest();
      expect(app.page('Not shown. Crepe bandage is off sale'), isTrue);
      expect(app.page('3 showing'), isTrue);
    });

    testWidgets('one is switched off, and another deleted', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      await app.pressText('Vitamins for every day');
      await app.press(find.text('Switched on'));
      await tester.tap(button('Save banner'));
      await app.rest();
      expect(app.all.get(Col.promos, 'prm_vitamins').active, isFalse);
      expect(app.page('3 showing'), isTrue);
      expect(app.page('Switched off'), isTrue);

      await app.pressText('Vitamins for every day');
      await app.press(find.text('Delete banner'));
      await tester.tap(button('Delete banner'));
      await app.rest();
      expect(app.all.find(Col.promos, 'prm_vitamins'), isNull);
      expect(find.byType(BannerCard), findsNWidgets(3));
    });

    testWidgets('says why one is not shown, and what to do when there is none', (tester) async {
      final app = await _admin(tester, Paths.adminPromos);
      final free = app.coupon('FREERIDE')!;
      app.as(app.me.id, 'saveCoupon', free.copyWith(active: false).toJson());
      await app.rest();
      expect(app.page('Not shown. FREERIDE is switched off'), isTrue);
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
      await app.type('Name', '');
      // Closed again, and still found.
      await app.press(find.text('Shop'));
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(app.page('Give the shop a name.'), isTrue);
      expect(app.page('Check the email address, or leave it empty.'), isTrue);
      expect(app.page('It looks like name@bank.'), isTrue);
      expect(shop(app).name, isNotEmpty);
      await app.type('Name', 'Corner Pharmacy');
      await app.type('Email', 'hello@corner.example');
      await app.type('UPI ID', 'corner@okbank');
      expect(find.byType(UpiQr), findsOneWidget);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).upiId, 'corner@okbank');
      expect(shop(app).email, 'hello@corner.example');
      expect(app.log.first.details, 'UPI payments now go to corner@okbank');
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
      await app.press(find.text('Currency'));
      expect(app.page('Prices look like ₹1,249.50'), isTrue);
      expect(app.page('Only the sign changes'), isFalse);
      await app.press(find.text('€'));
      expect(app.page('Prices look like €1,249.50'), isTrue);
      expect(app.page('₹100 becomes €100'), isTrue);
      await tester.tap(button('Save changes'));
      await app.rest();
      expect(shop(app).currency, '€');
      expect(app.page('Up to 8 km, €25, free from €299'), isTrue);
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

  group('message everyone', () {
    List<Notice> about(TestApp app, String title) => [
      ...app.all.all(Col.notices).where((n) => n.title == title),
    ];

    testWidgets('counts who gets it, asks, and lands on every phone', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      final customers = app.all
          .all(Col.users)
          .where((u) => u.role == Role.customer && u.isActive)
          .length;
      expect(button('Send to $customers people'), findsOneWidget);
      await app.type('Title', 'Closed on Sunday');
      await app.type('Message', 'We stay at home.');
      final phones = tester.widget<PhonesPreview>(find.byType(PhonesPreview));
      expect((phones.title, phones.body), ('Closed on Sunday', 'We stay at home.'));

      await tester.tap(button('Send to $customers people'));
      await app.rest();
      expect(app.page('Send this to $customers people?'), isTrue);
      await tester.tap(button('Not yet'));
      await app.rest();
      expect(about(app, 'Closed on Sunday'), isEmpty);
      expect(app.written('Title'), 'Closed on Sunday');

      await tester.tap(button('Send to $customers people'));
      await app.rest();
      await tester.tap(button('Send it'));
      await app.rest(500);
      expect(app.page('Sent to $customers people'), isTrue);
      final sent = about(app, 'Closed on Sunday');
      expect(sent, hasLength(customers));
      expect(sent.every((n) => n.body == 'We stay at home.'), isTrue);

      // Then the page is ready for the next one, and remembers this one.
      await app.rest(2000);
      expect(app.written('Title'), isEmpty);
      await app.reach(find.text('Sent before'));
      expect(app.page('Customers, by you, just now'), isTrue);
    });

    testWidgets('the button only says that it worked when it did', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      final send = find.descendant(
        of: find.byType(CapsuleButton).last,
        matching: find.textContaining('Send to'),
      );
      // The tick stands where the words were.
      bool ticked() =>
          tester
              .widget<Opacity>(find.ancestor(of: send, matching: find.byType(Opacity)).first)
              .opacity <
          0.5;

      await tester.tap(send);
      await app.rest(400);
      expect(app.page('Write a title.'), isTrue);
      expect(ticked(), isFalse, reason: 'nothing was sent without a title');

      await app.type('Title', 'Closed on Sunday');
      await tester.tap(send);
      await app.rest();
      await tester.tap(button('Not yet'));
      await app.rest(700);
      expect(ticked(), isFalse, reason: 'nothing was sent after "Not yet"');

      await tester.tap(send);
      await app.rest();
      await tester.tap(button('Send it'));
      await app.rest(700);
      expect(ticked(), isTrue, reason: 'it is out, together with the words that say so');
      expect(app.page('Sent to'), isTrue);
      await app.rest(1200);
      expect(ticked(), isFalse);

      await app.type('Title', 'Open again');
      await tester.tap(send);
      await app.rest();
      await tester.tap(button('Not yet'));
      await app.rest(700);
      expect(ticked(), isFalse, reason: 'the second one was not sent');
    });

    testWidgets('the next one can be written at once', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      await app.type('Title', 'Closed on Sunday');
      await tester.tap(find.byType(CapsuleButton).last);
      await app.rest();
      await tester.tap(button('Send it'));
      await app.rest(700);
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
      await tester.tap(find.byType(CapsuleButton).last);
      await app.rest();
      await tester.tap(button('Send it'));
      await app.rest(700);
      await app.back();
      expect(app.path, isNot(Paths.adminBroadcast));
      // The page would have been cleared by now, and nothing goes wrong without it.
      await app.rest();
      expect(about(app, 'Closed on Sunday'), isNotEmpty);
    });

    testWidgets('several roles, with a link that only customers get', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      final counts = app.container.read(audienceProvider);
      expect(counts.containsKey(Role.admin), isFalse);
      final riders = counts[Role.rider]!, customers = counts[Role.customer]!;
      await app.type('Title', 'Rain is coming');
      await app.press(find.text('Riders'));
      expect(app.page('For customers'), isTrue);
      await app.press(find.text('Offers'));
      await tester.tap(button('Send to ${customers + riders} people'));
      await app.rest();
      await tester.tap(button('Send it'));
      await app.rest();
      final sent = about(app, 'Rain is coming');
      expect(sent, hasLength(customers + riders));
      for (final n in sent) {
        final isCustomer = app.all.get(Col.users, n.userId).role == Role.customer;
        expect(n.route, isCustomer ? Paths.offers : '', reason: n.userId);
      }
      await app.rest(2000);
      expect(app.page('Customers and riders, by you'), isTrue);
    });

    testWidgets('needs a title and somebody to get it', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      await app.press(find.text('Customers'));
      expect(find.text('Where does it lead?'), findsNothing);
      await tester.tap(button('Send'));
      await app.rest();
      expect(app.page('Write a title.'), isTrue);
      expect(app.page('Choose who gets it.'), isTrue);
      await app.type('Title', 'Only for one');
      await app.press(find.text('Support'));
      expect(app.page('Choose who gets it.'), isFalse);
      await tester.tap(button('Send to 1 person'));
      await app.rest();
      expect(app.page('Send this to 1 person?'), isTrue);
      await tester.tap(button('Send it'));
      await app.rest();
      expect(about(app, 'Only for one'), hasLength(1));
      await app.rest(2000);
    });

    testWidgets('somebody who is blocked meanwhile is not counted', (tester) async {
      final app = await _admin(tester, Paths.adminBroadcast);
      final before = app.container.read(audienceProvider)[Role.customer]!;
      app.as(app.me.id, 'setUserStatus', {'id': 'usr_zoya', 'status': 'blocked'});
      await app.rest();
      expect(button('Send to ${before - 1} people'), findsOneWidget);
    });

    test('says who got it in plain words', () {
      expect(receivers('customer'), 'Customers');
      expect(receivers('customer, delivery partner'), 'Customers and riders');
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
      expect(app.page('Only ${first.userName.split(' ').first} still sees it'), isTrue);
      expect(app.log.first.action, 'Hid a review');

      await app.press(find.text('Hidden'));
      expect(find.byType(ReviewCard), findsNWidgets(before.hidden + 1));
      while (button('Show again').evaluate().isNotEmpty && !app.page('Show all')) {
        await app.press(button('Show again'));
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
      await app.press(button('Show again'));
      expect(named('1 star, 1 review'), findsOneWidget);
      await app.press(find.text('Show all'));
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
      expect(app.page('No review has this many stars'), isTrue);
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
      await app.press(named('Open ${app.all.get(Col.products, id).name}'));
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
          'changed the price of Crepe bandage',
          'From ₹90 to ₹95',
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
          'Sent a message to customer, delivery partner',
          'Closed on Sunday',
          'wrote to customers and riders',
          'Closed on Sunday',
        ),
        (
          'Took down a banner',
          'Free for all. The coupon was deleted',
          'took down the banner "Free for all"',
          'The coupon was deleted',
        ),
        ('Blocked an account', 'Zoya Khan, customer', 'blocked Zoya Khan, customer', ''),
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
      expect(app.page('received ₹'), isTrue);
      expect(app.page('corrected the stock'), isFalse);
      await app.press(find.text('Everything'));
      await tester.enterText(find.byType(EditableText), 'ors orange');
      await app.rest();
      expect(app.page('corrected the stock of ORS orange'), isTrue);
      expect(app.page('received ₹'), isFalse);
      await tester.enterText(find.byType(EditableText), 'no such thing');
      await app.rest();
      expect(app.page('Nothing in the log fits'), isTrue);
      await app.press(find.text('Show everything'));
      expect(app.page('received ₹'), isTrue);
      expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, isEmpty);
    });

    testWidgets('new entries come in at the top, and lead to what they are about', (tester) async {
      final app = await _admin(tester, Paths.adminAudit);
      final product = app.all.all(Col.products).firstWhere((p) => p.name == 'Crepe bandage');
      app.as(_shop, 'setProductActive', {'id': product.id, 'active': false});
      await app.rest(1500);
      expect(app.page('Today'), isTrue);
      expect(app.page('took Crepe bandage off sale'), isTrue);
      await app.press(find.textContaining('took Crepe bandage off sale'));
      expect(app.path, Paths.shopProduct(product.id));
    });

    testWidgets('my own entries say so', (tester) async {
      final app = await _admin(tester, Paths.adminAudit);
      app.as(app.me.id, 'setShopOpen', {'open': false});
      await app.rest(1500);
      expect(app.page('You closed the shop'), isTrue);
      await app.press(find.text('You').first);
      expect(app.page('received ₹'), isFalse);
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
      expect(app.page('Nothing has happened yet'), isTrue);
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
        await typeInSight(app, 'Smallest basket', '300');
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
    }
  });

  group('with less motion', () {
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
      await tester.tap(button('Save coupon'));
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
      await tester.tap(button('Send it'));
      await app.rest(2000);
      expect(app.all.all(Col.notices).where((n) => n.title == 'Closed on Sunday'), isNotEmpty);
      expect(app.written('Title'), isEmpty);
    });

    testWidgets('a banner has its new colour, and the settings their button', (tester) async {
      final app = await _admin(tester, Paths.adminPromos, lessMotion: true);
      await app.pressText('Send us your prescription');
      await app.reach(named('Background: Pink'));
      await tester.tap(named('Background: Pink'));
      await app.rest(300);
      final cards = find.descendant(
        of: find.byType(PaintedBanner),
        matching: find.byType(PromoCard),
      );
      expect(cards, findsOneWidget);
      await tester.tap(button('Save banner'));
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
    testWidgets('every tool says what is going on in it, live', (tester) async {
      final app = await _admin(tester, Paths.adminMore);
      expect(app.page('4 running'), isTrue);
      expect(app.page('4 showing'), isTrue);
      expect(app.page('Open day and night'), isTrue);
      final since = _at(12);
      final fresh = app.all.all(Col.reviews).where((r) => !r.createdAt.isBefore(since)).length;
      expect(app.page('$fresh reviews this week'), isTrue);

      app
        ..as(app.me.id, 'deleteCoupon', {'id': 'cpn_save50'})
        ..as(app.me.id, 'deletePromo', {'id': 'prm_vitamins'})
        ..as(app.me.id, 'setShopOpen', {'open': false});
      await app.rest();
      expect(app.page('3 running'), isTrue);
      expect(app.page('3 showing'), isTrue);
      expect(app.page('Closed for now'), isTrue);
      expect(app.page('You, just now'), isTrue);
    });

    testWidgets('every tool and every screen of the shop opens', (tester) async {
      final app = await _admin(tester, Paths.adminMore);
      for (final (title, path) in [
        ('Coupons', Paths.adminCoupons),
        ('Banners', Paths.adminPromos),
        ('Shop settings', Paths.adminSettings),
        ('Message everyone', Paths.adminBroadcast),
        ('Reviews', Paths.adminReviews),
        ('Activity log', Paths.adminAudit),
        ('Stock', Paths.shopStock),
        ('Riders and cash', Paths.shopRiders),
        ('Reports', Paths.shopReports),
        ('Categories', Paths.shopCategories),
        ('Your profile', Paths.profile),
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
