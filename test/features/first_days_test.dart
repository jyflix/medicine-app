import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy/core/edition.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy/features/admin/widgets/first_days.dart';
import 'package:pharmacy/features/admin/widgets/joining.dart';
import 'package:pharmacy/features/common/tube_steps.dart';
import 'package:pharmacy/features/staff/pulse.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, ShareResult, ShareResultStatus;

import '../support/app_harness.dart';
import '../support/new_shop.dart';

const _door = GeoPoint(12.9352, 77.6245);

extension on TestApp {
  ShopSettings get shop => all.shop;

  void change(ShopSettings Function(ShopSettings s) to) =>
      as(me.id, 'saveSettings', to(shop).toJson());

  void hire(String name, Role role, String phone) => as(me.id, 'createStaff', {
    'name': name,
    'phone': phone,
    'role': role.name,
    'password': 'first-day-1',
  });

  void addMedicine() => as(me.id, 'saveProduct', firstMedicine(all.all(Col.categories).first.id));

  /// Everything but the shutter.
  void prepare() {
    change((s) => s.copyWith(at: _door, addressLine: '12 Church Street', licenceNo: 'KA-1'));
    addMedicine();
    hire('Ravi Kumar', Role.shopkeeper, '5550100901');
    hire('Faizan Khan', Role.rider, '5550100902');
  }

  List<TubeStep> get steps => [...tester.widgetList<TubeStep>(find.byType(TubeStep))];

  /// The title of the step that is open, and of those that are ticked off.
  String? get open => steps.where((s) => s.open).firstOrNull?.title;
  Iterable<String> get done => steps.where((s) => s.fill == 1).map((s) => s.title);

  Future<void> say(String words) async {
    final target = find.text(words).last;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      Scrollable.ensureVisible(tester.element(target), alignment: 0.5).ignore();
      await settle(300);
    }
    await tester.tap(target);
    await settle();
  }

  Future<void> type(String label, String words) async {
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(AppField, label).last,
        matching: find.byType(EditableText),
      ),
      words,
    );
    await settle(400);
  }

  Future<void> back() async {
    router.pop();
    await settle();
  }

  bool shows(String words) => find.textContaining(words).evaluate().isNotEmpty;
}

Future<TestApp> _firstDay(
  WidgetTester tester, {
  void Function(Db db) prepare = newShop,
  bool lessMotion = false,
}) => startApp(
  tester,
  role: Role.admin,
  path: Paths.adminHome,
  prepare: prepare,
  lessMotion: lessMotion,
);

