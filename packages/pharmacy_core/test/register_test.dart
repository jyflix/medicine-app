import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// The prescription register that a pharmacy has to keep.
void main() {
  late World w;
  setUp(() => w = World());

  List<RxSale> register([DateTime? from, DateTime? to]) =>
      rxRegister(w.db.all(Col.orders), from: from ?? w.time, to: to ?? w.time);

  test('lists prescription medicines that left the shop, and nothing else', () async {
    final rx = await w
        .as('cust')
        .addPrescription(patientName: 'Asha', doctorName: 'Dr. Rao', photos: ['photo-1']);
    await w.as('shop1').reviewPrescription(rx.id, approve: true, doctorName: 'Dr. S. Rao');
    final o = await w.orderAt(OrderStatus.accepted, of: w.draft({'amox': 2, 'para': 1}, rx: rx.id));
    expect(register(), isEmpty, reason: 'It is still in the shop');
    await w.advance(o.id, OrderStatus.delivered);

    final sale = register().single;
    expect((sale.order.id, sale.line.productId, sale.line.qty), (o.id, 'amox', 2));
    expect((sale.patient, sale.doctor, sale.checkedBy), ('Asha', 'Dr. S. Rao', 'Person shop1'));

    // It says what was true on the day, whatever becomes of the prescription.
    await w.as('shop1').reviewPrescription(rx.id, approve: false, note: 'Used up');
    expect(register().single.checkedBy, 'Person shop1');
    w.db.remove(Col.prescriptions, rx.id);
    expect(register().single.patient, 'Asha');
  });

  test('writes nothing down about orders without prescription medicines', () async {
    final o = await w.orderAt(OrderStatus.delivered);
    final sale = await w
        .as('shop1')
        .counterSale(
          items: const [CartItem(productId: 'para', qty: 1)],
          method: PayMethod.cash,
          customerName: 'Ravi',
          doctorName: 'Dr. Mehta',
        );
    for (final id in [o.id, sale.id]) {
      final kept = w.order(id);
      expect((kept.patientName, kept.doctorName, kept.checkedBy), ('', '', ''));
    }
    expect(register(), isEmpty);
  });

  test('has sales over the counter with the doctor who was written down', () async {
    final sale = await w
        .as('shop1')
        .counterSale(
          items: const [
            CartItem(productId: 'amox', qty: 1),
            CartItem(productId: 'para', qty: 1),
          ],
          method: PayMethod.cash,
          customerName: 'Ravi',
          rxChecked: true,
          doctorName: ' Dr. Mehta ',
        );
    expect(w.order(sale.id).doctorName, 'Dr. Mehta');
    expect(Order.fromJson(sale.toJson()).doctorName, 'Dr. Mehta');
    final row = register().single;
    expect((row.patient, row.doctor, row.checkedBy), ('Ravi', 'Dr. Mehta', 'Person shop1'));

    await w.as('shop1').cancelOrder(sale.id, 'Rung up wrongly');
    expect(register(), isEmpty, reason: 'It went back on the shelf');
  });

  test('covers whole days, newest first', () async {
    Future<void> sell() => w
        .as('shop1')
        .counterSale(
          items: const [CartItem(productId: 'amox', qty: 1)],
          method: PayMethod.cash,
          rxChecked: true,
        );
    for (final at in [
      DateTime(2026, 6, 14, 23, 59),
      DateTime(2026, 6, 15),
      DateTime(2026, 6, 16, 23, 59),
      DateTime(2026, 6, 17),
    ]) {
      w.time = at;
      await sell();
    }
    final days = register(DateTime(2026, 6, 15, 18), DateTime(2026, 6, 16, 9));
    expect(days.map((s) => s.at), [DateTime(2026, 6, 16, 23, 59), DateTime(2026, 6, 15)]);
  });

  test('of an older month comes from the shop, because phones do not carry it', () async {
    final rx = await w.prescription();
    final o = await w.orderAt(OrderStatus.delivered, of: w.draft({'amox': 2}, rx: rx));
    final other = await w.orderAt(OrderStatus.delivered);
    final open = await w.orderAt(OrderStatus.accepted);
    final day = w.time;
    w.time = DateTime(2027, 1, 10, 11);
    final phone = Db()..apply(w.engine.snapshot((id: 'shop1', role: Role.shopkeeper)));
    expect([for (final o in phone.all(Col.orders)) o.id], [open.id]);

    final june = (from: DateTime(2026, 6), to: DateTime(2026, 7));
    final found = await w.as('shop1').pastOrders(from: june.from, to: june.to, onlyRx: true);
    final sale = rxRegister(found, from: day, to: day).single;
    expect((sale.order.id, sale.patient, sale.line.batches.single.batchNo), (o.id, 'Asha', 'B1'));

    final asked = await w.as('help').pastOrders(from: june.from, to: june.to);
    expect({for (final o in asked) o.id}, {o.id, other.id});
    expect(asked.map((o) => o.patientName), everyElement(''), reason: 'support sees what it may');

    // The first moment counts and the last does not, so months join without a gap.
    Future<int> count(DateTime from, DateTime to) async =>
        (await w.as('boss').pastOrders(from: from, to: to)).length;
    final done = o.timeOf(OrderStatus.delivered)!;
    expect(await count(done, done.add(const Duration(minutes: 1))), 2);
    expect(await count(done.subtract(const Duration(days: 1)), done), 0);

    await w.refuses('bad-input', () => count(DateTime(2026, 5), DateTime(2026, 7)));
    await w.refuses('bad-input', () => count(june.to, june.from));
  });

  test('becomes a table an inspector can read', () async {
    final rx = await w.prescription();
    await w.orderAt(OrderStatus.delivered, of: w.draft({'amox': 2}, rx: rx));
    final [headings, row] = rxRegisterTable(register());
    expect(row, hasLength(headings.length));
    final cells = {for (final (i, name) in headings.indexed) '$name': row[i]};
    expect(cells, {
      'Date': '2026-06-15 11:00',
      'Bill': 'P-1001',
      'Patient': 'Asha',
      'Phone': '9000000001',
      'Address': '12 Lake View, Indiranagar, Bengaluru, 560038',
      'Doctor': '',
      "Doctor's address": '',
      'Medicine': 'amox',
      'Schedule': 'H',
      'Maker': 'Test Labs',
      'Pack': 'Strip of 10 tablets',
      'Quantity': 2,
      'Batch': 'B1',
      'Expiry': '2027-06-30',
      'Checked by': 'Person shop1',
    });
  });
}
