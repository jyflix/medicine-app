import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late World w;
  late Rpc cust, other, shop, rider, rider2, help, boss;
  setUp(() {
    w = World();
    cust = w.as('cust');
    other = w.as('other');
    shop = w.as('shop1');
    rider = w.as('ride1');
    rider2 = w.as('ride2');
    help = w.as('help');
    boss = w.as('boss');
  });

  ChatThread thread(String id) => w.db.get(Col.threads, id);

  /// Everyone's notifications since the last call, as (who, title, body, where it leads).
  List<(String, String, String, String)> news() {
    final all = [for (final n in w.db.all(Col.notices)) (n.userId, n.title, n.body, n.route)];
    for (final n in w.db.all(Col.notices).toList()) {
      w.db.remove(Col.notices, n.id);
    }
    return all;
  }

  /// Whether [user] still has the thread on their phone.
  bool sees(String user, String threadId) {
    final phone = Db()..apply(w.engine.snapshot((id: user, role: w.user(user).role)));
    return phone.find(Col.threads, threadId) != null;
  }

  Future<Order> order({bool accepted = false, String? takenBy}) async {
    final o = await cust.placeOrder(w.draft({'para': 1}));
    if (accepted || takenBy != null) await shop.acceptOrder(o.id);
    if (takenBy != null) await w.as(takenBy).takeJob(o.id);
    return w.order(o.id);
  }

  group('an order chat', () {
    test('is one conversation, whoever opens it', () async {
      final o = await order(takenBy: 'ride1');
      final chat = await cust.orderChat(o.id);
      expect(
        (chat.kind, chat.customerId, chat.orderNumber, chat.subject),
        (ThreadKind.order, 'cust', o.number, 'Order ${o.number}'),
      );
      expect(chat.members, ['cust', 'ride1']);
      final changes = <Touched>[];
      w.engine.changes.listen(changes.add);
      for (final user in ['cust', 'shop1', 'ride1', 'help', 'boss']) {
        expect((await w.as(user).orderChat(o.id)).id, chat.id, reason: user);
      }
      expect(changes, isEmpty, reason: 'looking is not a change');
      expect(w.db.all(Col.threads), hasLength(1));
    });

    test('can be started by the shop, support or an admin', () async {
      for (final user in ['shop1', 'help', 'boss']) {
        final o = await order();
        final chat = await w.as(user).orderChat(o.id);
        expect(chat.members, ['cust'], reason: user);
        news();
        await w.as(user).sendMessage(chat.id, text: 'About your order');
        expect(news().first, ('cust', 'Person $user', 'About your order', Paths.chat(chat.id)));
        expect(sees('cust', chat.id), isTrue);
        expect(sees('other', chat.id), isFalse);
      }
    });

    test('is closed to everybody else', () async {
      final o = await order(takenBy: 'ride1');
      await w.refuses('not-found', () => other.orderChat(o.id));
      await w.refuses('not-found', () => rider2.orderChat(o.id));
      await w.refuses('not-found', () => cust.orderChat('made-up'));
      final chat = await cust.orderChat(o.id);
      for (final stranger in [other, rider2]) {
        await w.refuses('not-found', () => stranger.sendMessage(chat.id, text: 'Hello'));
        await w.refuses('not-found', () => stranger.readThread(chat.id));
      }
      final sale = await shop.counterSale(
        items: const [CartItem(productId: 'para', qty: 1)],
        method: PayMethod.cash,
      );
      await w.refuses('not-found', () => shop.orderChat(sale.id));
    });

    test('tells the other people in it, each on their own screen', () async {
      final o = await order(takenBy: 'ride1');
      final chat = await cust.orderChat(o.id);
      final route = Paths.chat(chat.id);
      news();
      await cust.sendMessage(chat.id, text: 'Please ring twice');
      expect(news(), [
        ('ride1', 'Person cust', 'Please ring twice', route),
        ('shop1', 'Person cust', 'Please ring twice', route),
      ]);
      await rider.sendMessage(chat.id, text: 'Two minutes away');
      expect(news(), [
        ('cust', 'Person ride1', 'Two minutes away', route),
        ('shop1', 'Person ride1', 'Two minutes away', route),
      ]);
      await shop.sendMessage(chat.id, photo: 'pic_1');
      expect(news(), [
        ('cust', 'Person shop1', 'Sent a photo', route),
        ('ride1', 'Person shop1', 'Sent a photo', route),
      ]);
      expect(thread(chat.id).status, TicketStatus.open, reason: 'only tickets have a status');
      expect(thread(chat.id).agentId, isNull);
    });

    test('follows the order from rider to rider', () async {
      final o = await order(accepted: true);
      final chat = await cust.orderChat(o.id);
      await cust.sendMessage(chat.id, text: 'The bell is broken');
      expect(sees('ride1', chat.id), isFalse);

      await rider.takeJob(o.id);
      expect(sees('ride1', chat.id), isTrue);
      await rider.sendMessage(chat.id, text: 'I will call you');

      await shop.assignRider(o.id, 'ride2');
      expect(thread(chat.id).members, ['cust', 'ride2']);
      news();
      await cust.sendMessage(chat.id, text: 'Are you new?');
      expect({for (final n in news()) n.$1}, {'ride2', 'shop1'});
    });

    test('shows each rider only what was said since they came', () async {
      final o = await order(accepted: true);
      final chat = await cust.orderChat(o.id);
      List<String> reads(String id, Role role) => [
        for (final m
            in (viewOf((id: id, role: role), Col.threads, thread(chat.id))! as ChatThread).messages)
          m.text,
      ];
      void later() => w.time = w.time.add(const Duration(minutes: 1));

      await cust.sendMessage(chat.id, text: 'Is this one safe with my heart medicine?');
      later();
      await rider.takeJob(o.id);
      expect(reads('ride1', Role.rider), isEmpty);
      final opened = await rider.orderChat(o.id);
      expect(opened.messages, isEmpty, reason: 'opening it must not give away more');
      expect(opened.unreadFor('ride1'), 0);
      await rider.sendMessage(chat.id, text: 'I am on my way');
      expect(reads('ride1', Role.rider), ['I am on my way']);

      later();
      await shop.assignRider(o.id, 'ride2');
      expect(reads('ride2', Role.rider), isEmpty);
      await cust.sendMessage(chat.id, text: 'Are you new?');
      expect(reads('ride2', Role.rider), ['Are you new?']);

      later();
      await shop.assignRider(o.id, 'ride1');
      expect(reads('ride1', Role.rider), isEmpty, reason: 'they came back just now');
      expect(reads('cust', Role.customer), hasLength(3));
      expect(reads('shop1', Role.shopkeeper), hasLength(3));
      expect(thread(chat.id).joinedAt.keys, ['ride1'], reason: 'no trace of who has left');
    });

    for (final (how, code, leave) in <(String, String, Future<void> Function(Order))>[
      ('another rider gets the job', 'not-found', (o) => shop.assignRider(o.id, 'ride2')),
      ('they pass the job on', 'not-found', (o) => rider.passJob(o.id)),
      ('the order is cancelled', 'closed', (o) => shop.cancelOrder(o.id, 'We ran out')),
      ('the order is delivered', 'closed', (o) => w.advance(o.id, OrderStatus.delivered)),
      ('nobody was home', 'closed', (o) => w.advance(o.id, OrderStatus.returned)),
    ]) {
      test('shuts out the rider once $how', () async {
        final o = await order(takenBy: 'ride1');
        final chat = await cust.orderChat(o.id);
        await rider.sendMessage(chat.id, text: 'On my way');
        await cust.sendMessage(chat.id, text: 'I waited all day');
        final phone = Db()..apply(w.engine.snapshot((id: 'ride1', role: Role.rider)));
        w.engine.changes.listen(
          (touched) => phone.apply(w.engine.delta((id: 'ride1', role: Role.rider), touched)),
        );

        await leave(o);

        expect(phone.all(Col.threads), isEmpty, reason: 'it goes from their phone at once');
        final quotes = phone.all(Col.notices).where((n) => n.body.contains('I waited'));
        expect(quotes, isEmpty, reason: 'and so does what it said in their news');
        expect(sees('ride1', chat.id), isFalse);
        await w.refuses('not-found', () => rider.sendMessage(chat.id, text: 'Hello?'));
        await w.refuses('not-found', () => rider.readThread(chat.id));
        await w.refuses(code, () => rider.orderChat(o.id));
        // People ask the pharmacist about their medicines here, which is not for riders.
        news();
        await cust.sendMessage(chat.id, text: 'Can I take this with my heart medicine?');
        final told = {for (final n in news()) n.$1};
        expect(told, isNot(contains('ride1')));
        expect(told, contains('shop1'));
      });
    }

    test('started after the delivery is without the rider', () async {
      final o = await order(takenBy: 'ride1');
      await w.advance(o.id, OrderStatus.delivered);
      expect((await cust.orderChat(o.id)).members, ['cust']);
    });

    test('is not possible once the customer has left', () async {
      final o = await order(takenBy: 'ride1');
      await w.advance(o.id, OrderStatus.delivered);
      await cust.deleteAccount('secret1');
      for (final staff in [shop, help, boss]) {
        await w.refuses('no-account', () => staff.orderChat(o.id));
      }
    });

    test('reaches an admin when the shop has nobody at the counter', () async {
      await boss.setUserStatus('shop1', UserStatus.blocked);
      final o = await order();
      final chat = await cust.orderChat(o.id);
      news();
      await cust.sendMessage(chat.id, text: 'Hello?');
      expect(news(), [('boss', 'Person cust', 'Hello?', Paths.chat(chat.id))]);
    });
  });

  group('a question for the pharmacist', () {
    Future<ChatThread> ask({String? productId = 'para'}) => cust.openTicket(
      subject: 'Paracetamol',
      text: 'How much for my son?',
      topic: pharmacistTopic,
      productId: productId,
    );

    test('goes to the shop, and support sees it', () async {
      news();
      final t = await ask();
      expect((t.isForPharmacist, t.productId), (true, 'para'));
      expect(t.messages.single.productId, isNull, reason: 'the card is on top already');
      expect(news(), [('shop1', 'Question: Paracetamol', 'From Person cust.', Paths.chat(t.id))]);
      for (final user in ['cust', 'shop1', 'help', 'boss']) {
        expect(sees(user, t.id), isTrue, reason: user);
      }
      for (final user in ['other', 'ride1']) {
        expect(sees(user, t.id), isFalse, reason: user);
      }
    });

    test('reaches an admin when the shop has nobody at the counter', () async {
      await boss.setUserStatus('shop1', UserStatus.blocked);
      news();
      await ask();
      expect({for (final n in news()) n.$1}, {'boss'});
    });

    test('is answered and solved by the shop, with a product when it helps', () async {
      final t = await ask(productId: null);
      await help.sendMessage(t.id, text: 'The pharmacist will answer here.');
      expect(
        (thread(t.id).status, thread(t.id).agentId),
        (TicketStatus.open, null),
        reason: 'that is not the answer yet',
      );
      news();
      await shop.sendMessage(t.id, productId: 'para');
      final said = thread(t.id).messages.last;
      expect((said.text, said.productId), (w.product('para').name, 'para'));
      expect((thread(t.id).status, thread(t.id).agentId), (TicketStatus.waiting, 'shop1'));
      expect({for (final n in news()) n.$1}, {'cust'});
      await cust.sendMessage(t.id, text: 'Thank you');
      expect({for (final n in news()) n.$1}, {'shop1'});
      await shop.updateTicket(t.id, status: TicketStatus.resolved);
      expect(thread(t.id).status, TicketStatus.resolved);
    });

    test('can only be about a product that its owner sees', () async {
      await w.refuses('not-found', () => ask(productId: 'made-up'));
      w.db.put(Col.products, w.product('para').copyWith(active: false));
      await w.refuses('not-found', ask);
      final t = await ask(productId: null);
      final fault = await w.refuses('bad-input', () => shop.sendMessage(t.id, productId: 'para'));
      expect(fault.message, contains('Show it in the shop first'));
    });

    test('can come from support, and go back there', () async {
      final t = await cust.openTicket(subject: 'Syrup', text: 'How much for my son?');
      await help.sendMessage(t.id, text: 'I will ask the pharmacist.');
      await w.refuses('not-found', () => shop.updateTicket(t.id, assignToMe: true));
      expect(sees('shop1', t.id), isFalse);

      news();
      await help.updateTicket(t.id, topic: pharmacistTopic);
      expect((thread(t.id).status, thread(t.id).agentId), (TicketStatus.open, null));
      expect(sees('shop1', t.id), isTrue);
      final told = w.db.all(Col.notices).single;
      expect((told.userId, told.title, told.route), ('shop1', 'Question: Syrup', Paths.chat(t.id)));

      final change = w.engine.changes.first;
      await shop.updateTicket(t.id, topic: 'Payment');
      expect(sees('shop1', t.id), isFalse);
      expect({for (final n in news()) n.$1}, {'help'}, reason: 'it is no longer for the shop');
      final delta = deltaFor((id: 'shop1', role: Role.shopkeeper), w.db, await change);
      expect(delta.removes[Col.threads], [t.id], reason: 'it has to leave the phones in the shop');
    });
  });

  group('a ticket', () {
    Future<ChatThread> open({Rpc? by, String subject = 'Wrong item', String? orderId}) =>
        (by ?? cust).openTicket(subject: subject, text: 'I got the wrong strip', orderId: orderId);

    test('starts with its first message and reaches the support team', () async {
      w.addUser('help2', Role.support, '5550100001');
      w.addUser('help3', Role.support, '5550100002', status: UserStatus.blocked);
      final o = await order();
      news();
      final t = await cust.openTicket(
        subject: ' Wrong item ',
        text: ' I got the wrong strip ',
        topic: 'Order',
        orderId: o.id,
        photo: 'pic_1',
      );
      expect(
        (t.kind, t.subject, t.topic, t.status, t.priority),
        (ThreadKind.support, 'Wrong item', 'Order', TicketStatus.open, TicketPriority.normal),
      );
      expect((t.customerId, t.orderId, t.orderNumber), ('cust', o.id, o.number));
      final first = t.messages.single;
      expect(
        (first.senderId, first.senderRole, first.text, first.photo),
        ('cust', Role.customer, 'I got the wrong strip', 'pic_1'),
      );
      expect(thread(t.id).toJson(), t.toJson());
      final route = Paths.supportTicket(t.id);
      expect(news(), [
        ('help', 'New ticket: Wrong item', 'From Person cust.', route),
        ('help2', 'New ticket: Wrong item', 'From Person cust.', route),
      ]);
    });

    test('is private to its owner, support and admins', () async {
      final t = await open();
      for (final user in ['cust', 'help', 'boss']) {
        expect(sees(user, t.id), isTrue, reason: user);
      }
      for (final user in ['other', 'shop1', 'ride1']) {
        expect(sees(user, t.id), isFalse, reason: user);
        await w.refuses('not-found', () => w.as(user).sendMessage(t.id, text: 'Hello'));
        await w.refuses('not-found', () => w.as(user).readThread(t.id));
      }
    });

    test('can only be about an order its owner may see', () async {
      final o = await order(takenBy: 'ride1');
      await w.refuses('not-found', () => open(by: other, orderId: o.id));
      await w.refuses('not-found', () => open(by: rider2, orderId: o.id));
      await w.refuses('not-found', () => open(orderId: 'made-up'));
      expect((await open(by: rider, orderId: o.id)).orderNumber, o.number);
      expect((await open(by: shop, orderId: o.id)).orderNumber, o.number);
    });

    test('has room for a whole bag and what somebody wrote about it', () async {
      final bag = [for (var i = 0; i < maxProducts; i++) 'Cough syrup of the maker number $i'];
      final text = 'Missing: ${bag.join(', ')}\n${'I need it today. ' * 58}'.trim();
      expect(text.length, greaterThan(2000));
      final t = await cust.openTicket(subject: 'Missing', text: text);
      expect(t.messages.single.text, text);
      // What people write to each other stays short.
      await w.refuses('bad-input', () => cust.sendMessage(t.id, text: text));
    });

    test('needs a subject and a first message', () async {
      await w.refuses('bad-input', () => cust.openTicket(subject: ' ', text: 'Hello'));
      await w.refuses('bad-input', () => cust.openTicket(subject: 'Hello', text: ' '));
    });

    test('is limited to ten unsolved ones each', () async {
      final all = [for (var i = 0; i < 10; i++) await open()];
      await w.refuses('too-many', open);
      await open(by: other);
      await help.updateTicket(all.first.id, status: TicketStatus.resolved);
      await open();
      await w.refuses('too-many', open);
    });

    test('goes to whoever answers first and stays with them', () async {
      w.addUser('help2', Role.support, '5550100001');
      final t = await open();
      news();
      await help.sendMessage(t.id, text: 'Sorry about that');
      expect(
        (thread(t.id).agentId, thread(t.id).agentName, thread(t.id).status),
        ('help', 'Person help', TicketStatus.waiting),
      );
      expect(news(), [('cust', 'Person help', 'Sorry about that', Paths.chat(t.id))]);

      await cust.sendMessage(t.id, text: 'When will it come?');
      expect(thread(t.id).status, TicketStatus.open);
      expect(news(), [('help', 'Person cust', 'When will it come?', Paths.supportTicket(t.id))]);

      await w.as('help2').sendMessage(t.id, text: 'Today');
      expect(thread(t.id).agentId, 'help', reason: 'a colleague may add something');
      expect({for (final n in news()) n.$1}, {'cust'});
    });

    test('is passed to the team again when its agent has left', () async {
      w.addUser('help2', Role.support, '5550100001');
      final t = await open();
      await help.sendMessage(t.id, text: 'Looking into it');
      await boss.setUserStatus('help', UserStatus.blocked);
      news();
      await cust.sendMessage(t.id, text: 'Any news?');
      expect({for (final n in news()) n.$1}, {'help2'});
      await w.as('help2').sendMessage(t.id, text: 'I have it now');
      expect((thread(t.id).agentId, thread(t.id).agentName), ('help2', 'Person help2'));
    });

    test('reaches an admin when nobody does support', () async {
      await boss.setUserStatus('help', UserStatus.blocked);
      news();
      final t = await open();
      expect(news(), [('boss', 'New ticket: Wrong item', 'From Person cust.', Paths.chat(t.id))]);
      await boss.sendMessage(t.id, text: 'Hello');
      expect(thread(t.id).agentId, 'boss');
      news();
      await cust.sendMessage(t.id, text: 'Hi');
      expect(news(), [('boss', 'Person cust', 'Hi', Paths.chat(t.id))]);
    });

    test('reopens when its owner writes again, but not for a last word', () async {
      final t = await open();
      await help.sendMessage(t.id, text: 'A new strip is on its way');
      await help.updateTicket(t.id, status: TicketStatus.resolved);
      await help.sendMessage(t.id, text: 'Get well soon');
      expect(thread(t.id).status, TicketStatus.resolved);
      news();
      await cust.sendMessage(t.id, text: 'It is the wrong one again');
      expect(thread(t.id).status, TicketStatus.open);
      expect({for (final n in news()) n.$1}, {'help'});
    });

    test('works for riders and shopkeepers too', () async {
      for (final user in ['ride1', 'shop1']) {
        final t = await open(by: w.as(user));
        await help.sendMessage(t.id, text: 'How can I help?');
        final told = news().last;
        expect((told.$1, told.$4), (user, Paths.chat(t.id)));
        await w.as(user).sendMessage(t.id, text: 'My app is slow');
        expect(thread(t.id).status, TicketStatus.open);
      }
    });
  });

  group('a report', () {
    late Review review;
    setUp(() async {
      final o = await order();
      await w.advance(o.id, OrderStatus.delivered);
      await cust.reviewProduct('para', stars: 1, text: 'Only fools buy this');
      review = w.db.all(Col.reviews).single;
      news();
    });
    ChatThread last() => w.db.all(Col.threads).last;
    Db phone(String user) => Db()..apply(w.engine.snapshot((id: user, role: w.user(user).role)));
    bool reads(String user) => phone(user).find(Col.reviews, review.id) != null;

    test(
      'about a review goes to the admins, and whoever sent it reads the review no more',
      () async {
        final heard = w.engine.changes.first;
        await other.report(review.id, reason: ReportReason.rude);
        final t = last();
        expect(
          (t.kind, t.isReport, t.reportedId, t.reportedIn),
          (ThreadKind.support, true, review.id, null),
        );
        expect((t.subject, t.topic, t.customerId), ('Reported review: para', 'Report', 'other'));
        expect((t.last!.senderId, t.last!.text), ('other', 'Rude or hurtful'));
        expect(news(), [('boss', 'Reported review: para', 'From Person other.', Paths.chat(t.id))]);

        expect(reads('other'), isFalse);
        final change = w.engine.delta((id: 'other', role: Role.customer), await heard);
        expect(change.removes[Col.reviews], [review.id], reason: 'it leaves their phone at once');
        for (final user in ['cust', 'shop1', 'ride1', 'help', 'boss']) {
          expect(reads(user), isTrue, reason: user);
          final names = phone(user).get(Col.reviews, review.id).reportedBy;
          expect(names, user == 'boss' ? ['other'] : isEmpty, reason: 'who it was, for $user');
        }
        expect((w.product('para').rating, w.product('para').ratingCount), (1, 1));
      },
    );

    test('counts for the review however often it is written again', () async {
      await other.report(review.id, reason: ReportReason.other, text: ' Not true ');
      expect(last().last!.text, 'Not true');
      await cust.reviewProduct('para', stars: 1, text: 'Only fools buy this!');
      expect(reads('other'), isFalse);
      await boss.setReviewHidden(last().reportedId!, true);
      expect([reads('ride1'), reads('cust')], [false, true]);
    });

    test('about a message says which order it was, and not what was written', () async {
      final o = await order(takenBy: 'ride1');
      final chat = await cust.orderChat(o.id);
      await cust.sendMessage(chat.id, text: 'You are a fool');
      final rude = thread(chat.id).last!;
      news();
      await rider.report(
        rude.id,
        threadId: chat.id,
        reason: ReportReason.rude,
        text: 'I only rang the bell',
      );
      final t = last();
      expect((t.reportedId, t.reportedIn), (rude.id, chat.id));
      expect((t.subject, t.orderId), ('Reported message: order ${o.number}', null));
      expect(t.last!.text, 'Rude or hurtful\nI only rang the bell');
      expect({for (final n in news()) n.$1}, {'boss'});
      expect(thread(chat.id).last!.text, 'You are a fool', reason: 'the chat goes on as it was');

      final question = await other.openTicket(subject: 'My secret', text: 'Is it private?');
      await help.sendMessage(question.id, text: 'Go away');
      await other.report(
        thread(question.id).last!.id,
        threadId: question.id,
        reason: ReportReason.rude,
      );
      expect(last().subject, 'Reported message');
    });

    test('can come from everybody who sees the thing, once from each', () async {
      final chat = await cust.orderChat((await order(takenBy: 'ride1')).id);
      await cust.sendMessage(chat.id, text: 'Buy from me instead');
      final (inChat, before) = (thread(chat.id).last!.id, w.db.all(Col.threads).length);
      for (final user in ['ride1', 'shop1', 'help', 'boss']) {
        for (final (id, threadId) in [(inChat, chat.id), (review.id, null)]) {
          Future<void> report() =>
              w.as(user).report(id, threadId: threadId, reason: ReportReason.advertising);
          await report();
          final again = await w.refuses('done', report);
          expect(again.message, 'You already reported this.');
        }
      }
      expect(w.db.all(Col.threads), hasLength(before + 8));
      expect(w.db.get(Col.reviews, review.id).reportedBy, ['ride1', 'shop1', 'help', 'boss']);
      expect(reads('shop1'), isFalse);
      expect(reads('boss'), isTrue, reason: 'nobody else could hide it from everybody');
    });

    test('is not possible about something that they cannot see', () async {
      final o = await order(accepted: true);
      final chat = await cust.orderChat(o.id);
      await cust.sendMessage(chat.id, text: 'It is for my heart');
      final early = thread(chat.id).last!.id;
      Future<void> report(Rpc by, String id, [String? threadId]) =>
          by.report(id, threadId: threadId, reason: ReportReason.privateDetails);
      await w.refuses('not-found', () => report(other, early, chat.id));
      w.time = w.time.add(const Duration(minutes: 1));
      await rider.takeJob(o.id);
      await w.refuses('not-found', () => report(rider, early, chat.id));
      await w.refuses('not-found', () => report(shop, early));
      await w.refuses('not-found', () => report(shop, 'made-up', chat.id));
      await w.refuses('not-found', () => report(shop, review.id, chat.id));
      await w.refuses('not-found', () => report(other, 'made-up'));
      await boss.setReviewHidden(review.id, true);
      await w.refuses('not-found', () => report(other, review.id));
      await report(shop, review.id);
    });

    test('is about somebody else, and has a reason', () async {
      final fault = await w.refuses(
        'bad-input',
        () => cust.report(review.id, reason: ReportReason.rude),
      );
      expect(fault.message, 'You can only report what somebody else wrote.');
      final t = await cust.openTicket(subject: 'Late', text: 'Where is it?');
      await w.refuses(
        'bad-input',
        () => cust.report(t.messages.single.id, threadId: t.id, reason: ReportReason.rude),
      );
      for (final text in ['', ' \n ', 'x' * 501]) {
        await w.refuses(
          'bad-input',
          () => other.report(review.id, reason: ReportReason.other, text: text),
        );
      }
      await w.refuses('bad-input', () => other.call('report', {'id': review.id}));
      await w.refuses('bad-input', () => other.call('report', {'id': review.id, 'reason': 'fun'}));
      expect(reads('other'), isTrue);
    });

    test('is read, answered and solved by the admins alone', () async {
      await other.report(review.id, reason: ReportReason.medicine);
      final t = last();
      for (final user in ['cust', 'shop1', 'ride1', 'help']) {
        expect(sees(user, t.id), isFalse, reason: user);
        await w.refuses('not-found', () => w.as(user).sendMessage(t.id, text: 'Hello'));
      }
      for (final helper in [help, shop]) {
        await w.refuses('not-found', () => helper.updateTicket(t.id, assignToMe: true));
      }
      news();
      await boss.sendMessage(t.id, text: 'Thank you. It is gone now.');
      expect((thread(t.id).agentId, thread(t.id).status), ('boss', TicketStatus.waiting));
      expect(news(), [('other', 'Person boss', 'Thank you. It is gone now.', Paths.chat(t.id))]);
      await other.sendMessage(t.id, text: 'Thanks');
      expect(news(), [('boss', 'Person other', 'Thanks', Paths.chat(t.id))]);

      // An app from before reports were known offers to pass a ticket on.
      await boss.updateTicket(t.id, topic: pharmacistTopic);
      expect((thread(t.id).isForPharmacist, sees('shop1', t.id)), (false, false));
      expect(news(), isEmpty);
      await boss.updateTicket(t.id, status: TicketStatus.resolved);
      expect(news().single.$2, 'We marked "Reported review: para" as solved');
      await w.refuses('done', () => other.report(review.id, reason: ReportReason.medicine));
    });

    test('of somebody in support is a chat with the owner for them, and no work', () async {
      final t = await cust.openTicket(subject: 'Late', text: 'You fools');
      await help.report(t.messages.single.id, threadId: t.id, reason: ReportReason.rude);
      final own = last();
      await boss.updateTicket(own.id, priority: TicketPriority.high);
      final seen = viewOf((id: 'help', role: Role.support), Col.threads, thread(own.id));
      expect((seen! as ChatThread).priority, TicketPriority.normal);
      news();
      await boss.sendMessage(own.id, text: 'I will call them');
      expect(news(), [('help', 'Person boss', 'I will call them', Paths.chat(own.id))]);
      await w.refuses('not-found', () => help.updateTicket(own.id, status: TicketStatus.resolved));
      await help.sendMessage(own.id, text: 'Thank you');
      expect((thread(own.id).agentId, thread(own.id).status), ('boss', TicketStatus.open));
    });

    test('does not use up the questions somebody can ask, and there are ten at a time', () async {
      final chat = await cust.orderChat((await order()).id);
      final ids = <String>[];
      for (var i = 0; i < 11; i++) {
        await cust.sendMessage(chat.id, text: 'Fool number $i');
        ids.add(thread(chat.id).last!.id);
      }
      Future<void> report(String id) =>
          shop.report(id, threadId: chat.id, reason: ReportReason.rude);
      for (final id in ids.take(10)) {
        await report(id);
      }
      await w.refuses('too-many', () => report(ids.last));
      for (var i = 0; i < 10; i++) {
        await shop.openTicket(subject: 'Question $i', text: 'Hello');
      }
      final first = w.db.all(Col.threads).firstWhere((t) => t.isReport);
      await boss.updateTicket(first.id, status: TicketStatus.resolved);
      await report(ids.last);
    });

    test('brings an old chat back to the phone of the owner', () async {
      final o = await order();
      final chat = await cust.orderChat(o.id);
      await shop.sendMessage(chat.id, text: 'Go somewhere else');
      await w.advance(o.id, OrderStatus.delivered);
      w.time = w.time.add(const Duration(days: Engine.daysOnPhones + 1));
      expect(sees('boss', chat.id), isFalse);
      final change = w.engine.changes.first;
      await cust.report(thread(chat.id).last!.id, threadId: chat.id, reason: ReportReason.rude);
      final delta = w.engine.delta((id: 'boss', role: Role.admin), await change);
      expect({for (final t in delta.puts[Col.threads]!) t['id']}, {chat.id, last().id});

      // The same for a phone that signs in while the report is there, but only for the owner.
      Set<Object?> threads(String id, Role role) => {
        for (final t in w.engine.snapshot((id: id, role: role)).puts[Col.threads] ?? const <Json>[])
          t['id'],
      };
      final report = last().id;
      expect(threads('boss', Role.admin), {chat.id, report});
      expect(threads('shop1', Role.shopkeeper), isEmpty);
      await boss.updateTicket(report, status: TicketStatus.resolved);
      expect(threads('boss', Role.admin), {chat.id, report});
      w.time = w.time.add(const Duration(days: Engine.daysOnPhones + 1));
      expect(threads('boss', Role.admin), isEmpty);
    });
  });

  group('a message', () {
    late ChatThread t;
    setUp(() async {
      t = await cust.openTicket(subject: 'Help', text: 'Hello');
      await help.sendMessage(t.id, text: 'Hi');
      news();
    });

    test('has some text or a photo', () async {
      await w.refuses('bad-input', () => cust.sendMessage(t.id));
      await w.refuses('bad-input', () => cust.sendMessage(t.id, text: ' \n '));
      await w.refuses('bad-input', () => cust.sendMessage(t.id, photo: ' '));
      await w.refuses(
        'bad-input',
        () => cust.sendMessage(t.id, text: 'See', photo: 'data:image/png;base64,${'A' * 5000}'),
      );
      await w.refuses('bad-input', () => cust.call('sendMessage', {'id': t.id, 'text': 5}));
      await w.refuses('not-found', () => cust.sendMessage('made-up', text: 'Hello'));
      await cust.sendMessage(t.id, photo: 'pic_1');
      expect(thread(t.id).last!.photo, 'pic_1');
    });

    test('is shown in short, on one line, without breaking a character', () async {
      Future<String> preview(String text) async {
        await cust.sendMessage(t.id, text: text);
        return news().single.$3;
      }

      expect(await preview('Two\n\nlines\tand  spaces'), 'Two lines and spaces');
      expect(await preview('x' * 120), 'x' * 120);
      expect(await preview('x' * 121), '${'x' * 117}…');
      final smiles = await preview('😀' * 200);
      expect(smiles, '${'😀' * 117}…');
      expect(smiles.runes, isNot(contains(0xFFFD)));
      expect(utf8.decode(utf8.encode(smiles)), smiles);
    });

    test('is unread for others until they open the chat', () async {
      int unread(String user) => thread(t.id).unreadFor(user);
      Future<void> later(Future<void> Function() step) {
        w.time = w.time.add(const Duration(minutes: 1));
        return step();
      }

      await later(() => help.readThread(t.id));
      await later(() => cust.sendMessage(t.id, text: 'One'));
      await later(() => cust.sendMessage(t.id, text: 'Two'));
      expect((unread('cust'), unread('help')), (0, 2));
      final waiting = w.db.all(Col.notices).where((n) => n.userId == 'help' && !n.read);
      expect(waiting, hasLength(1));
      await later(() => help.readThread(t.id));
      expect(unread('help'), 0);
      expect(waiting, isEmpty, reason: 'opening the chat clears its notifications');

      final changes = <Touched>[];
      w.engine.changes.listen(changes.add);
      await later(() => help.readThread(t.id));
      expect(changes, isEmpty, reason: 'nothing new to read');
      // Answering means the messages above were seen.
      await later(() => cust.sendMessage(t.id, text: 'Three'));
      await later(() => help.sendMessage(t.id, text: 'Four'));
      expect((unread('cust'), unread('help')), (1, 0));
      expect(unread('boss'), greaterThan(1), reason: 'an admin has not looked yet');
    });

    test('takes the place of the last one among the notifications', () async {
      List<(String, String)> list(String user) => [
        for (final n in w.db.all(Col.notices))
          if (n.userId == user) (n.title, n.body),
      ];
      final second = await cust.openTicket(subject: 'Another', text: 'Hello');
      await w.as('help').creditWallet('cust', Money.of(5), 'Sorry');
      w.db.all(Col.notices).toList().forEach((n) {
        if (n.userId == 'help') w.db.remove(Col.notices, n.id);
      });
      for (final text in ['One', 'Two', 'Three']) {
        await cust.sendMessage(t.id, text: text);
        await help.sendMessage(t.id, text: 'Re: $text');
        await help.readThread(t.id);
      }
      await cust.sendMessage(second.id, text: 'And this?');
      await cust.sendMessage(t.id, text: 'Four');
      expect(list('help'), [('Person cust', 'And this?'), ('Person cust', 'Four')]);
      expect(list('cust'), [
        ('₹5 added to your wallet', 'Sorry'),
        ('Person help', 'Re: Three'),
      ], reason: 'the talk did not bury the rest');
      await help.updateTicket(t.id, status: TicketStatus.resolved);
      expect(list('cust'), [
        ('₹5 added to your wallet', 'Sorry'),
        ('We marked "Help" as solved', 'Reply if you still need help.'),
      ]);
    });

    test('is off the list of the whole team once one of them has answered', () async {
      w.addUser('shop2', Role.shopkeeper, '5550100001');
      final chat = await cust.orderChat((await order(takenBy: 'ride1')).id);
      Iterable<String> waiting(String user) => [
        for (final n in w.db.all(Col.notices))
          if (n.userId == user && !n.read && n.route.endsWith(chat.id)) n.body,
      ];
      await cust.sendMessage(chat.id, text: 'Is it ready?');
      await rider.sendMessage(chat.id, text: 'I am at the counter');
      expect(waiting('shop1'), ['I am at the counter']);
      expect(waiting('shop2'), ['I am at the counter']);
      await shop.sendMessage(chat.id, text: 'Two minutes');
      expect([...waiting('shop1'), ...waiting('shop2')], isEmpty);
      expect(waiting('cust'), ['Two minutes'], reason: 'the customer has not read that yet');
      await cust.sendMessage(chat.id, text: 'Thanks');
      expect(waiting('shop2'), ['Thanks'], reason: 'a new message is for all of them again');
    });

    test('reading one chat leaves the notifications of others alone', () async {
      final second = await cust.openTicket(subject: 'Another', text: 'Hello');
      await help.sendMessage(second.id, text: 'Hi again');
      await help.sendMessage(t.id, text: 'And here');
      await cust.readThread(t.id);
      final left = w.db.all(Col.notices).where((n) => n.userId == 'cust' && !n.read);
      expect([for (final n in left) n.route], [Paths.chat(second.id)]);
    });

    test('pushes out the oldest one after three hundred', () async {
      for (var i = 0; i < 320; i++) {
        await cust.sendMessage(t.id, text: 'Message $i');
      }
      final kept = thread(t.id).messages;
      expect(kept, hasLength(300));
      expect((kept.first.text, kept.last.text), ('Message 20', 'Message 319'));
      expect({for (final m in kept) m.id}, hasLength(300));
    });

    test('pushes out more of them when they are long', () async {
      for (var i = 0; i < 80; i++) {
        await cust.sendMessage(t.id, text: '$i ${'ಅ' * 990}');
      }
      final kept = thread(t.id);
      expect(kept.messages.length, inInclusiveRange(40, 60));
      expect(kept.messages.last.text, startsWith('79 '));
      // The server hangs up on a phone when a million characters wait for it.
      expect(utf8.encode(jsonEncode(kept.toJson())).length, lessThan(256 << 10));
    });
  });
}
