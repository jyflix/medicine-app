import 'enums.dart';
import 'models/orders.dart';
import 'rules.dart';

/// One prescription medicine that left the shop.
typedef RxSale = ({
  DateTime at,
  Order order,
  OrderLine line,
  String patient,
  String doctor,

  /// The pharmacist who saw the prescription.
  String checkedBy,
});

/// The prescription register: every prescription medicine among [orders] that was handed over
/// from the day of [from] to the day of [to], newest first. Pharmacies have to keep this for
/// years, and phones do not carry it all, so ask `pastOrders` for the orders.
///
/// With [only] it is the medicines of one schedule. An inspector asks for H1 as a list of its
/// own.
List<RxSale> rxRegister(
  Iterable<Order> orders, {
  required DateTime from,
  required DateTime to,
  Schedule? only,
}) {
  final first = dayOf(from), last = dayOf(to);
  final sales = <RxSale>[];
  for (final o in orders) {
    if (o.status != OrderStatus.delivered || !o.needsRx) continue;
    final at = o.timeOf(OrderStatus.delivered) ?? o.updatedAt;
    if (at.isBefore(first) || dayOf(at).isAfter(last)) continue;
    for (final l in o.lines.where((l) => only == null ? l.needsRx : l.schedule == only)) {
      sales.add((
        at: at,
        order: o,
        line: l,
        patient: o.patientName,
        doctor: o.doctorName,
        checkedBy: o.checkedBy,
      ));
    }
  }
  return sales..sort((a, b) => b.at.compareTo(a.at));
}

/// [sales] as a table for a spreadsheet, headings first and oldest at the top, the way an
/// inspector reads it.
List<List<Object?>> rxRegisterTable(Iterable<RxSale> sales) {
  String two(int n) => '$n'.padLeft(2, '0');
  String date(DateTime t) => '${t.year}-${two(t.month)}-${two(t.day)}';
  return [
    const [
      'Date',
      'Bill',
      'Patient',
      'Phone',
      'Address',
      'Doctor',
      "Doctor's address",
      'Medicine',
      'Schedule',
      'Maker',
      'Pack',
      'Quantity',
      'Batch',
      'Expiry',
      'Checked by',
    ],
    for (final s in sales.toList().reversed)
      [
        '${date(s.at)} ${two(s.at.hour)}:${two(s.at.minute)}',
        s.order.number,
        s.patient,
        s.order.customer.phone,
        s.order.address?.oneLine ?? '',
        s.doctor,
        s.order.doctorAddress,
        s.line.name,
        s.line.schedule.name.toUpperCase(),
        s.line.maker,
        s.line.pack,
        s.line.qty,
        [for (final b in s.line.batches) b.batchNo].join(', '),
        [for (final b in s.line.batches) date(b.expiry)].join(', '),
        s.checkedBy,
      ],
  ];
}
