import 'dart:async';
import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/pharmacy_server.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestServer server;
  setUp(() async => server = await TestServer.start());

  group('what a phone is told', () {
    test('starts with everything this person may see', () async {
      final cust = await server.phone('cust');
      final live = await cust.live();
      await live.reach(0);
      expect(live.frames, hasLength(1));
      expect(asJson(live.frames.single['delta'])['reset'], isTrue);
      expect(live.db.all(Col.users).map((u) => u.id), ['cust']);
      expect(live.db.all(Col.products), hasLength(2));
      expect(live.db.shop.name, 'Test Pharmacy');
    });

    test('says how far the clock in the shop is from UTC, also when that changes', () async {
      late Books books;
      final server = await TestServer.start(fill: (it) => books = it);
      final live = await (await server.phone('cust')).live();
      await live.reach(0);
      final here = server.time.timeZoneOffset.inMinutes;
      expect(live.db.shop.utcOffset, here);

      await server.server.remind();
      // The night in which clocks are put forward.
      books.db.put(Col.settings, books.db.shop.copyWith(utcOffset: () => here - 60));
      final before = live.seq;
      await server.server.remind();
      await live.reach(before + 1);
      expect(live.frames, hasLength(2));
      final told = asJson(asJson(live.frames.last['delta'])['puts']);
      expect(told.keys, ['settings']);
      expect(live.db.shop.utcOffset, here);
      expect((await server.onDisk()).books.db.shop.utcOffset, here);
    });

    test('starts that way even when others are first in line and things change', () async {
      // So many that it takes a while to send them all.
      final server = await TestServer.start(
        fill: (books) {
          final para = books.db.get(Col.products, 'para');
          for (var i = 0; i < 2000; i++) {
            books.db.put(Col.products, para.copyWith(id: 'more$i'));
          }
        },
      );
      final cust = await server.phone('cust');
      final shop1 = await server.phone('shop1');
      final lives = [for (var i = 0; i < 8; i++) await (i.isEven ? cust : shop1).live()];
      final orders = [for (var i = 0; i < 5; i++) await cust.order()];
      for (final live in lives) {
        await live.reach(cust.seq);
        expect(live.db.all(Col.orders).map((o) => o.id).toSet(), {for (final o in orders) o.id});
        expect(asJson(live.frames.first['delta'])['reset'], isTrue);
        final seqs = [for (final frame in live.frames) frame.integer('seq')];
        expect(seqs, [for (var seq = seqs.first; seq <= cust.seq; seq++) seq]);
      }
    });

    test('goes on with every change that this person may see', () async {
      final cust = await server.phone('cust');
      final [mine, shop, other] = [
        await cust.live(),
        await (await server.phone('shop1')).live(),
        await (await server.phone('other')).live(),
      ];
      final order = await cust.order();
      for (final live in [mine, shop, other]) {
        await live.reach(cust.seq);
        expect(live.frames.last.keys, ['seq', 'delta']);
        expect(asJson(live.frames.last['delta']).containsKey('reset'), isFalse);
      }
      expect(mine.db.get(Col.orders, order.id).pickupCode, isNull);
      expect(shop.db.get(Col.orders, order.id).pickupCode, isNotNull);
      expect(shop.db.get(Col.orders, order.id).deliveryCode, isNull);

      // Everybody sees how many are left, and nobody else hears about the order.
      expect(other.db.get(Col.products, 'para').stockOn(server.time), 19);
      expect('${other.frames.last}', isNot(contains(order.id)));
    });

    test('is nothing at all when a change is none of their business', () async {
      final cust = await server.phone('cust');
      final other = await (await server.phone('other')).live();
      await other.reach(0);
      await cust.toggleFavourite('para');
      final watcher = await cust.live();
      await watcher.reach(cust.seq);
      expect(other.frames, hasLength(1));
    });

    test('leaves out an order when only what is hidden from them changed', () async {
      final cust = await server.phone('cust'), shop1 = await server.phone('shop1');
      final order = await cust.order();
      final [mine, shop] = [await cust.live(), await shop1.live()];
      await mine.reach(cust.seq);
      await shop1.setCost('para', 'B1', Money.of(20));
      await shop.reach(shop1.seq);
      final packs = shop.db.get(Col.orders, order.id).lines.single.batches.single;
      expect(packs.cost, Money.of(20));
      await shop1.setShopNote(order.id, 'Call before you come');
      await mine.reach(shop1.seq);
      expect(['${mine.frames[1]}'.contains(order.id), mine.frames.length], [false, 3]);
    });

    test('takes away what this person may no longer see', () async {
      final cust = await server.phone('cust');
      final [shop1, ride1, ride2] = [
        await server.phone('shop1'),
        await server.phone('ride1'),
        await server.phone('ride2'),
      ];
      final offered = await ride2.live();
      final order = await cust.order();
      await shop1.acceptOrder(order.id);
      await offered.reach(shop1.seq);
      expect(offered.db.find(Col.orders, order.id), isNotNull);

      await ride1.takeJob(order.id);
      await offered.reach(ride1.seq);
      expect(offered.db.find(Col.orders, order.id), isNull);
      expect(asJson(asJson(offered.frames.last['delta'])['removes']), {
        'orders': [order.id],
        // Whether they want it is no longer a question either.
        'notices': ['ntc_${order.id}_offer_ride2'],
      });
    });

    test('always reaches the seq of their own calls', () async {
      final cust = await server.phone('cust');
      final [first, second] = [await cust.live(), await cust.live()];

      // Marking nothing as read changes nothing, so there is nothing to show either.
      final answer = await cust.tryCall('readNotices');
      await first.reach(answer.json.integer('seq'));
      await cust.toggleFavourite('para');
      for (final live in [first, second]) {
        await live.reach(cust.seq);
        expect(live.db.get(Col.users, 'cust').favourites, ['para']);
      }
      expect(first.frames.map((f) => f.keys), [
        ['seq', 'run', 'protocol', 'delta'],
        ['seq'],
        ['seq', 'delta'],
      ]);
    });

    test('includes much more once an account is approved', () async {
      await (await server.phone('cust')).order();
      final newcomer = await server.applicant();
      final live = await newcomer.live();
      await live.reach(0);
      expect(live.db.all(Col.orders), isEmpty, reason: 'anybody can say that they work here');
      expect(live.db.all(Col.users), hasLength(1));

      final boss = await server.phone('boss');
      await boss.setUserStatus(newcomer.id, UserStatus.active);
      await live.reach(boss.seq);
      expect(asJson(live.frames.last['delta'])['reset'], isTrue);
      expect(live.db.all(Col.orders), hasLength(1));
    });

    test('does not go on before that, however long it takes', () async {
      final server = await TestServer.start(
        fill: (books) {
          final para = books.db.get(Col.products, 'para');
          for (var i = 0; i < 2000; i++) {
            books.db.put(Col.products, para.copyWith(id: 'more$i'));
          }
        },
      );
      final cust = await server.phone('cust'), boss = await server.phone('boss');
      final newcomer = await server.applicant();
      final live = await newcomer.live();
      await live.opening;

      for (var i = 0; i < 8; i++) {
        await cust.live();
      }
      await boss.setUserStatus(newcomer.id, UserStatus.active);
      await boss.setShopOpen(false);
      await boss.broadcast(title: 'Hello', body: '', roles: {Role.shopkeeper});
      await live.reach(boss.seq);
      // If the connection had dropped after anything else, the phone would have gone on from
      // there, and never got what it can see now.
      expect(live.frames[1].integer('seq'), greaterThanOrEqualTo(boss.seq - 2));
      expect(asJson(live.frames[1]['delta'])['reset'], isTrue);
      expect(live.db.all(Col.users), hasLength(greaterThan(1)));
    });

    test('includes, every minute, what is due without anybody asking', () async {
      final everyMinute = <void Function()>[];
      final server = await runZoned(
        TestServer.start,
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (_, parent, zone, period, work) {
            final timer = parent.createPeriodicTimer(zone, period, work);
            if (period == const Duration(minutes: 1)) everyMinute.add(() => work(timer));
            return timer;
          },
        ),
      );
      final cust = await server.phone('cust');
      final shop1 = await server.phone('shop1');
      await cust.order();
      final live = await shop1.live();
      await live.reach(cust.seq);
      final notices = live.db.all(Col.notices).length;

      server.pass(const Duration(minutes: 4));
      everyMinute.single();
      server.pass(const Duration(minutes: 1));
      everyMinute.single();
      // The next change is that the shop hears of an order that has waited for five minutes.
      await live.reach(cust.seq + 1);
      expect(live.db.all(Col.notices), hasLength(notices + 1));
    });

    test('leaves out what was finished long ago, but not for customers', () async {
      final cust = await server.phone('cust'), shop1 = await server.phone('shop1');
      final ride1 = await server.phone('ride1'), help = await server.phone('help');
      Future<Order> delivered(Phone cust, Phone shop1, Phone ride1) async {
        final order = await cust.order(packs: 3);
        await cust.orderChat(order.id);
        await shop1.prepare(order);
        await ride1.takeJob(order.id);
        await server.deliver(order, ride1);
        return order;
      }

      final old = await delivered(cust, shop1, ride1);
      final waiting = await cust.order();
      final [solved, unsolved] = [
        for (final text in ['Thanks', 'And now?'])
          await cust.openTicket(subject: 'A question', text: text),
      ];
      await help.updateTicket(solved.id, status: TicketStatus.resolved);
      await help.creditWallet('cust', Money.of(70), 'A gift');

      server.pass(const Duration(days: Engine.daysOnPhones + 1));
      final phones = {for (final who in phoneOf.keys) who: await server.phone(who)};
      final recent = await delivered(phones['cust']!, phones['shop1']!, phones['ride1']!);

      final all = (await server.onDisk()).books.db;
      final seen = <String, Db>{};
      for (final MapEntry(key: who, value: phone) in phones.entries) {
        final live = await phone.live();
        await live.opening;
        final right = Db()
          ..apply(snapshotFor((id: who, role: phone.session.role), all, from: server.phonesFrom));
        expect(sorted(live.db), sorted(right), reason: who);
        seen[who] = live.db;
      }

      Set<String> ids(String who, Col<Entity> col) => {
        for (final row in seen[who]!.all<Entity>(col)) row.id,
      };
      for (final who in ['shop1', 'boss', 'help']) {
        expect(ids(who, Col.orders), {waiting.id, recent.id}, reason: who);
        expect(ids(who, Col.threads), isNot(contains(solved.id)), reason: who);
      }
      expect(ids('ride1', Col.orders), {recent.id});
      expect(ids('help', Col.threads), contains(unsolved.id));
      expect(ids('cust', Col.orders), {old.id, waiting.id, recent.id});
      expect(ids('cust', Col.threads), containsAll([solved.id, unsolved.id]));

      // What is left out still counts.
      for (final (watcher, owner, kind) in [
        ('boss', 'ride1', LedgerKind.cash),
        ('shop1', 'ride1', LedgerKind.earning),
        ('ride1', 'ride1', LedgerKind.cash),
        ('help', 'cust', LedgerKind.wallet),
        ('cust', 'cust', LedgerKind.points),
      ]) {
        final balance = balanceOf(all, owner, kind);
        expect(balance, isPositive);
        expect(balanceOf(seen[watcher]!, owner, kind), balance, reason: '$kind for $watcher');
      }
      expect(ids('boss', Col.ledger), contains('led_before_ride1_cash'));
    });

    test('brings an old chat back to the owner when a message in it is reported', () async {
      final shop1 = await server.phone('shop1');
      final order = await (await server.phone('cust')).order();
      final chat = await shop1.orderChat(order.id);
      await shop1.sendMessage(chat.id, text: 'Go somewhere else');

      server.pass(const Duration(days: Engine.daysOnPhones + 1));
      Future<LivePhone> fresh(String who) async {
        final live = await (await server.phone(who)).live();
        await live.opening;
        return live;
      }

      final boss = await fresh('boss');
      expect(boss.db.find(Col.threads, chat.id), isNull);
      final said = (await fresh('cust')).db.find(Col.threads, chat.id)!.last!;
      final cust = await server.phone('cust');
      await cust.report(said.id, threadId: chat.id, reason: ReportReason.rude);
      await boss.reach(cust.seq);
      final report = boss.db.all(Col.threads).singleWhere((t) => t.isReport);
      expect(report.reportedIn, chat.id);
      expect(boss.db.find(Col.threads, chat.id)?.last?.text, 'Go somewhere else');

      // It stays with the report, also on a phone that signs in later.
      expect((await fresh('boss')).db.find(Col.threads, chat.id), isNotNull);
      expect((await fresh('shop1')).db.find(Col.threads, chat.id), isNull);
    });

    test('never counts old money twice when its entry changes', () async {
      final helper = await server.phone('help');
      await helper.creditWallet('cust', Money.of(70), 'For Person cust');
      server.pass(const Duration(days: Engine.daysOnPhones + 1));

      final boss = await server.phone('boss'), tablet = await server.phone('boss');
      final shop1 = await server.phone('shop1');
      final [live, away, counter] = [await boss.live(), await tablet.live(), await shop1.live()];
      for (final live in [live, away, counter]) {
        await live.opening;
      }
      expect(balanceOf(live.db, 'cust', LedgerKind.wallet), 7000);
      away.drop();

      // Their name is taken out of the old entry, and a new one closes the account.
      final cust = await server.phone('cust');
      await cust.deleteAccount(secret);
      await boss.readNotices([]);
      await live.reach(boss.seq);
      final back = await tablet.live(before: away);
      await back.opening;
      for (final Db db in [live.db, back.db]) {
        expect(db.find(Col.users, 'cust'), isNull);
        expect(balanceOf(db, 'cust', LedgerKind.wallet), 0);
        expect('${sorted(db)['ledger']}', isNot(contains('Person cust')));
      }
      // The counter cannot see that entry, so it need not start again.
      await shop1.readNotices([]);
      await counter.reach(shop1.seq);
      expect(counter.db.find(Col.users, 'cust'), isNull);
      expect('${counter.frames.skip(1)}', isNot(contains('reset')));
    });

    test('adds up to what the shared rules say, for everybody', () async {
      final phones = {for (final who in phoneOf.keys) who: await server.phone(who)};
      final newcomer = await server.applicant();
      phones[newcomer.id] = newcomer;
      final lives = {for (final MapEntry(:key, :value) in phones.entries) key: await value.live()};
      final Phone(:order) = phones['cust']!;
      final shop1 = phones['shop1']!, ride1 = phones['ride1']!, cust = phones['cust']!;

      Future<void> compare() async {
        for (final MapEntry(key: who, value: live) in lives.entries) {
          server.pass(const Duration(seconds: 1));
          // What this phone has not heard of after its own call, it was not told.
          await phones[who]!.clearNotices();
          await live.reach(phones[who]!.seq);
          final all = (await server.onDisk()).books.db;
          final Role role = all.get(Col.users, who).role;
          final right = Db()
            ..apply(snapshotFor((id: who, role: role), all, from: server.phonesFrom));
          expect(sorted(live.db), sorted(right), reason: who);
          final fresh = await phones[who]!.live();
          await fresh.reach(phones[who]!.seq);
          expect(sorted(fresh.db), sorted(right), reason: '$who on a new phone');
          await fresh.socket.close();
        }
      }

      final first = await order(packs: 3);
      await compare();
      await shop1.acceptOrder(first.id);
      await shop1.setLinePacked(first.id, 'para', true);
      await shop1.packOrder(first.id);
      await ride1.takeJob(first.id);
      await compare();
      final pickupCode = lives['shop1']!.db.get(Col.orders, first.id).pickupCode!;
      await ride1.pickUp(first.id, pickupCode);
      await ride1.moveRider(const GeoPoint(12.975, 77.642), heading: 40);
      await compare();
      await ride1.arrive(first.id);
      final deliveryCode = lives['cust']!.db.get(Col.orders, first.id).deliveryCode!;
      await ride1.deliver(first.id, deliveryCode);
      await compare();

      final second = await order();
      final chat = await cust.orderChat(second.id);
      await cust.call('sendMessage', {'id': chat.id, 'text': 'Please ring twice'});
      await cust.cancelOrder(second.id, 'Changed my mind');
      await cust.deleteAddress('home');
      final boss = phones['boss']!;
      await boss.broadcast(title: 'Hello', body: 'We are open', roles: {...Role.values});
      await boss.setUserStatus(newcomer.id, UserStatus.active);
      await compare();
    });
  });

  group('the server hangs up', () {
    test('when the token is not valid', () async {
      for (final message in ['{"token":"x"}', '{"token":7}', '{}', '[]', 'hello']) {
        final live = LivePhone(await server.socket())..socket.add(message);
        expect(await live.closed, LiveClose.signedOut, reason: message);
      }
      final live = LivePhone(await server.socket())..socket.add([1, 2, 3]);
      expect(await live.closed, LiveClose.signedOut);
    });

    test('when no token comes in time', () async {
      final live = LivePhone(await server.socket());
      expect(await live.closed, LiveClose.noToken);
    });

    test('when somebody signs out, on that device only', () async {
      final [phone, tablet] = [await server.phone('cust'), await server.phone('cust')];
      final [onPhone, onTablet] = [await phone.live(), await tablet.live()];
      await onTablet.reach(0);
      await phone.send('POST', '/v1/signout');
      expect(await onPhone.closed, LiveClose.signedOut);
      await tablet.toggleFavourite('para');
      await onTablet.reach(tablet.seq);
    });

    test('when somebody deletes their account, on every device', () async {
      final [phone, tablet] = [await server.phone('cust'), await server.phone('cust')];
      final [onPhone, onTablet] = [await phone.live(), await tablet.live()];
      await onTablet.reach(0);
      await phone.deleteAccount(secret);
      expect(await onPhone.closed, LiveClose.signedOut);
      expect(await onTablet.closed, LiveClose.signedOut);
      expect((await phone.tryCall('clearNotices')).outcome, '401 signed-out');
      expect((await tablet.tryCall('clearNotices')).outcome, '401 signed-out');
    });

    test('when the password was changed on another device', () async {
      final [phone, tablet] = [await server.phone('cust'), await server.phone('cust')];
      final [onPhone, onTablet] = [await phone.live(), await tablet.live()];
      await onTablet.reach(0);
      await phone.changePassword(current: secret, next: 'blue kite');
      expect(await onTablet.closed, LiveClose.signedOut);
      await onPhone.reach(phone.seq);
      expect((await tablet.tryCall('clearNotices')).outcome, '401 signed-out');
      expect((await phone.tryCall('clearNotices')).outcome, '200');
    });

    test('when an admin set another password, on every device', () async {
      final [phone, tablet] = [await server.phone('ride1'), await server.phone('ride1')];
      final [onPhone, onTablet] = [await phone.live(), await tablet.live()];
      await onTablet.reach(0);
      final boss = await server.phone('boss');
      await boss.resetPassword('ride1', 'blue kite');
      expect(await onPhone.closed, LiveClose.signedOut);
      expect(await onTablet.closed, LiveClose.signedOut);
      expect((await boss.tryCall('clearNotices')).outcome, '200');
    });

    test('when one person has too many connections, on the oldest', () async {
      final cust = await server.phone('cust');
      final lives = [for (var i = 0; i < 11; i++) await cust.live()];
      expect(await lives.first.closed, LiveClose.policy);
      await cust.toggleFavourite('para');
      await Future.wait(lives.skip(1).map((l) => l.reach(cust.seq)));
    });

    test('when a phone says anything but its token', () async {
      final live = await (await server.phone('cust')).live();
      await live.reach(0);
      live.socket.add('{"token":"again"}');
      expect(await live.closed, LiveClose.policy);
    });

    test('when it stops, and phones can go on after it is back', () async {
      final cust = await server.phone('cust');
      final live = await cust.live();
      await live.reach(0);
      await server.close();
      expect(await live.closed, LiveClose.goingAway);

      await server.open();
      final again = await cust.live();
      await again.reach(live.seq);
      expect(again.seq, live.seq);
    });
  });

  group('somebody who is blocked', () {
    late Phone cust, boss;
    late LivePhone live;
    late String photo;
    setUp(() async {
      cust = await server.phone('cust');
      boss = await server.phone('boss');
      await cust.order();
      photo = await cust.addPhoto();
      await cust.addPrescription(patientName: 'Asha', photos: [photo]);
      final reminder = await cust.saveReminder(
        Reminder(
          id: '',
          userId: '',
          medicine: 'Iron syrup',
          times: const [8 * 60],
          startsOn: server.time,
          createdAt: server.time,
        ),
      );
      await cust.logDose(reminder.id, DateTime(2026, 6, 15, 8), DoseState.taken);
      live = await cust.live();
      await live.reach(cust.seq);
    });

    Future<void> block() => boss.setUserStatus('cust', UserStatus.blocked);

    /// The shop's details and what is about them alone is all that is left to see.
    Future<void> expectLittle(LivePhone live) async {
      final Db(:all, :get) = live.db;
      expect(get(Col.users, 'cust').status, UserStatus.blocked);
      expect(all(Col.reminders).single.medicine, 'Iron syrup');
      expect(all(Col.doses).single.state, DoseState.taken);
      for (final col in [Col.orders, Col.prescriptions, Col.addresses, Col.products, Col.ledger]) {
        expect(all<Entity>(col), isEmpty, reason: col.name);
      }
      final db = (await server.onDisk()).books.db;
      final right = Db()..apply(snapshotFor((id: 'cust', role: Role.customer), db));
      expect(sorted(live.db), sorted(right));
    }

    test('stays connected, and only keeps what is their own', () async {
      await block();
      await live.reach(boss.seq);
      expect(asJson(live.frames.last['delta'])['reset'], isTrue);
      await expectLittle(live);

      await boss.setProductActive('para', false);
      await boss.setShopOpen(false);
      await live.reach(boss.seq);
      expect(live.db.shop.openOn(server.time), isFalse);
      await expectLittle(live);
    });

    test('gets no more than that when they come back', () async {
      final tablet = await server.phone('cust');
      final away = await tablet.live();
      await away.opening;
      away.drop();
      await block();

      var back = await tablet.live(before: away);
      expect(asJson((await back.opening)['delta'])['reset'], isTrue);
      await expectLittle(back);
      back.drop();
      await boss.setShopOpen(false);
      back = await tablet.live(before: back);
      expect(asJson((await back.opening)['delta']).keys, ['puts', 'removes']);
      await expectLittle(back);
      final fresh = await cust.live();
      await fresh.opening;
      await expectLittle(fresh);
    });

    test('is told so whatever they try, but can sign out', () async {
      await block();
      final asked = [
        for (final (method, args) in [
          ('placeOrder', cust.orderFor({'para': 1}).toJson()),
          ('clearNotices', <String, Object?>{}),
          ('sendMessage', {'id': 'none', 'text': 'Why?', 'photo': 'pic_none'}),
        ])
          await cust.tryCall(method, args),
        await cust.send('POST', '/v1/photos', body: jpeg),
        await cust.send('GET', '/v1/photos/$photo'),
        await server.signInAs(phoneOf['cust']!),
      ];
      for (final answer in asked) {
        expect(answer.outcome, '403 blocked');
        expect(answer.json.str('message'), 'This account is blocked. Please contact the pharmacy.');
      }

      expect((await cust.send('POST', '/v1/signout')).status, 200);
      expect(await live.closed, LiveClose.signedOut);
      expect((await cust.tryCall('clearNotices')).outcome, '401 signed-out');
    });

    test('can delete the account all the same', () async {
      await block();
      final wrong = await cust.tryCall('deleteAccount', {'password': 'wrong'});
      expect(wrong.outcome, '409 bad-login');

      await cust.deleteAccount(secret);
      expect(await live.closed, LiveClose.signedOut);
      expect((await server.onDisk()).books.db.find(Col.users, 'cust'), isNull);
      expect((await server.signInAs(phoneOf['cust']!)).outcome, '409 bad-login');
    });

    test('has everything back on the same connection when it is over', () async {
      await block();
      await live.reach(boss.seq);
      await boss.setUserStatus('cust', UserStatus.active);
      await live.reach(boss.seq);
      expect(asJson(live.frames.last['delta'])['reset'], isTrue);
      expect(live.db.all(Col.orders), hasLength(1));
      final fresh = await cust.live();
      await fresh.opening;
      expect(sorted(live.db), sorted(fresh.db));

      await cust.order();
      await live.reach(cust.seq);
      expect(live.db.all(Col.orders), hasLength(2));
      expect((await cust.send('GET', '/v1/photos/$photo')).status, 200);
    });
  });

  group('a phone that', () {
    test('answers every ping stays, and one that does not is cut off', () async {
      final server = await TestServer.start(beat: const Duration(milliseconds: 100));
      final cust = await server.phone('cust');
      final live = await cust.live();
      final silent = await RudePhone.connect(server)
        ..show(cust.token);
      await silent.gone;
      await Future<void>.delayed(const Duration(seconds: 1));
      await cust.toggleFavourite('para');
      await live.reach(cust.seq);
    });

    test('does not keep up is cut off, and the others go on', () async {
      final cust = await server.phone('cust');
      final shop1 = await server.phone('shop1');
      final chat = await cust.orderChat((await cust.order()).id);
      final live = await shop1.live();
      final slow = await RudePhone.connect(server)
        ..show(cust.token);
      await live.reach(cust.seq);
      slow.stopReading();
      // Each message sends the whole conversation again, so this is about 20 MB.
      for (var i = 1; i <= 400; i++) {
        server.pass(const Duration(seconds: 1));
        await cust.call('sendMessage', {'id': chat.id, 'text': '$i'.padRight(1000, 'x')});
      }
      await live.reach(cust.seq);
      slow.readOn();
      await slow.gone;
      expect(slow.received, lessThan(12 << 20));
      expect(live.db.get(Col.threads, chat.id).messages.last.text, startsWith('400x'));
    });

    test('never stops talking is cut off', () async {
      final cust = await server.phone('cust');
      final pinging = await RudePhone.connect(server)
        ..show(cust.token);
      for (var i = 0; i < 100; i++) {
        pinging.send(RudePhone.ping, List.filled(100, 1));
      }
      await pinging.gone;

      // A message in endless parts never becomes a message.
      final rambling = await RudePhone.connect(server)
        ..send(RudePhone.text, [123], isLast: false);
      for (var i = 0; i < 100; i++) {
        rambling.send(0, List.filled(100, 32), isLast: false);
      }
      await rambling.gone;
    });

    test('is gone does not matter to anybody', () async {
      final cust = await server.phone('cust');
      (await RudePhone.connect(server)).leave();
      (await RudePhone.connect(server)
            ..show(cust.token))
          .leave();
      await cust.toggleFavourite('para');
      await (await cust.live()).reach(cust.seq);
      expect(server.said, isEmpty);
    });
  });

  test('messages are packed when the phone can unpack them', () async {
    final cust = await server.phone('cust');
    final request = await HttpClient().open('GET', '127.0.0.1', server.server.port, '/v1/live');
    request.headers
      ..set('connection', 'Upgrade')
      ..set('upgrade', 'websocket')
      ..set('sec-websocket-version', '13')
      ..set('sec-websocket-key', 'AQEBAQEBAQEBAQEBAQEBAQ==')
      ..set('sec-websocket-extensions', 'permessage-deflate');
    final response = await request.close();
    expect(response.statusCode, 101);
    expect(response.headers.value('sec-websocket-extensions'), contains('permessage-deflate'));
    (await response.detachSocket()).destroy();
    await (await cust.live()).reach(0);
  });
}
