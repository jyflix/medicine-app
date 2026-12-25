import 'package:pillion_core/pillion_core.dart';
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
    await shop.reviewPrescription(rx.id, approve: true, doctorName: doctor, doctorAddress: address);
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
      of: w.draft({'cefi': 1, 'insulin': 1, 'para': 1}, rx: await approved()),
      rider: null,
    );
    List<(String, Schedule, bool)> lines() => [
      for (final l in w.order(o.id).lines) (l.maker, l.schedule, l.cold),
    ];
    const asOrdered = [
      ('Test Labs', Schedule.h1, false),
      ('Test Labs', Schedule.h, true),
      ('Test Labs', Schedule.none, false),
    ];
    expect(lines(), asOrdered);
    await shop.saveProduct(w.product('cefi').copyWith(maker: 'Other', schedule: Schedule.h));
    expect(lines(), asOrdered);

    // Whoever is only offered the job learns nothing of what is in the bag.
    final phone = Db()..apply(w.engine.snapshot((id: 'ride1', role: Role.rider)));
    for (final l in phone.get(Col.orders, o.id).lines) {
      expect((l.maker, l.schedule, l.cold), ('', Schedule.none, false));
    }
  });

  group('Schedule X', () {
    test('is never sold for a delivery', () async {
      final rx = await approved();
      const basket = [CartItem(productId: 'keta', qty: 1)];
      final keta = w.product('keta');
      final words = keta.limitBeside(const []);
      expect(keta.roomBeside(const []), 0);
      for (final ask in <Future<void> Function()>[
        () => w.as('cust').placeOrder(w.draft({'keta': 1, 'para': 1}, rx: rx)),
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
        final fault = await w.refuses('counter-only', ask);
        expect(fault.message, words);
      }
      expect(
        words,
        'keta is only handed over in the shop, against the paper prescription. Leave it out here.',
      );
      expect((await sell('keta')).lines.single.schedule, Schedule.x);
    });

    test('stays in the shop when it was put on the list after it was ordered', () async {
      final rx = await approved();
      final alone = await w.orderAt(OrderStatus.accepted, of: w.draft({'amox': 1}, rx: rx));
      final o = await w.orderAt(OrderStatus.packed, of: w.draft({'amox': 2, 'para': 1}, rx: rx));
      await shop.setLinePacked(alone.id, 'amox', true);
      await shop.saveProduct(w.product('amox').copyWith(schedule: Schedule.x));

      final atCounter = await w.refuses('counter-only', () => shop.packOrder(alone.id));
      expect(atCounter.message, 'amox is only handed over in the shop. Cancel the order.');
      Future<void> collect() => w.as('ride1').pickUp(o.id, o.pickupCode!);
      final toRider = await w.refuses('counter-only', collect);
      expect(toRider.message, endsWith('Leave it here and ask the shop to look at it.'));

      // The packs are in the bag, so they go back to the others.
      final before = shelf('amox');
      await shop.dropLine(o.id, 'amox');
      expect(shelf('amox'), before + 2);
      await collect();
    });
  });

  group('Schedule H1', () {
    test('goes over the counter once patient, doctor and address are written down', () async {
      const list = 'cefi is on Schedule H1. Write down';
      for (final (patient, doctor, address, words) in [
        ('', '', '', "$list who it is for, and the doctor's name and address."),
        ('Ravi', ' ', '4 Lake Road', "$list the doctor's name."),
        ('Ravi', 'Dr. Mehta', ' ', "$list the doctor's address."),
        (' ', 'Dr. Mehta', '4 Lake Road', '$list who it is for.'),
      ]) {
        final fault = await w.refuses(
          'needs-doctor',
          () => sell('cefi', patient: patient, doctor: doctor, address: address),
        );
        expect(fault.message, words);
        // The till can say so before anybody taps.
        expect(
          missingForRegister(
            [w.product('para'), w.product('cefi')],
            patient: patient,
            doctor: doctor,
            doctorAddress: address,
          ),
          words,
        );
      }
      // The other lists ask for less.
      await sell('amox', patient: '', doctor: '', address: '');

      final sale = await sell('cefi', address: ' 4 Lake Road ');
      expect(w.order(sale.id).doctorAddress, '4 Lake Road');
      await shop.cancelOrder(sale.id, 'Rung up wrongly');
      expect(w.order(sale.id).doctorAddress, isEmpty, reason: 'Nothing was handed over');
    });

    test('is only packed for a prescription that says who wrote it, and where', () async {
      final rx = await approved(doctor: null, address: null);
      final o = await w.as('cust').placeOrder(w.draft({'cefi': 1}, rx: rx));
      final fault = await w.refuses('needs-doctor', () => shop.acceptOrder(o.id));
      expect(
        fault.message,
        "cefi is on Schedule H1. Write down the doctor's name and address. "
        'You can do that on the prescription.',
      );
      // An admin can stand at the counter, and may not open the prescription.
      final other = await w.refuses('needs-doctor', () => w.as('boss').acceptOrder(o.id));
      expect(other.message, endsWith('A shopkeeper can do that on the prescription.'));

      await shop.reviewPrescription(
        rx,
        approve: true,
        doctorName: 'Dr. Mehta',
        doctorAddress: ' 4 Lake Road ',
      );
      await w.advance(o.id, OrderStatus.delivered);
      final done = w.order(o.id);
      expect((done.doctorName, done.doctorAddress), ('Dr. Mehta', '4 Lake Road'));
    });

    test('has a list of its own in the register', () async {
      final rx = await approved();
      await w.orderAt(OrderStatus.delivered, of: w.draft({'cefi': 2, 'amox': 1}, rx: rx));
      await sell('amox');
      w.time = w.time.add(const Duration(minutes: 5));
      await sell('cefi', doctor: 'Dr. Iyer', address: '9 Hill Street');
      List<RxSale> register([Schedule? only]) =>
          rxRegister(w.db.all(Col.orders), from: w.time, to: w.time, only: only);
      expect(register(), hasLength(4));
      expect(register(Schedule.x), isEmpty);
      final h1 = register(Schedule.h1);
      expect(
        [for (final s in h1) (s.patient, s.doctor, s.order.doctorAddress, s.line.qty)],
        [('Ravi', 'Dr. Iyer', '9 Hill Street', 1), ('Asha', 'Dr. Mehta', '4 Lake Road', 2)],
      );
      final [headings, first, _] = rxRegisterTable(h1);
      final cells = {for (final (i, name) in headings.indexed) name: first[i]};
      const asked = ['Bill', "Doctor's address", 'Medicine', 'Schedule', 'Maker', 'Quantity'];
      expect(
        [for (final name in asked) cells[name]],
        ['P-1001', '4 Lake Road', 'cefi', 'H1', 'Test Labs', 2],
      );
    });
  });

  test('where the doctor works is for the pharmacy and the patient, and outlasts them', () async {
    final rx = await approved(address: '4 Lake Road, call Person cust on 9000000001');
    final o = await w.orderAt(OrderStatus.delivered, of: w.draft({'cefi': 1}, rx: rx));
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