void main() {
  testWidgets('an owner gets from nothing to an open shop', (tester) async {
    final shared = <ShareParams>[], before = Share.sender;
    Share.sender = (params) async {
      shared.add(params);
      return const ShareResult('', ShareResultStatus.success);
    };
    addTearDown(() => Share.sender = before);

    final app = await _firstDay(tester);
    expect(app.shows('7 small steps'), isTrue);
    expect(app.open, 'Put the shop on the map');

    // Where it is, taken from another map, and how that is written.
    await app.say('Put it on the map');
    await app.say('Not there? Take it from another map');
    await app.type('Coordinates', '12.9352, 77.6245');
    await app.say('The shop is here');
    await app.say('Save');
    expect(app.shows("Add the shop's address."), isTrue, reason: 'it cannot be left out');
    await app.type('Address', '12 Church Street, Bengaluru');
    await app.say('Save');
    expect(app.shop.at.kmTo(_door), lessThan(0.01));
    expect(app.shop.addressLine, '12 Church Street, Bengaluru');
    expect(app.shows('1 of 7 steps done'), isTrue);

    // The settings open where they are needed.
    expect(app.open, 'Say who you are');
    await app.say('Fill it in');
    expect(app.path, startsWith(Paths.adminSettings));
    await app.type('Drug licence', 'KA-B1-10234');
    await app.say('Save changes');
    await app.back();
    expect(app.open, 'Open from 8 am to 10 pm?');
    await app.say('Yes');
    expect(app.done, contains('Open from 8 am to 10 pm'));

    expect(app.open, 'Fill the shelves');
    await app.say('Add a medicine');
    expect(app.path, Paths.newProduct);
    await app.back();
    app.addMedicine();
    await app.settle();

    expect(app.open, 'Add a pharmacist');
    await app.say('I do it myself');
    expect(app.done, contains('You pack the orders yourself'));

    // The form begins with the role that is needed.
    expect(app.open, 'Add a rider');
    await app.say('Add one');
    expect(app.path, Paths.newStaff);
    await app.type('Full name', 'Faizan Khan');
    await app.type('Mobile number', '55501 00902');
    await app.say('Create account');
    await app.back();
    expect(app.all.all(Col.users).singleWhere((u) => u.name == 'Faizan Khan').role, Role.rider);

    expect(app.open, 'Open the shop');
    await tester.ensureVisible(find.byType(ShopShutter));
    await app.settle(300);
    tester.widget<ShopShutter>(find.byType(ShopShutter)).onChanged(true).ignore();
    await app.settle(900);
    expect(app.shop.open, isTrue);
    expect(find.byType(ShopShutter), findsOne, reason: 'it goes up in front of their eyes');
    await app.settle(3000);
    expect(app.shows('Everything is ready'), isTrue);
    expect(app.steps.where((s) => s.fill == 1), hasLength(7));
    await app.say('Tell your customers');
    expect(shared.single.text, contains('Corner Pharmacy'));
    expect(tester.takeException(), isNull);
  });

  test('an invitation says how a new phone gets to this pharmacy', () {
    String? way({required String to, Edition? edition}) {
      final app = ProviderContainer(
        overrides: [
          storeProvider.overrideWithValue(MemoryStore()..write('settings', '{"server": "$to"}')),
          editionProvider.overrideWithValue(edition ?? Edition()),
        ],
      );
      addTearDown(app.dispose);
      return app.read(wayInProvider);
    }

    const shop = 'https://shop.example.com', other = 'https://other.example.com';
    const type = 'Get the $appName app, tap "Connect to your pharmacy" and type';
    expect(way(to: ''), isNull);
    expect(way(to: shop), '$type shop.example.com.');
    // The app of one pharmacy opens there, so there is nothing to type.
    expect(
      way(
        to: shop,
        edition: Edition(server: shop),
      ),
      'Get the $appName app.',
    );
    expect(
      way(
        to: other,
        edition: Edition(server: shop),
      ),
      '$type other.example.com.',
    );
  });

  testWidgets('any step can be done first, and changed later', (tester) async {
    final app = await _firstDay(tester);
    await app.say('Add a rider');
    expect(app.open, 'Add a rider');
    await app.say('Add a rider');
    expect(app.open, isNull);
    app.addMedicine();
    await app.settle();
    expect(app.done, ['1 medicine on the shelves']);
    expect(app.shows('1 of 7 steps done'), isTrue);
    await app.say('1 medicine on the shelves');
    expect(app.shows('The more you add'), isTrue);
  });

  testWidgets('somebody who asked to join is a step away', (tester) async {
    final app = await _firstDay(
      tester,
      prepare: (db) {
        final rider = db.all(Col.users).firstWhere((u) => u.role == Role.rider);
        newShop(db);
        db.put(Col.users, rider.copyWith(name: 'Faizan Khan', status: UserStatus.pending));
      },
    );
    await app.say('Add a rider');
    expect(app.shows('Faizan would like to join'), isTrue);
    await app.say('Meet Faizan');
    expect(app.path, startsWith(Paths.adminPerson('')));
    expect(app.shows('Faizan Khan'), isTrue);
  });

  testWidgets('the very first order drops into the overview', (tester) async {
    final app = await _firstDay(tester);
    app.prepare();
    app.as(app.me.id, 'setShopOpen', {'open': true});
    await app.settle();
    expect(find.byType(FirstDays), findsOne);

    app.as(app.me.id, 'counterSale', {
      'items': [CartItem(productId: app.all.all(Col.products).single.id, qty: 2).toJson()],
      'method': 'cash',
      'customerName': '',
      'customerPhone': '',
      'rxChecked': false,
      'doctorName': '',
    });
    await app.settle(600);
    final first = app.all.all(Col.orders).single;
    expect(find.byType(FirstDays), findsNothing);
    expect(
      app.container.read(landedProvider),
      isNot(contains(first.id)),
      reason: 'it is still on its way into the total',
    );
    await app.settle(3000);
    expect(app.container.read(landedProvider), contains(first.id));
    expect(find.text('Welcome'), findsNothing);
  });

  testWidgets('a shop that sells already has its overview', (tester) async {
    final app = await _firstDay(tester, prepare: (_) {});
    expect(find.byType(FirstDays), findsNothing);
    // Not the page for a new one, even for a moment, when somebody leaves.
    app.container.read(backendProvider).signOut().ignore();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(FirstDays), findsNothing);
    }
  });

  testWidgets('stands still at once with less motion', (tester) async {
    final app = await _firstDay(tester, lessMotion: true);
    await app.settle(400);
    expect(tester.hasRunningAnimations, isFalse);
    app.prepare();
    await app.settle(900);
    expect(tester.hasRunningAnimations, isFalse);
    expect(app.open, 'Open from 8 am to 10 pm?');
  });
}
