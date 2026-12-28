import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/mine.dart';
import '../../core/state/reads.dart';

// Bills that are not paid yet: the one at the counter, those that were put aside, and what each of
// them comes to at today's prices.

/// The bill of the customer at the counter. It stays on this phone until the sale is done, so
/// a look at another tab, a call or an empty battery costs nobody a second scan.
@immutable
final class CounterBill {
  const CounterBill({
    this.items = const {},
    this.rxSeen = false,
    this.doctor = '',
    this.doctorAddress = '',
    this.customerId = '',
    this.patientId = '',
    this.customer = '',
    this.phone = '',
  });

  factory CounterBill.fromJson(Json j) => CounterBill(
    items: j.intMap('items'),
    rxSeen: j.flag('rxSeen', or: false),
    doctor: j.str('doctor', or: ''),
    doctorAddress: j.str('doctorAddress', or: ''),
    customerId: j.str('customerId', or: ''),
    patientId: j.str('patientId', or: ''),
    customer: j.str('customer', or: ''),
    phone: j.str('phone', or: ''),
  );

  /// Units by product id, in the order they were added.
  final Map<String, int> items;

  /// Somebody looked at the paper prescription for what is on this bill.
  final bool rxSeen;

  /// Who wrote it, where that doctor is, and who it is for. Any of them may be empty, unless
  /// something on the bill is on a strict list, see [BillView.missingFor].
  final String doctor;
  final String doctorAddress;

  /// The account it is for, and who in that family takes it. Both empty for somebody whose name
  /// is only written on the bill.
  final String customerId;
  final String patientId;
  final String customer;
  final String phone;

  bool get isEmpty => items.isEmpty;

  /// The same bill before anybody had looked at a prescription for it.
  CounterBill get withoutPaper =>
      copyWith(rxSeen: false, doctor: '', doctorAddress: '', patientId: '');

  Json toJson() => {
    'items': items,
    'rxSeen': rxSeen,
    'doctor': doctor,
    'doctorAddress': doctorAddress,
    'customerId': customerId,
    'patientId': patientId,
    'customer': customer,
    'phone': phone,
  };

  CounterBill copyWith({
    Map<String, int>? items,
    bool? rxSeen,
    String? doctor,
    String? doctorAddress,
    String? customerId,
    String? patientId,
    String? customer,
    String? phone,
  }) => CounterBill(
    items: items ?? this.items,
    rxSeen: rxSeen ?? this.rxSeen,
    doctor: doctor ?? this.doctor,
    doctorAddress: doctorAddress ?? this.doctorAddress,
    customerId: customerId ?? this.customerId,
    patientId: patientId ?? this.patientId,
    customer: customer ?? this.customer,
    phone: phone ?? this.phone,
  );
}

/// The bill at the counter.
final counterBillProvider = NotifierProvider<CounterBillKeeper, CounterBill>(CounterBillKeeper.new);

/// Changes the bill at the counter and writes every change to this phone, so that it is still there
/// after a restart of the app.
final class CounterBillKeeper extends Notifier<CounterBill> {
  static const _key = 'counter-bill';

  @override
  CounterBill build() {
    final saved = ref.watch(myStoreProvider).read(_key);
    if (saved == null) return const CounterBill();
    try {
      return CounterBill.fromJson(asJson(jsonDecode(saved)));
    } on FormatException {
      return const CounterBill();
    }
  }

  void _keep(CounterBill bill) {
    // A prescription goes with its medicines. The next one on this bill has to be looked at.
    final hasPaper = bill.rxSeen || bill.doctor.isNotEmpty || bill.patientId.isNotEmpty;
    state = hasPaper && !bill.items.keys.any(_needsRx) ? bill.withoutPaper : bill;
    // A regular customer is often known before the first pack is on the counter.
    final nothing = state.isEmpty && state.customerId.isEmpty;
    ref.read(myStoreProvider).write(_key, nothing ? null : jsonEncode(state.toJson()));
  }

  bool _needsRx(String productId) =>
      ref.read(backendProvider).db.find(Col.products, productId)?.needsRx ?? false;

  /// Puts back a bill that was cleared or undone.
  void restore(CounterBill bill) => _keep(bill);

  /// Sets how many of a product are on the bill, as far as the shelf and the paper go. Returns
  /// how many there are now. When that is less, [whyNoMore] has the words for it.
  int setQty(Product product, int qty) {
    final units = _hasRoomFor(product) ? math.max(0, math.min(qty, _left(product))) : 0;
    final items = {...state.items};
    units == 0 ? items.remove(product.id) : items[product.id] = units;
    _keep(state.copyWith(items: items));
    return units;
  }

