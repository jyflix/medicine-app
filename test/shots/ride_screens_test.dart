import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/kit.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/app_harness.dart';

/// Pictures of every page of a rider, for looking at them.
void main() {
  setUpAll(loadFonts);

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    testWidgets('home, $look', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderHome, dark: dark);
      await app.settle(1500);
      await shot(tester, 'ride_home_offers_$look');
    });

    testWidgets('a whole delivery, $look', (tester) async {
      final app = await startApp(tester, role: Role.rider, path: Paths.riderHome, dark: dark);
      final order = app.all.all(Col.orders).firstWhere((o) => o.status == OrderStatus.packed);
      Order now() => app.all.get(Col.orders, order.id);
      app.as(app.me.id, 'takeJob', {'id': order.id});
      await app.settle(1500);
      await shot(tester, 'ride_home_job_$look');
      await app.push(Paths.riderJob(order.id));
      await app.settle(1500);
      await shot(tester, 'ride_job_1shop_$look');

      app.write(Role.shopkeeper, order.id, 'It is ready at the counter. The pickup code is ${now().pickupCode}.');
      await tester.tap(find.text('I am at the counter'));
      await app.settle();
      await shot(tester, 'ride_job_2code_$look');
      await tester.tap(find.text('Use ${now().pickupCode}'));
      await app.settle(2500);
      await app.settle(20000);
      await shot(tester, 'ride_job_3ride_$look');
      await app.settle(45000);
      await shot(tester, 'ride_job_4near_$look');
      await tester.drag(find.byType(SwipeToConfirm), const Offset(400, 0));
      await app.settle(3000);
      await shot(tester, 'ride_job_5cash_$look');
      await tester.tap(find.text('₹400'));
      await app.settle();
      await shot(tester, 'ride_job_5change_$look');
      await tester.tap(find.text('UPI').first);
      await app.settle();
      await shot(tester, 'ride_job_5upi_$look');
      await tester.tap(find.text('Card').first);
      await app.settle();
      await shot(tester, 'ride_job_5card_$look');
      await tester.tap(find.text('Cash').first);
      await app.settle();
      await tester.tap(find.text('I have the cash'));
      await app.settle();
      app.write(Role.customer, order.id, 'Coming to the door. My code is ${now().deliveryCode}.', as: order.customer.id);
      await app.settle();
      await shot(tester, 'ride_job_6door_$look');
      await tester.tap(find.text('Use ${now().deliveryCode}'));
      await app.settle(6500);
      await shot(tester, 'ride_job_7done_$look');
    });
  }

  testWidgets('going online', (tester) async {
    final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
    await tester.tap(find.bySemanticsLabel('Online'));
    await filmstrip(tester, 'ride_home_offline', [0, 200, 500, 900, 1400, 1900, 2300, 2800], columns: 4);
    await app.settle(1000);
    await tester.tap(find.bySemanticsLabel('Online'));
    await filmstrip(tester, 'ride_home_online', [0, 60, 160, 260, 400, 600, 800, 1000, 1300, 1700, 2200, 2800], columns: 6);
  });
}

extension on TestApp {
  /// Writes in the chat of an order, as whoever plays [role] or as [as].
  void write(Role role, String orderId, String text, {String? as}) {
    final who = as ?? person(role).id;
    final chat = this.as(who, 'orderChat', {'id': orderId})! as Json;
    this.as(who, 'sendMessage', {'id': chat['id'], 'text': text});
  }
}
