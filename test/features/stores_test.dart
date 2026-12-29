import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/features/common/tick_mark.dart';
import 'package:pharmacy/features/ride/widgets/offer_card.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/app_harness.dart';
import '../support/pharmacy_server.dart';

/// A phone that may be asked where it is, and says yes.
final class _WillingPhone extends GeolocatorPlatform {
  var _now = LocationPermission.denied;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => _now;

  @override
  Future<LocationPermission> requestPermission() async => _now = LocationPermission.whileInUse;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) => const Stream.empty();
}

/// Those who check the app for a store get a text with every button to tap. It is in
/// docs/stores.md. Here somebody does what it says, so that the text cannot fall behind the app.
void main() {
  setUpAll(loadFonts);

  final guide = File('docs/stores.md').readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

  late TestApp app;
  late WidgetTester tester;

  Future<void> open(WidgetTester t) async {
    tester = t;
    app = await startApp(tester, path: Paths.signIn);
    app.container
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(server: 'https://try.example.com', serverName: 'Test'));
    await app.connectTo(PharmacyServer.new);
  }

  /// Scrolls down to [what] and taps it.
  Future<void> press(Finder what, {int then = 1500}) async {
    for (var i = 0; i < 14 && what.hitTestable().evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(195, 600), const Offset(0, -240));
      await app.settle(300);
    }
    await tester.tap(what.hitTestable().first);
    await app.settle(then);
  }

  /// Taps what the text calls [words].
  Future<void> tap(String words, {int then = 1500}) {
    expect(guide, contains('"$words"'), reason: 'The text for the stores has to say it like this');
    return press(find.text(words), then: then);
  }

  Future<void> swipe(String words, {Finder? within}) async {
    expect(guide, contains('"$words"'), reason: 'The text for the stores has to say it like this');
    final all = find.byWidgetPredicate((w) => w is SwipeToConfirm && w.label.startsWith(words));
    final track = tester.getRect(
      within == null ? all.last : find.descendant(of: within, matching: all),
    );
    await tester.dragFrom(track.centerLeft + const Offset(50, 0), Offset(track.width, 0));
    await app.settle(3000);
  }

  Future<void> signIn(String phone) async {
    expect(guide, contains(phone));
    final boxes = find.byType(EditableText);
    await tester.enterText(boxes.at(0), phone.replaceAll(' ', ''));
    await tester.enterText(boxes.at(1), demoPassword);
    await app.settle(300);
    await press(find.widgetWithText(CapsuleButton, 'Sign in'), then: 3000);
  }

  Future<void> signOut(String tab) async {
    await tap(tab);
    await press(find.text('Sign out'));
    // Only customers are asked, because their reminders stop.
    final sure = find.widgetWithText(CapsuleButton, 'Sign out').hitTestable();
    if (sure.evaluate().isNotEmpty) await press(sure);
    await app.settle(1500);
    expect(app.path, Paths.signIn);
  }

  testWidgets('one order goes through all hands on one phone', (t) async {
    final before = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _WillingPhone();
    addTearDown(() => GeolocatorPlatform.instance = before);
    await open(t);
    Order order() => app.all
        .all(Col.orders)
        .where((o) => o.customer.name == 'Ananya Rao')
        .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

    await signIn('55500 00001');
    await press(find.bySemanticsLabel(RegExp('^Add Paracetamol 650')));
    await tap('View basket');
    await tap('Checkout');
    await swipe('Swipe to order');
    expect(order().status, OrderStatus.placed);
    app.router.go(Paths.customerHome);
    await app.settle();
    await signOut('Account');

    await signIn('55500 00002');
    await tap('New orders');
    await press(find.text(order().customer.name));
    await tap('Accept order', then: 9000);
    await press(find.textContaining('Paracetamol 650').last, then: 2500);
    await tap('Mark as packed', then: 9000);
    expect(order().status, OrderStatus.packed);
    app.router.go(Paths.shopHome);
    await app.settle();
    await signOut('More');

    await signIn('55500 00003');
    expect(guide, contains('the order for Jeevan Bima Nagar'));
    final place = find.textContaining('Jeevan Bima Nagar');
    for (var i = 0; i < 14 && place.hitTestable().evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(195, 600), const Offset(0, -240));
      await app.settle(300);
    }
    await swipe(
      'Swipe to accept',
      within: find.ancestor(of: place.hitTestable(), matching: find.byType(OfferCard)),
    );
    await tap('Reached pharmacy');
    await tester.enterText(find.byType(EditableText).last, order().pickupCode!);
    await app.settle(3000);
    expect(order().status, OrderStatus.pickedUp);
    await tap('Continue');
    app.router.go(Paths.riderHome);
    await app.settle();
    // With a bag on the way it is only there.
    await tap('Account');
    await tap('Settings');
    await press(find.text('Sign out'), then: 2500);
    expect(app.path, Paths.signIn);

    await signIn('55500 00001');
    await tap('Orders');
    await tap('Track order');
    expect(app.path, Paths.customerOrder(order().id));
    expect(guide, contains('"Show"'));
    expect(find.text('Show'), findsOne);
    // The whole card can be tapped, not only the word.
    await press(find.bySemanticsLabel('Show code'));
    expect(find.bySemanticsLabel(RegExp(order().deliveryCode!.split('').join(' ?'))), findsWidgets);
    app.router.go(Paths.customerHome);
    await app.settle();
    await signOut('Account');

    await signIn('55500 00003');
    await tap('Deliver to Ananya');
    await tap('Continue');
    await swipe('Swipe on arrival');
    expect(order().status, OrderStatus.arrived);
    await tap('Cash collected');
    await tester.enterText(find.byType(EditableText).last, order().deliveryCode!);
    await app.settle(4000);
    await tap('Done');
    expect(order().status, OrderStatus.delivered);
  });

  testWidgets('a new account can be made and deleted', (t) async {
    await open(t);
    await tap('Create account');
    final boxes = find.byType(EditableText);
    for (final (i, words) in ['A reviewer', '5550012345', 'three blue boats'].indexed) {
      await tester.enterText(boxes.at(i), words);
    }
    await app.settle(300);
    await press(find.byType(TickMark));
    await press(find.widgetWithText(CapsuleButton, 'Create account'), then: 3500);
    final me = app.me.id;
    expect(app.path, Paths.customerHome);
    await tap('Account');
    await tap('Settings');
    await tap('Delete account');
    await tester.enterText(find.byType(EditableText).last, 'three blue boats');
    await app.settle(300);
    await press(find.widgetWithText(CapsuleButton, 'Delete account'), then: 3000);
    expect(app.all.find(Col.users, me), isNull);
    expect(app.path, Paths.signIn);
  });

  testWidgets('a review can be reported, and the owner finds the report', (t) async {
    await open(t);
    await signIn('55500 00001');
    await press(find.bySemanticsLabel(RegExp('^Paracetamol 650')), then: 2500);
    expect(guide, contains('the flag beside one of its reviews'));
    await press(find.byIcon(Icons.flag_outlined));
    await press(find.text(ReportReason.advertising.label));
    await press(find.text('Send report'));
    app.router.go(Paths.customerHome);
    await app.settle();
    await signOut('Account');

    await signIn('55500 00004');
    await tap('Manage');
    await tap('Tickets');
    await press(find.textContaining('Reported review: Paracetamol 650'));
    expect(find.text(ReportReason.advertising.label), findsOne);
    expect(find.text('Hide'), findsOne);
  });
}
