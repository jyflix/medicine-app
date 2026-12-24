import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/backend/backend.dart';
import 'package:pillion/core/backend/local_backend.dart';
import 'package:pillion/core/kit.dart';
import 'package:pillion/core/state/cart.dart';
import 'package:pillion/core/state/reads.dart';
import 'package:pillion/features/account/widgets/balance_capsule.dart';
import 'package:pillion/features/account/widgets/living_list.dart';
import 'package:pillion/features/account/widgets/order_sheet.dart';
import 'package:pillion/features/account/widgets/purse.dart';
import 'package:pillion_core/pillion_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../kit/services_test.dart' show FakePicker, develop, phoneJpeg;
import '../support/app_harness.dart';

const _ananya = 'usr_ananya';

/// A round button, by what it says to a screen reader.
Finder iconFor(String label) =>
    find.byWidgetPredicate((w) => w is RoundButton && w.label == label, description: label);

/// What a server would look like to the screens: the same pharmacy, only not a demo.
final class _Server implements Backend {
  _Server(this._inner);

  final LocalBackend _inner;

  @override
  bool get isDemo => false;
  @override
  Db get db => _inner.db;
  @override
  Stream<Set<Col<Entity>>> get changes => _inner.changes;
  @override
  ValueListenable<Session?> get session => _inner.session;
  @override
  ValueListenable<Link> get link => _inner.link;
  @override
  Future<void> open() => _inner.open();
  @override
  Future<Session> signIn(String login, String password) => _inner.signIn(login, password);
  @override
  Future<Session> signUp(SignUp form) => _inner.signUp(form);
  @override
  Future<void> signOut() => _inner.signOut();
  @override
  Future<String> putPhoto(Uint8List bytes) => _inner.putPhoto(bytes);
  @override
  Future<Uint8List?> photo(String id) => _inner.photo(id);
  @override
  void setActive(bool active) => _inner.setActive(active);
  @override
  Future<void> dispose() => _inner.dispose();
  @override
  Future<Object?> call(String method, [Json args = const {}]) => _inner.call(method, args);
}

extension on TestApp {
  /// Goes over from the demo to a pharmacy's own server.
  Future<void> connect() async {
    final engine = backend.engine;
    final inner = LocalBackend.inMemory(
      engine.db,
      engine.vault,
      clock: container.read(clockProvider),
    );
    await inner.signIn(demoLogins[Role.customer]!, demoPassword);
    container.read(backendProvider.notifier).use(_Server(inner)).ignore();
    await settle();
  }

  /// Brings something into the middle of the screen and taps it.
  Future<void> press(Finder what) async {
    for (var i = 0; i < 30 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(AppPage).last, const Offset(0, -260));
      await settle(300);
    }
    final target = what.first;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      Scrollable.ensureVisible(tester.element(target), alignment: 0.5).ignore();
      await settle(200);
    }
    await tester.tap(target);
    await settle();
  }

  Future<void> pressText(String words) => press(find.text(words));

  Future<void> pressIcon(String label) => press(iconFor(label));

  Future<void> type(String field, String words) async {
    final target = find.widgetWithText(AppField, field);
    Scrollable.ensureVisible(tester.element(target.first), alignment: 0.5).ignore();
    await settle(200);
    await tester.enterText(
      find.descendant(of: target.first, matching: find.byType(EditableText)),
      words,
    );
    await settle(300);
  }

  Address address(String id) => all.get(Col.addresses, id);
  Iterable<Address> get addresses => all.all(Col.addresses).where((a) => a.userId == _ananya);
  int balance(LedgerKind kind) => balanceOf(all, _ananya, kind);
}

