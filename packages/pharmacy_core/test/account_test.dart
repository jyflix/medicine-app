import 'dart:convert';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

AppUser join(
  World w, {
  String name = 'Asha Rao',
  String phone = '55501 12345',
  String password = 'mango tree',
  String email = '',
  Role role = Role.customer,
  String code = '',
  String plate = '',
  String licence = '',
}) => w.engine.signUp(
  SignUp(
    name: name,
    phone: phone,
    password: password,
    email: email,
    role: role,
    referralCode: code,
    plate: plate,
    licenceNo: licence,
  ),
);

Address place({
  String id = '',
  String label = 'Home',
  String recipient = 'Asha Rao',
  String phone = '55501 12345',
  String line1 = '7 Palm Grove',
  String city = 'Bengaluru',
  bool isDefault = false,
}) => Address(
  id: id,
  userId: '',
  label: label,
  recipient: recipient,
  phone: phone,
  line1: line1,
  city: city,
  pincode: '560038',
  at: const GeoPoint(12.9812, 77.6489),
  isDefault: isDefault,
);

void main() {
  late World w;
  setUp(() => w = World());

  group('signing in', () {
    test('works with the phone number in any format', () {
      join(w, phone: '+91 55501 12345');
      join(w, name: 'Vikram', phone: '5550167890');
      for (final (stored, typed) in [
        for (final f in [
          '+91 55501 12345',
          '+915550112345',
          '55501 12345',
          '5550112345',
          '055501 12345',
          '0091-55501-12345',
          '(55501) 12345',
          '55501.12345',
          '  55501 12345\n',
          '\u202A+91 55501 12345\u202C',
        ])
          ('Asha Rao', f),
        for (final f in ['5550167890', '+91 55501-67890', '0 55501 67890']) ('Vikram', f),
      ]) {
        expect(w.engine.signIn(typed, 'mango tree').name, stored, reason: '"$typed"');
        // Guesses are counted by this, so no way to write a number may be a new start.
        expect(loginKey(typed), stored == 'Vikram' ? '5550167890' : '5550112345');
      }
    });

    test('works with the email address in any case, however it was pasted', () {
      // Copied from a contact, it comes in marks that say which way it runs.
      expect(join(w, email: ' \u202AAsha.Rao@Example.com\u202C ').email, 'asha.rao@example.com');
      for (final typed in [
        'asha.rao@example.com',
        'ASHA.RAO@EXAMPLE.COM',
        ' asha.rao@example.com',
        '\u202Aasha.rao@example.com\u202C',
        'asha.rao\u200B@example.com',
      ]) {
        expect(w.engine.signIn(typed, 'mango tree').name, 'Asha Rao', reason: '"$typed"');
        expect(loginKey(typed), 'asha.rao@example.com');
      }
      w.db.put(Col.users, w.user('other').copyWith(email: () => 'Other@Shop.in'));
      expect(w.engine.signIn('other@shop.in', 'secret1').id, 'other');
    });

    test('never says whether the account or the password was wrong', () async {
      join(w, email: 'asha@example.com');
      Future<String> reply(String login, String password) async {
        try {
          w.engine.signIn(login, password);
        } on AppFault catch (f) {
          expect(f.code, 'bad-login', reason: '"$login"');
          return f.message;
        }
        return 'let in';
      }

      final byPhone = {
        await reply('5550112345', 'mango'),
        await reply('5550112345', ''),
        await reply('9111111111', 'mango tree'),
        await reply('', 'mango tree'),
        await reply('12345', 'mango tree'),
        await reply('nobody', 'mango tree'),
      };
      expect(byPhone, {'Wrong mobile number or password.'});
      final byEmail = {
        await reply('asha@example.com', 'mango'),
        await reply('nobody@example.com', 'mango tree'),
        await reply('@', 'mango tree'),
      };
      expect(byEmail, {'Wrong email address or password.'});
    });

    test('takes as long to refuse an unknown number as a wrong password', () {
      final engine = Engine(db: w.db, passwords: const Passwords(rounds: 15000));
      engine.vault['cust'] = const Passwords(rounds: 15000).hash('secret1');
      Duration time(String login) {
        final tries = [
          for (var i = 0; i < 3; i++)
            () {
              final watch = Stopwatch()..start();
              expect(() => engine.signIn(login, 'wrong one'), throwsA(isA<AppFault>()));
              return watch.elapsed;
            }(),
        ];
        return tries.reduce((a, b) => a < b ? a : b);
      }

      time('9000000001');
      expect(time('9111111111') * 3, greaterThan(time('9000000001')));
    });

    test('tells a blocked person so, but only once the password is right', () async {
      await w.as('boss').setUserStatus('cust', UserStatus.blocked);
      await w.refuses('blocked', () async => w.engine.signIn('9000000001', 'secret1'));
      await w.refuses('bad-login', () async => w.engine.signIn('9000000001', 'secret2'));
    });

    test('lets riders and shopkeepers in while they wait for approval, but not to work', () async {
      final rider = join(w, name: 'Ravi', role: Role.rider);
      final keeper = join(w, name: 'Neha', phone: '5550100002', role: Role.shopkeeper);
      expect(w.engine.signIn('5550112345', 'mango tree').status, UserStatus.pending);
      expect(w.engine.signIn('5550100002', 'mango tree').status, UserStatus.pending);
      await w.refuses('pending', () => w.as(rider.id).setOnline(true));
      await w.refuses('pending', () => w.as(keeper.id).setShopOpen(false));
      await w.as(rider.id).updateProfile(name: 'Ravi Kumar');
      expect(w.user(rider.id).name, 'Ravi Kumar');
    });

    test('is impossible without a stored password', () async {
      w.engine.vault.remove('cust');
      await w.refuses('bad-login', () async => w.engine.signIn('9000000001', 'secret1'));
      await w.refuses('bad-login', () async => w.engine.signIn('9000000001', ''));
      w.engine.vault['cust'] = 'damaged';
      await w.refuses('bad-login', () async => w.engine.signIn('9000000001', 'secret1'));
    });
  });

  group('signing up', () {
    test('gives a customer a working account at once', () {
      final me = join(
        w,
        name: '  Asha \n  Rao ',
        phone: ' 55501 12345 ',
        email: ' Asha@Example.com',
      );
      expect(me.role, Role.customer);
      expect(me.status, UserStatus.active);
      expect((me.name, me.phone, me.email), ('Asha Rao', '55501 12345', 'asha@example.com'));
      expect(me.referralCode, matches(r'^ASHA\d{3}$'));
      expect(me.rider, isNull);
      expect(w.engine.vault[me.id], isNotNull);
      expect(w.engine.signIn('55501 12345', 'mango tree').id, me.id);
      expect(jsonEncode(w.db.toJson()), isNot(contains('mango tree')));
    });

    test('makes riders and shopkeepers wait and tells the admins', () {
      final rider = join(
        w,
        name: 'Ravi Kumar',
        role: Role.rider,
        plate: ' ka 01 ab 1234 ',
        licence: 'ka-0120',
      );
      expect(rider.status, UserStatus.pending);
      expect((rider.rider!.plate, rider.rider!.licenceNo), ('KA 01 AB 1234', 'KA-0120'));
      expect(rider.rider!.online, isFalse);
      expect(rider.referralCode, isEmpty, reason: 'invites are for customers');

      final keeper = join(w, name: 'Neha Shah', phone: '5550100002', role: Role.shopkeeper);
      expect(keeper.status, UserStatus.pending);
      expect(keeper.rider, isNull);

      final told = w.db.all(Col.notices).toList();
      expect({for (final n in told) n.userId}, {'boss'});
      expect(
        [for (final n in told) (n.title, n.body, n.route)],
        [
          ('New rider to approve', 'Ravi Kumar', Paths.adminPerson(rider.id)),
          ('New shopkeeper to approve', 'Neha Shah', Paths.adminPerson(keeper.id)),
        ],
      );
    });

    test('cannot make an admin or support account', () async {
      for (final role in [Role.admin, Role.support]) {
        await w.refuses('denied', () async => join(w, role: role));
      }
    });

    test('needs a yes to the terms, but lets in apps that never asked', () async {
      const form = {'name': 'Asha Rao', 'phone': '5550112345', 'password': 'mango tree'};
      for (final role in ['customer', 'shopkeeper', 'rider']) {
        final no = SignUp.fromJson({...form, 'role': role, 'acceptsTerms': false});
        final fault = await w.refuses('bad-input', () async => w.engine.signUp(no));
        expect(fault.message, contains('the terms of use and the privacy policy'));
      }
      expect(w.engine.signUp(SignUp.fromJson(form)).status, UserStatus.active);
    });

    test('refuses a phone number or email that is already used', () async {
      join(w, email: 'asha@example.com');
      await w.as('boss').setUserStatus('other', UserStatus.blocked);
      for (final phone in ['5550112345', '+91-55501-12345', '0 55501 12345', '9000000002']) {
        await w.refuses('taken', () async => join(w, name: 'Someone', phone: phone));
      }
      await w.refuses(
        'taken',
        () async => join(w, name: 'Someone', phone: '5550199999', email: 'ASHA@example.com'),
      );
    });

    test('refuses details nobody could use', () async {
      for (final name in ['', ' ', 'A', '12345', '...', 'Asha 😀', 'Asha <3 ₹', '\u3164\u3164']) {
        await w.refuses('bad-input', () async => join(w, name: name));
      }
      for (final phone in [
        '',
        '12345',
        '1234567',
        'call me',
        '55501 12345 or 55501 67890',
        '55501 12345 / 67',
        '55501 12345, 98123',
        '55501 12345 ext',
        '1234567890123456',
        '9 8 4 5 0 - 1 2 3 4 5 - 67',
      ]) {
        await w.refuses('bad-input', () async => join(w, phone: phone));
      }
      for (final phone in ['2345 6789', '+123456789012345', '+1 (234) 567 - 890 - 1234']) {
        expect(join(w, phone: phone).phone, phone);
      }
      for (final email in [
        'asha',
        'asha@',
        '@example.com',
        'asha@example',
        'a b@example.com',
        'a@@b.c',
      ]) {
        await w.refuses('bad-input', () async => join(w, email: email));
      }
      AppUser ride(int plate, int licence) => join(
        w,
        role: Role.rider,
        phone: '55501 11111',
        plate: 'K' * plate,
        licence: 'L' * licence,
      );
      await w.refuses('bad-input', () async => ride(21, 30));
      await w.refuses('bad-input', () async => ride(20, 31));
      expect(ride(20, 30).rider!.plate, 'K' * 20);
    });

    test('refuses passwords that are short, endless or easy to guess', () async {
      for (final password in [
        '',
        '12345',
        'mango',
        'mango' * 26,
        '123456',
        '000000',
        'password',
        'Qwerty',
        '5550112345',
        '+91 55501 12345',
      ]) {
        await w.refuses('bad-input', () async => join(w, password: password));
      }
      // Six characters will do, and so will somebody else's number or one with a word to it.
      final fine = ['mango1', 'a mango' * 18, '97531 86420', 'call 55501 12345'];
      for (final (i, password) in fine.indexed) {
        final phone = i == 3 ? '55501 12345' : '55501 1111$i';
        final me = join(w, phone: phone, password: password);
        expect(w.engine.signIn(phone, password).id, me.id);
      }
    });

    test('welcomes names in every script', () {
      const names = [
        'மீனா குமார்',
        'मीरा शर्मा',
        "Siobhán O'Brien-Smith",
        'محمد علي',
        '李雷',
        'Dr. K. Rao, Sr.',
      ];
      for (final (i, name) in names.indexed) {
        final me = join(w, name: name, phone: '55501000${10 + i}');
        expect(me.name, name);
        expect(me.referralCode, hasLength(greaterThanOrEqualTo(7)));
      }
    });

    test('drops the invisible marks that come along with pasted text', () {
      final me = join(w, name: '\uFEFFAsha\u200B Rao\u202C', phone: '\u202A55501 12345\u202C');
      expect((me.name, me.phone), ('Asha Rao', '55501 12345'));
    });

    test('accepts an invite code however it is typed', () {
      final inviter = join(w);
      final friend = join(
        w,
        name: 'Vikram',
        phone: '5550167890',
        code: ' \u200B${inviter.referralCode.toLowerCase()} ',
      );
      expect(friend.referredBy, inviter.id);
    });

    test('refuses an invite code that is wrong or whose owner was blocked', () async {
      final inviter = join(w);
      await w.refuses(
        'bad-input',
        () async => join(w, name: 'Vikram', phone: '5550167890', code: 'NOPE999'),
      );
      await w.as('boss').setUserStatus(inviter.id, UserStatus.blocked);
      await w.refuses(
        'bad-input',
        () async => join(w, name: 'Vikram', phone: '5550167890', code: inviter.referralCode),
      );
    });

    test('ignores invite codes on staff forms', () {
      final inviter = join(w);
      final rider = join(
        w,
        name: 'Ravi',
        phone: '5550167890',
        role: Role.rider,
        code: inviter.referralCode,
      );
      expect(rider.referredBy, isNull);
      expect(
        join(w, name: 'Neha', phone: '5550100002', role: Role.shopkeeper, code: 'NOPE').id,
        isNotEmpty,
      );
    });

    test('still finds a code when a thousand people share a first name', () {
      for (var i = 100; i < 1000; i++) {
        w.db.put(
          Col.users,
          w.user('other').copyWith(id: 'meera$i', phone: '80000$i', referralCode: 'MEER$i'),
        );
      }
      final codes = {
        for (var i = 0; i < 20; i++)
          join(w, name: 'Meera', phone: '55501000${10 + i}').referralCode,
      };
      expect(codes, hasLength(20));
      expect(codes, everyElement(matches(r'^MEER\d{4}$')));
    }, timeout: const Timeout(Duration(seconds: 20)));

    test('leaves nothing behind when it is refused half way', () async {
      final changes = <Touched>[];
      w.engine.changes.listen(changes.add);
      await w.refuses('bad-input', () async => join(w, password: 'short'));
      expect(changes, isEmpty);
    });
  });

  group('the profile', () {
    test('can be changed one part at a time', () async {
      await w.as('cust').updateProfile(email: 'Cust@Example.com');
      expect(w.user('cust').email, 'cust@example.com');
      await w.as('cust').updateProfile(name: ' New  Name ');
      expect((w.user('cust').name, w.user('cust').email), ('New Name', 'cust@example.com'));
      await w.as('cust').updateProfile(phone: '+91 55501 12345');
      expect(w.engine.signIn('5550112345', 'secret1').id, 'cust');
      await w.as('cust').updateProfile(email: '');
      expect(w.user('cust').email, isNull);
    });

    test('refuses details that are taken or unusable', () async {
      await w.as('other').updateProfile(email: 'other@example.com');
      await w.refuses('taken', () => w.as('cust').updateProfile(phone: '+91 90000 00002'));
      await w.refuses('taken', () => w.as('cust').updateProfile(email: 'OTHER@example.com'));
      await w.refuses('bad-input', () => w.as('cust').updateProfile(phone: ''));
      await w.refuses('bad-input', () => w.as('cust').updateProfile(name: ' '));
      await w.refuses('bad-input', () => w.as('cust').updateProfile(name: 'Fine', email: 'nope'));
      await w.as('cust').updateProfile(phone: '+91 90000 00001', name: 'Person cust');
      expect(w.user('cust').phone, '+91 90000 00001', reason: 'your own number is not taken');
    });

    test('keeps the copies on prescriptions, tickets and reviews in step', () async {
      final rx = await w.as('cust').addPrescription(patientName: 'Baby', photos: ['pic_1']);
      final ticket = await w.as('cust').openTicket(subject: 'Help', text: 'Hello');
      final theirs = await w.as('other').openTicket(subject: 'Other', text: 'Hello');
      await w.as('help').sendMessage(ticket.id, text: 'Hi');
      await w.orderAt(OrderStatus.delivered);
      await w.as('cust').reviewProduct('para', stars: 5, text: 'Good');

      await w.as('cust').updateProfile(name: 'New Name', phone: '5550112345');
      await w.as('help').updateProfile(name: 'New Agent');

      final seen = w.db.get(Col.prescriptions, rx.id);
      expect((seen.customerName, seen.customerPhone), ('New Name', '5550112345'));
      final thread = w.db.get(Col.threads, ticket.id);
      expect((thread.customerName, thread.agentName), ('New Name', 'New Agent'));
      expect(w.db.get(Col.threads, theirs.id).customerName, 'Person other');
      expect(w.db.all(Col.reviews).single.userName, 'New Name');
    });

    test("updates a rider's number on the deliveries under way, not on old ones", () async {
      final done = await w.orderAt(OrderStatus.delivered);
      final open = await w.as('cust').placeOrder(w.draft({'para': 1}));
      await w.as('shop1').acceptOrder(open.id);
      await w.as('ride1').takeJob(open.id);
      await w.as('ride1').updateProfile(phone: '5550112345');
      expect(w.order(open.id).rider!.phone, '5550112345');
      expect(w.order(done.id).rider!.phone, '9000000004');
    });

    test('logs a new name, so older records can still be matched to a person', () async {
      await w.as('ride1').updateProfile(name: 'Ravi Kumar');
      final entry = w.db.all(Col.audit).single;
      expect(
        (entry.actorName, entry.action, entry.details),
        ('Person ride1', 'Changed their name', 'Now Ravi Kumar'),
      );
    });
  });

  group('any number for the demo', () {
    test('stands wherever the old one did, as if it had always been there', () async {
      final home = await w.as('cust').saveAddress(place(phone: '90000 00001'));
      final mothers = await w.as('cust').saveAddress(place(phone: '55501 00031'));
      final rx = await w.as('cust').addPrescription(patientName: 'Baby', photos: ['pic_1']);
      final order = await w.orderAt(OrderStatus.delivered);
      w.db.put(Col.users, w.user('cust').copyWith(confirmedAt: () => w.time));

      w.engine
        ..renumber(w.user('cust'), '98765 43210')
        ..renumber(w.user('ride1'), '98765 43211');

      expect(w.user('cust').phone, '98765 43210');
      expect(w.db.get(Col.addresses, home.id).phone, '98765 43210');
      expect(w.db.get(Col.addresses, mothers.id).phone, '55501 00031');
      expect(w.db.get(Col.prescriptions, rx.id).customerPhone, '98765 43210');
      expect(w.order(order.id).customer.phone, '98765 43210');
      expect(w.order(order.id).rider!.phone, '98765 43211');
      expect(w.user('cust').past, isEmpty);
      expect(w.user('cust').confirmedAt, isNotNull);
      expect(w.engine.signIn('+91 98765 43210', 'secret1').id, 'cust');
    });

    test('is not one that somebody else has', () {
      final taken = w.user('other').phone;
      expect(() => w.engine.renumber(w.user('cust'), taken), throwsA(isA<AppFault>()));
      expect(w.user('cust').phone, '9000000001');
    });
  });

  group('changing the password', () {
    test('swaps the old one for the new one', () async {
      final changes = <Touched>[];
      w.engine.changes.listen(changes.add);
      await w.as('cust').changePassword(current: 'secret1', next: 'mango tree');
      expect(w.engine.signIn('9000000001', 'mango tree').id, 'cust');
      await w.refuses('bad-login', () async => w.engine.signIn('9000000001', 'secret1'));
      expect(w.engine.signIn('9000000002', 'secret1').id, 'other', reason: 'only their own');
      expect(changes, [isEmpty], reason: 'it still has to be saved');
    });

    test('needs the current password and a decent new one', () async {
      Future<void> change(String current, String next) =>
          w.as('cust').changePassword(current: current, next: next);
      await w.refuses('bad-login', () => change('wrong', 'mango tree'));
      await w.refuses('bad-login', () => change('', 'mango tree'));
      for (final next in ['', 'short', 'secret1', '123456', '9000000001', 'x y z ' * 30]) {
        await w.refuses('bad-input', () => change('secret1', next));
      }
    });
  });

  group('notices', () {
    setUp(() async {
      for (final user in ['cust', 'cust', 'cust', 'other']) {
        await w.as('help').creditWallet(user, Money.of(1), 'Hello');
      }
    });
    Set<String> unread(String user) => {
      for (final n in w.db.all(Col.notices))
        if (n.userId == user && !n.read) n.id,
    };

    test('can be marked read one by one or all together', () async {
      final mine = unread('cust').toList();
      final theirs = unread('other');
      await w.as('cust').readNotices([mine.first, theirs.single]);
      expect(unread('cust'), mine.skip(1).toSet());
      expect(unread('other'), theirs, reason: "someone else's");
      await w.as('cust').readNotices([]);
      expect(unread('cust'), hasLength(2));
      await w.as('cust').readNotices();
      expect(unread('cust'), isEmpty);
      expect(unread('other'), theirs);
    });

    test('are cleared for one person only', () async {
      await w.as('cust').clearNotices();
      expect(w.db.all(Col.notices).single.userId, 'other');
    });
  });

  group('addresses', () {
    List<Address> mine([String user = 'cust']) =>
        w.db.all(Col.addresses).where((a) => a.userId == user).toList();

    test('are tidied and default to the account holder', () async {
      final saved = await w
          .as('other')
          .saveAddress(
            place(label: ' ', recipient: ' ', line1: '  9 Hill Road ', phone: ' +91 55501-12345 '),
          );
      expect(saved.userId, 'other');
      expect((saved.label, saved.recipient, saved.line1), ('Home', 'Person other', '9 Hill Road'));
      expect(saved.phone, '+91 55501-12345');
      expect(saved.isDefault, isTrue, reason: 'the first one');
      expect(mine('other').single.toJson(), saved.toJson());
    });

    test('are refused when a rider could not use them', () async {
      for (final bad in [
        place(line1: ' '),
        place(city: ''),
        place(phone: ''),
        place(phone: '12345'),
        place(phone: 'ask the guard'),
      ]) {
        await w.refuses('bad-input', () => w.as('cust').saveAddress(bad));
      }
      final json = place().toJson()..['at'] = {'lat': 200, 'lng': 0};
      await w.refuses('bad-input', () => w.as('cust').call('saveAddress', json));
    });

    test('stop at ten, though the ten can still be edited', () async {
      while (mine().length < 10) {
        await w.as('cust').saveAddress(place(line1: '${mine().length} Palm Grove'));
      }
      await w.refuses('too-many', () => w.as('cust').saveAddress(place()));
      await w.as('cust').saveAddress(place(id: mine().last.id, line1: '99 Palm Grove'));
      expect(mine(), hasLength(10));
      expect(mine().last.line1, '99 Palm Grove');
    });

    test('belong to one person', () async {
      await w.refuses('not-found', () => w.as('other').saveAddress(place(id: 'home')));
      await w.refuses('not-found', () => w.as('other').deleteAddress('home'));
      await w.refuses('not-found', () => w.as('cust').saveAddress(place(id: 'made-up')));
      await w.refuses('not-found', () => w.as('cust').deleteAddress('made-up'));
    });

    test('always have exactly one default, whatever happens to them', () async {
      final random = Random(11);
      for (var step = 0; step < 300; step++) {
        final all = mine();
        final one = all.isEmpty ? null : all[random.nextInt(all.length)];
        final isDefault = random.nextBool();
        switch (random.nextInt(4)) {
          case 0 when all.length < 10:
            await w.as('cust').saveAddress(place(isDefault: isDefault));
          case 1 when one != null:
            await w.as('cust').saveAddress(one.copyWith(isDefault: isDefault));
          case 2 when one != null:
            await w.as('cust').deleteAddress(one.id);
          default:
            await w
                .as('other')
                .saveAddress(place(id: mine('other').firstOrNull?.id ?? '', isDefault: isDefault));
        }
        for (final user in ['cust', 'other']) {
          final defaults = mine(user).where((a) => a.isDefault);
          expect(defaults, hasLength(mine(user).isEmpty ? 0 : 1), reason: 'step $step, $user');
        }
      }
    });
  });

  group('family members', () {
    Patient person({
      String id = '',
      String name = 'Baby',
      int? born,
      List<String> allergies = const [],
    }) => Patient(id: id, name: name, relation: 'Son', birthYear: born, allergies: allergies);

    test('can be added, edited in place and removed', () async {
      for (final name in ['Baby', 'Amma', 'Appa']) {
        await w.as('cust').savePatient(person(name: ' $name '));
      }
      final ids = [for (final p in w.user('cust').patients) p.id];
      expect(ids.toSet(), hasLength(3));
      await w
          .as('cust')
          .savePatient(
            person(
              id: ids[1],
              name: 'Grandma',
              born: 1950,
              allergies: ['Penicillin', ' ', 'penicillin '],
            ),
          );
      expect([for (final p in w.user('cust').patients) p.name], ['Baby', 'Grandma', 'Appa']);
      expect(w.user('cust').patients[1].allergies, ['Penicillin'], reason: 'no blanks or repeats');
      await w.as('cust').savePatient(person(id: ids[0], name: 'Kavya'));
      expect([for (final p in w.user('cust').patients) p.name], ['Kavya', 'Grandma', 'Appa']);
      expect([for (final p in w.user('cust').patients) p.id], ids, reason: 'nobody was replaced');
      await w.as('cust').deletePatient(ids[0]);
      expect([for (final p in w.user('cust').patients) p.id], ids.skip(1));
    });

    test('are checked and limited to ten', () async {
      await w.refuses('bad-input', () => w.as('cust').savePatient(person(name: ' ')));
      final long = [for (var i = 0; i < 21; i++) 'Pollen $i'];
      await w.refuses('too-many', () => w.as('cust').savePatient(person(allergies: long)));
      await w.as('cust').savePatient(person(allergies: long.sublist(1)));
      await w.as('cust').deletePatient(w.user('cust').patients.single.id);
      for (var i = 0; i < 10; i++) {
        await w.as('cust').savePatient(person(name: 'Child $i', born: 2026));
      }
      await w.refuses('too-many', () => w.as('cust').savePatient(person()));
      for (final p in [w.user('cust').patients.first, w.user('cust').patients.last]) {
        await w.as('cust').savePatient(person(id: p.id, name: 'Renamed'));
      }
      expect(
        [for (final p in w.user('cust').patients) p.name],
        ['Renamed', for (var i = 1; i < 9; i++) 'Child $i', 'Renamed'],
      );
    });

    test('can have their doses in another language', () async {
      final cust = w.as('cust');
      await cust.savePatient(person().copyWith(reads: () => DoseLanguage.kannada));
      Patient saved() => w.user('cust').patients.single;
      expect(saved().reads, DoseLanguage.kannada);
      await cust.savePatient(saved().copyWith(name: 'Ajji'));
      expect((saved().name, saved().reads), ('Ajji', DoseLanguage.kannada));
      await cust.savePatient(saved().copyWith(reads: () => null));
      expect(saved().toJson().keys, isNot(contains('reads')));
    });

    test('belong to one person', () async {
      await w.as('cust').savePatient(person());
      final id = w.user('cust').patients.single.id;
      await w.refuses('not-found', () => w.as('other').savePatient(person(id: id)));
      await w.refuses('not-found', () => w.as('other').deletePatient(id));
      await w.refuses('not-found', () => w.as('cust').savePatient(person(id: 'made-up')));
      await w.refuses('not-found', () => w.as('cust').deletePatient('made-up'));
    });

    test('take their reminders with them', () async {
      await w.as('cust').savePatient(person());
      final id = w.user('cust').patients.single.id;
      final today = DateTime(2026, 6, 15);
      Reminder reminder(String patientId) => Reminder(
        id: '',
        userId: '',
        patientId: patientId,
        medicine: 'Syrup',
        times: const [480],
        startsOn: today,
        createdAt: today,
      );
      final theirs = await w.as('cust').saveReminder(reminder(id));
      final mine = await w.as('cust').saveReminder(reminder(''));
      for (final r in [theirs, mine]) {
        await w.as('cust').logDose(r.id, DateTime(2026, 6, 15, 8), DoseState.taken);
      }
      await w.as('cust').deletePatient(id);
      expect(w.db.all(Col.reminders).single.id, mine.id, reason: 'not left looking like their own');
      expect(w.db.all(Col.doses).single.reminderId, mine.id);
    });
  });

  test('favourites toggle, newest first, and survive a product going off sale', () async {
    await w.as('cust').toggleFavourite('para');
    await w.as('cust').toggleFavourite('amox');
    expect(w.user('cust').favourites, ['amox', 'para']);
    await w.as('shop1').setProductActive('para', false);
    await w.as('cust').toggleFavourite('para');
    expect(w.user('cust').favourites, ['amox'], reason: 'it can still be taken off');
    await w.refuses('not-found', () => w.as('cust').toggleFavourite('para'));
    await w.refuses('not-found', () => w.as('cust').toggleFavourite('made-up'));
    expect(w.user('other').favourites, isEmpty);
  });

  group('deleting an account', () {
    Future<void> leave(String user, [String password = 'secret1']) =>
        w.as(user).deleteAccount(password);

    /// Which of [traces] can still be found in [data]. A phone number counts however it is spaced.
    List<String> found(Object data, List<String> traces) {
      final text = jsonEncode(data).toLowerCase();
      final joined = text.replaceAll(RegExp(r'[\s().-]'), '');
      return [
        for (final t in traces)
          if (text.contains(t.toLowerCase()) || joined.contains(t.toLowerCase())) t,
      ];
    }

    test('needs the password', () async {
      await w.refuses('bad-login', () => leave('cust', 'wrong one'));
      await w.refuses('bad-login', () => leave('cust', ''));
      await leave('cust');
      await w.refuses('signed-out', () => w.as('cust').updateProfile(name: 'Back again'));
      await w.refuses('bad-login', () async => w.engine.signIn('9000000001', 'secret1'));
      expect(w.engine.vault.containsKey('cust'), isFalse);
      expect(w.engine.signIn('9000000002', 'secret1').id, 'other');
    });

    test('waits for open orders, on both ends of the trip', () async {
      final o = await w.as('cust').placeOrder(w.draft({'para': 1}));
      await w.refuses('busy', () => leave('cust'));
      await w.as('shop1').acceptOrder(o.id);
      await w.as('ride1').takeJob(o.id);
      await w.refuses('busy', () => leave('cust'));
      await w.refuses('busy', () => leave('ride1'));
      await w.as('ride1').passJob(o.id);
      await leave('ride1');
      await w.as('shop1').cancelOrder(o.id, 'Closed early');
      await leave('cust');
    });

    test('waits until a rider is square with the shop', () async {
      final o = await w.orderAt(OrderStatus.delivered);
      await w.refuses('busy', () => leave('ride1'));
      await w.as('boss').setUserStatus('ride1', UserStatus.blocked);
      await w.refuses('busy', () => leave('ride1'));
      await w.as('shop1').settleCash('ride1', o.bill.total);
      final fault = await w.refuses('busy', () => leave('ride1'));
      expect(fault.message, contains('${o.riderPay}'), reason: 'they would never get their pay');
      await w.as('shop1').payRider('ride1', o.riderPay);
      await leave('ride1');
      expect(w.db.find(Col.users, 'ride1'), isNull);
    });

    test('is not possible for the last admin', () async {
      await w.refuses('last-admin', () => leave('boss'));
      w.addUser('boss2', Role.admin, '9000000008', status: UserStatus.blocked);
      await w.refuses('last-admin', () => leave('boss'));
      await w.as('boss').setUserStatus('boss2', UserStatus.active);
      await leave('boss');
      await w.refuses('last-admin', () => leave('boss2'));
      // Whoever is blocked runs nothing any more.
      w.addUser('boss3', Role.admin, '9000000009', status: UserStatus.blocked);
      await leave('boss3');
    });

    test('works while still waiting for approval, and clears the admin’s to-do', () async {
      final rider = join(w, name: 'Ravi Kumar', role: Role.rider);
      expect(w.db.all(Col.notices), hasLength(1));
      await leave(rider.id, 'mango tree');
      expect(w.db.all(Col.notices), isEmpty);
    });

    test('works for somebody who is blocked, and they stay blocked when they come back', () async {
      final boss = w.as('boss');
      await boss.setUserStatus('cust', UserStatus.blocked);
      await w.refuses('bad-login', () => leave('cust', 'wrong one'));
      await leave('cust');
      expect(w.db.find(Col.users, 'cust'), isNull);
      expect(w.engine.vault.containsKey('cust'), isFalse);
      expect(found(w.db.counters, ['9000000001']), isEmpty, reason: 'nobody can read whose it is');

      final again = join(w, phone: '+91 90000 00001');
      expect(again.status, UserStatus.blocked);
      expect(join(w, name: 'Vikram', phone: '5550167890').status, UserStatus.active);
      // Once the owner has let them back in, all of that is forgotten.
      await boss.setUserStatus(again.id, UserStatus.active);
      await leave(again.id, 'mango tree');
      expect(join(w, phone: '90000 00001').status, UserStatus.active);
    });

    test('lets an applicant who was turned down start again like anybody', () async {
      final rider = join(w, name: 'Ravi Kumar', role: Role.rider);
      await w.as('boss').setUserStatus(rider.id, UserStatus.blocked);
      await leave(rider.id, 'mango tree');
      expect(join(w, name: 'Ravi Kumar').status, UserStatus.active);
    });

    test('erases a customer from every record and keeps only the bills', () async {
      final inviter = join(w, name: 'Vikram Shetty', phone: '5550167890');
      final me = join(w, email: 'asha.rao@example.com', code: inviter.referralCode).id;
      // Everything a customer can leave behind.
      final home = await w.as(me).saveAddress(place());
      await w.as(me).savePatient(const Patient(id: '', name: 'Baby Rao', relation: 'Son'));
      await w.as(me).toggleFavourite('para');
      final rx = await w
          .as(me)
          .addPrescription(patientName: 'Baby Rao', doctorName: 'Dr. Mehta', photos: ['pic_asha']);
      await w.as('shop1').reviewPrescription(rx.id, approve: true, note: 'For Baby Rao');
      final reminder = await w
          .as(me)
          .saveReminder(
            Reminder(
              id: '',
              userId: '',
              medicine: 'Iron syrup',
              times: const [480],
              startsOn: w.time,
              createdAt: w.time,
            ),
          );
      await w.as(me).logDose(reminder.id, DateTime(2026, 6, 15, 8), DoseState.taken);
      await w
          .as(me)
          .saveRefill(
            RefillPlan(
              id: '',
              userId: '',
              title: 'Asha monthly',
              items: const [CartItem(productId: 'para', qty: 1)],
              nextOn: w.time,
              createdAt: w.time,
            ),
          );
      final order = await w
          .as(me)
          .placeOrder(
            OrderDraft(
              items: const [
                CartItem(productId: 'para', qty: 5),
                CartItem(productId: 'amox', qty: 1),
              ],
              addressId: home.id,
              slot: w.express,
              payMethod: PayMethod.cash,
              prescriptionId: rx.id,
              note: 'Ring for Asha, blue gate',
            ),
          );
      await w.as('shop1').setShopNote(order.id, 'Asha Rao is a regular');
      final chat = await w.as(me).orderChat(order.id);
      await w.as(me).sendMessage(chat.id, text: 'Asha here, is it ready?');
      await w.advance(order.id, OrderStatus.delivered);
      final bill = w.order(order.id);
      await w.as(me).rateOrder(order.id, shopStars: 5, riderStars: 4, comment: 'Love, Asha Rao');
      await w.as(me).reviewProduct('para', stars: 5, text: 'Asha says it works. asha rao');
      final failed = await w.as(me).placeOrder(w.draft({'amox': 1}, address: home.id, rx: rx.id));
      await w.as('shop1').cancelOrder(failed.id, 'Asha Rao asked us to');
      final ticket = await w
          .as(me)
          .openTicket(subject: 'Asha needs help', text: 'Call 55501 12345');
      await w.as('help').sendMessage(ticket.id, text: 'Hello Asha Rao');

      // What others wrote about her.
      final riders = await w
          .as('ride1')
          .openTicket(
            orderId: order.id,
            subject: 'Asha Rao was late',
            text: 'Asha did not pick up on 55501-12345 or +915550112345. Ask asha rao.',
          );
      final unrelated = await w
          .as('ride2')
          .openTicket(subject: 'Wrong number', text: 'Who has (55501) 12345? Not Asha Sharma.');
      await w.as('help').creditWallet(me, Money.of(20), 'Asha waited too long');
      await w.as('help').refundOrder(order.id, Money.of(10), 'Asha Rao got a torn strip');
      await w.as('boss').resetPassword(me, 'plum tree');
      await w.as('boss').setUserStatus(me, UserStatus.blocked);
      await w.as('boss').setUserStatus(me, UserStatus.active);
      await w
          .as('shop1')
          .counterSale(
            items: const [CartItem(productId: 'amox', qty: 1)],
            method: PayMethod.cash,
            customerName: 'Asha',
            customerPhone: '+91 55501-12345',
            rxChecked: true,
            doctorName: 'Dr. Iyer, for Asha Rao (55501 12345)',
          );
      // She marries, so an older name is about too.
      await w.as(me).updateProfile(name: 'Asha Kulkarni');
      await w.as('help').creditWallet(me, Money.of(5), 'Goodwill');
      expect(w.wallet(me), Money.of(85), reason: '50 welcome + 20 + 10 + 5');
      // Someone else with a bit of everything.
      final theirs = await w
          .as('other')
          .saveAddress(
            place(
              recipient: 'Other',
              line1: '9 Hill Road',
              phone: '9000000002',
            ).copyWith(at: const GeoPoint(12.975, 77.642)),
          );
      final delivered = await w.as('other').placeOrder(w.draft({'para': 1}, address: theirs.id));
      await w.advance(delivered.id, OrderStatus.delivered);
      await w.as('other').reviewProduct('para', stars: 2, text: 'Too big to swallow');
      expect((w.product('para').rating, w.product('para').ratingCount), (3.5, 2));
      await w.as('other').placeOrder(w.draft({'para': 1}, address: theirs.id));
      await w.as('other').openTicket(subject: 'Hours', text: 'When do you open?');
      await w.as('help').creditWallet('other', Money.of(5), 'Goodwill');
      // All but what she thought of a product: her review, and the stars it had with hers.
      Json seenByOther() {
        final phone = Db()..apply(w.engine.snapshot((id: 'other', role: Role.customer)));
        phone.all(Col.reviews).where((r) => r.userId != 'other').toList().forEach((r) {
          phone.remove(Col.reviews, r.id);
        });
        for (final p in phone.all(Col.products).toList()) {
          phone.put(Col.products, p.copyWith(rating: 0, ratingCount: 0));
        }
        return phone.toJson();
      }

      final before = seenByOther();

      await leave(me, 'plum tree');

      // Pharmacies have to keep who prescription medicines were for. Without that column,
      // nothing of her is left.
      final rest = Db.fromJson(w.db.toJson());
      for (final o in rest.all(Col.orders).toList()) {
        rest.put(Col.orders, o.copyWith(patientName: '', doctorName: ''));
      }
      expect(
        found(rest.toJson(), [
          'Asha R',
          'Rao',
          'Kulkarni',
          'asha.rao',
          '5550112345',
          'Palm Grove',
          '12.9812',
          '77.6489',
          'Baby',
          'pic_asha',
          'Iron syrup',
          'blue gate',
        ]),
        isEmpty,
      );
      expect('Asha'.allMatches(jsonEncode(rest.toJson())), hasLength(1), reason: 'Asha Sharma');
      expect(w.db.get(Col.threads, unrelated.id).last!.text, contains('Not Asha Sharma'));
      for (final col in [
        Col.addresses,
        Col.prescriptions,
        Col.reminders,
        Col.doses,
        Col.refills,
        Col.notices,
        Col.threads,
      ]) {
        final mine = w.db.all<Entity>(col).where((e) => jsonEncode(e.toJson()).contains(me));
        expect(mine, isEmpty, reason: col.name);
      }

      // The bill still adds up.
      final kept = w.order(order.id);
      expect(kept.customer.name, 'Former customer');
      expect(kept.number, bill.number);
      expect(
        jsonEncode(kept.lines),
        jsonEncode(bill.lines),
        reason: 'batches are kept for recalls',
      );
      expect(jsonEncode(kept.bill), jsonEncode(bill.bill));
      expect(
        (kept.status, kept.payMethod, kept.payStatus),
        (OrderStatus.delivered, PayMethod.cash, PayStatus.paid),
      );
      expect(
        [for (final e in kept.events) (e.status, e.at)],
        [for (final e in bill.events) (e.status, e.at)],
      );
      expect(kept.rating, isNull, reason: 'the stars she gave are hers and no part of the bill');
      expect(kept.rider!.id, 'ride1');
      expect(w.order(failed.id).doctorName, isEmpty, reason: 'nothing was handed over');
      final register = rxRegister(w.db.all(Col.orders), from: w.time, to: w.time);
      expect(
        {for (final s in register) (s.line.productId, s.patient, s.doctor, s.checkedBy)},
        {
          ('amox', 'Baby Rao', 'Dr. Mehta', 'Person shop1'),
          ('amox', 'Asha', 'Dr. Iyer, for Asha Rao (Former customer)', 'Person shop1'),
        },
        reason: 'the pharmacy has to be able to show whose prescription it was',
      );
      for (final row in rxRegisterTable(register).skip(1)) {
        expect((row[3], row[4]), ('', ''), reason: 'no phone number or address');
      }

      // What she wrote for everybody to read is gone, and the stars are worked out again.
      expect(
        [for (final r in w.db.all(Col.reviews)) (r.userId, r.stars, r.text)],
        [('other', 2, 'Too big to swallow')],
      );
      expect((w.product('para').rating, w.product('para').ratingCount), (2, 1));

      // The books are closed and still show why.
      expect(w.wallet(me), Money.zero);
      expect(w.points(me), 0);
      expect(w.db.all(Col.ledger).last.title, 'Account closed');
      expect(w.wallet(inviter.id), Money.of(50));
      expect(w.wallet('other'), Money.of(5));
      expect(
        [
          for (final e in w.db.all(Col.ledger))
            if (e.userId == inviter.id) e.title,
        ],
        ['Former customer joined'],
      );
      expect(
        [
          for (final n in w.db.all(Col.notices))
            if (n.userId == inviter.id) n.title,
        ],
        ['₹50 for inviting Former customer'],
      );

      // The trail says what the staff did, and nothing about whom.
      final trail = [for (final a in w.db.all(Col.audit)) '${a.action}: ${a.details}'];
      expect(trail, [
        'Credited a wallet: ₹20 to Former customer: Former customer waited too long',
        'Refunded an order: ₹10 on ${order.number}. Former customer got a torn strip',
        'Reset a password: Former customer',
        'Blocked an account: Former customer, customer',
        'Unblocked an account: Former customer, customer',
        'Credited a wallet: ₹5 to Former customer: Goodwill',
        'Credited a wallet: ₹5 to Person other: Goodwill',
        'Deleted their account: ',
      ]);
      expect(
        w.db.get(Col.threads, riders.id).last!.text,
        'Former customer did not pick up on Former customer or Former customer. '
        'Ask Former customer.',
      );

      // Nobody else lost anything, and she can start afresh.
      expect(seenByOther(), before);
      expect(Db.fromJson(w.db.toJson()).toJson(), w.db.toJson());
      final again = join(w, email: 'asha.rao@example.com');
      final seen = Db()..apply(w.engine.snapshot((id: again.id, role: Role.customer)));
      expect(seen.all(Col.orders), isEmpty);
      expect(balanceOf(seen, again.id, LedgerKind.wallet), 0);
    });

    test('takes the last review of a product with it, and its stars', () async {
      await w.orderAt(OrderStatus.delivered);
      await w.as('cust').reviewProduct('para', stars: 5, text: 'Works');
      final review = w.db.all(Col.reviews).single;
      final heard = w.engine.changes.first;
      await leave('cust');
      expect(w.db.all(Col.reviews), isEmpty);
      expect((w.product('para').rating, w.product('para').ratingCount), (0, 0));
      final change = w.engine.delta((id: 'other', role: Role.customer), await heard);
      expect(change.removes[Col.reviews], [review.id], reason: 'nobody reads it any more');
      expect(change.puts[Col.products]!.single['ratingCount'], 0);
    });

    test('takes their own reports along, and their name out of those about them', () async {
      final me = join(w).id;
      final home = await w.as(me).saveAddress(place());
      for (final (user, address) in [(me, home.id), ('cust', 'home')]) {
        await w.orderAt(
          OrderStatus.delivered,
          of: w.draft({'para': 1}, address: address),
          by: user,
        );
        await w.as(user).reviewProduct('para', stars: 1, text: 'Only fools buy this');
      }
      final [hers, his] = [...w.db.all(Col.reviews)];
      await w.as(me).report(his.id, reason: ReportReason.rude);
      await w.as('other').report(his.id, reason: ReportReason.rude);
      await w
          .as('other')
          .report(hers.id, reason: ReportReason.other, text: 'Asha Rao from 55501 12345 again');
      await leave(me, 'mango tree');

      expect(w.db.all(Col.reviews).single.reportedBy, ['other']);
      final reports = [...w.db.all(Col.threads).where((t) => t.isReport)];
      expect(
        [for (final t in reports) (t.customerId, t.reportedId, t.last!.text)],
        [
          ('other', his.id, 'Rude or hurtful'),
          ('other', hers.id, 'Former customer from Former customer again'),
        ],
      );
    });

    test("cannot be used to spoil other people's records", () async {
      await w.as('shop1').adjustStock('para', 'B1', 12, 'Counted the shelf');
      await w.as('help').creditWallet('other', Money.of(20), 'Late order');
      final ticket = await w
          .as('other')
          .openTicket(subject: 'The bill', text: 'Is the total right?');
      await w.as('boss').saveSettings(w.db.shop.copyWith(email: 'care@example.com'));
      await w
          .as('help')
          .sendMessage(ticket.id, text: 'Call 90000 00000 or write to care@example.com');
      await w.as('other').sendMessage(ticket.id, text: 'para, to be sure');
      final before = jsonEncode([
        for (final col in [Col.audit, Col.threads, Col.ledger, Col.notices])
          for (final e in w.db.all<Entity>(col)) e.toJson(),
      ]);

      // Names that are also words, and the owner, who signed up with the shop's own details.
      final names = ['para', 'the', 'to', 'is', 'Late order', 'Counted', 'Person other to'];
      for (final (i, name) in names.indexed) {
        final me = i == 0
            ? join(w, name: 'Someone', phone: '9000000000', email: 'care@example.com')
            : join(w, name: 'Someone', phone: '55501000${10 + i}');
        await w.as(me.id).updateProfile(name: name);
        await leave(me.id, 'mango tree');
      }
      final after = jsonEncode([
        for (final col in [Col.audit, Col.threads, Col.ledger, Col.notices])
          for (final e in w.db.all<Entity>(col))
            if (e is! AuditEntry || e.actorRole != Role.customer) e.toJson(),
      ]);
      expect(after, before);
      expect(w.db.shop.phone, '9000000000');
    });

    test('hides whom their orders went to, on records about those orders only', () async {
      // Typed in a hurry, as most people do.
      final me = join(w, name: 'asha rao', phone: '05550112345').id;
      await w.as(me).savePatient(const Patient(id: '', name: 'Meenakshi', relation: 'Mother'));
      final work = await w
          .as(me)
          .saveAddress(place(label: 'Work', recipient: 'Kiran Das', phone: '98111 22333'));
      final o = await w.as(me).placeOrder(w.draft({'para': 1}, address: work.id));
      await w.advance(o.id, OrderStatus.delivered);
      final about = await w
          .as('ride1')
          .openTicket(
            orderId: o.id,
            subject: 'Kiran was out',
            text: 'Nobody answered on +91 98111 22333. Asha came down and paid for Meenakshi.',
          );
      final unrelated = await w
          .as('ride2')
          .openTicket(subject: 'My number', text: 'It is 98111 22333 now. Kiran Das set it up.');
      await leave(me, 'mango tree');
      final left = w.db.get(Col.threads, about.id);
      expect(left.subject, 'Former customer was out');
      expect(
        left.last!.text,
        'Nobody answered on Former customer. Former customer came down and paid for '
        'Former customer.',
      );
      expect(found([...w.db.all(Col.notices)], ['Kiran', 'Asha']), isEmpty);
      expect(
        w.db.get(Col.threads, unrelated.id).last!.text,
        'It is 98111 22333 now. Kiran Das set it up.',
        reason: 'that number may be the one of somebody else with an account',
      );
    });

    test('takes their number and email out of whatever others wrote', () async {
      final me = join(w, email: 'asha@example.com').id;
      final theirs = await w
          .as('other')
          .saveAddress(place(recipient: 'Other', phone: '9000000002', line1: '9 Hill Road'));
      Future<Order> order() => w
          .as('other')
          .placeOrder(
            OrderDraft(
              items: const [CartItem(productId: 'para', qty: 1)],
              addressId: theirs.id,
              slot: w.express,
              payMethod: PayMethod.cash,
              note: 'Not in? Ring my neighbour: 0091 55501-12345',
            ),
          );
      final done = await order();
      await w.as('shop1').setShopNote(done.id, 'Or write to Asha@Example.com');
      await w.advance(done.id, OrderStatus.delivered);
      await w.as('other').rateOrder(done.id, shopStars: 5, riderStars: 5, comment: '5550112345');
      await w.as('other').reviewProduct('para', stars: 5, text: 'Ask on (55501) 12345.');
      await w.as('help').creditWallet('other', Money.of(5), '915550112345 asked for it');
      await w.as('help').creditWallet('other', Money.of(5), 'Ref 1555011234599 is not a phone');
      final onTheWay = await order();
      await w.as('shop1').acceptOrder(onTheWay.id);
      final still = w.order(onTheWay.id).toJson();

      await leave(me, 'mango tree');
      final kept = w.order(done.id);
      expect(kept.customerNote, 'Not in? Ring my neighbour: Former customer');
      expect(kept.shopNote, 'Or write to Former customer');
      expect(kept.rating!.comment, 'Former customer');
      expect(w.db.all(Col.reviews).single.text, 'Ask on Former customer.');
      expect(w.db.all(Col.reviews).single.userName, 'Person other', reason: 'it is still theirs');
      expect(
        [for (final e in w.db.all(Col.ledger).where((e) => e.kind == LedgerKind.wallet)) e.title],
        ['Former customer asked for it', 'Ref 1555011234599 is not a phone'],
      );
      expect(
        w.order(onTheWay.id).toJson(),
        still,
        reason: 'the rider needs that number until the delivery is over',
      );
    });

    test('finds their number however it was written, and no other number', () async {
      final me = join(w).id;
      final short = join(w, phone: '2090 9090').id;
      const written = {
        '55501 12345': 'Former customer',
        '(55501) 12345': 'Former customer',
        '(55501 12345)': '(Former customer)',
        '+91 (55501) 12345': 'Former customer',
        '(+91) 55501.12345': 'Former customer',
        '+915550112345': 'Former customer',
        '05550112345': 'Former customer',
        'P-1001 55501 12345': 'P-1001 Former customer',
        '55501123456': '55501123456',
        '1555011234599': '1555011234599',
        '2090-9090': '2090-9090',
      };
      final t = await w
          .as('ride1')
          .openTicket(subject: 'Which is it?', text: written.keys.join(', '));
      await leave(me, 'mango tree');
      String left() => w.db.get(Col.threads, t.id).last!.text;
      expect(left().split(', '), written.values);
      final note = await w.as('ride2').openTicket(subject: 'And this?', text: 'Call 2090 9090');
      await leave(short, 'mango tree');
      expect(left(), endsWith('1555011234599, Former customer'));
      expect(w.db.get(Col.threads, note.id).last!.text, 'Call Former customer');
    });

    test('leaves the orders of other people as they were', () async {
      final me = join(w).id;
      final counter = await w
          .as('shop1')
          .counterSale(
            items: const [CartItem(productId: 'para', qty: 1)],
            method: PayMethod.cash,
            customerName: 'Asha',
          );
      // Her mother gives the same number for her own deliveries.
      final home = await w.as('other').saveAddress(place(recipient: 'Lata Rao'));
      final o = await w.as('other').placeOrder(w.draft({'para': 1}, address: home.id));
      await w.advance(o.id, OrderStatus.delivered);
      String kept() => jsonEncode([
        w.order(counter.id),
        w.order(o.id),
        [
          for (final a in w.db.all(Col.addresses))
            if (a.userId == 'other') a,
        ],
      ]);
      final before = kept();
      final changes = <Touched>[];
      w.engine.changes.listen(changes.add);
      await leave(me, 'mango tree');
      expect(kept(), before);
      expect(changes.single.keys.toSet(), {Col.users, Col.audit}, reason: 'no news for others');
    });

    test('only touches the trail of their own bills', () async {
      final me = join(w).id;
      final home = await w.as(me).saveAddress(place());
      final o = await w.as(me).placeOrder(w.draft({'para': 1}, address: home.id));
      w.db.counters['order'] = 10009;
      final longer = await w.as('cust').placeOrder(w.draft({'para': 1}));
      expect(longer.number, startsWith(o.number), reason: 'P-1001 is not P-10010');
      for (final (id, reason) in [(o.id, 'Asha agreed'), (longer.id, 'Asha Shah agreed')]) {
        await w.advance(id, OrderStatus.delivered);
        await w.as('help').refundOrder(id, Money.of(1), reason);
      }
      await w.as('help').refundOrder(longer.id, Money.of(1), 'Asha from the shop agreed');
      await leave(me, 'mango tree');
      expect(
        [
          for (final a in w.db.all(Col.audit))
            if (a.action == 'Refunded an order') a.details,
        ],
        [
          '₹1 on P-1001. Former customer agreed',
          '₹1 on P-10010. Asha Shah agreed',
          '₹1 on P-10010. Asha from the shop agreed',
        ],
      );
    });

    test('takes a rider out of what customers see', () async {
      final ravi = join(
        w,
        name: 'Ravi Kumar',
        phone: '55501 54321',
        role: Role.rider,
        plate: 'KA01AB1234',
        licence: 'KA-LIC-42',
      ).id;
      await w.as('boss').setUserStatus(ravi, UserStatus.active);
      await w.as(ravi).setOnline(true);
      final o = await w.as('cust').placeOrder(w.draft({'para': 1}, pay: PayMethod.upi));
      final chat = await w.as('cust').orderChat(o.id);
      await w.as('shop1').acceptOrder(o.id);
      await w.as('shop1').setLinePacked(o.id, 'para', true);
      await w.as('shop1').packOrder(o.id);
      await w.as(ravi).takeJob(o.id);
      await w.as(ravi).sendMessage(chat.id, text: 'Ravi here, call 5550154321');
      await w.as('cust').sendMessage(chat.id, text: 'Thanks Ravi. Is Ravi Sharma off today?');
      await w.as(ravi).pickUp(o.id, w.order(o.id).pickupCode!);
      await w.as(ravi).arrive(o.id);
      await w.as(ravi).deliver(o.id, w.order(o.id).deliveryCode!);
      await w.as('cust').rateOrder(o.id, shopStars: 5, riderStars: 5, comment: 'Ravi was kind');
      // He turns down another one.
      final second = await w.as('cust').placeOrder(w.draft({'para': 1}));
      await w.as('shop1').acceptOrder(second.id);
      await w.as(ravi).takeJob(second.id);
      await w.as(ravi).passJob(second.id);
      await w.as('shop1').payRider(ravi, w.order(o.id).riderPay);

      await leave(ravi, 'mango tree');

      final seen = [
        for (final (id, role) in [
          ('cust', Role.customer),
          ('shop1', Role.shopkeeper),
          ('help', Role.support),
          ('ride1', Role.rider),
        ])
          w.engine.snapshot((id: id, role: role)).toJson(),
      ];
      expect(
        'Ravi'.allMatches(jsonEncode(seen)),
        hasLength('Ravi Sharma'.allMatches(jsonEncode(seen)).length),
      );
      expect(found(w.db.toJson(), ['5550154321', 'KA01AB1234', 'KA-LIC-42']), isEmpty);
      expect(
        w.db.get(Col.threads, chat.id).last!.text,
        'Thanks Former team member. Is Ravi Sharma off today?',
      );
      expect(w.order(o.id).rider!.name, 'Former team member');
      expect(w.order(o.id).rating!.comment, 'Former team member was kind');

      // The shop can still tell who it paid.
      final named = [
        for (final a in w.db.all(Col.audit))
          if ('$a ${a.details}'.contains('Ravi')) a.action,
      ];
      expect(named, ['Approved an account', 'Paid a rider']);
      expect(w.db.all(Col.audit).last.actorName, 'Ravi Kumar');
    });

    test('keeps who dispensed and who took the cash when a shopkeeper leaves', () async {
      await w.as('shop1').updateProfile(name: 'Neha Shah', email: 'neha@example.com');
      final rx = await w.as('cust').addPrescription(patientName: 'Cust', photos: ['pic_1']);
      await w.as('shop1').reviewPrescription(rx.id, approve: true);
      final o = await w.orderAt(OrderStatus.delivered);
      await w.as('shop1').settleCash('ride1', o.bill.total);
      final chat = await w.as('cust').orderChat(o.id);
      await w.as('shop1').sendMessage(chat.id, text: 'Neha Shah from the shop');

      await leave('shop1');

      expect(w.db.get(Col.prescriptions, rx.id).reviewedBy, 'Neha Shah');
      expect(w.db.all(Col.ledger).last.title, 'Handed to Neha');
      expect(w.db.all(Col.audit).last.actorName, 'Neha Shah');
      final message = w.db.get(Col.threads, chat.id).messages.single;
      expect(message.senderName, 'Former team member');
      expect(message.text, 'Former team member from the shop');
      expect(
        [
          for (final n in w.db.all(Col.notices))
            if (n.kind == NoticeKind.chat) n.title,
        ],
        ['Former team member'],
      );
      expect(found(w.db.toJson(), ['neha@example.com', '9000000003']), isEmpty);
    });

    test('hands the tickets of a support agent back to the team', () async {
      await w.as('help').updateProfile(name: 'Meera Das');
      final ticket = await w.as('cust').openTicket(subject: 'Late', text: 'Where is it?');
      await w.as('help').sendMessage(ticket.id, text: 'Looking into it');
      expect(w.db.get(Col.threads, ticket.id).agentName, 'Meera Das');
      await leave('help');
      final thread = w.db.get(Col.threads, ticket.id);
      expect((thread.agentId, thread.agentName), (null, null));
      expect(
        jsonEncode(w.engine.snapshot((id: 'cust', role: Role.customer))),
        isNot(contains('Meera')),
      );
      await w.as('cust').sendMessage(ticket.id, text: 'Anyone?');
      expect(w.db.all(Col.notices).last.userId, 'boss', reason: 'nobody else is left to answer');
    });
  });

  test('an avatar has one colour on every phone', () async {
    // Written out, because everybody would change colour if these did.
    expect(
      [
        for (final id in ['usr_ananya', 'usr_ravi', 'usr_santhosh', 'cust', '']) tintOf(id),
      ],
      [3, 0, 7, 2, 0],
    );
    final w = World();
    final people = [for (var i = 0; i < 400; i++) join(w, phone: '${5550100000 + i}')];
    expect([for (final p in people) p.tint], [for (final p in people) tintOf(p.id)]);
    for (var colour = 0; colour < 8; colour++) {
      final share = people.where((p) => p.tint == colour).length;
      expect(share, inInclusiveRange(25, 75), reason: 'about 50 of 400 each');
    }
    // Records from before the colour came from the id still open.
    for (final old in <Object?>[5, 'blue', null]) {
      final read = AppUser.fromJson({...people.first.toJson(), 'tint': old});
      expect(read.toJson(), people.first.toJson());
    }
  });

  test('forms and sessions survive the trip to a server', () {
    const form = SignUp(
      name: 'Ravi',
      phone: '5550112345',
      password: 'mango tree',
      email: 'r@example.com',
      role: Role.rider,
      vehicle: VehicleType.bicycle,
      plate: 'KA01',
      licenceNo: 'L1',
      referralCode: 'ASHA123',
      acceptsTerms: false,
    );
    expect(SignUp.fromJson(asJson(jsonDecode(jsonEncode(form)))).toJson(), form.toJson());
    final least = SignUp.fromJson({'name': 'A B', 'phone': '1', 'password': 'p'});
    expect(
      (least.role, least.vehicle, least.referralCode, least.acceptsTerms),
      (Role.customer, VehicleType.scooter, '', true),
    );
    expect(() => SignUp.fromJson({'name': 'A'}), throwsFormatException);
    expect(
      () => SignUp.fromJson({'name': 'A', 'phone': '1', 'password': 'p', 'role': 'owner'}),
      throwsFormatException,
    );

    const session = Session(userId: 'u1', role: Role.support, token: 't');
    expect(Session.fromJson(asJson(jsonDecode(jsonEncode(session)))).toJson(), session.toJson());
    expect(() => Session.fromJson({'userId': 'u1'}), throwsFormatException);
  });
}