  /// Puts a line back where it was in [before], whatever else has changed since. The
  /// prescription that went with it comes back too, unless it is about somebody else now.
  void putBack(String productId, CounterBill before) {
    final now = state.items, hasNew = state.rxSeen || state.doctor.isNotEmpty;
    final isSame = before.customerId == state.customerId && before.customer == state.customer;
    final paper = isSame && !hasNew ? before : state;
    _keep(
      state.copyWith(
        items: {
          for (final MapEntry(key: id, value: qty) in before.items.entries)
            if (id == productId || now.containsKey(id)) id: qty,
          ...now,
        },
        rxSeen: paper.rxSeen,
        doctor: paper.doctor,
        doctorAddress: paper.doctorAddress,
        patientId: paper.patientId,
      ),
    );
  }

  int _left(Product product) => product.stockOn(ref.read(clockProvider)());

  bool _hasRoomFor(Product product) =>
      state.items.containsKey(product.id) || state.items.length < maxProducts;

  /// What to say when no more of [product] goes on the bill.
  String whyNoMore(Product product) => switch (_left(product)) {
    0 => '${product.name} is sold out',
    _ when !_hasRoomFor(product) => tooManyProducts,
    final left => 'Only $left of ${product.name} left',
  };

  /// One more of [product]. False when no more goes on the bill.
  bool add(Product product) {
    final before = state.items[product.id] ?? 0;
    return setQty(product, before + 1) > before;
  }

  /// What the paper says. Whom it is for is a name, or with an account somebody of the family.
  void noteRx({
    required bool seen,
    required String doctor,
    required String doctorAddress,
    String? customer,
    String? patientId,
  }) => _keep(
    state.copyWith(
      rxSeen: seen,
      doctor: doctor.trim(),
      doctorAddress: doctorAddress.trim(),
      customer: customer?.trim(),
      patientId: patientId,
    ),
  );

  /// The bill to write [name] on, or the account [id]. A prescription that was noted for somebody
  /// else does not count for them. Typing more of a name, or less of it, does not make it another
  /// person.
  CounterBill _billFor(String name, [String id = '']) {
    final had = state.customer.toLowerCase(), now = name.toLowerCase();
    final isOther = id.isNotEmpty && state.customerId.isNotEmpty && state.customerId != id;
    final isSame = now.isNotEmpty && (now.contains(had) || had.contains(now));
    return had.isEmpty || isSame && !isOther ? state : state.withoutPaper;
  }

  void noteCustomer({required String name, required String phone}) => _keep(
    _billFor(name.trim())
        .copyWith(customerId: '', patientId: '', customer: name.trim(), phone: phone.trim()),
  );

  /// Makes it the bill of somebody with an account.
  void chooseCustomer(AppUser person) => _keep(
    _billFor(
      person.name,
      person.id,
    ).copyWith(customerId: person.id, patientId: '', customer: person.name, phone: person.phone),
  );

  void clear() => _keep(const CounterBill());
}

/// A bill that waits for its customer, who has gone to fetch their wallet.
@immutable
final class AsideBill {
  const AsideBill(this.bill, this.since);

  factory AsideBill.fromJson(Json j) =>
      AsideBill(j.obj('bill', CounterBill.fromJson), j.date('since'));

  final CounterBill bill;
  final DateTime since;

  String get id => '${since.millisecondsSinceEpoch}';

  Json toJson() => {'bill': bill.toJson(), 'since': since.millisecondsSinceEpoch};
}

/// The bills that wait for their customers.
final asideBillsProvider = NotifierProvider<AsideBills, List<AsideBill>>(AsideBills.new);

/// Bills that were put aside so that the queue can go on, the latest first and at most five. Like
/// the one at the counter they stay on this phone, and they hold nothing back from the shelves.
final class AsideBills extends Notifier<List<AsideBill>> {
  static const _key = 'counter-bills-aside', _most = 5;

  @override
  List<AsideBill> build() {
    final saved = ref.watch(myStoreProvider).read(_key);
    if (saved == null) return const [];
    try {
      return [for (final j in jsonDecode(saved) as List) AsideBill.fromJson(asJson(j))];
    } on FormatException {
      return const [];
    }
  }

  void _keep(List<AsideBill> bills) {
    state = bills;
    ref.read(myStoreProvider).write(_key, bills.isEmpty ? null : jsonEncode(bills));
  }

