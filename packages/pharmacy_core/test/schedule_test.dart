import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Which list a medicine is on, and what the pharmacy has to do about it.
void main() {
  late World w;
  late Rpc shop;
  setUp(() {
    w = World()
      ..addProduct('cefi', price: 90, mrp: 105, stock: 10, schedule: Schedule.h1)
      ..addProduct('keta', price: 60, mrp: 70, stock: 10, schedule: Schedule.x)
      ..addProduct('insulin', price: 160, mrp: 178, stock: 5, needsRx: true, cold: true);
    shop = w.as('shop1');
  });

  List<String> audit() => [for (final a in w.db.all(Col.audit)) '${a.action}: ${a.details}'];
  int shelf(String id) => w.product(id).stockOn(w.time);

  /// A checked prescription with everything the register asks for, or only what is given.
  Future<String> approved({String? doctor = 'Dr. Mehta', String? address = '4 Lake Road'}) async {
    final rx = await w.as('cust').addPrescription(patientName: 'Asha', photos: ['photo-1']);
    await shop.reviewPrescription(
      rx.id,
      approve: true,
      doctorName: doctor,
      doctorAddress: address,
      found: const {'cefi': true, 'amox': true},
    );
    return rx.id;
  }

  Future<Order> sell(
    String id, {
    String patient = 'Ravi',
    String doctor = 'Dr. Mehta',
    String address = '4 Lake Road',
  }) => shop.counterSale(
    items: [CartItem(productId: id, qty: 1)],
    method: PayMethod.cash,
    rxChecked: true,
    customerName: patient,
    doctorName: doctor,
    doctorAddress: address,
  );

  group('a record', () {
    test('from before the lists says as much as it knows', () {
      Json without(Json row) => row
        ..remove('schedule')
        ..remove('cold');
      Schedule product(String id) => Product.fromJson(without(w.product(id).toJson())).schedule;
      expect((product('para'), product('amox')), (Schedule.none, Schedule.h));
      expect(product('cefi'), Schedule.h, reason: 'It only said that it needs a prescription');

      final old = OrderLine.fromJson({
        'productId': 'amox',
        'name': 'amox',
        'pack': 'Strip',
        'form': 'tablet',
        'colorA': 0,
        'colorB': 0,
        'qty': 1,
        'price': 100,
        'mrp': 100,
        'needsRx': true,
      });
      expect((old.schedule, old.maker, old.cold), (Schedule.h, '', false));
    });

    test('only says what an app of last year does not know already', () {
      List<String> extra(String id) => [
        for (final key in ['schedule', 'cold'])
          if (w.product(id).toJson().containsKey(key)) key,
      ];
      expect(extra('para'), isEmpty);
      expect(extra('amox'), isEmpty);
      expect(extra('cefi'), ['schedule']);
      expect(extra('insulin'), ['cold']);
      for (final id in ['para', 'amox', 'cefi', 'keta', 'insulin']) {
        final p = w.product(id);
        expect(p.toJson()['needsRx'], p.schedule != Schedule.none);
        final again = Product.fromJson(p.toJson());
        expect((again.schedule, again.cold), (p.schedule, p.cold));
      }
    });

    test('stays on its list when only the prescription is asked about', () {
      final cefi = w.product('cefi');
      expect(cefi.copyWith(needsRx: true).schedule, Schedule.h1);
      expect(cefi.copyWith(needsRx: false).schedule, Schedule.none);
      expect(w.product('para').copyWith(needsRx: true).schedule, Schedule.h);
      expect(cefi.copyWith(schedule: Schedule.h).schedule, Schedule.h);
      expect(cefi.copyWith(price: Money.of(1)).schedule, Schedule.h1);
    });
  });

  group('a product', () {
    test('changes its list, and the log says so', () async {
      Future<void> save(String id, Schedule list) =>
          shop.saveProduct(w.product(id).copyWith(schedule: list));
      await save('para', Schedule.h1);
      await save('para', Schedule.h1);
      await save('para', Schedule.h);
      await save('para', Schedule.x);
      await save('para', Schedule.none);
      await save('para', Schedule.h);
      expect(audit(), [
        'Changed a prescription rule: para now needs a prescription, Schedule H1',
        'Changed a prescription rule: para: Schedule H1 to Schedule H',
        'Changed a prescription rule: para: Schedule H to Schedule X',
        'Changed a prescription rule: para no longer needs a prescription',
        'Changed a prescription rule: para now needs a prescription',
      ]);
    });

    test('keeps its list and its place in the fridge when an older app saves it', () async {
      Future<void> save(String id, Json Function(Json form) change) => shop.call(
        'saveProduct',
        change(
          w.product(id).toJson()
            ..remove('schedule')
            ..remove('cold'),
        ),
      );
      await save('cefi', (form) => form..['about'] = 'For infections');
      await save('insulin', (form) => form..['about'] = 'For diabetes');
      expect((w.product('cefi').schedule, w.product('insulin').cold), (Schedule.h1, true));
      expect(audit(), isEmpty);
      await save('cefi', (form) => form..['needsRx'] = false);
      expect(w.product('cefi').schedule, Schedule.none);

      await shop.saveProduct(w.product('insulin').copyWith(cold: false));
      expect(w.product('insulin').cold, isFalse);
    });
  });

  test('an order knows the maker, the list and the fridge as they were that day', () async {
    final o = await w.orderAt(
      OrderStatus.accepted,
      of: w.draft({'amox': 1, 'insulin': 1, 'para': 1}, rx: await approved()),
      rider: null,
    );
    List<(String, Schedule, bool)> lines() => [
      for (final l in w.order(o.id).lines) (l.maker, l.schedule, l.cold),
    ];
    const asOrdered = [
      ('Test Labs', Schedule.h, false),
      ('Test Labs', Schedule.h, true),
      ('Test Labs', Schedule.none, false),
    ];
    expect(lines(), asOrdered);
    await shop.saveProduct(w.product('amox').copyWith(maker: 'Other', schedule: Schedule.none));
    expect(lines(), asOrdered);

    // Whoever is only offered the job learns nothing of what is in the bag.
    final phone = Db()..apply(w.engine.snapshot((id: 'ride1', role: Role.rider)));
    for (final l in phone.get(Col.orders, o.id).lines) {
      expect((l.maker, l.schedule, l.cold), ('', Schedule.none, false));
    }
  });

  for (final list in [Schedule.h1, Schedule.x]) {
    group('a medicine on ${list.label}', () {
      Future<void> putOnList(String id) => shop.saveProduct(w.product(id).copyWith(schedule: list));
      final id = list == Schedule.h1 ? 'cefi' : 'keta';

      test('is never sold for a delivery', () async {
        final rx = await approved();
        final basket = [CartItem(productId: id, qty: 1)];
        final words = w.product(id).limitBeside(const []);
        expect(w.product(id).roomBeside(const []), 0);
        for (final ask in <Future<void> Function()>[
          () => w.as('cust').placeOrder(w.draft({id: 1, 'para': 1}, rx: rx)),
          () => shop.reviewPrescription(rx, approve: true, suggested: basket),
          () => w
              .as('cust')
              .saveRefill(
                RefillPlan(
                  id: '',
                  userId: '',
                  title: '',
                  items: basket,
                  nextOn: DateTime(2026, 7),
                  createdAt: w.time,
                ),
              ),
        ]) {
          expect((await w.refuses('counter-only', ask)).message, words);
        }
        expect(
          words,
          '$id is only handed over in the shop, against the paper prescription. Leave it out here.',
        );
      });

      test('goes over the counter once patient, doctor and address are written down', () async {
        final start = '$id is on ${list.label}. Write down';
        for (final (patient, doctor, address, words) in [
          ('', '', '', "$start who it is for, and the doctor's name and address."),
          ('Ravi', ' ', '4 Lake Road', "$start the doctor's name."),
          ('Ravi', 'Dr. Mehta', ' ', "$start the doctor's address."),
          (' ', 'Dr. Mehta', '4 Lake Road', '$start who it is for.'),
        ]) {
          final fault = await w.refuses(
            'needs-doctor',
            () => sell(id, patient: patient, doctor: doctor, address: address),
          );
          expect(fault.message, words);
          // The till can say so before anybody taps.
          expect(
            missingForRegister(
              [w.product('para'), w.product(id)],
              patient: patient,
              doctor: doctor,
              doctorAddress: address,
            ),
            words,
          );
        }
        // The other lists ask for less.
        await sell('amox', patient: '', doctor: '', address: '');

        final sale = await sell(id, address: ' 4 Lake Road ');
        expect(sale.lines.single.schedule, list);
        expect(w.order(sale.id).doctorAddress, '4 Lake Road');
        await shop.cancelOrder(sale.id, 'Rung up wrongly');
        expect(w.order(sale.id).doctorAddress, isEmpty, reason: 'Nothing was handed over');
      });

      test('is taken off an order that is still open in the shop', () async {
        final rx = await approved();
        Future<Order> ordered(OrderStatus at, Map<String, int> items) =>
            w.orderAt(at, of: w.draft(items, rx: rx));
        final alone = await ordered(OrderStatus.placed, {'amox': 1});
        final open = await ordered(OrderStatus.accepted, {'amox': 1, 'para': 1});
        for (final item in ['amox', 'para']) {
          await shop.setLinePacked(open.id, item, true);
        }
        await putOnList('amox');

        const only = 'amox is only handed over in the shop.';
        final cancel = await w.refuses('counter-only', () => shop.acceptOrder(alone.id));
        expect(cancel.message, '$only Cancel the order.');
        final drop = await w.refuses('counter-only', () => shop.packOrder(open.id));
        expect(drop.message, '$only Take it off the order.');
        // The packing list can mark it before anybody taps.
        final own = counterOnlyIn(w.order(open.id), w.product);
        expect(own?.productId, 'amox');

        // The packs are in the shop, so they go back to the others.
        final before = shelf('amox');
        await shop.dropLine(open.id, 'amox');
        expect(shelf('amox'), before + 1);
        final news = w.notices('cust').last;
        expect(news.title, 'amox is only handed over in the shop');
        expect(news.body, endsWith('Bring the paper prescription and we give it to you here.'));
        expect(counterOnlyIn(w.order(open.id), w.product), isNull);
        await w.advance(open.id, OrderStatus.delivered);
      });

      test('goes on when its bag was closed before anybody knew', () async {
        final rx = await approved();
        Future<Order> ordered(OrderStatus at) =>
            w.orderAt(at, of: w.draft({'amox': 1, 'para': 1}, rx: rx));
        final packed = await ordered(OrderStatus.packed);
        final onTheWay = await ordered(OrderStatus.pickedUp);
        final other = await ordered(OrderStatus.packed);
        await putOnList('amox');
        for (final o in [packed, onTheWay]) {
          await w.advance(o.id, OrderStatus.delivered);
          expect(w.order(o.id).doctorAddress, '4 Lake Road');
        }
        // The shop can still take it out of a bag that is there.
        final before = shelf('amox');
        await shop.dropLine(other.id, 'amox');
        expect(shelf('amox'), before + 1);
      });
    });
  }

  test('Schedule H1 has a list of its own in the register', () async {
    await w.orderAt(OrderStatus.delivered, of: w.draft({'amox': 1}, rx: await approved()));
    await sell('cefi');
    w.time = w.time.add(const Duration(minutes: 5));
    await sell('keta');
    await sell('cefi', doctor: 'Dr. Iyer', address: '9 Hill Street');
    List<RxSale> register([Schedule? only]) =>
        rxRegister(w.db.all(Col.orders), from: w.time, to: w.time, only: only);
    expect(register(), hasLength(4));
    expect(register(Schedule.x).single.line.name, 'keta');
    final h1 = register(Schedule.h1);
    expect(
      [for (final s in h1) (s.patient, s.doctor, s.order.doctorAddress)],
      [('Ravi', 'Dr. Iyer', '9 Hill Street'), ('Ravi', 'Dr. Mehta', '4 Lake Road')],
    );
    final [headings, first, _] = rxRegisterTable(h1);
    final cells = {for (final (i, name) in headings.indexed) name: first[i]};
    const asked = ['Bill', "Doctor's address", 'Medicine', 'Schedule', 'Maker', 'Quantity'];
    expect(
      [for (final name in asked) cells[name]],
      ['P-1002', '4 Lake Road', 'cefi', 'H1', 'Test Labs', 1],
    );
  });

  test('where the doctor works is for the pharmacy and the patient, and outlasts them', () async {
    final rx = await approved(address: '4 Lake Road, call Person cust on 9000000001');
    final o = await w.orderAt(OrderStatus.delivered, of: w.draft({'amox': 1}, rx: rx));
    String? seenBy(String user) =>
        (Db()..apply(w.engine.snapshot((id: user, role: w.user(user).role))))
            .find(Col.orders, o.id)
            ?.doctorAddress;
    expect(seenBy('shop1'), startsWith('4 Lake Road'));
    expect(seenBy('cust'), startsWith('4 Lake Road'));
    expect((seenBy('help'), seenBy('ride1')), ('', ''));

    await w.as('cust').deleteAccount('secret1');
    final kept = w.order(o.id);
    expect((kept.patientName, kept.doctorName), ('Asha', 'Dr. Mehta'));
    expect(kept.doctorAddress, allOf(startsWith('4 Lake Road'), isNot(contains('9000000001'))));
  });
}
