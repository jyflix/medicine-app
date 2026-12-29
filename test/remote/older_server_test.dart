import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'support.dart';

/// The app has learned something, and the shop has not updated its server yet.
void main() {
  test('what an older server does not know, the app says in kind words', () async {
    final server = await openShop();
    final order = await server.as('cust').placeOrder(server.draft());
    final chat = await server.as('cust').orderChat(order.id);
    await server.as('shop1').sendMessage(chat.id, text: 'We are packing it.');
    server.unheard.add('report');
    final phone = await server.phoneOf('cust');
    final said = phone.app.db.get(Col.threads, chat.id).last!;
    Future<void> report() =>
        phone.app.report(said.id, threadId: chat.id, reason: ReportReason.advertising);

    await expectLater(
      report(),
      throwsA(
        isFault('older-server').having(
          (fault) => fault.message,
          'message',
          "Sorry, this pharmacy's server is too old for that. Please ask the pharmacy to update it.",
        ),
      ),
    );
    expect(server.db.all(Col.threads).where((t) => t.isReport), isEmpty);

    // Everything else goes on, and so does this once the server is updated.
    await phone.app.toggleFavourite('p1');
    server.unheard.clear();
    await report();
    expect(phone.app.db.all(Col.threads).where((t) => t.isReport), hasLength(1));
    server.expectLikeNew(phone);
  });
}