  AsideBill get _current => AsideBill(ref.read(counterBillProvider), ref.read(clockProvider)());

  /// Makes room at the counter for the next customer. Null when enough bills are waiting.
  AsideBill? putAside() {
    if (state.length >= _most) return null;
    final aside = _current;
    _keep([aside, ...state]);
    ref.read(counterBillProvider.notifier).clear();
    return aside;
  }

  /// Lets go of [bill], because it is done with.
  void drop(CounterBill bill) {
    if (!state.any((a) => identical(a.bill, bill))) return;
    _keep([...state.where((a) => !identical(a.bill, bill))]);
  }

  /// Opens one of them again. A bill that is at the counter takes its place, and is returned.
  AsideBill? open(AsideBill aside) {
    final current = _current, swap = !current.bill.isEmpty;
    _keep([
      for (final a in state)
        if (a.id != aside.id) a else if (swap) current,
    ]);
    ref.read(counterBillProvider.notifier).restore(aside.bill);
    return swap ? current : null;
  }
}

/// One product on the bill, at today's price.
typedef BillLine = ({Product product, int qty, int stock});

/// The counter bill worked out against today's prices and shelves.
@immutable
final class BillView {
  const BillView({required this.lines, required this.bill});

  /// The one that was added last comes first, right under the shelf it came from.
  final List<BillLine> lines;
  final Bill bill;

  Money get total => bill.total;
  bool get isEmpty => lines.isEmpty;
  bool get needsRx => lines.any((l) => l.product.needsRx);
  int get units => lines.fold(0, (sum, l) => sum + l.qty);

  /// The first medicine on a list for which the register wants to know everything.
  Product? get strict => _asAdded.where((p) => p.schedule.namesDoctor).firstOrNull;

  Iterable<Product> get _asAdded => lines.reversed.map((l) => l.product);

  /// What the register still needs to know about [bill] before it is paid. Null when nothing.
  String? missingFor(CounterBill bill) => missingForRegister(
    _asAdded,
    patient: bill.customer,
    doctor: bill.doctor,
    doctorAddress: bill.doctorAddress,
  );

  /// Lines with more units than are left on the shelf, for example because an order took some.
  Iterable<BillLine> get short => lines.where((l) => l.qty > l.stock);
}

/// The bill at the counter with its prices, its total and what is left on the shelves.
final billViewProvider = Provider<BillView>(
  (ref) => _workOut(ref, ref.watch(counterBillProvider.select((b) => b.items))),
);

/// A bill that was put aside, by its id.
final asideViewProvider = Provider.autoDispose.family<BillView, String>((ref, id) {
  final bills = ref.watch(asideBillsProvider);
  return _workOut(ref, bills.where((a) => a.id == id).firstOrNull?.bill.items ?? const {});
});

BillView _workOut(Ref ref, Map<String, int> items) {
  final now = ref.watch(clockProvider)();
  final lines = <BillLine>[
    for (final MapEntry(key: id, value: qty) in items.entries)
      if (ref.row(Col.products, id) case final p? when p.active)
        (product: p, qty: qty, stock: p.stockOn(now)),
  ];
  // The same sum the sale is made with: no delivery, no packing.
  final result = quote(
    shop: ref
        .watch(shopProvider)
        .copyWith(deliveryFee: Money.zero, expressFee: Money.zero, handlingFee: Money.zero),
    items: [for (final l in lines) (product: l.product, qty: l.qty)],
    now: now,
    slot: SlotKind.scheduled,
  );
  return BillView(lines: lines.reversed.toList(), bill: result.bill);
}

/// Doctors whose prescriptions the shop has had lately, and where each of them is when somebody
/// wrote that down before. Those of the regular at the counter come first, then the most
/// frequent.
final knownDoctorsProvider = Provider<Map<String, String>>((ref) {
  final customer = ref.watch(counterBillProvider.select((b) => b.customerId));
  final seen = <String, int>{}, places = <String, String>{};
  for (final o in ref.watch(ordersProvider)) {
    if (o.doctorName.isEmpty) continue;
    final weight = customer.isNotEmpty && o.customer.id == customer ? 1000 : 1;
    seen.update(o.doctorName, (n) => n + weight, ifAbsent: () => weight);
    if (o.doctorAddress.isNotEmpty) places.putIfAbsent(o.doctorName, () => o.doctorAddress);
  }
  final names = [...seen.keys]..sort((a, b) => seen[b]!.compareTo(seen[a]!));
  return {for (final name in names) name: places[name] ?? ''};
});
