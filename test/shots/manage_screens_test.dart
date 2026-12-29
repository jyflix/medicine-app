import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/features/admin/admin_paths.dart';
import 'package:pharmacy/features/admin/manage/capsule_slider.dart';
import 'package:pharmacy/features/admin/manage/days_off.dart';
import 'package:pharmacy/features/admin/manage/settings_draft.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';

const _small = Size(320, 640), _tablet = Size(834, 1112);

/// A phone that is held by somebody who stands in the shop.
final class _AtTheShop extends GeolocatorPlatform {
  _AtTheShop({this.allowed = LocationPermission.whileInUse});

  final LocationPermission allowed;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => allowed;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async => Position(
    latitude: 12.9716,
    longitude: 77.5946,
    timestamp: DateTime(2026, 6, 18),
    accuracy: 9,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

const _pages = {
  'more': Paths.adminMore,
  'coupons': Paths.adminCoupons,
  'coupon_new': Paths.newCoupon,
  'banners': Paths.adminPromos,
  'settings': Paths.adminSettings,
  'message': Paths.adminBroadcast,
  'reviews': Paths.adminReviews,
  'log': Paths.adminAudit,
};

Future<TestApp> _open(
  WidgetTester tester,
  String path, {
  bool dark = false,
  double text = 1,
  Size size = phone,
  void Function(Db db)? prepare,
}) async {
  final app = await startApp(
    tester,
    role: Role.admin,
    path: Paths.adminMore,
    dark: dark,
    text: text,
    size: size,
    prepare: prepare,
  );
  if (path != Paths.adminMore) await app.push(path);
  return app;
}

extension on TestApp {
  Future<void> tap(Finder what) async {
    Scrollable.ensureVisible(tester.element(what.first), alignment: 0.4).ignore();
    await settle(200);
    await tester.tap(what.first);
    await settle();
  }

  /// Types, and leaves the page to react as long as [ms] says.
  Future<void> type(String field, String words, [int ms = 500]) async {
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(AppField, field).first,
        matching: find.byType(EditableText),
      ),
      words,
    );
    if (ms > 0) await settle(ms);
  }

  Future<void> scroll(double by) async {
    await tester.drag(find.byType(AppPage).last, Offset(0, -by));
    await settle();
  }

  /// Taps and lets the first frame pass, so that a film can begin.
  Future<void> start(Finder what) async {
    await tester.tap(what.first);
    await tester.pump();
  }
}

