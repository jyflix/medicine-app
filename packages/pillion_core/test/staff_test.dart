import 'dart:convert';
import 'dart:math';

import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late World w;
  late Rpc boss, help, shop, cust, rider;
  setUp(() {
    w = World();
    boss = w.as('boss');
    help = w.as('help');
    shop = w.as('shop1');
    cust = w.as('cust');
    rider = w.as('ride1');
  });

  List<String> audit() => [for (final a in w.db.all(Col.audit)) '${a.action}: ${a.details}'];
  List<Notice> noticesOf(String user) => [
    for (final n in w.db.all(Col.notices))
      if (n.userId == user) n,
  ];

  group('shop settings', () {
    test('are saved tidily and logged', () async {
      w.time = w.time.add(const Duration(hours: 1));
      await boss.saveSettings(
        w.db.shop.copyWith(
          id: 'something else',
          name: ' Lake View Pharmacy ',
          phone: ' +91 80 4000 1234 ',
          whatsapp: ' ',
          email: ' Hello@LakeView.in ',
          gstin: '29abcde1234f1z5',
          upiId: ' lakeview@okbank ',
          radiusKm: 5,
        ),
      );
      final s = w.db.all(Col.settings).single;
      expect(s.id, 'shop');
      expect(
        (s.name, s.phone, s.whatsapp, s.email),
        ('Lake View Pharmacy', '+91 80 4000 1234', '', 'hello@lakeview.in'),
      );
      expect(
        (s.gstin, s.upiId, s.radiusKm, s.updatedAt),
        ('29ABCDE1234F1Z5', 'lakeview@okbank', 5, w.time),
      );
    });

    test('spell out where payments go when that changes', () async {
      await boss.saveSettings(w.db.shop.copyWith(tagline: 'Medicines at your door'));
      await boss.saveSettings(w.db.shop.copyWith(upiId: 'lakeview@okbank'));
      await boss.saveSettings(w.db.shop.copyWith(upiId: ''));
      expect(audit(), [
        'Changed shop settings: ',
        'Changed shop settings: UPI payments now go to lakeview@okbank',
        'Changed shop settings: UPI payments now go to nobody',
      ]);
    });

    test('do not reopen a shop that closed while the form was open', () async {
      final form = w.db.shop;
      await shop.setShopOpen(false);
      await boss.saveSettings(form.copyWith(name: 'New name'));
      expect(w.db.shop.open, isFalse);
    });

    test('are refused when the shop could not work with them', () async {
      final s = w.db.shop;
      for (final bad in [
        s.copyWith(name: ' '),
        s.copyWith(phone: ''),
        s.copyWith(phone: 'call us'),
        s.copyWith(phone: '12345'),
        s.copyWith(whatsapp: 'same number'),
        s.copyWith(email: 'nobody'),
        s.copyWith(addressLine: ' '),
        s.copyWith(currency: ' '),
        s.copyWith(upiId: '9876543210'),
        s.copyWith(upiId: 'name@ bank'),
        s.copyWith(radiusKm: 0.5),
        s.copyWith(opensAt: 600, closesAt: 600),
        // Worth more than the purchase that earned them.
        s.copyWith(pointsPer100: 101, pointValue: Money.of(1)),
        s.copyWith(pointsPer100: 1 << 62, pointValue: const Money(4)),
      ]) {
        await w.refuses('bad-input', () => boss.saveSettings(bad));
      }
      await w.refuses(
        'bad-input',
        () => boss.call('saveSettings', s.toJson()..['at'] = {'lat': 91, 'lng': 0}),
      );
      await boss.saveSettings(s.copyWith(pointsPer100: 100, pointValue: Money.of(1)));
      await boss.saveSettings(s.copyWith(pointsPer100: 0, pointValue: Money.zero));
      await boss.saveSettings(s.copyWith(opensAt: 1200, closesAt: 240));
      await boss.saveSettings(s.copyWith(opensAt: 0, closesAt: 1440));
    });
  });

  group('coupons', () {
    Coupon coupon({
      String id = '',
      String code = 'WELCOME',
      CouponKind kind = CouponKind.percent,
      int value = 20,
    }) => Coupon(
      id: id,
      code: code,
      title: 'Welcome',
      kind: kind,
      value: value,
      startsAt: DateTime(2026, 6),
      endsAt: DateTime(2026, 7),
    );

    test('are saved in capitals and keep their count', () async {
      await boss.saveCoupon(coupon(code: ' welcome ').copyWith(title: ' Welcome ', used: 500));
      final made = w.db.all(Col.coupons).single;
      expect((made.code, made.title, made.used), ('WELCOME', 'Welcome', 0));
      await cust.placeOrder(w.draft({'para': 1}, coupon: 'welcome'));
      await boss.saveCoupon(made.copyWith(value: 10));
      final changed = w.db.all(Col.coupons).single;
      expect((changed.id, changed.value, changed.used), (made.id, 10, 1));
      await boss.deleteCoupon(made.id);
      expect(w.db.all(Col.coupons), isEmpty);
      expect(audit(), [
        'Created a coupon: WELCOME',
        'Changed a coupon: WELCOME',
        'Deleted a coupon: WELCOME',
      ]);
    });

    test('keep their code once somebody has used it', () async {
      await boss.saveCoupon(coupon(code: 'WELCOM').copyWith(perUser: 1));
      final made = w.db.all(Col.coupons).single;
      await boss.saveCoupon(made.copyWith(code: 'WELCOME'));
      final o = await cust.placeOrder(w.draft({'para': 1}, coupon: 'WELCOME'));
      final used = w.db.all(Col.coupons).single;
      final fault = await w.refuses(
        'in-use',
        () => boss.saveCoupon(used.copyWith(code: 'WELCOME2')),
      );
      expect(fault.message, 'WELCOME has been used, so its code has to stay.');
      await boss.saveCoupon(used.copyWith(title: 'Hello'));
      await cust.cancelOrder(o.id, 'Changed my mind');
      expect(w.db.all(Col.coupons).single.used, 0, reason: 'the order still finds its coupon');
    });

    test('take their banners down when they go', () async {
      Promo advert(String code) =>
          Promo(id: '', title: 'Use $code', body: '', target: 'coupon:$code');
      Iterable<String> showing() => [
        for (final p in w.db.all(Col.promos))
          if (p.active) p.target,
      ];
      for (final code in ['RAIN', 'SUN', 'WIND']) {
        await boss.saveCoupon(coupon(code: code));
        await boss.savePromo(advert(code.toLowerCase()));
      }
      final [rain, sun, _] = w.db.all(Col.coupons).toList();
      await boss.deleteCoupon(rain.id);
      expect(showing(), ['coupon:sun', 'coupon:wind']);
      await boss.saveCoupon(sun.copyWith(code: 'SUNNY'));
      expect(showing(), ['coupon:wind']);
      expect(audit().last, 'Took down a banner: Use sun. What it led to is gone');
    });

    test('are refused when they make no sense', () async {
      final c = coupon();
      for (final bad in [
        coupon(code: 'AB'),
        coupon(code: 'WITH SPACE'),
        coupon(code: 'HALF-OFF'),
        coupon(kind: CouponKind.flat, value: 0),
        coupon(kind: CouponKind.flat, value: -500),
        c.copyWith(title: ' '),
        c.copyWith(endsAt: c.startsAt),
        c.copyWith(endsAt: DateTime(2026, 5)),
      ]) {
        await w.refuses('bad-input', () => boss.saveCoupon(bad));
      }
      await boss.saveCoupon(c);
      await w.refuses('taken', () => boss.saveCoupon(coupon(code: 'welcome')));
      await w.refuses('not-found', () => boss.saveCoupon(coupon(id: 'made-up', code: 'OTHER')));
      await w.refuses('not-found', () => boss.deleteCoupon('made-up'));
      await boss.saveCoupon(coupon(code: 'FREE', kind: CouponKind.freeDelivery, value: 0));
      await boss.saveCoupon(coupon(code: 'PAISA', kind: CouponKind.flat, value: 1));
    });
  });

  group('banners', () {
    Promo promo(String target) => Promo(id: '', title: ' Monsoon care ', body: '', target: target);

    test('lead to something that exists', () async {
      await boss.saveCoupon(
        Coupon(
          id: '',
          code: 'RAIN',
          title: 'Rain',
          kind: CouponKind.flat,
          value: 500,
          startsAt: DateTime(2026, 6),
          endsAt: DateTime(2026, 7),
        ),
      );
      for (final target in [
        '',
        'category:cat',
        'product:para',
        'coupon:rain',
        'route:${Paths.offers}',
      ]) {
        await boss.savePromo(promo(target));
      }
      for (final target in [
        'category:gone',
        'product:gone',
        'coupon:GONE',
        'route:${Paths.adminHome}',
        'route:https://example.com',
        'https://example.com',
        'offers',
        'route:/c/${'x' * 200}',
      ]) {
        await w.refuses('bad-input', () => boss.savePromo(promo(target)));
      }
      expect(w.db.all(Col.promos), hasLength(5));
      expect(w.db.all(Col.promos).first.title, 'Monsoon care');
    });

    test('can be changed and removed', () async {
      await boss.savePromo(promo(''));
      final made = w.db.all(Col.promos).single;
      await boss.savePromo(made.copyWith(active: false));
      expect(w.db.all(Col.promos).single.active, isFalse);
      await w.refuses('bad-input', () => boss.savePromo(made.copyWith(title: '')));
      await w.refuses('not-found', () => boss.savePromo(made.copyWith(id: 'made-up')));
      await w.refuses('not-found', () => boss.deletePromo('made-up'));
      await boss.deletePromo(made.id);
      expect(w.db.all(Col.promos), isEmpty);
    });
  });

  test('the trail holds the id of everybody and every order it names', () async {
    w.addProduct('soap', price: 40, mrp: 50, stock: 20);
    w.addUser('new', Role.rider, '9845012345', status: UserStatus.pending);
    await boss.setUserStatus('new', UserStatus.active);
    await boss.resetPassword('new', 'mango tree');
    await help.creditWallet('cust', Money.of(20), 'Late order');

    final both = await w.orderAt(OrderStatus.accepted, of: w.draft({'para': 1, 'soap': 1}));
    await shop.dropLine(both.id, 'soap');
    await w.advance(both.id, OrderStatus.arrived);
    await shop.failDelivery(both.id, 'Nobody was home');
    final done = await w.orderAt(OrderStatus.delivered);
    await shop.settleCash('ride1', done.bill.payable);
    await shop.payRider('ride1', done.riderPay);
    await help.refundOrder(done.id, Money.of(10), 'One was broken');
    const items = [CartItem(productId: 'para', qty: 1)];
    final sale = await shop.counterSale(items: items, method: PayMethod.cash);
    await shop.cancelOrder(sale.id, 'Wrong item');

    final ids = {
      for (final u in w.db.all(Col.users)) u.name: u.id,
      for (final o in w.db.all(Col.orders)) o.number: o.id,
    };
    for (final a in w.db.all(Col.audit)) {
      final named = {
        for (final e in ids.entries)
          if (a.details.contains(e.key)) e.value,
      };
      expect({?a.subjectId}, named, reason: '${a.action}: ${a.details}');
    }
    expect(w.db.all(Col.audit).where((a) => a.subjectId != null), hasLength(9));
  });

  group('letting people in and out', () {
    test('approves someone who signed up, and tells them', () async {
      w.addUser('new', Role.rider, '9845012345', status: UserStatus.pending);
      await w.refuses('pending', () => w.as('new').setOnline(true));
      await boss.setUserStatus('new', UserStatus.active);
      await w.as('new').setOnline(true);
      expect(noticesOf('new').single.title, 'You are approved');
      expect(audit(), ['Approved an account: Person new, delivery partner']);
    });

    test('takes someone off the list of every admin once one has decided', () async {
      w.addUser('boss2', Role.admin, '9000000008');
      final waiting = [
        for (final phone in ['98450 11111', '98450 22222'])
          w.engine.signUp(
            SignUp(name: 'Ravi', phone: phone, password: 'mango tree', role: Role.rider),
          ),
      ];
      await boss.setUserStatus(waiting.first.id, UserStatus.blocked);
      for (final admin in ['boss', 'boss2']) {
        final left = noticesOf(admin).where((n) => !n.read);
        expect([for (final n in left) n.route], [Paths.adminPerson(waiting.last.id)]);
      }
    });

    test('blocks and unblocks, once each', () async {
      await boss.setUserStatus('cust', UserStatus.blocked);
      await boss.setUserStatus('cust', UserStatus.blocked);
      await w.refuses('blocked', () => cust.toggleFavourite('para'));
      await boss.setUserStatus('cust', UserStatus.active);
      await cust.toggleFavourite('para');
      expect(audit(), [
        'Blocked an account: Person cust, customer',
        'Unblocked an account: Person cust, customer',
      ]);
    });

    test('says "approved" when somebody may work here for the first time', () async {
      w.addUser('new', Role.rider, '9845012345', status: UserStatus.pending);
      await boss.setUserStatus('new', UserStatus.blocked);
      expect(w.user('new').needsApproval, isTrue, reason: 'The button should not say "Unblock"');
      await boss.setUserStatus('new', UserStatus.active);
      expect(noticesOf('new').single.title, 'You are approved');
      await boss.setUserStatus('new', UserStatus.blocked);
      expect(w.user('new').needsApproval, isFalse);
      await boss.setUserStatus('new', UserStatus.active);
      expect(noticesOf('new'), hasLength(1));
      expect(
        [for (final a in w.db.all(Col.audit)) a.action],
        ['Blocked an account', 'Approved an account', 'Blocked an account', 'Unblocked an account'],
      );
    });

    test('refuses what would lock everybody out', () async {
      await w.refuses('bad-input', () => boss.setUserStatus('boss', UserStatus.blocked));
      await w.refuses('bad-input', () => boss.setUserStatus('cust', UserStatus.pending));
      await w.refuses('not-found', () => boss.setUserStatus('made-up', UserStatus.blocked));
      await w.refuses(
        'bad-input',
        () => boss.call('setUserStatus', {'id': 'cust', 'status': 'gone'}),
      );
    });
  });

  group('blocking a rider', () {
    test('takes them offline, and they stay offline when they return', () async {
      await boss.setUserStatus('ride1', UserStatus.blocked);
      expect(w.user('ride1').rider!.online, isFalse);
      await w.refuses('blocked', () => rider.setOnline(true));
      await boss.setUserStatus('ride1', UserStatus.active);
      expect(w.user('ride1').rider!.online, isFalse);
      await rider.setOnline(true);
    });

    for (final stage in [OrderStatus.accepted, OrderStatus.packed]) {
      test('gives a job that is still at the shop (${stage.name}) to someone else', () async {
        final o = await w.orderAt(stage);
        final chat = await cust.orderChat(o.id);
        await cust.clearNotices();
        await shop.clearNotices();
        await w.as('ride2').clearNotices();

        await boss.setUserStatus('ride1', UserStatus.blocked);

        final next = w.order(o.id);
        expect((next.status, next.rider, next.riderAt), (stage, null, null));
        expect(w.db.get(Col.threads, chat.id).members, ['cust']);
        expect(noticesOf('ride2').single.title, startsWith('New delivery'));
        final told = noticesOf('shop1').single;
        expect((told.title, told.route), ('${o.number} needs a new rider', Paths.shopOrder(o.id)));

        await w.as('ride2').takeJob(o.id);
        expect(w.order(o.id).rider!.id, 'ride2');
        expect(w.db.get(Col.threads, chat.id).members, ['cust', 'ride2']);
      });
    }

    for (final stage in [OrderStatus.pickedUp, OrderStatus.arrived]) {
      test('closes and refunds an order they already carry (${stage.name})', () async {
        await help.creditWallet('cust', Money.of(200), 'Hello');
        final o = await w.orderAt(stage, of: w.draft({'para': 2}, pay: PayMethod.wallet));
        final chat = await cust.orderChat(o.id);
        expect(w.product('para').stockOn(w.time), 18);
        expect(w.wallet('cust'), Money.of(200) - o.bill.total);
        await cust.clearNotices();
        await shop.clearNotices();

        await boss.setUserStatus('ride1', UserStatus.blocked);

        final next = w.order(o.id);
        expect(
          (next.status, next.payStatus, next.refunded),
          (OrderStatus.returned, PayStatus.refunded, o.bill.total),
        );
        expect(next.cancelReason, 'The delivery partner could not finish the trip.');
        expect(next.events.last.byUserId, 'boss');
        expect(w.product('para').stockOn(w.time), 20);
        expect(w.wallet('cust'), Money.of(200));
        // The trip happened, and they still have to bring the bag back.
        expect(balanceOf(w.db, 'ride1', LedgerKind.earning), o.riderPay.minor);
        expect(w.db.get(Col.threads, chat.id).members, ['cust']);
        final told = noticesOf('cust').single;
        expect(
          (told.title, told.route),
          ('We could not deliver ${o.number}', Paths.customerOrder(o.id)),
        );
        expect(noticesOf('shop1').single.title, '${o.number} is coming back');
      });
    }

    test('leaves finished trips and other riders alone', () async {
      final done = await w.orderAt(OrderStatus.delivered);
      final theirs = await cust.placeOrder(w.draft({'para': 1}));
      await shop.acceptOrder(theirs.id);
      await w.as('ride2').takeJob(theirs.id);
      final before = jsonEncode([w.order(done.id), w.order(theirs.id)]);
      final cash = balanceOf(w.db, 'ride1', LedgerKind.cash);
      await boss.setUserStatus('ride1', UserStatus.blocked);
      expect(jsonEncode([w.order(done.id), w.order(theirs.id)]), before);
      expect(balanceOf(w.db, 'ride1', LedgerKind.cash), cash, reason: 'they still owe it');
    });

    test('handles three jobs at different stages at once', () async {
      final carried = await w.orderAt(OrderStatus.pickedUp);
      final packed = await w.orderAt(OrderStatus.packed);
      final accepted = await w.orderAt(OrderStatus.accepted);
      await boss.setUserStatus('ride1', UserStatus.blocked);
      expect(
        [
          for (final o in [carried, packed, accepted]) w.order(o.id).status,
        ],
        [OrderStatus.returned, OrderStatus.packed, OrderStatus.accepted],
      );
      expect(w.db.all(Col.orders).where((o) => o.rider?.id == 'ride1' && o.status.isOpen), isEmpty);
    });
  });

  group('team members', () {
    test('are added with every role but customer and can start at once', () async {
      final roles = [Role.shopkeeper, Role.rider, Role.admin, Role.support];
      for (final (i, role) in roles.indexed) {
        await boss.createStaff(
          name: 'Neha Shah',
          phone: '98450 0000$i',
          role: role,
          password: 'mango tree',
        );
        final made = w.engine.signIn('984500000$i', 'mango tree');
        expect((made.role, made.status), (role, UserStatus.active));
        expect(made.rider == null, role != Role.rider);
        expect(audit().last, 'Added a team member: Neha Shah, ${role.label.toLowerCase()}');
      }
    });

    test('are refused with details that cannot be right', () async {
      Future<void> add({
        String name = 'Neha Shah',
        String phone = '9845012345',
        Role role = Role.support,
        String password = 'mango tree',
      }) => boss.createStaff(name: name, phone: phone, role: role, password: password);
      await w.refuses('bad-input', () => add(role: Role.customer));
      await w.refuses('bad-input', () => add(name: ' '));
      await w.refuses('bad-input', () => add(phone: '123'));
      await w.refuses('bad-input', () => add(password: 'short'));
      await w.refuses('bad-input', () => add(password: '98450 12345'));
      await w.refuses('taken', () => add(phone: '+91 90000 00001'));
    });
  });

  group('resetting a password', () {
    test('lets the person in with the new one and tells them', () async {
      await boss.resetPassword('cust', 'mango tree');
      expect(w.engine.signIn('9000000001', 'mango tree').id, 'cust');
      await w.refuses('bad-login', () async => w.engine.signIn('9000000001', 'secret1'));
      expect(noticesOf('cust').single.title, 'Your password was reset');
      expect(audit(), ['Reset a password: Person cust']);
      expect(jsonEncode(w.db.toJson()), isNot(contains('mango')));
    });

    test('is not a way around the current password, or for a weak one', () async {
      await w.refuses('bad-input', () => boss.resetPassword('boss', 'mango tree'));
      await w.refuses('bad-input', () => boss.resetPassword('cust', 'short'));
      await w.refuses('bad-input', () => boss.resetPassword('cust', '9000000001'));
      await w.refuses('not-found', () => boss.resetPassword('made-up', 'mango tree'));
    });
  });

  test('hiding a review takes its stars out of the rating', () async {
    for (final (user, stars) in [('cust', 5), ('other', 1)]) {
      if (user == 'other') {
        w.db.put(
          Col.addresses,
          w.db.get(Col.addresses, 'home').copyWith(id: 'work', userId: 'other'),
        );
      }
      final o = await w
          .as(user)
          .placeOrder(w.draft({'para': 1}, address: user == 'cust' ? 'home' : 'work'));
      await w.advance(o.id, OrderStatus.delivered);
      await w.as(user).reviewProduct('para', stars: stars, text: 'By $user');
    }
    expect((w.product('para').rating, w.product('para').ratingCount), (3, 2));
    final rude = w.db.all(Col.reviews).last;
    await boss.setReviewHidden(rude.id, true);
    await boss.setReviewHidden(rude.id, true);
    expect((w.product('para').rating, w.product('para').ratingCount), (5, 1));
    final seen = Db()..apply(w.engine.snapshot((id: 'cust', role: Role.customer)));
    expect(seen.find(Col.reviews, rude.id), isNull);
    await boss.setReviewHidden(rude.id, false);
    expect((w.product('para').rating, w.product('para').ratingCount), (3, 2));
    expect(audit(), ['Hid a review: On para', 'Showed a review again: On para']);
    await w.refuses('not-found', () => boss.setReviewHidden('made-up', true));
  });

  group('a message to everyone', () {
    test('goes to the chosen roles only', () async {
      w.addUser('gone', Role.customer, '9845000001', status: UserStatus.blocked);
      w.addUser('new', Role.rider, '9845000002', status: UserStatus.pending);
      await boss.broadcast(
        title: ' Closed on Friday ',
        body: ' For Independence Day ',
        roles: {Role.customer, Role.rider, Role.admin},
        route: Paths.offers,
      );
      expect(
        {for (final n in w.db.all(Col.notices)) n.userId: (n.title, n.body, n.kind, n.route)},
        {
          for (final id in ['cust', 'other'])
            id: ('Closed on Friday', 'For Independence Day', NoticeKind.offer, Paths.offers),
          // A rider cannot open the customer's offers.
          for (final id in ['ride1', 'ride2'])
            id: ('Closed on Friday', 'For Independence Day', NoticeKind.system, ''),
        },
      );
      expect(audit(), ['Sent a message to customer, delivery partner, admin: Closed on Friday']);
    });

    test('to an empty role is not passed on to anyone else', () async {
      w.addUser('boss2', Role.admin, '9000000008');
      await boss.setUserStatus('shop1', UserStatus.blocked);
      Future<void> send(Set<Role> roles) =>
          boss.broadcast(title: 'Hello', body: 'Team only', roles: roles);
      final fault = await w.refuses('bad-input', () => send({Role.shopkeeper}));
      expect(fault.message, 'Nobody would get this. Choose someone else.');
      await send({Role.shopkeeper, Role.support});
      expect(w.db.all(Col.notices).map((n) => n.userId), ['help']);
    });

    test('needs a title and somebody to read it', () async {
      Future<Object?> send(Object? roles, {String title = 'Hello', String body = ''}) =>
          boss.call('broadcast', {'title': title, 'body': body, 'roles': roles});
      await w.refuses('bad-input', () => send(<String>[]));
      await w.refuses('bad-input', () => send(['everyone']));
      await w.refuses('bad-input', () => send(['customer', 'everyone']));
      await w.refuses('bad-input', () => send(['customer', 7]));
      await w.refuses('bad-input', () => send(['customer'], title: ' '));
    });
  });

  group('goodwill money', () {
    test('reaches the wallet with its reason', () async {
      await help.creditWallet('cust', Money.of(75), ' Late order ');
      expect(w.wallet('cust'), Money.of(75));
      expect(w.db.all(Col.ledger).single.title, 'Late order');
      final n = noticesOf('cust').single;
      expect(
        (n.title, n.body, n.route),
        ('₹75 added to your wallet', 'Late order', Paths.customerWallet),
      );
      expect(audit(), ['Credited a wallet: ₹75 to Person cust. Late order']);
    });

    test('has a limit, needs a reason and is for customers', () async {
      Future<void> give(num amount, {String to = 'cust', String why = 'Sorry'}) =>
          help.creditWallet(to, Money.of(amount), why);
      await w.refuses('bad-input', () => give(5000.01));
      await w.refuses('bad-input', () => give(5, why: ' '));
      await w.refuses('bad-input', () => give(5, to: 'ride1'));
      await w.refuses('bad-input', () => give(5, to: 'help'));
      await w.refuses('not-found', () => give(5, to: 'made-up'));
      await give(5000);
    });
  });

  group('a refund', () {
    /// What the customer is out of pocket for one order, at the door and from the wallet.
    Money paid(Order o) {
      final door = o.status == OrderStatus.delivered ? o.bill.payable : Money.zero;
      final wallet = w.db
          .all(Col.ledger)
          .where((e) => e.orderId == o.id && e.userId == 'cust' && e.kind == LedgerKind.wallet)
          .fold(0, (t, e) => t + e.amount);
      return door - Money(wallet);
    }

    test('can come in parts but never adds up to more than was paid', () async {
      final o = await cust.placeOrder(w.draft({'para': 2}));
      final total = o.bill.total;
      await w.refuses('wrong-step', () => help.refundOrder(o.id, Money.of(10), 'Late'));
      await w.advance(o.id, OrderStatus.delivered);
      await help.refundOrder(o.id, Money.of(10), ' Torn strip ');
      expect((w.order(o.id).refunded, w.order(o.id).payStatus), (Money.of(10), PayStatus.paid));
      expect(noticesOf('cust').last.body, 'Torn strip');
      expect(audit().last, 'Refunded an order: ₹10 on ${o.number}. Torn strip');

      final rest = total - Money.of(10);
      await w.refuses('bad-input', () => boss.refundOrder(o.id, rest + const Money(1), 'More'));
      await w.refuses('bad-input', () => boss.refundOrder(o.id, Money.zero, 'More'));
      await w.refuses('bad-input', () => boss.refundOrder(o.id, Money.of(-5), 'More'));
      await w.refuses('bad-input', () => boss.refundOrder(o.id, Money.of(5), ' '));
      await boss.refundOrder(o.id, rest, 'All of it');
      expect((w.order(o.id).refunded, w.order(o.id).payStatus), (total, PayStatus.refunded));
      expect(w.wallet('cust'), total);
      expect(paid(w.order(o.id)), Money.zero);
      final fault = await w.refuses(
        'bad-input',
        () => boss.refundOrder(o.id, const Money(1), 'More'),
      );
      expect(fault.message, contains('in full'));
    });

    test('takes back the points that were earned and returns those used', () async {
      await boss.saveSettings(w.db.shop.copyWith(pointsPer100: 5));
      final first = await cust.placeOrder(w.draft({'para': 10}));
      await w.advance(first.id, OrderStatus.delivered);
      expect(w.points('cust'), 20);
      final second = await cust.placeOrder(w.draft({'para': 5}, points: 15));
      expect(second.bill.pointsUsed, 15);
      await w.advance(second.id, OrderStatus.delivered);
      expect(w.points('cust'), 10, reason: '20 - 15 + 5');
      await help.refundOrder(second.id, second.bill.total - Money.of(1), 'Most of it');
      expect(w.points('cust'), 10, reason: 'they kept something');
      await help.refundOrder(second.id, Money.of(1), 'The rest');
      expect(w.points('cust'), 20);
    });

    test('never leaves someone with fewer than no points', () async {
      await boss.saveSettings(w.db.shop.copyWith(pointsPer100: 5));
      final first = await cust.placeOrder(w.draft({'para': 10}));
      await w.advance(first.id, OrderStatus.delivered);
      await cust.placeOrder(w.draft({'para': 5}, points: 18));
      expect(w.points('cust'), 2);
      await help.refundOrder(first.id, first.bill.total, 'Wrong medicine');
      expect(w.points('cust'), 0);
    });

    test('is not possible where there is no wallet, or no sale', () async {
      final counter = await shop.counterSale(
        items: const [CartItem(productId: 'para', qty: 1)],
        method: PayMethod.cash,
      );
      await w.refuses('bad-input', () => help.refundOrder(counter.id, Money.of(1), 'Late'));
      final cancelled = await cust.placeOrder(w.draft({'para': 1}));
      await cust.cancelOrder(cancelled.id, 'Changed my mind');
      await w.refuses('wrong-step', () => help.refundOrder(cancelled.id, Money.of(1), 'Late'));
      await w.refuses('not-found', () => help.refundOrder('made-up', Money.of(1), 'Late'));
      final done = await cust.placeOrder(w.draft({'para': 1}));
      await w.advance(done.id, OrderStatus.delivered);
      await cust.deleteAccount('secret1');
      await w.refuses('bad-input', () => help.refundOrder(done.id, Money.of(1), 'Late'));
    });

    test('adds up however an order was paid, changed and refunded', () async {
      final random = Random(5);
      for (var round = 0; round < 60; round++) {
        w = World();
        boss = w.as('boss');
        help = w.as('help');
        shop = w.as('shop1');
        cust = w.as('cust');
        for (var i = 0; i < 4; i++) {
          w.addProduct('p$i', price: 7 + random.nextInt(9000) / 100, mrp: 200, stock: 50);
        }
        await help.creditWallet('cust', Money(1 + random.nextInt(60000)), 'Hello');
        final start = w.wallet('cust');
        final o = await cust.placeOrder(
          w.draft(
            {for (var i = 0; i < 4; i++) 'p$i': 1 + random.nextInt(3)},
            pay: random.nextBool() ? PayMethod.cash : PayMethod.upi,
            useWallet: random.nextBool(),
            tip: Money.of(random.nextInt(3) * 10),
          ),
        );
        await w.advance(o.id, OrderStatus.accepted);
        final drops = random.nextInt(4);
        for (var i = 0; i < drops; i++) {
          await shop.dropLine(o.id, 'p$i');
        }
        await w.advance(o.id, OrderStatus.delivered);
        final bill = w.order(o.id).bill;
        expect(paid(w.order(o.id)), bill.total, reason: 'round $round');

        var left = bill.total;
        while (left.isPositive) {
          final part = random.nextInt(3) == 0 ? left : Money(1 + random.nextInt(left.minor));
          await help.refundOrder(o.id, part, 'Part');
          left -= part;
          expect(paid(w.order(o.id)), left, reason: 'round $round');
          expect(w.order(o.id).payStatus, left.isZero ? PayStatus.refunded : PayStatus.paid);
          await w.refuses(
            'bad-input',
            () => help.refundOrder(o.id, left + const Money(1), 'Too much'),
          );
        }
        expect(w.wallet('cust'), start + bill.payable, reason: 'round $round');
      }
    });
  });

  group('tickets', () {
    late ChatThread ticket;
    ChatThread seen() => w.db.get(Col.threads, ticket.id);
    setUp(() async {
      ticket = await cust.openTicket(subject: 'Late order', text: 'Where is it?');
      await cust.clearNotices();
    });

    test('can be taken, sorted and solved', () async {
      await help.updateTicket(ticket.id, priority: TicketPriority.high, assignToMe: true);
      expect(
        (seen().priority, seen().agentId, seen().agentName, seen().status),
        (TicketPriority.high, 'help', 'Person help', TicketStatus.open),
      );
      await boss.updateTicket(ticket.id, assignToMe: true);
      expect(seen().agentId, 'boss');
      expect(noticesOf('cust'), isEmpty);
      await help.updateTicket(ticket.id, status: TicketStatus.resolved);
      expect(noticesOf('cust'), hasLength(1));
      await help.updateTicket(ticket.id, status: TicketStatus.resolved);
      expect((seen().status, seen().agentId), (TicketStatus.resolved, 'boss'));
      final told = noticesOf('cust').single;
      expect((told.title, told.route), ('We marked "Late order" as solved', Paths.chat(ticket.id)));
    });

    test('leave the list of the others once somebody has them', () async {
      w.addUser('help2', Role.support, '9000000008');
      final other = await cust.openTicket(subject: 'Hours', text: 'When do you open?');
      List<int> waiting() => [
        for (final user in ['help', 'help2', 'cust']) noticesOf(user).where((n) => !n.read).length,
      ];
      expect(waiting(), [2, 1, 0], reason: 'the second one joined later');
      await help.updateTicket(other.id, priority: TicketPriority.high);
      expect(waiting(), [2, 1, 0], reason: 'that is not an answer yet');
      await help.updateTicket(ticket.id, assignToMe: true);
      expect(waiting(), [1, 1, 0]);
      await help.updateTicket(other.id, status: TicketStatus.resolved);
      expect(waiting(), [0, 0, 1], reason: 'for the customer it is news');
    });

    test('are not order chats', () async {
      final o = await cust.placeOrder(w.draft({'para': 1}));
      final chat = await cust.orderChat(o.id);
      await w.refuses('not-found', () => help.updateTicket(chat.id, status: TicketStatus.resolved));
      await w.refuses('not-found', () => help.updateTicket('made-up'));
      await w.refuses(
        'bad-input',
        () => help.call('updateTicket', {'id': ticket.id, 'status': 'done'}),
      );
    });
  });
}
