import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';

/// Goes through the demo the way somebody does who has just installed the app: opens it, takes the
/// tour, signs in as the customer, orders a medicine, waits until the shop has packed it, and then
/// switches to every other role.
///
/// [picture] is called at each stop with a name for what is on the screen.
Future<void> walkThroughTheDemo(
  WidgetTester tester, {
  required Future<void> Function(String name) picture,
}) async {
  Finder said(Pattern words) => find.bySemanticsLabel(words);

  // Who made it.
  await tester.see(find.text('Open the demo'));
  await picture('00-made-by');
  await tester.tapOn(find.text('Open the demo'));

  // The tour.
  await tester.see(find.text('Next'));
  await picture('01-welcome');
  await tester.tapOn(find.text('Next'));
  await tester.tapOn(find.text('Next'));
  await tester.tapOn(find.text('Get started'));
  await tester.see(find.text('Login as'));
  await picture('02-roles');

  // Any number gets in.
  await tester.tapOn(find.text('Customer'));
  await tester.see(find.byType(MobileField));
  await tester.enterText(find.byType(EditableText), '98765 43210');
  await tester.see(find.text('Continue'));
  await picture('02-sign-in');

  // An order.
  await tester.tapOn(find.text('Continue'));
  final paracetamol = said(RegExp('^Add Paracetamol 650'));
  await tester.see(paracetamol);
  await picture('03-customer');
  await tester.tapOn(paracetamol);
  await tester.tapOn(said(RegExp('^View basket')));
  await tester.see(said(RegExp('^Checkout')));
  await picture('04-basket');
  await tester.tapOn(said(RegExp('^Checkout')));
  await tester.see(find.byType(SwipeToConfirm));
  await picture('05-checkout');
  final track = tester.getRect(find.byType(SwipeToConfirm).last);
  await tester.timedDragFrom(
    track.centerLeft + const Offset(40, 0),
    Offset(track.width - 80, 0),
    const Duration(milliseconds: 600),
  );
  await tester.see(find.text('Track order'));
  await picture('06-placed');

  // The shop accepts and packs it while the customer watches.
  await tester.tapOn(find.text('Track order'));
  await tester.see(
    find.textContaining(RegExp('Order packed|is picking up|picked up your|Arriving in')),
  );
  await picture('07-order');

  // The same shop through the eyes of the others.
  await tester.tapOn(said('Back'));
  await tester.tapOn(find.text('Account'));
  for (final (i, (role, own, tab)) in const [
    ('Shopkeeper', 'Today', 'More'),
    ('Rider', 'Home', 'Account'),
    ('Admin', 'Overview', 'Manage'),
    ('Support', 'Tickets', 'Account'),
  ].indexed) {
    await tester.scrollTo(said('Switch to $role'));
    await tester.tapOn(said('Switch to $role'));
    await tester.see(find.text(own));
    await picture('${'${i + 8}'.padLeft(2, '0')}-${role.toLowerCase()}');
    await tester.tapOn(find.text(tab));
  }
}

extension on WidgetTester {
  /// Waits until [what] is on the screen and has come to rest. Something always moves in this app,
  /// so `pumpAndSettle` would wait for ever.
  Future<void> see(Finder what, {int seconds = 90}) async {
    for (var tenth = 0; what.hitTestable().evaluate().isEmpty; tenth++) {
      if (tenth > seconds * 10) fail('Waited $seconds seconds for $what');
      await pump(const Duration(milliseconds: 100));
    }
    for (var tenth = 0; tenth < 12; tenth++) {
      await pump(const Duration(milliseconds: 100));
    }
  }

  /// Moves the page up until [what] is on the screen.
  Future<void> scrollTo(Finder what) async {
    await see(find.byType(CustomScrollView));
    await dragUntilVisible(
      what,
      find.byType(CustomScrollView).hitTestable().last,
      const Offset(0, -160),
    );
  }

  /// Taps [what] as soon as it is there.
  Future<void> tapOn(Finder what) async {
    await see(what);
    await tap(what.hitTestable().first);
    await pump(const Duration(milliseconds: 100));
  }
}