void main() {
  Future<TestApp> customer(
    WidgetTester tester, [
    String path = Paths.customerAccount,
    void Function(Db db)? prepare,
  ]) => startApp(tester, role: Role.customer, path: path, prepare: prepare);

  group('every page', () {
    const pages = [
      Paths.customerAccount,
      Paths.customerWallet,
      '${Paths.customerWallet}?show=points',
      Paths.addresses,
      Paths.newAddress,
      '/c/address/adr_home',
      '/c/address/gone',
      Paths.family,
      Paths.invite,
      Paths.help,
      Paths.notices,
    ];

    /// Names and amounts as long as they get in life.
    void stretch(Db db) {
      const long = 'Venkatanarasimharajuvaripeta Subrahmanyam';
      final me = db.get(Col.users, _ananya);
      db
        ..put(
          Col.users,
          me.copyWith(
            name: long,
            patients: [for (final p in me.patients) p.copyWith(name: '$long ${p.name}')],
          ),
        )
        ..put(
          Col.addresses,
          db.get(Col.addresses, 'adr_work').copyWith(label: 'The office behind the station'),
        );
      // ₹1,28,450.50 in all, in the largest amounts the pharmacy can give at once.
      for (var i = 0; i < 26; i++) {
        db.put(
          Col.ledger,
          LedgerEntry(
            id: 'led_much_$i',
            userId: _ananya,
            kind: LedgerKind.wallet,
            amount: 494040,
            title: 'Refund for a very large order of equipment',
            at: DateTime(2026, 6, 18, 9, i),
          ),
        );
      }
    }

    for (final (name, size, text, dark) in const [
      ('a small phone with large text', Size(320, 640), 2.0, true),
      ('a phone', Size(390, 844), 1.0, false),
      ('a tablet', Size(834, 1112), 1.3, false),
    ]) {
      testWidgets('fits $name from top to bottom', (tester) async {
        final app = await startApp(
          tester,
          role: Role.customer,
          size: size,
          text: text,
          dark: dark,
          prepare: stretch,
        );
        for (final path in pages) {
          await app.go(Paths.customerHome);
          await app.go(path);
          final page = find.byType(AppPage).last;
          for (var i = 0; i < 12; i++) {
            expect(tester.takeException(), isNull, reason: '$path, $i screens down');
            await tester.dragFrom(
              tester.getBottomLeft(page) + const Offset(8, -140),
              Offset(0, -size.height * 0.5),
            );
            await app.settle(200);
          }
        }
      });
    }

    testWidgets('can be used by touch and by ear', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await startApp(tester, role: Role.customer, lessMotion: true);
      for (final path in pages) {
        await app.go(Paths.customerHome);
        await app.go(path);
        // Further down, rows that are half under the title bar would count as too low.
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: path);
        for (var i = 0; i < 4; i++) {
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: path);
          await tester.dragFrom(const Offset(8, 600), const Offset(0, -420));
          await app.settle(200);
        }
      }
      semantics.dispose();
    });
  });

  group('account', () {
    testWidgets('every row leads where it says', (tester) async {
      final app = await customer(tester);
      const rows = {
        'Ananya Rao': Paths.profile,
        'Addresses': Paths.addresses,
        'Family': Paths.family,
        'Saved items': Paths.favourites,
        'Offers': Paths.offers,
        'Invite friends': Paths.invite,
        'Notifications': Paths.notices,
        'Settings': Paths.settings,
        'Help': Paths.help,
      };
      for (final MapEntry(key: row, value: path) in rows.entries) {
        await app.pressText(row);
        expect(app.path, path, reason: row);
        app.router.pop();
        await app.settle();
      }
    });

    testWidgets('each half of the capsule opens its side of the wallet', (tester) async {
      final app = await customer(tester);
      expect(find.byType(BalanceCapsule), findsOne);
      await app.press(find.text('Points'));
      expect(find.text('Your points'), findsOne);
      app.router.pop();
      await app.settle();
      await app.press(find.text('Wallet'));
      expect(find.text('In your wallet'), findsOne);
    });

    testWidgets('help goes straight to the one order that is open', (tester) async {
      final app = await customer(tester);
      await app.pressText('Help with P-1439');
      expect(app.path, startsWith('/chat/'));
      final thread = app.all.get(Col.threads, app.path.split('/').last);
      expect(thread.orderNumber, 'P-1439');
    });

    testWidgets('help asks which order when none is open', (tester) async {
      final app = await customer(tester, Paths.customerAccount, (db) {
        final open = db.all(Col.orders).where((o) => o.number == 'P-1439').single;
        db.put(Col.orders, open.copyWith(status: OrderStatus.delivered));
      });
      await app.pressText('Help with an order');
      expect(find.text('Help with which order?'), findsOne);
      await tester.tap(find.textContaining('P-1400'));
      await app.settle();
      expect(app.path, startsWith('/chat/'));
      expect(app.all.get(Col.threads, app.path.split('/').last).orderNumber, 'P-1400');
    });

    testWidgets('counts what is waiting', (tester) async {
      final app = await customer(tester);
      final ticket = app.all.all(Col.threads).firstWhere((t) => t.kind == ThreadKind.support);
      app
        ..as('usr_farah', 'sendMessage', {'id': ticket.id, 'text': 'Did the strip arrive?'})
        ..as(_ananya, 'readNotices');
      await tester.drag(find.byType(AppPage), const Offset(0, -500));
      await app.settle();
      expect(find.bySemanticsLabel('Help\n1 new'), findsOne);
    });

    testWidgets('signs out without a question in the demo', (tester) async {
      final app = await customer(tester);
      expect(find.text('See it as someone else', skipOffstage: false), findsWidgets);
      await app.pressText('Sign out');
      await app.settle(2500);
      expect(app.container.read(sessionProvider), isNull);
      expect(app.path, Paths.signIn);
    });

    testWidgets('on a real account it says that reminders will stop', (tester) async {
      final app = await customer(tester);
      await app.connect();
      await app.go(Paths.customerAccount);
      await tester.drag(find.byType(AppPage), const Offset(0, -900));
      await app.settle();
      expect(find.text('See it as someone else'), findsNothing);
      await app.pressText('Sign out');
      expect(find.textContaining('will not ring on this phone'), findsOne);
      await tester.tap(find.text('Stay'));
      await app.settle();
      expect(app.container.read(sessionProvider), isNotNull);
      await app.pressText('Sign out');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Sign out'));
      await app.settle(2500);
      expect(app.container.read(sessionProvider), isNull);
    });
  });

  group('wallet', () {
    testWidgets('demo money drops in and the figure follows', (tester) async {
      final app = await customer(tester, Paths.customerWallet);
      final before = app.balance(LedgerKind.wallet);
      Money shown() => tester.widget<RollingMoney>(find.byType(RollingMoney)).value;
      expect(shown(), Money(before));
      await tester.tap(find.widgetWithText(CapsuleButton, '₹500'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(app.balance(LedgerKind.wallet), before + 50000);
      expect(shown(), Money(before), reason: 'No coin has landed yet.');
      await app.settle(2000);
      expect(shown(), Money(before + 50000));
      expect(find.text('Today'), findsOne);
      expect(find.text('+₹500'), findsOne);
    });

    testWidgets('money that leaves while coins still fall is counted too', (tester) async {
      final app = await customer(tester, Paths.customerWallet);
      final before = app.balance(LedgerKind.wallet);
      Money shown() => tester.widget<RollingMoney>(find.byType(RollingMoney)).value;
      await tester.tap(find.widgetWithText(CapsuleButton, '₹1,000'));
      await app.settle(700);
      expect(shown(), Money(before + 100000), reason: 'The first coins are down.');
      // The same person pays for an order on another phone.
      final now = app.container.read(clockProvider)();
      app.as(
        _ananya,
        'placeOrder',
        OrderDraft(
          items: const [CartItem(productId: 'vitamin-c-500', qty: 2)],
          addressId: 'adr_home',
          slot: DeliverySlot(kind: SlotKind.express, start: now, end: now),
          payMethod: PayMethod.wallet,
        ).toJson(),
      );
      await app.settle(2000);
      expect(app.balance(LedgerKind.wallet), lessThan(before + 100000));
      expect(shown(), Money(app.balance(LedgerKind.wallet)));
    });

    testWidgets('without motion the figure is right at once', (tester) async {
      final app = await startApp(
        tester,
        role: Role.customer,
        path: Paths.customerWallet,
        lessMotion: true,
      );
      final before = app.balance(LedgerKind.wallet);
      await tester.tap(find.widgetWithText(CapsuleButton, '₹100'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.widget<RollingMoney>(find.byType(RollingMoney)).value, Money(before + 10000));
      await app.settle();
    });

    testWidgets('a real pharmacy never offers pretend money', (tester) async {
      final app = await customer(tester, Paths.customerWallet);
      expect(find.text('Add demo money'), findsOne);
      await app.connect();
      await app.go(Paths.customerWallet);
      expect(find.text('Add demo money'), findsNothing);
      expect(find.text('Refunds'), findsOne);
      await app.pressText('Friends you invite');
      expect(app.path, Paths.invite);
    });

    testWidgets('points show what they are worth and only their own history', (tester) async {
      final app = await customer(tester, Paths.customerWallet);
      await tester.tap(find.bySemanticsLabel('Points'));
      await app.settle();
      expect(find.text('Worth ₹56 when you pay'), findsOne);
      expect(find.text('2 points for every ₹100'), findsOne);
      expect(find.textContaining('Refund for'), findsNothing);
      await app.pressText('Earned on P-1419');
      expect(app.path, startsWith('/c/order/'));
    });

    testWidgets('starts empty and says so', (tester) async {
      await customer(tester, Paths.customerWallet, (db) {
        for (final e in db.all(Col.ledger).where((e) => e.userId == _ananya).toList()) {
          db.remove(Col.ledger, e.id);
        }
      });
      expect(tester.widget<Purse>(find.byType(Purse)).money, Money.zero);
      expect(find.text('Refunds and rewards land here'), findsOne);
      expect(find.text('Nothing has moved yet'), findsOne);
    });
  });

  group('addresses', () {
    testWidgets('show how far away they are, the chosen one first', (tester) async {
      await customer(tester, Paths.addresses, (db) {
        final work = db.get(Col.addresses, 'adr_work');
        db.put(Col.addresses, work.copyWith(at: const GeoPoint(13.2, 77.7)));
      });
      expect(find.text('Orders go here'), findsOne);
      expect(find.text('1.8 km away'), findsOne);
      expect(find.text('Outside our delivery area'), findsOne);
      expect(
        tester.getTopLeft(find.text('Home')).dy,
        lessThan(tester.getTopLeft(find.text('Amma')).dy),
      );
    });

    testWidgets('another one can be chosen', (tester) async {
      final app = await customer(tester, Paths.addresses);
      await app.pressIcon('More for Work');
      await app.pressText('Bring orders here');
      expect(app.address('adr_work').isDefault, isTrue);
      expect(app.address('adr_home').isDefault, isFalse);
      expect(
        tester.getTopLeft(find.text('Work')).dy,
        lessThan(tester.getTopLeft(find.text('Home')).dy),
      );
    });

    testWidgets('a deleted one comes back as it was, also from another page', (tester) async {
      final app = await customer(tester, Paths.addresses);
      app.container
          .read(cartProvider.notifier)
          .change((c) => c.copyWith(addressId: () => 'adr_home'));
      await app.pressIcon('More for Home');
      await app.pressText('Delete');
      expect(app.all.find(Col.addresses, 'adr_home'), isNull);
      expect(find.text('Home'), findsNothing);
      await app.go(Paths.customerAccount);
      await tester.tap(find.text('Undo'));
      await app.settle();
      final back = app.addresses.singleWhere((a) => a.label == 'Home');
      expect(back.isDefault, isTrue);
      expect(back.line1, startsWith('Flat 3B, Jasmine Court'));
      expect(app.container.read(cartProvider).addressId, back.id);
    });

    testWidgets('the first one is asked for', (tester) async {
      final app = await customer(tester, Paths.addresses, (db) {
        for (final a in db.all(Col.addresses).where((a) => a.userId == _ananya).toList()) {
          db.remove(Col.addresses, a.id);
        }
      });
      expect(find.text('Where shall we bring it?'), findsOne);
      await app.pressText('Add an address');
      expect(app.path, Paths.newAddress);
    });
  });

  group('one address', () {
    Future<void> dragMap(TestApp app, [Offset by = const Offset(-80, 100)]) async {
      await app.tester.drag(find.byType(PlacePicker), by);
      await app.settle();
    }

    testWidgets('needs a place and the words to find it', (tester) async {
      final app = await customer(tester, Paths.addresses);
      final before = app.addresses.length;
      await app.pressText('Add an address');
      await app.pressText('Save address');
      expect(find.text('Add a house or flat number and the building.'), findsOne);
      expect(find.textContaining('The pin is still at the pharmacy'), findsOne);
      await dragMap(app);
      expect(find.textContaining('The pin is still at the pharmacy'), findsNothing);
      expect(find.textContaining('from the pharmacy'), findsOne);
      await app.type('Name of this place', 'Gym');
      await app.type('Flat, floor and building', '12, Second floor');
      await app.type('PIN code', '56003');
      await app.pressText('Save address');
      expect(find.text('A PIN code has 6 digits.'), findsOne);
      expect(app.addresses, hasLength(before));
      await app.type('PIN code', '560038');
      await app.pressText('Save address');
      expect(app.path, Paths.addresses);
      final saved = app.addresses.singleWhere((a) => a.label == 'Gym');
      expect(saved.city, 'Bengaluru');
      expect(saved.recipient, 'Ananya Rao');
      expect(phoneKey(saved.phone), phoneKey(app.me.phone));
      expect(saved.at.kmTo(app.all.shop.at), greaterThan(0.1), reason: 'It is where the pin is.');
      expect(app.container.read(cartProvider).addressId, isNot(saved.id));
    });

    testWidgets('added on the way to paying, this order goes there', (tester) async {
      final app = await customer(tester, Paths.customerHome);
      await app.push(Paths.cart);
      await app.push(Paths.newAddress);
      await dragMap(app);
      await app.type('Name of this place', 'Hotel');
      await app.type('Flat, floor and building', 'Room 12');
      await app.type('PIN code', '560038');
      await app.pressText('Save address');
      expect(app.path, Paths.cart);
      final saved = app.addresses.singleWhere((a) => a.label == 'Hotel');
      expect(app.container.read(cartProvider).addressId, saved.id);
    });

    testWidgets('keeps what was there and what is changed', (tester) async {
      final app = await customer(tester, Paths.addresses);
      await app.pressText('Home');
      expect(app.path, Paths.address('adr_home'));
      final before = app.address('adr_home');
      await app.type('Landmark, if there is one', 'Blue gate');
      await app.pressText('Save address');
      expect(app.path, Paths.addresses);
      expect(app.address('adr_home'), isNot(same(before)));
      expect(app.address('adr_home').landmark, 'Blue gate');
      expect(app.address('adr_home').at, before.at);
      expect(app.address('adr_home').isDefault, isTrue);
    });

    testWidgets('asks before changes are lost', (tester) async {
      final app = await customer(tester, Paths.addresses);
      await app.pressText('Home');
      await app.type('Landmark, if there is one', 'Blue gate');
      await app.pressIcon('Back');
      expect(find.text('Leave without saving?'), findsOne);
      await tester.tap(find.text('Keep editing'));
      await app.settle();
      expect(app.path, Paths.address('adr_home'));
      await app.pressIcon('Back');
      await tester.tap(find.text('Leave'));
      await app.settle();
      expect(app.path, Paths.addresses);
      expect(app.address('adr_home').landmark, isNot('Blue gate'));
    });

    testWidgets('may be out of reach, and says so', (tester) async {
      final app = await customer(tester, Paths.addresses, (db) {
        final home = db.get(Col.addresses, 'adr_home');
        db.put(Col.addresses, home.copyWith(at: GeoPoint(db.shop.at.lat + 0.0715, db.shop.at.lng)));
      });
      await app.pressText('Home');
      expect(find.text('We deliver here'), findsOne);
      await dragMap(app, const Offset(0, 160));
      expect(find.textContaining('We deliver up to 8 km'), findsOne);
      await app.pressText('Save address');
      expect(app.all.shop.delivers(app.address('adr_home').at), isFalse);
    });

    testWidgets('explains a refusal and keeps what was typed', (tester) async {
      final app = await customer(tester, Paths.addresses, (db) {
        final home = db.get(Col.addresses, 'adr_home');
        for (var i = 0; i < 7; i++) {
          db.put(Col.addresses, home.copyWith(id: 'adr_$i', label: 'Place $i', isDefault: false));
        }
      });
      await app.pressText('Add an address');
      await dragMap(app);
      await app.type('Name of this place', 'Eleventh');
      await app.type('Flat, floor and building', 'Room 11');
      await app.type('PIN code', '560038');
      await app.pressText('Save address');
      expect(find.text('You can save up to 10 addresses.'), findsOne);
      expect(app.path, Paths.newAddress);
      expect(find.text('Room 11'), findsOne);
    });

    testWidgets('that is gone says so', (tester) async {
      final app = await customer(tester, Paths.addresses);
      await app.pressText('Work');
      app.as(_ananya, 'deleteAddress', {'id': 'adr_work'});
      await app.settle();
      expect(find.text('This address is gone'), findsOne);
      await app.pressText('See your addresses');
      expect(app.path, Paths.addresses);
    });
  });

  group('family', () {
    Patient person(TestApp app, String name) =>
        app.me.patients.singleWhere((p) => p.name.startsWith(name));

    testWidgets('someone new, with an allergy that was typed but not added', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressText('Add someone');
      await app.pressText('Add to family');
      expect(find.text('Please enter a name.'), findsOne);
      await app.type('Full name', 'Meera Rao');
      await app.pressText('Daughter');
      await app.type('Year of birth', '2031');
      await app.pressText('Add to family');
      expect(find.text('Check the year of birth.'), findsOne);
      await app.type('Year of birth', '2015');
      expect(find.text('Turns 11 this year'), findsOne);
      await app.pressText('O-');
      await app.pressText('Sulfa');
      await app.type('Another allergy', 'strawberries');
      await app.pressText('Add to family');
      final meera = person(app, 'Meera');
      expect(meera.relation, 'Daughter');
      expect(meera.birthYear, 2015);
      expect(meera.bloodGroup, 'O-');
      expect(meera.allergies, ['Sulfa', 'Strawberries']);
      await tester.scrollUntilVisible(find.text('Meera Rao'), 200);
      expect(find.text('Allergy: Strawberries'), findsOne);
    });

    testWidgets('allergies can be taken off again', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressIcon('Edit Lakshmi');
      await app.pressText('Penicillin');
      await app.pressText('Save');
      expect(person(app, 'Lakshmi').allergies, isEmpty);
      expect(person(app, 'Lakshmi').conditions, hasLength(2));
    });

    testWidgets('changes are not lost by a slip', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressIcon('Edit Vihaan');
      await app.pressText('Latex');
      await tester.tap(iconFor('Close'));
      await app.settle();
      expect(find.text('Leave without saving?'), findsOne);
      await tester.tap(find.text('Leave'));
      await app.settle();
      expect(find.text('Save'), findsNothing);
      expect(person(app, 'Vihaan').allergies, ['Peanuts']);
    });

    testWidgets('someone without reminders goes, and can come back', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressIcon('Edit Karthik');
      await app.pressText('Remove Karthik');
      expect(app.me.patients.map((p) => p.name), isNot(contains('Karthik Rao')));
      await tester.tap(find.text('Undo'));
      await app.settle();
      expect(person(app, 'Karthik').bloodGroup, 'O+');
    });

    testWidgets('someone with reminders only goes after a warning', (tester) async {
      final app = await customer(tester, Paths.family);
      final id = person(app, 'Lakshmi').id;
      Iterable<Reminder> theirs() => app.all.all(Col.reminders).where((r) => r.patientId == id);
      expect(theirs(), hasLength(2));
      await app.pressIcon('Edit Lakshmi');
      await app.pressText('Remove Lakshmi');
      expect(find.textContaining('2 medicine reminders for Lakshmi'), findsOne);
      await tester.tap(find.text('Keep Lakshmi'));
      await app.settle();
      expect(theirs(), hasLength(2));
      await app.pressText('Remove Lakshmi');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Remove'));
      await app.settle();
      expect(theirs(), isEmpty);
      expect(find.text('Lakshmi Rao'), findsNothing);
      expect(find.text('Undo'), findsNothing, reason: 'The reminders could not come back.');
    });

    testWidgets('a medical card shows and shares what a doctor needs', (tester) async {
      final shared = <ShareParams>[];
      final real = Share.sender;
      addTearDown(() => Share.sender = real);
      Share.sender = (what) async {
        shared.add(what);
        return const ShareResult('', ShareResultStatus.success);
      };
      final app = await customer(tester, Paths.family);
      await app.pressText('Lakshmi Rao');
      expect(find.text('Medical card'), findsOne);
      expect(find.text('Allergic to'), findsOne);
      expect(find.text('Penicillin'), findsOne);
      expect(find.text('68 years'), findsOne);
      expect(find.text('Metformin 500'), findsOne);
      await app.pressText('Share as text');
      expect(shared.single.text, contains('Allergies: Penicillin'));
      expect(shared.single.text, contains('Blood group: B+'));
      expect(shared.single.text, contains('- Metformin 500, '));
      app.as(_ananya, 'deletePatient', {'id': person(app, 'Lakshmi').id});
      await app.settle();
      expect(find.text('This card is gone'), findsOne);
    });

    testWidgets('the customer has a card too, with their own medicines', (tester) async {
      final app = await customer(tester, Paths.family);
      await app.pressText('Add yourself');
      expect(find.text('Ananya Rao'), findsOne);
      await app.pressText('Add to family');
      expect(person(app, 'Ananya').relation, 'Self');
      expect(find.text('Add yourself'), findsNothing);
      await app.pressText('Ananya Rao');
      expect(find.text('Levothyroxine 50'), findsOne);
      expect(find.text('None noted'), findsNWidgets(2));
    });

    testWidgets('has room for ten and says so', (tester) async {
      final app = await customer(tester, Paths.family, (db) {
        final me = db.get(Col.users, _ananya);
        db.put(
          Col.users,
          me.copyWith(
            patients: [
              for (var i = 0; i < 10; i++) Patient(id: 'p$i', name: 'No $i', relation: ''),
            ],
          ),
        );
      });
      await app.pressText('Add someone');
      await app.type('Full name', 'Eleventh');
      await app.pressText('Add to family');
      expect(find.text('You can add up to 10 people.'), findsOne);
      expect(app.me.patients, hasLength(10));
    });

    testWidgets('starts with a question', (tester) async {
      final app = await customer(tester, Paths.family, (db) {
        db.put(Col.users, db.get(Col.users, _ananya).copyWith(patients: const []));
      });
      expect(find.text('Who do you look after?'), findsOne);
      await app.press(find.widgetWithText(CapsuleButton, 'Add someone'));
      expect(find.text('Full name'), findsOne);
    });
  });

  group('invite', () {
    testWidgets('the code can be copied and shared', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final shared = <ShareParams>[];
      final real = Share.sender;
      addTearDown(() => Share.sender = real);
      Share.sender = (what) async {
        shared.add(what);
        return const ShareResult('', ShareResultStatus.success);
      };
      final app = await customer(tester, Paths.invite);
      await app.settle();
      await app.pressText('Copy');
      expect(copied, 'ANAN214');
      await app.pressText('Share your code');
      expect(shared.single.text, contains('ANAN214'));
      expect(shared.single.text, contains('₹50'));
      await tester.scrollUntilVisible(find.text('Rohan'), 200);
      expect(find.text('1 friend joined'), findsOne);
    });

    testWidgets('promises nothing when the pharmacy gives nothing', (tester) async {
      await customer(tester, Paths.invite, (db) {
        db.put(Col.settings, db.shop.copyWith(referralReward: Money.zero));
      });
      expect(find.text('Bring a friend along'), findsOne);
      expect(find.textContaining('₹0'), findsNothing);
    });
  });

  group('help', () {
    late List<String> opened;
    final real = Launch.opener;
    setUp(() {
      opened = [];
      Launch.opener = (uri, _) async {
        opened.add('$uri');
        return true;
      };
    });
    tearDown(() => Launch.opener = real);

    testWidgets('puts the emergency number first', (tester) async {
      final app = await customer(tester, Paths.help);
      final first = find.text('In an emergency, call 112');
      expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(find.text('Call')).dy));
      await tester.tap(first);
      await app.settle();
      expect(opened, ['tel:112']);
    });

    testWidgets('reaches a real pharmacy, and nobody in the demo', (tester) async {
      final app = await customer(tester, Paths.help);
      await app.pressText('Call');
      expect(opened, isEmpty);
      final shop = app.all.shop;
      // Nobody can have these: no number in India starts like this. The app does not know
      // that, as it only keeps 55500 for the demo.
      app.as(app.person(Role.admin).id, 'saveSettings', {
        ...shop.copyWith(phone: '55501 01234', whatsapp: '55501 05678').toJson(),
      });
      await app.settle();
      await app.pressText('Call');
      await app.pressText('WhatsApp');
      expect(opened.first, 'tel:5550101234');
      expect(opened.last, startsWith('https://wa.me/915550105678?text=Hello'));
    });

    testWidgets('says when the door is shut', (tester) async {
      await customer(tester, Paths.help, (db) {
        db.put(Col.settings, db.shop.copyWith(opensAt: 14 * 60, closesAt: 22 * 60));
      });
      expect(find.text('Closed, opens at 2 pm'), findsOne);
    });

    testWidgets('answers unfold and fold', (tester) async {
      final app = await customer(tester, Paths.help);
      const answer = 'Yes, until it is packed';
      expect(find.textContaining(answer), findsNothing);
      await app.pressText('Can I cancel an order?');
      expect(find.textContaining(answer), findsOne);
      await app.pressText('Can I cancel an order?');
      expect(find.textContaining(answer), findsNothing);
      await app.pressText('Who sees what I write down here?');
      expect(find.textContaining('the names of the patient and the doctor'), findsOne);
    });

    testWidgets('promises no delivery faster than the pharmacy does', (tester) async {
      final app = await customer(tester, Paths.help);
      await app.pressText('How long does delivery take?');
      final answer = tester.widget<Text>(find.textContaining('at the edge of our area')).data!;
      final promised = int.parse(RegExp(r'up to (\d+)').firstMatch(answer)![1]!);
      final shop = app.all.shop;
      for (final (north, east) in const [(1.0, 0.0), (0.0, 1.0), (0.7, 0.7), (-0.7, 0.7)]) {
        final edge = GeoPoint(
          shop.at.lat + north * shop.radiusKm / 111.4,
          shop.at.lng + east * shop.radiusKm / 108.6,
        );
        expect(shop.delivers(edge), isTrue);
        expect(etaMinutes(pathKm(streetPath(shop.at, edge))), lessThanOrEqualTo(promised));
      }
    });

    testWidgets('a question about an order becomes a conversation', (tester) async {
      final app = await customer(tester, Paths.help);
      await app.pressText('Write to us');
      await app.pressText('Send');
      expect(find.text('Write a few words, or add a photo.'), findsOne);
      await app.pressText('Delivery');
      await app.type('What happened?', 'The rider rang the wrong bell. Please try again.');
      await app.pressText('Send');
      expect(app.path, startsWith('/chat/'));
      final ticket = app.all.get(Col.threads, app.path.split('/').last);
      expect(ticket.topic, 'Delivery');
      expect(ticket.orderNumber, 'P-1439');
      expect(ticket.subject, 'The rider rang the wrong bell');
      expect(ticket.messages.single.text, contains('Please try again.'));
      app.router.pop();
      await app.settle();
      expect(find.text('The rider rang the wrong bell'), findsOne);
      expect(find.textContaining('We have it'), findsOne);
      app.as('usr_farah', 'updateTicket', {'id': ticket.id, 'assignToMe': true});
      await app.settle();
      expect(find.textContaining('Farah is on it'), findsOne);
      app.as('usr_farah', 'sendMessage', {'id': ticket.id, 'text': 'He is on his way back.'});
      await app.settle();
      expect(find.textContaining('Farah answered'), findsOne);
      expect(find.bySemanticsLabel(RegExp('wrong bell.*1 new', dotAll: true)), findsOne);
    });

    testWidgets('a photo says enough, about any of the orders', (tester) async {
      final real = Photos.picker;
      addTearDown(() => Photos.picker = real);
      Photos.picker = FakePicker((_) async => XFile.fromData(phoneJpeg));
      final app = await customer(tester, Paths.help);

      Future<void> addPhoto() async {
        await app.pressText('Add a photo');
        await tester.tap(find.text('Camera'));
        await develop(tester);
        await app.settle();
      }

      await app.pressText('Write to us');
      await addPhoto();
      expect(find.bySemanticsLabel('Your photo'), findsOne);
      await app.press(iconFor('Remove photo'));
      expect(find.text('Add a photo'), findsOne);
      await addPhoto();
      await app.press(iconFor('Not about this order'));
      await app.pressText('Which order?');
      await tester.tap(
        find.descendant(of: find.byType(OrderRow), matching: find.textContaining('P-1400')),
      );
      await app.settle();
      await app.pressText('Send');
      final ticket = app.all.get(Col.threads, app.path.split('/').last);
      expect(ticket.orderNumber, 'P-1400');
      expect(ticket.subject, 'Order, P-1400');
      expect(ticket.messages.single.text, isEmpty);
      expect(await app.backend.photo(ticket.messages.single.photo!), isNotNull);
    });

    testWidgets('an account question is about no order', (tester) async {
      final app = await customer(tester, Paths.help);
      await app.pressText('Write to us');
      await app.pressText('Account');
      expect(iconFor('Not about this order'), findsNothing);
      await app.type('What happened?', 'My number has changed');
      await app.pressText('Send');
      expect(app.all.get(Col.threads, app.path.split('/').last).orderId, isNull);
    });

    testWidgets('explains why it cannot take more questions', (tester) async {
      final app = await customer(tester, Paths.help);
      for (var i = 0; i < 10; i++) {
        app.as(_ananya, 'openTicket', {'subject': 'No $i', 'text': 'Hello', 'topic': 'Order'});
      }
      await app.settle();
      await app.pressText('Write to us');
      await app.type('What happened?', 'One more');
      await app.pressText('Send');
      expect(find.textContaining('You already have 10 open requests'), findsOne);
      expect(app.path, Paths.help);
      expect(find.text('One more'), findsOne);
    });
  });

  group('notices', () {
    int unread(TestApp app) =>
        app.all.all(Col.notices).where((n) => n.userId == app.me.id && !n.read).length;

    for (final role in Role.values) {
      testWidgets('lead every ${role.name} somewhere', (tester) async {
        final app = await startApp(tester, role: role, path: Paths.notices);
        final all = app.container.read(noticesProvider);
        expect(all, isNotEmpty);
        for (final n in all) {
          if (n.route.isEmpty) continue;
          await app.go(Paths.homeOf(role));
          await app.push(Paths.notices);
          await tester.scrollUntilVisible(
            find.byKey(ValueKey(n.id)),
            300,
            scrollable: find.byType(Scrollable).last,
          );
          await app.press(find.byKey(ValueKey(n.id)));
          expect(app.path, n.route, reason: n.title);
          expect(app.all.get(Col.notices, n.id).read, isTrue);
          // A page leads back to the list. A tab has nothing behind it.
          if (app.router.canPop()) {
            app.router.pop();
            await app.settle();
            expect(app.path, Paths.notices, reason: n.title);
          }
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('are all read at once', (tester) async {
      final app = await customer(tester, Paths.notices);
      expect(unread(app), greaterThan(3));
      expect(find.text('${unread(app)} unread'), findsOne);
      await app.pressText('Mark all read');
      expect(unread(app), 0);
      expect(find.text('All read'), findsOne);
      expect(find.text('Mark all read'), findsNothing);
    });

    testWidgets('are only cleared by somebody who is sure', (tester) async {
      final app = await customer(tester, Paths.notices);
      await app.pressText('Clear all');
      await tester.tap(find.text('Keep them'));
      await app.settle();
      expect(app.container.read(noticesProvider), isNotEmpty);
      await app.pressText('Clear all');
      await tester.tap(find.widgetWithText(CapsuleButton, 'Clear all').last);
      await app.settle();
      expect(app.container.read(noticesProvider), isEmpty);
      expect(find.text('Nothing new'), findsOne);
    });

    testWidgets('without a way anywhere are only marked as read', (tester) async {
      final app = await customer(tester, Paths.customerHome, (db) {
        db.put(
          Col.notices,
          Notice(
            id: 'ntc_far',
            userId: _ananya,
            kind: NoticeKind.system,
            title: 'For the shop',
            route: Paths.shopHome,
            at: DateTime(2026, 6, 18, 11, 19),
          ),
        );
      });
      await app.push(Paths.notices);
      await app.pressText('For the shop');
      expect(app.path, Paths.notices);
      expect(app.all.get(Col.notices, 'ntc_far').read, isTrue);
    });
  });

  group('a list that changes', () {
    for (final (what, corner, rises) in [
      ('lifts cards', Corner.large, true),
      ('leaves rows on one panel flat', null, false),
    ]) {
      testWidgets('$what on the way to another place', (tester) async {
        Widget list(List<String> items) => MaterialApp(
          theme: buildTheme(Role.customer, Brightness.light),
          home: Align(
            alignment: Alignment.topCenter,
            child: LivingList(
              items: items,
              idOf: (name) => name,
              corner: corner,
              builder: (_, name) => SizedBox(height: 60, child: Text(name)),
            ),
          ),
        );
        final all = find.byType(LivingList<String>);
        final flat = isNot(paints..rrect());
        await tester.pumpWidget(list(['Home', 'Work']));
        expect(all, flat);
        await tester.pumpWidget(list(['Work', 'Home']));
        await tester.pump();
        await tester.pump(Motion.slow ~/ 2);
        expect(all, rises ? (paints..rrect()) : flat);
        await tester.pumpAndSettle();
        expect(all, flat);
        expect(tester.getTopLeft(find.text('Work')).dy, 0);
      });
    }
  });
}