void main() {
  for (final MapEntry(key: name, value: path) in _pages.entries) {
    testWidgets('$name light', (tester) async {
      await _open(tester, path);
      await shot(tester, 'manage_${name}_light');
    });
    testWidgets('$name dark', (tester) async {
      await _open(tester, path, dark: true);
      await shot(tester, 'manage_${name}_dark');
    });
    testWidgets('$name with large words', (tester) async {
      await _open(tester, path, text: 2);
      await shot(tester, 'manage_${name}_large');
    });
    testWidgets('$name on a small phone', (tester) async {
      await _open(tester, path, size: _small);
      await shot(tester, 'manage_${name}_small');
    });
    testWidgets('$name on a tablet', (tester) async {
      await _open(tester, path, size: _tablet);
      await shot(tester, 'manage_${name}_tablet');
    });
  }

  testWidgets('manage, all of it', (tester) async {
    await _open(tester, Paths.adminMore, size: const Size(390, 1700));
    await shot(tester, 'manage_more_whole');
  });

  testWidgets('one coupon, all of it', (tester) async {
    await _open(tester, Paths.coupon('cpn_welcome'), size: const Size(390, 2100));
    await shot(tester, 'manage_coupon_whole');
  });

  for (final (look, dark, text) in const [
    ('light', false, 1.0),
    ('dark', true, 1.0),
    ('largest', false, 1.3),
  ]) {
    testWidgets('settings, group by group, $look', (tester) async {
      final app = await _open(
        tester,
        Paths.adminSettings,
        size: const Size(390, 1500),
        dark: dark,
        text: text,
      );
      for (final group in SettingsGroup.values) {
        await app.push(AdminPaths.settings(group));
        if (group == SettingsGroup.hours) await app.tap(find.text('Open 24 hours'));
        await app.settle();
        await shot(tester, 'manage_settings_${group.name}_$look');
        if (group == SettingsGroup.hours) await app.tap(find.text('Undo'));
        app.router.pop();
        await app.settle();
      }
    });
  }

  for (final (look, dark, text, size) in const [
    ('light', false, 1.0, phone),
    ('dark', true, 1.0, phone),
    ('large', false, 2.0, _small),
    ('small', false, 1.0, _small),
    ('tablet', false, 1.0, _tablet),
  ]) {
    testWidgets('days off, $look', (tester) async {
      final app = await _open(
        tester,
        AdminPaths.settings(SettingsGroup.hours),
        dark: dark,
        text: text,
        size: size,
      );
      await app.tap(find.bySemanticsLabel('Open on Saturdays'));
      final sunday = find.bySemanticsLabel('Open on Sundays');
      if (look == 'light' || look == 'dark') {
        final week = tester.getRect(find.byType(WeekShutters));
        await tester.tap(sunday);
        await filmstrip(
          tester,
          'manage_days_off_film_$look',
          [16, 64, 112, 160, 224, 288, 368, 480, 640],
          columns: 1,
          crop: week.inflate(6),
        );
      } else {
        await app.tap(sunday);
      }
      await Scrollable.ensureVisible(tester.element(find.byType(WeekShutters)), alignment: 0.4);
      await app.settle();
      await shot(tester, 'manage_days_off_$look');

      await app.push(AdminPaths.settings(SettingsGroup.holidays));
      await shot(tester, 'manage_holidays_none_$look');
      await app.tap(find.text('Add holiday'));
      await app.tap(find.text('26'));
      await app.tap(find.text('OK'));
      await app.settle();
      await shot(tester, 'manage_holidays_$look');
    });
  }

  testWidgets('the banner editor', (tester) async {
    final app = await _open(tester, Paths.adminPromos);
    await app.tap(find.text('Vitamins for every day').last);
    await shot(tester, 'manage_banner_edit');
  });

  testWidgets('a message on its way', (tester) async {
    final app = await _open(tester, Paths.adminBroadcast);
    await app.type('Title', 'Closed on Sunday');
    await app.type('Message', 'We are back on Monday at eight.');
    await app.tap(find.text('Riders'));
    await app.scroll(-900);
    await shot(tester, 'manage_message_typed');
  });

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('previews fold away, $look', (tester) async {
      final app = await _open(tester, Paths.coupon('cpn_care15'), dark: dark);
      await app.scroll(420);
      await shot(tester, 'manage_coupon_folded_$look');
      await app.go(Paths.adminMore);
      await app.push(Paths.adminBroadcast);
      await app.type('Title', 'Closed on Sunday');
      await app.type('Message', 'We are back on Monday at eight.');
      await app.scroll(420);
      await shot(tester, 'manage_message_folded_$look');
    });
  }

  for (final (name, size, keyboard) in [('phone', phone, 336.0), ('small', _small, 260.0)]) {
    testWidgets('writing with the keyboard open, $name', (tester) async {
      Future<void> write(TestApp app, String field, String words, String picture) async {
        final text = find.descendant(
          of: find.widgetWithText(AppField, field).first,
          matching: find.byType(EditableText),
        );
        await tester.showKeyboard(text);
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard * tester.view.devicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        await app.settle(500);
        await app.type(field, words, 900);
        await shot(tester, 'manage_keyboard_${picture}_$name');
      }

      final app = await _open(tester, Paths.adminBroadcast, size: size);
      await write(app, 'Title', 'Closed on Sunday', 'title');
      const words = 'We are back on Monday at eight. Order today and we bring it.';
      await write(app, 'Message', words, 'message');
      tester.view.resetViewInsets();
      await app.go(Paths.adminMore);
      await app.push(Paths.newCoupon);
      await write(app, 'Name', 'Monsoon offer', 'coupon');
      tester.view.resetViewInsets();
      await app.go(Paths.adminMore);
      await app.push(AdminPaths.settings(SettingsGroup.points));
      await write(app, 'Reward for each friend', '75', 'settings');
    });
  }

  group('the first day,', () {
    /// Nothing but the owner, the shelves and a shop without an address, as on a new server.
    void firstDay(Db db) {
      for (final col in Col.values) {
        if (col == Col.categories) continue;
        for (final row in db.all(col).toList()) {
          final stays = row is ShopSettings || row is AppUser && row.role == Role.admin;
          if (!stays) db.remove(col, row.id);
        }
      }
      db.put(
        Col.settings,
        db.shop.copyWith(at: const GeoPoint(0, 0), addressLine: '', open: false),
      );
    }

    for (final (name, dark) in [('light', false), ('dark', true)]) {
      testWidgets(name, (tester) async {
        for (final (page, path) in [
          ('more', Paths.adminMore),
          ('banners', Paths.adminPromos),
          ('message', Paths.adminBroadcast),
        ]) {
          await _open(tester, path, dark: dark, prepare: firstDay);
          await shot(tester, 'manage_first_${page}_$name');
        }
      });
    }
  });

  group('the place of the shop,', () {
    setUp(() {
      final was = GeolocatorPlatform.instance;
      addTearDown(() => GeolocatorPlatform.instance = was);
      GeolocatorPlatform.instance = _AtTheShop();
    });

    /// A new shop, as a server without any data begins.
    void withoutPlace(Db db) => db.put(
      Col.settings,
      db.shop.copyWith(at: const GeoPoint(0, 0), addressLine: '', open: false),
    );

    for (final (name, dark, text, size) in [
      ('light', false, 1.0, phone),
      ('dark', true, 1.0, phone),
      ('large', false, 2.0, phone),
      ('small', false, 1.0, _small),
      ('small_large', false, 2.0, _small),
      ('tablet', false, 1.0, _tablet),
    ]) {
      testWidgets(name, (tester) async {
        final app = await _open(
          tester,
          AdminPaths.settings(SettingsGroup.area),
          dark: dark,
          text: text,
          size: size,
          prepare: withoutPlace,
        );
        await shot(tester, 'manage_place_none_$name');
        await app.tap(find.text('Set location'));
        await app.settle(600);
        await shot(tester, 'manage_place_ask_$name');
        await tester.tap(find.widgetWithText(CapsuleButton, 'Use my location'));
        await app.settle(2200);
        await shot(tester, 'manage_place_found_$name');
        await tester.tap(find.text('Enter coordinates'));
        await app.settle(300);
        final keyboard = size == _small ? 260.0 : 336.0;
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard * tester.view.devicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        await app.settle(300);
        const words = '12.9784, 77.6408';
        for (var i = 1; i <= words.length; i++) {
          await app.type('Coordinates', words.substring(0, i), 60);
        }
        await app.settle(1600);
        await shot(tester, 'manage_place_typed_$name');
        await app.type('Coordinates', 'https://maps.example/x7Yq', 800);
        await shot(tester, 'manage_place_wrong_$name');
        tester.view.resetViewInsets();
        await app.settle(300);
        await tester.tap(find.text('Confirm location'));
        await app.settle(1600);
        await shot(tester, 'manage_place_set_$name');
      });
    }

    testWidgets('how the pin finds it', (tester) async {
      final app = await _open(
        tester,
        AdminPaths.settings(SettingsGroup.area),
        prepare: withoutPlace,
      );
      await app.start(find.text('Set location'));
      await filmstrip(tester, 'manage_place_film_open', const [
        80, 160, 260, 400, 1200, 2000, //
      ], columns: 6);
      await tester.tap(find.widgetWithText(CapsuleButton, 'Use my location'));
      await filmstrip(tester, 'manage_place_film_find', const [
        60, 160, 300, 500, 700, 860, 920, 980, 1040, 1300, //
      ], columns: 5);
      await app.start(find.text('Confirm location'));
      await filmstrip(tester, 'manage_place_film_set', const [
        100, 250, 400, 600, 900, 1400, //
      ], columns: 6);
    });

    testWidgets('a phone that may not tell', (tester) async {
      GeolocatorPlatform.instance = _AtTheShop(allowed: LocationPermission.deniedForever);
      final app = await _open(
        tester,
        AdminPaths.settings(SettingsGroup.area),
        prepare: withoutPlace,
      );
      await app.tap(find.text('Set location'));
      await app.settle(600);
      await tester.tap(find.widgetWithText(CapsuleButton, 'Use my location'));
      await app.settle(700);
      await shot(tester, 'manage_place_blocked');
    });
  });

  group('film:', () {
    testWidgets('the ticket is printed', (tester) async {
      final app = await _open(tester, Paths.adminMore);
      app.router.push<void>(Paths.newCoupon).ignore();
      await tester.pump();
      await filmstrip(tester, 'manage_ticket_film_print', const [
        100, 250, 330, 420, 500, 600, 700, 800, 950, 1200, //
      ], columns: 5);
    });

    testWidgets('a saved ticket falls', (tester) async {
      final app = await _open(tester, Paths.adminCoupons);
      await app.push(Paths.newCoupon);
      await app.type('Name', 'Monsoon offer');
      await app.start(find.widgetWithText(CapsuleButton, 'Save'));
      await filmstrip(tester, 'manage_ticket_film_tear', const [
        100, 200, 260, 320, 380, 440, 500, 560, 640, 760, 900, 1100, 1400, 1900, 2600, //
      ], columns: 5);
    });

    testWidgets('a message lands while it is typed', (tester) async {
      final app = await _open(tester, Paths.adminBroadcast);
      await app.type('Title', 'Closed on', 0);
      await filmstrip(tester, 'manage_message_film_land', const [
        60, 120, 180, 260, 360, 520, 800, //
      ], columns: 7);
    });

    testWidgets('phones step in, and buzz when it is sent', (tester) async {
      final app = await _open(tester, Paths.adminBroadcast);
      await app.type('Title', 'Closed on Sunday');
      await app.type('Message', 'We are back on Monday at eight.');
      await app.start(find.text('Riders'));
      await filmstrip(tester, 'manage_message_film_out', const [
        60, 140, 240, 400, 700, //
      ], columns: 5);
      await app.start(find.text('Customers'));
      await filmstrip(tester, 'manage_message_film_phones', const [
        60, 140, 240, 400, 700, //
      ], columns: 5);
      await app.start(find.byType(CapsuleButton).last);
      await app.settle();
      await shot(tester, 'manage_message_ask');
      await app.start(find.widgetWithText(CapsuleButton, 'Send'));
      await filmstrip(tester, 'manage_message_film_sent', const [
        100, 250, 400, 460, 520, 580, 700, 1000, 1400, 1900, 2400, 3200, //
      ], columns: 6);
      await app.tap(find.byIcon(Icons.history_rounded));
      await shot(tester, 'manage_message_list');
    });

    testWidgets('the button to save comes and goes', (tester) async {
      final app = await _open(tester, AdminPaths.settings(SettingsGroup.points));
      await app.type('Earn per ${Money.of(100)}', '3', 0);
      await filmstrip(tester, 'manage_settings_film_change', const [
        60, 140, 240, 360, 600, //
      ], columns: 5);
      await app.start(find.widgetWithText(CapsuleButton, 'Save'));
      await filmstrip(tester, 'manage_settings_film_save', const [
        100, 250, 400, 600, 800, 1000, 1300, 1700, 2200, 3000, //
      ], columns: 5);
    });

    testWidgets('the delivery area grows with the slider', (tester) async {
      final app = await _open(tester, AdminPaths.settings(SettingsGroup.area));
      final slider = tester.getRect(find.byType(CapsuleSlider));
      final hand = await tester.startGesture(
        Offset(slider.left + slider.width * 0.35, slider.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 30));
      await hand.moveBy(Offset(slider.width * 0.35, 0));
      await tester.pump();
      await filmstrip(tester, 'manage_settings_film_area', const [
        40, 100, 180, 300, 600, //
      ], columns: 5);
      await hand.up();
      await app.settle();
    });

    testWidgets('a banner is painted', (tester) async {
      final app = await _open(tester, Paths.adminPromos);
      await app.start(find.text('Vitamins for every day').last);
      await filmstrip(tester, 'manage_banner_film_open', const [
        100, 200, 300, 450, 700, //
      ], columns: 5);
      await app.type('Title', 'Vitamins for every morning', 0);
      await filmstrip(tester, 'manage_banner_film_type', const [60, 160, 400], columns: 3);
      final plum = find.bySemanticsLabel('Background: Plum');
      Scrollable.ensureVisible(tester.element(plum), alignment: 0.7).ignore();
      await app.settle(300);
      await app.start(plum);
      await filmstrip(tester, 'manage_banner_film_paint', const [
        60, 140, 240, 360, 520, 800, //
      ], columns: 6);
    });

    testWidgets('a review is hidden and the figures follow', (tester) async {
      final app = await _open(tester, Paths.adminReviews);
      await app.scroll(200);
      await app.start(find.widgetWithText(CapsuleButton, 'Hide'));
      await filmstrip(tester, 'manage_reviews_film_hide', const [
        60, 200, 400, 700, 1100, 1700, //
      ], columns: 6);
    });

    testWidgets('the sign on the door turns', (tester) async {
      final app = await _open(tester, Paths.adminMore);
      app.as(app.me.id, 'setShopOpen', {'open': false});
      await tester.pump();
      await filmstrip(tester, 'manage_more_film_sign', const [
        40, 120, 200, 300, 420, 600, 900, //
      ], columns: 7);
    });
  });
}
