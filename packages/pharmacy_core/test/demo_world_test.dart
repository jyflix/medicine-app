import 'dart:convert';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_core/src/seed/catalogue.dart';
import 'package:pharmacy_core/src/seed/demo_people.dart';
import 'package:test/test.dart';

/// A busy Thursday evening.
final _evening = DateTime(2026, 12, 24, 18, 45);

/// Moments when someone might open the demo for the first time.
final _moments = <String, (DateTime, int)>{
  'on a busy evening': (_evening, 7),
  'at two in the night, on new year': (DateTime(2027, 1, 1, 2), 7),
  'at 23:30 on a Saturday': (DateTime(2026, 12, 26, 23, 30), 7),
  'two minutes into the first of March': (DateTime(2028, 3, 1, 0, 2), 7),
  'early on a Sunday': (DateTime(2026, 8, 2, 7, 10), 7),
  'at noon with different luck': (DateTime(2026, 6, 18, 12), 99),
};

typedef _Check = Iterable<String> Function(Db db, DateTime now);

/// Everything that has to hold in any shop, however long it has been running.
final _books = <String, _Check>{
  'bills add up the way the till works them out': _bills,
  'every order went through its steps in order': _timelines,
  'the ledger matches the orders and nobody ever owes anything': _money,
  'everything that is mentioned exists': _references,
  'nothing on prescription was sold without one': _prescriptions,
  'notices lead to screens that exist': _notices,
  'counts and ratings are what the records say': _counts,
};

Iterable<Order> _ordersBefore(Db db, Order o) => db
    .all(Col.orders)
    .where((x) => x.customer.id == o.customer.id && x.id != o.id && !x.status.isFailed)
    .where((x) => x.createdAt.isBefore(o.createdAt));

Iterable<String> _bills(Db db, DateTime now) sync* {
  final counter = db.shop.copyWith(
    deliveryFee: Money.zero,
    expressFee: Money.zero,
    handlingFee: Money.zero,
  );
  for (final o in db.all(Col.orders)) {
    final b = o.bill;
    if (o.lines.isEmpty) yield '${o.number} is empty';
    if (b.subtotal != Money.sum(o.lines.map((l) => l.price * l.qty))) {
      yield '${o.number} has the wrong subtotal';
    }
    final before = _ordersBefore(db, o);
    final again = quote(
      shop: o.isCounter ? counter : db.shop,
      items: [for (final l in o.lines) (product: db.get(Col.products, l.productId), qty: l.qty)],
      now: o.createdAt,
      slot: o.slot?.kind ?? SlotKind.scheduled,
      coupon: db.all(Col.coupons).where((c) => c.code == b.couponCode).firstOrNull,
      couponUses: before.where((x) => x.bill.couponCode == b.couponCode).length,
      firstOrder: before.isEmpty,
      points: b.pointsUsed,
      wallet: b.walletUsed,
      tip: b.tip,
    );
    if (again.couponProblem != null) yield '${o.number} used a coupon: ${again.couponProblem}';
    if (b.payable != b.payable.round()) yield '${o.number} leaves ${b.payable} to pay';
    if ('${again.bill.toJson()}' != '${b.toJson()}') {
      yield '${o.number} costs ${again.bill.toJson()}, not ${b.toJson()}';
    }
    for (final l in o.lines) {
      final p = db.get(Col.products, l.productId);
      if (l.qty < 1 || l.qty > p.maxPerOrder) yield '${o.number} has ${l.qty} of ${p.name}';
      if (p.createdAt.isAfter(o.createdAt)) yield '${o.number} has ${p.name} before it was sold';
      if (l.name != p.name || l.mrp != p.mrp || l.maker != p.maker) {
        yield '${o.number} describes ${p.name} differently';
      }
      if (l.schedule != p.schedule || l.cold != p.cold) yield '${o.number} treats ${p.name} oddly';
      if (l.batches.fold(0, (t, b) => t + b.qty) != l.qty) {
        yield '${o.number} does not say which batches ${p.name} came from';
      }
      if (l.batches.any((b) => b.expiry.isBefore(o.createdAt))) {
        yield '${o.number} has expired ${p.name}';
      }
    }
  }
}

Iterable<String> _timelines(Db db, DateTime now) sync* {
  Role? roleOf(String id) => db.find(Col.users, id)?.role;
  for (final o in db.all(Col.orders)) {
    final events = o.events;
    if (events.last.status != o.status) yield '${o.number} ends with ${events.last.status.name}';
    if (events.first.at != o.createdAt) yield '${o.number} did not start when it was made';
    if (o.updatedAt.isBefore(events.last.at) || o.updatedAt.isAfter(now)) {
      yield '${o.number} was changed at ${o.updatedAt}';
    }
    for (var i = 1; i < events.length; i++) {
      final a = events[i - 1], b = events[i];
      if (b.at.isBefore(a.at)) yield '${o.number} goes back in time at ${b.status.name}';
      if (!nextStatuses[a.status]!.contains(b.status)) {
        yield '${o.number} went from ${a.status.name} to ${b.status.name}';
      }
    }
    for (final e in events) {
      if (o.isCounter) {
        if (roleOf(e.byUserId) != Role.shopkeeper) yield '${o.number} was sold by ${e.byUserId}';
        continue;
      }
      final right = switch (e.status) {
        OrderStatus.placed when o.byPhone => roleOf(e.byUserId) == Role.shopkeeper,
        OrderStatus.placed => e.byUserId == o.customer.id,
        OrderStatus.accepted || OrderStatus.packed => roleOf(e.byUserId) == Role.shopkeeper,
        OrderStatus.cancelled =>
          e.byUserId == o.customer.id || roleOf(e.byUserId) == Role.shopkeeper,
        _ => e.byUserId == o.rider?.id,
      };
      if (!right) yield '${o.number} was ${e.status.name} by ${e.byUserId}';
    }
    if (o.isCounter) continue;

    final packed = o.timeOf(OrderStatus.packed) != null;
    if (packed && !o.allPacked) yield '${o.number} was closed before everything was in';
    if (o.status.isFailed && o.cancelReason.isEmpty) yield '${o.number} failed without a reason';
    if (o.status == OrderStatus.returned && o.comingBack != (o.backAt == null)) {
      yield '${o.number} is neither back nor on its way back';
    }
    if (o.pickupCode?.length != 4 || o.deliveryCode?.length != 4) yield '${o.number} has no codes';
    if (o.distanceKm < 0.5 || o.distanceKm > 12) yield '${o.number} goes ${o.distanceKm} km';
    if (o.riderPay != riderPayFor(db.shop, o.distanceKm) || o.riderPay != o.riderPay.round()) {
      yield '${o.number} pays the rider ${o.riderPay}';
    }
    if (o.rating case final r?) {
      final delivered = o.timeOf(OrderStatus.delivered);
      if (delivered == null || r.at.isBefore(delivered) || r.at.isAfter(now)) {
        yield '${o.number} was rated at ${r.at}';
      }
    }
    if (o.slot case final slot? when o.isScheduled) {
      if (slot.start.hour.isOdd || slot.end.difference(slot.start).inHours != 2) {
        yield '${o.number} has an odd window';
      }
      if (slot.start.difference(o.createdAt).inMinutes < 60) yield '${o.number} is too soon';
      final arrived = o.timeOf(OrderStatus.arrived);
      if (arrived != null && (arrived.isBefore(slot.start) || arrived.isAfter(slot.end))) {
        yield '${o.number} came at $arrived, planned for ${slot.start}';
      }
    }
  }
}

Iterable<String> _money(Db db, DateTime now) sync* {
  final want = <(String, String, LedgerKind), int>{};
  final kept = {
    for (final e in db.all(Col.ledger))
      if (e.title.startsWith('Change from ')) e.title.split(' ').last: e.amount,
  };
  if (kept.isEmpty) yield 'nobody ever had to wait for change';
  for (final o in db.all(Col.orders)) {
    void add(String userId, LedgerKind kind, int amount) {
      if (amount != 0) want[(o.id, userId, kind)] = amount;
    }

    if (Money.sum(o.refunds.map((r) => r.amount)) != o.refunded) {
      yield '${o.number} does not say how ${o.refunded} went back';
    }
    for (final r in o.refunds) {
      final by = db.find(Col.users, r.byUserId);
      if (by?.name != r.byName) yield '${o.number} was refunded by ${r.byName}';
      if (r.reason.isEmpty) yield '${o.number} was refunded without a reason';
      if (r.at.isBefore(o.events.last.at) || r.at.isAfter(now)) {
        yield '${o.number} was refunded at ${r.at}';
      }
    }
    final b = o.bill, me = o.customer.id;
    final goods = b.subtotal - b.couponOff - b.pointsOff;
    final done = o.status == OrderStatus.delivered;
    if (o.isCounter) {
      if (me.isNotEmpty && done) add(me, LedgerKind.points, pointsFor(goods, db.shop));
      continue;
    }
    // Somebody paid with a big note, and the rider had no change.
    final over = Money(kept[o.number] ?? 0);
    if (!over.isZero && (!done || o.payMethod != PayMethod.cash || o.payWith != b.payable + over)) {
      yield '${o.number} got $over in change from ${o.payWith}';
    }
    add(me, LedgerKind.wallet, (o.refunded - b.walletUsed + over).minor);
    add(me, LedgerKind.points, switch (o.status) {
      OrderStatus.delivered => pointsFor(goods, db.shop) - b.pointsUsed,
      OrderStatus.cancelled || OrderStatus.returned => 0,
      _ => -b.pointsUsed,
    });
    if (o.status.isFailed && o.refunded != b.walletUsed && o.payStatus != PayStatus.refunded) {
      yield '${o.number} failed and gave back ${o.refunded}';
    }
    if (o.rider case final rider?) {
      if (done) add(rider.id, LedgerKind.earning, (o.riderPay + b.tip).minor);
      if (o.status == OrderStatus.returned) add(rider.id, LedgerKind.earning, o.riderPay.minor);
      if (done && o.payMethod == PayMethod.cash) {
        add(rider.id, LedgerKind.cash, (b.payable + over).minor);
      }
    }
    final settled = o.payStatus == PayStatus.paid || o.payStatus == PayStatus.refunded;
    if (done && !settled) yield '${o.number} was delivered without being paid';
  }

  final have = <(String, String, LedgerKind), int>{};
  final running = <(String, LedgerKind), int>{};
  final entries = db.all(Col.ledger).toList();
  final order = [for (var i = 0; i < entries.length; i++) i]
    ..sort((a, b) {
      final byTime = entries[a].at.compareTo(entries[b].at);
      return byTime == 0 ? a - b : byTime;
    });
  for (final e in order.map((i) => entries[i])) {
    if (e.at.isAfter(now) || e.amount == 0) yield 'odd entry ${e.toJson()}';
    if ((e.paidBy != null) != (e.kind == LedgerKind.earning && e.amount < 0)) {
      yield '${e.title} at ${e.at} does not say how, or should not';
    }
    if (e.orderId case final id?) {
      have.update((id, e.userId, e.kind), (n) => n + e.amount, ifAbsent: () => e.amount);
      final o = db.get(Col.orders, id);
      if (e.at.isBefore(o.createdAt)) yield '${e.title} came before the order';
      if (!e.title.contains(o.number)) yield '${e.title} belongs to ${o.number}';
    }
    final key = (e.userId, e.kind);
    final left = running.update(key, (n) => n + e.amount, ifAbsent: () => e.amount);
    if (left < 0) yield '${e.userId} is at $left ${e.kind.name} after ${e.title}';
  }
  have.removeWhere((_, n) => n == 0);
  for (final key in {...want.keys, ...have.keys}) {
    if (want[key] != have[key]) yield '$key should be ${want[key]} and is ${have[key]}';
  }
}

Iterable<String> _references(Db db, DateTime now) sync* {
  AppUser? person(String? id) => db.find(Col.users, id);
  bool isRole(String? id, Role role) => person(id)?.role == role;
  bool sold(String id) => db.find(Col.products, id) != null;
  bool hasPatient(String userId, String id) =>
      id.isEmpty || person(userId)!.patients.any((p) => p.id == id);

  for (final u in db.all(Col.users)) {
    if (u.createdAt.isAfter(now)) yield '${u.name} joins later';
    if (u.favourites.any((id) => !sold(id))) yield '${u.name} likes something unknown';
    if (u.referredBy != null && !isRole(u.referredBy, Role.customer)) yield '${u.name} came alone';
    if ((u.role == Role.rider) != (u.rider != null)) yield '${u.name} is half a rider';
  }
  for (final a in db.all(Col.addresses)) {
    if (!isRole(a.userId, Role.customer)) yield '${a.id} belongs to nobody';
    if (!db.shop.delivers(a.at)) yield '${a.id} is too far away';
  }
  for (final o in db.all(Col.orders)) {
    if (o.isCounter && o.customer.id.isEmpty) continue;
    final customer = person(o.customer.id);
    if (customer?.role != Role.customer) yield '${o.number} was placed by nobody';
    if (customer != null && customer.createdAt.isAfter(o.createdAt)) {
      yield '${o.number} was placed before ${customer.name} joined';
    }
    if (o.isCounter) continue;
    if (db.find(Col.addresses, o.address?.id)?.userId != o.customer.id) {
      yield '${o.number} goes to a strange address';
    }
    if (o.rider != null && !isRole(o.rider!.id, Role.rider)) yield '${o.number} has a fake rider';
    if (o.declinedBy.any((id) => !isRole(id, Role.rider))) yield '${o.number} was declined oddly';
  }
  for (final r in db.all(Col.reviews)) {
    final got = db
        .all(Col.orders)
        .where((o) => o.customer.id == r.userId && o.status == OrderStatus.delivered)
        .where((o) => o.lines.any((l) => l.productId == r.productId))
        .any((o) => o.timeOf(OrderStatus.delivered)!.isBefore(r.createdAt));
    if (!got) yield '${r.userName} reviewed ${r.productId} without having it';
    if (r.userName != person(r.userId)?.name) yield '${r.id} is signed ${r.userName}';
    if (r.createdAt.isAfter(now)) yield '${r.id} is from the future';
  }
  for (final p in db.all(Col.prescriptions)) {
    if (!isRole(p.userId, Role.customer)) yield '${p.id} belongs to nobody';
    if (p.suggested.any((i) => !sold(i.productId))) yield '${p.id} suggests something unknown';
  }
  for (final r in db.all(Col.reminders)) {
    if (!isRole(r.userId, Role.customer)) yield '${r.id} reminds nobody';
    if (!hasPatient(r.userId, r.patientId)) yield '${r.id} is for a stranger';
    if (r.productId != null && !sold(r.productId!)) yield '${r.id} is for something unknown';
  }
  for (final d in db.all(Col.doses)) {
    final r = db.find(Col.reminders, d.reminderId);
    if (r == null || r.userId != d.userId || !r.dosesOn(d.dueAt).contains(d.dueAt)) {
      yield '${d.id} was never due';
    }
    if (d.dueAt.isAfter(now) || d.at.isAfter(now) || d.at.isBefore(d.dueAt)) {
      yield '${d.id} was logged at ${d.at}';
    }
  }
  for (final r in db.all(Col.refills)) {
    if (!isRole(r.userId, Role.customer)) yield '${r.id} belongs to nobody';
    if (r.items.isEmpty || r.items.any((i) => !sold(i.productId))) yield '${r.id} is unusable';
  }
  for (final t in db.all(Col.threads)) {
    if (person(t.customerId)?.name != t.customerName) yield '${t.id} was opened by nobody';
    final team = t.isForPharmacist ? Role.shopkeeper : Role.support;
    if (t.agentId != null && !isRole(t.agentId, team)) yield '${t.id} has a fake agent';
    final o = t.orderId == null ? null : db.find(Col.orders, t.orderId);
    if (t.orderId != null && o?.number != t.orderNumber) yield '${t.id} is about no order';
    if (t.kind == ThreadKind.support && !t.members.contains(t.customerId)) {
      yield '${t.id} is hidden from ${t.customerName}';
    }
    if (t.messages.isEmpty && t.kind == ThreadKind.support) yield '${t.id} is empty';
    DateTime? last;
    for (final m in t.messages) {
      if (m.at.isAfter(now) || (last != null && m.at.isBefore(last))) yield '${m.id} is at ${m.at}';
      last = m.at;
      final who = person(m.senderId);
      if (who?.role != m.senderRole || who?.name != m.senderName) yield '${m.id} is by nobody';
      if (m.text.trim().isEmpty && m.photo == null) yield '${m.id} says nothing';
    }
  }
  for (final e in db.all(Col.ledger)) {
    final role = person(e.userId)?.role;
    final right = switch (e.kind) {
      LedgerKind.wallet || LedgerKind.points => Role.customer,
      LedgerKind.cash || LedgerKind.earning => Role.rider,
    };
    if (role != right) yield '${e.title} is on the account of ${e.userId}';
  }
  for (final a in db.all(Col.audit)) {
    final who = person(a.actorId);
    if (who?.role != a.actorRole || who?.name != a.actorName) yield '${a.action} was nobody';
    if (a.at.isAfter(now)) yield '${a.action} is from the future';
  }
  for (final p in db.all(Col.purchases)) {
    if (p.createdAt.isAfter(now) || (p.arrivedAt?.isAfter(now) ?? false)) {
      yield '${p.number} is from the future';
    }
    for (final l in p.lines) {
      final product = db.find(Col.products, l.productId);
      if (product?.name != l.name || product?.pack != l.pack) yield '${p.number} has no ${l.name}';
    }
  }
  DayClose? last;
  for (final c in db.all(Col.dayCloses)) {
    final day = c.id;
    if (c.id != DayClose.idOf(dayOf(c.at)) || !c.at.isBefore(now)) yield '$day was at ${c.at}';
    if (c.counted.isNegative || c.opening.isNegative) yield '$day has less than nothing';
    if (!c.difference.isZero && c.note.isEmpty) yield '$day does not fit: ${c.verdict}';
    if (last != null && !c.day.isAfter(last.day)) yield '$day was counted twice';
    final due = drawerSince(
      [?last],
      shop: db.shop,
      orders: db.all(Col.orders),
      ledger: db.all(Col.ledger),
      now: c.at,
      until: c.at,
      opening: c.opening,
    );
    if (due.expected != c.expected) yield '$day should hold ${due.expected}, not ${c.expected}';
    if (last != null && c.opening != last.counted && !c.note.contains('bank')) {
      yield '$day starts with ${c.opening} after ${last.counted}';
    }
    last = c;
  }
}

Iterable<String> _prescriptions(Db db, DateTime now) sync* {
  for (final o in db.all(Col.orders)) {
    final missing = missingForRegister(
      o.lines,
      patient: o.patientName,
      doctor: o.doctorName,
      doctorAddress: o.doctorAddress,
    );
    if (o.status == OrderStatus.delivered && missing != null) yield '${o.number}: $missing';
    if (o.isCounter) continue; // The shopkeeper looks at the paper one.
    final rx = db.find(Col.prescriptions, o.prescriptionId);
    if (!o.needsRx) continue;
    if (rx == null || rx.userId != o.customer.id) {
      yield '${o.number} needs a prescription';
      continue;
    }
    if (rx.createdAt.isAfter(o.createdAt)) yield '${o.number} came before its prescription';
    final accepted = o.timeOf(OrderStatus.accepted);
    if (accepted == null) continue;
    // A second look, for a later order, moves the time. Only the latest order can tell.
    final isLatest = db
        .all(Col.orders)
        .where((x) => x.prescriptionId == rx.id)
        .every((x) => !x.createdAt.isAfter(o.createdAt));
    if (rx.status != RxStatus.approved || isLatest && rx.reviewedAt!.isAfter(accepted)) {
      yield '${o.number} was accepted before the prescription was';
    }
    if (rx.validUntil!.isBefore(o.createdAt)) yield '${o.number} has an old prescription';
    for (final l in o.lines.where((l) => l.needsRx)) {
      final isOn = rx.lists(l.productId, (id) => db.find(Col.products, id));
      if (!isOn) yield '${o.number} has ${l.name}, which is not on its prescription';
    }
    if (rx.onceOnly && !o.status.isFailed && rx.usedOn != o.number) {
      yield '${o.number} came after ${rx.usedOn} on the same prescription';
    }
  }
  for (final p in db.all(Col.prescriptions)) {
    if (p.photos.isEmpty) yield '${p.id} has no photo';
    // Either one of the three samples, or a paper that says what the record says.
    if (p.photos.any(
      (f) =>
          f.startsWith('sample:') &&
          !samplePrescriptions.containsKey(f) &&
          !(f.startsWith('sample:${p.doctorName}|') &&
              {
                for (final i in p.suggested) i.productId,
                ...p.covers,
              }.every((id) => f.contains(db.get(Col.products, id).salt))),
    )) {
      yield '${p.id} has a photo of something else';
    }
    if (p.createdAt.isAfter(now) || (p.reviewedAt?.isBefore(p.createdAt) ?? false)) {
      yield '${p.id} has odd times';
    }
    if ((p.status == RxStatus.pending) != (p.reviewedAt == null)) yield '${p.id} is half checked';
    if (p.status == RxStatus.rejected && p.reviewNote.length < 20) yield '${p.id} says no reason';
  }
}

/// Screens with an id at the end of their address, and what the id stands for.
final _detailScreens = <String, Col<Entity>>{
  Paths.category(''): Col.categories,
  Paths.product(''): Col.products,
  Paths.customerOrder(''): Col.orders,
  Paths.customerPrescription(''): Col.prescriptions,
  Paths.reminder(''): Col.reminders,
  Paths.refill(''): Col.refills,
  Paths.shopOrder(''): Col.orders,
  Paths.shopPrescription(''): Col.prescriptions,
  Paths.shopProduct(''): Col.products,
  Paths.riderJob(''): Col.orders,
  Paths.adminOrder(''): Col.orders,
  Paths.adminPerson(''): Col.users,
  Paths.supportTicket(''): Col.threads,
  Paths.supportOrder(''): Col.orders,
  Paths.supportPerson(''): Col.users,
  Paths.chat(''): Col.threads,
};

const _plainScreens = {
  Paths.customerHome,
  Paths.customerWallet,
  Paths.customerPrescriptions,
  Paths.reminders,
  Paths.offers,
  Paths.help,
  Paths.shopHome,
  Paths.shopOrders,
  Paths.shopStock,
  Paths.shopPrescriptions,
  Paths.riderHome,
  Paths.riderEarnings,
  Paths.riderTrips,
  Paths.adminHome,
  Paths.adminPeople,
  Paths.supportHome,
};

Iterable<String> _notices(Db db, DateTime now) sync* {
  for (final n in db.all(Col.notices)) {
    final reader = db.find(Col.users, n.userId);
    if (reader == null) {
      yield '"${n.title}" is for nobody';
      continue;
    }
    if (n.title.isEmpty || n.at.isAfter(now)) yield '"${n.title}" is from ${n.at}';
    if (n.route.isEmpty) continue;
    if (!Paths.allowed(reader.role, n.route)) yield '${reader.name} may not open ${n.route}';
    if (_plainScreens.contains(n.route)) continue;
    final cut = n.route.lastIndexOf('/') + 1;
    final col = _detailScreens[n.route.substring(0, cut)];
    if (col == null || db.find<Entity>(col, n.route.substring(cut)) == null) {
      yield '"${n.title}" leads nowhere: ${n.route}';
    }
  }
}

Iterable<String> _counts(Db db, DateTime now) sync* {
  final orders = db.all(Col.orders);
  final numbers = [for (final o in orders) int.parse(o.number.substring(2))]..sort();
  if (numbers.toSet().length != numbers.length) yield 'an order number was used twice';
  if (numbers.last != db.counters['order']) yield 'the next order would not follow on';
  final byTime = orders.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  if ([for (final o in byTime) int.parse(o.number.substring(2))].join() != numbers.join()) {
    yield 'order numbers do not follow the clock';
  }

  double average(Iterable<int> stars) =>
      stars.isEmpty ? 0 : stars.fold(0, (t, s) => t + s) / stars.length;
  final before = {for (final p in demoProducts(now)) p.id: p.sold};
  for (final p in db.all(Col.products)) {
    var sold = before[p.id]!;
    for (final o in orders.where((o) => o.status == OrderStatus.delivered)) {
      for (final b in o.lines.where((l) => l.productId == p.id).expand((l) => l.batches)) {
        sold += b.qty - b.back;
      }
    }
    if (p.sold != sold) yield '${p.name} sold $sold, not ${p.sold}';
    final stars = [
      for (final r in db.all(Col.reviews))
        if (r.productId == p.id && !r.hidden) r.stars,
    ];
    if (p.ratingCount != stars.length || (p.rating - average(stars)).abs() > 1e-9) {
      yield '${p.name} is rated ${p.rating} by ${p.ratingCount}';
    }
  }
  for (final c in db.all(Col.coupons)) {
    final used = orders.where((o) => o.bill.couponCode == c.code && !o.status.isFailed).length;
    if (c.used != used) yield '${c.code} was used $used times, not ${c.used}';
  }
  for (final u in db.all(Col.users).where((u) => u.role == Role.rider)) {
    final stars = [
      for (final o in orders)
        if (o.rider?.id == u.id && o.rating != null && o.rating!.riderStars > 0)
          o.rating!.riderStars,
    ];
    if (u.rider!.ratingCount != stars.length || (u.rider!.rating - average(stars)).abs() > 1e-9) {
      yield '${u.name} is rated ${u.rider!.rating} by ${u.rider!.ratingCount}';
    }
  }
}

void main() {
  late int firstBuild;
  setUpAll(() {
    final watch = Stopwatch()..start();
    buildDemoWorld(_evening);
    firstBuild = watch.elapsedMilliseconds;
  });

  _moments.forEach((when, moment) {
    final (now, seed) = moment;
    group(when, () {
      late DemoWorld world;
      late Db db;
      late Engine engine;
      setUpAll(() {
        world = buildDemoWorld(now, seed: seed);
        db = world.db;
        engine = Engine(
          db: db,
          vault: world.vault,
          clock: () => now,
          random: Random(1),
          passwords: const Passwords(rounds: 1),
          planner: demoPlanner,
          testMoney: true,
        );
      });

      _books.forEach((what, check) {
        test(what, () => expect(check(db, now).toList(), isEmpty));
      });

      test('there is work waiting for everyone', () {
        final open = db.all(Col.orders).where((o) => o.status.isOpen);
        List<Order> at(OrderStatus s) => [
          for (final o in open)
            if (o.status == s) o,
        ];
        expect(open, hasLength(6));

        final placed = at(OrderStatus.placed);
        expect(placed, hasLength(2));
        final rx = [for (final o in placed) db.find(Col.prescriptions, o.prescriptionId)?.status];
        expect(rx.where((s) => s == RxStatus.pending), hasLength(1));
        for (final o in placed) {
          expect(now.difference(o.createdAt).inMinutes, lessThan(10));
        }

        final accepted = at(OrderStatus.accepted).single;
        expect(accepted.packedCount, inExclusiveRange(0, accepted.lines.length));

        final packed = at(OrderStatus.packed).single;
        expect((packed.rider, packed.byPhone), (null, true));

        final riding = at(OrderStatus.pickedUp);
        expect(riding, hasLength(2));
        expect(riding.map((o) => o.customer.id), contains(demoCustomerId));
        expect({for (final o in riding) o.rider!.id}, {...demoOtherRiders.take(2)});
        for (final o in riding) {
          final left = o.riderAt!.kmTo(o.address!.at), all = db.shop.at.kmTo(o.address!.at);
          expect(left / all, inInclusiveRange(0.2, 0.95), reason: 'somewhere on the way');
          expect(o.eta!.isAfter(now), isTrue);
        }

        final santhosh = db.get(Col.users, demoRiderId);
        expect(santhosh.rider!.online, isTrue);
        expect(santhosh.rider!.at!.kmTo(db.shop.at), lessThan(0.1), reason: 'outside the shop');
        expect(open.where((o) => o.rider?.id == demoRiderId), isEmpty);
        final seen = engine.snapshot((id: demoRiderId, role: Role.rider));
        final his = Db()..apply(seen);
        expect(his.all(Col.orders).where((o) => o.isOpenJob), isNotEmpty);

        final waiting = db.all(Col.users).where((u) => u.status == UserStatus.pending);
        expect({for (final u in waiting) u.role}, {Role.rider, Role.shopkeeper});
        final tickets = db.all(Col.threads).where((t) => t.kind == ThreadKind.support);
        final asked = tickets.where((t) => t.status == TicketStatus.open);
        expect({for (final t in asked) t.isForPharmacist}, {true, false}, reason: 'one for each');

        final coming = onTheWay(db.all(Col.purchases)).keys;
        final low = [
          for (final p in db.all(Col.products))
            if (p.isLowOn(now)) p.id,
        ];
        expect(low, containsAll(coming), reason: 'ordered without need');
        expect(low.length, greaterThan(coming.length), reason: 'there is something left to buy');
        final boxes = db.all(Col.purchases);
        expect(boxes.where((p) => p.missing.isNotEmpty), hasLength(1));

        final counts = db.all(Col.dayCloses);
        expect(
          counts.last.day,
          DateTime(now.year, now.month, now.day - 1),
          reason: 'not yet today',
        );
        expect(counts.length, greaterThan(40));
        final [short] = [...counts.where((c) => !c.difference.isZero)];
        expect(short.verdict, '₹20 short');
        expect(counts.where((c) => c.note.contains('bank')), isNotEmpty);
      });

      test('an order can be placed and delivered right away', () {
        expect(db.shop.openOn(now), isTrue);
        final slots = slotsFrom(db.shop, now);
        expect(slots, isNotEmpty);
        expect(slots.first.start.difference(now).inMinutes, greaterThanOrEqualTo(60));

        String place(DeliverySlot slot) {
          final draft = OrderDraft(
            items: const [CartItem(productId: 'ors-orange', qty: 2)],
            addressId: 'adr_home',
            slot: slot,
            payMethod: PayMethod.cash,
          );
          return asJson(engine.run(demoCustomerId, 'placeOrder', draft.toJson())).str('id');
        }

        final last = db.counters['order']!;
        final later = place(slots.first);
        final id = place(DeliverySlot(kind: SlotKind.express, start: now, end: now));
        Order o() => db.get(Col.orders, id);
        expect(o().number, 'P-${last + 2}');
        engine
          ..run(demoShopkeeperId, 'acceptOrder', {'id': id})
          ..run(demoShopkeeperId, 'setLinePacked', {
            'id': id,
            'productId': 'ors-orange',
            'packed': true,
          })
          ..run(demoShopkeeperId, 'packOrder', {'id': id})
          ..run(demoRiderId, 'takeJob', {'id': id})
          ..run(demoRiderId, 'pickUp', {'id': id, 'code': o().pickupCode})
          ..run(demoRiderId, 'arrive', {'id': id})
          ..run(demoRiderId, 'deliver', {'id': id, 'code': o().deliveryCode})
          ..run(demoCustomerId, 'cancelOrder', {'id': later, 'reason': 'Just trying'});
        expect(o().status, OrderStatus.delivered);
        _books.forEach((what, check) => expect(check(db, now).toList(), isEmpty, reason: what));
      });

      test('the medicine reminders have a dose left today', () {
        final mine = db.all(Col.reminders).where((r) => r.userId == demoCustomerId);
        final due = [for (final r in mine) ...r.dosesOn(now)];
        final logged = {for (final d in db.all(Col.doses)) (d.dueAt, d.reminderId)};
        expect(due.length, greaterThanOrEqualTo(4));
        final open = [
          for (final r in mine)
            for (final at in r.dosesOn(now))
              if (!logged.contains((at, r.id))) at,
        ];
        expect(open, isNotEmpty);
        expect(due.where((t) => t.isAfter(now)), everyElement(isIn(open)));
      });
    });
  });

  group('the demo shop', () {
    final now = _evening;
    late DemoWorld world;
    late Db db;
    setUpAll(() {
      world = buildDemoWorld(now);
      db = world.db;
    });
    Engine engine() => Engine(
      db: db,
      vault: world.vault,
      clock: () => now,
      passwords: const Passwords(rounds: 1),
      planner: demoPlanner,
    );

    test('has one account for each role, and everyone can sign in', () {
      demoLogins.forEach((role, phone) {
        final user = engine().signIn(phone, demoPassword);
        expect(user.role, role);
        expect(user.status, UserStatus.active);
      });
      final users = db.all(Col.users).toList();
      for (final u in users) {
        expect(engine().signIn(u.phone, demoPassword).id, u.id);
        expect(u.phone, matches(r'^\d{5} \d{5}$'));
        expect(isDemoPhone(u.phone), isTrue, reason: 'nobody real may be behind ${u.phone}');
        expect(u.email ?? '', anyOf(isEmpty, endsWith('@example.com')));
      }
      expect({for (final u in users) u.phone}, hasLength(users.length));
      expect(isDemoPhone(db.shop.phone) && isDemoPhone(db.shop.whatsapp), isTrue);

      List<Role> accounts(UserStatus status) => [
        for (final a in world.accounts)
          if (a.status == status) a.role,
      ];
      expect(accounts(UserStatus.active), [...demoLogins.keys, Role.rider]);
      expect(accounts(UserStatus.pending), unorderedEquals([Role.rider, Role.shopkeeper]));
    });

    test('keeps to the rules of the shop', () {
      final s = db.shop;
      expect(s.at.kmTo(const GeoPoint(12.9719, 77.6412)), lessThan(1));
      expect(s.licenceNo, contains('DEMO'));
      expect(s.gstin, contains('DEMO'));
      expect(
        [s.deliveryFee, s.freeDeliveryAbove, s.expressFee, s.handlingFee, s.riderBase],
        [Money.of(25), Money.of(299), Money.of(15), Money.of(5), Money.of(25)],
      );
      expect(
        [s.riderPerKm, s.pointValue, s.referralReward],
        [Money.of(7), Money.of(1), Money.of(50)],
      );
      expect((s.radiusKm, s.pointsPer100), (8, 2));
    });

    test('has a main customer with something on every screen', () {
      final me = db.get(Col.users, demoCustomerId);
      final homes = db.all(Col.addresses).where((a) => a.userId == me.id).toList();
      expect(homes, hasLength(3));
      for (final a in homes) {
        expect(a.at.kmTo(db.shop.at), lessThan(6));
      }
      expect(me.patients, hasLength(3));
      expect(me.patients.where((p) => p.allergies.isNotEmpty), isNotEmpty);
      expect(me.patients.where((p) => p.conditions.isNotEmpty), isNotEmpty);
      expect(me.favourites.length, greaterThanOrEqualTo(3));
      expect(balanceOf(db, me.id, LedgerKind.wallet), greaterThan(10000));
      expect(balanceOf(db, me.id, LedgerKind.points), greaterThan(20));

      final rx = db.all(Col.prescriptions).where((p) => p.userId == me.id).toList();
      final byStatus = {for (final p in rx) p.status: p};
      expect(rx, hasLength(3));
      expect(byStatus.keys, unorderedEquals(RxStatus.values));
      expect({for (final p in rx) ...p.photos}, {'sample:1', 'sample:2', 'sample:3'});
      expect(byStatus[RxStatus.approved]!.suggested, isNotEmpty);
      expect(byStatus[RxStatus.approved]!.usableOn(now), isTrue);
      expect(byStatus[RxStatus.rejected]!.reviewNote, contains('photo'));

      expect(db.all(Col.reminders).where((r) => r.userId == me.id), hasLength(4));
      final doses = db.all(Col.doses).toList();
      final skipped = doses.where((d) => d.state == DoseState.skipped).length;
      expect(skipped, greaterThan(1));
      expect(skipped / doses.length, lessThan(0.2));
      expect(doses.map((d) => dayOf(d.dueAt)).toSet().length, greaterThanOrEqualTo(20));

      final refills = db.all(Col.refills).where((r) => r.userId == me.id).toList();
      expect(refills, hasLength(2));
      final soon = refills.map((r) => r.nextOn.difference(now).inHours / 24).reduce(min);
      expect(soon, inExclusiveRange(1, 5));

      final mine = db.all(Col.threads).where((t) => t.customerId == me.id).toList();
      expect(mine.where((t) => t.kind == ThreadKind.order).single.messages.length, greaterThan(3));
      final asked = mine.where((t) => t.isForPharmacist).single;
      expect(asked.messages[1].productId, isNotNull, reason: 'answered with a product');
      final ticket = mine.where((t) => t.kind == ThreadKind.support && t != asked).single;
      expect(ticket.status, TicketStatus.resolved);
      expect(ticket.messages.length, greaterThan(3));
      expect(ticket.agentId, demoSupportId);

      final unread = db.all(Col.notices).where((n) => n.userId == me.id && !n.read);
      expect(unread.length, inInclusiveRange(1, 6));
    });

    test('keeps one default address for every customer', () {
      final homes = <String, int>{};
      for (final a in db.all(Col.addresses)) {
        homes.update(a.userId, (n) => a.isDefault ? n + 1 : n, ifAbsent: () => a.isDefault ? 1 : 0);
      }
      final customers = db.all(Col.users).where((u) => u.role == Role.customer);
      expect(homes, {for (final u in customers) u.id: 1});
      expect(demoNeighbours.length, inInclusiveRange(10, 12));
      expect(customers.length, demoNeighbours.length + 1);
    });

    test('has a month and a half of lively history', () {
      final perDay = <DateTime, int>{};
      final all = db.all(Col.orders).where((o) => !o.status.isOpen).toList();
      for (final o in all) {
        perDay.update(dayOf(o.createdAt), (n) => n + 1, ifAbsent: () => 1);
      }
      expect(perDay.length, inInclusiveRange(45, 46));
      final whole = {...perDay}..remove(dayOf(now));
      expect(whole.values.reduce(min), greaterThanOrEqualTo(4));
      expect(whole.values.reduce(max), lessThanOrEqualTo(18));
      double mean(Iterable<int> n) => n.fold(0, (t, x) => t + x) / n.length;
      expect(mean(whole.values), inInclusiveRange(6, 14));
      bool weekend(DateTime d) => d.weekday >= DateTime.saturday;
      expect(
        mean([
          for (final e in whole.entries)
            if (weekend(e.key)) e.value,
        ]),
        greaterThan(
          mean([
                for (final e in whole.entries)
                  if (!weekend(e.key)) e.value,
              ]) +
              1,
        ),
      );
      int between(int from, int to) =>
          all.where((o) => o.createdAt.hour >= from && o.createdAt.hour < to).length;
      expect(between(17, 21), greaterThan(between(9, 13) * 1.3));

      int count(bool Function(Order) test) => all.where(test).length;
      expect(count((o) => o.isCounter) / all.length, inInclusiveRange(0.15, 0.45));
      expect(count((o) => o.byPhone) / all.length, inInclusiveRange(0.02, 0.2));
      expect(count((o) => o.status == OrderStatus.cancelled), inInclusiveRange(4, 20));
      expect(count((o) => o.status == OrderStatus.returned), inInclusiveRange(2, 3));
      expect(count((o) => o.rating != null) / count((o) => !o.isCounter), greaterThan(0.4));
      expect(count((o) => o.isScheduled), greaterThan(40));
      expect(count((o) => o.bill.couponCode != null), greaterThan(10));
      expect({for (final o in all) o.payMethod}, PayMethod.values.toSet());

      for (final id in [demoRiderId, ...demoOtherRiders.take(2)]) {
        expect(count((o) => o.rider?.id == id), greaterThan(30));
        expect(db.get(Col.users, id).rider!.rating, inInclusiveRange(4, 5));
        // Settled every few days: something is due today, but not weeks of it.
        expect(balanceOf(db, id, LedgerKind.cash), inExclusiveRange(0, 500000));
        expect(balanceOf(db, id, LedgerKind.earning), inExclusiveRange(0, 500000));
      }
    });

    test('keeps the register that the drug inspector asks for', () {
      List<RxSale> register([Schedule? only]) =>
          rxRegister(db.all(Col.orders), from: DateTime(2026, 11), to: now, only: only);
      expect(register().length, greaterThan(50));
      final h1 = register(Schedule.h1);
      expect({for (final s in h1) s.line.productId}, {'cefixime-200'});
      expect({for (final s in h1) s.order.doctorAddress}.length, greaterThan(1));
    });

    test('earns something on its goods', () {
      final all = earnedOn(db.all(Col.orders));
      expect(all.known, inInclusiveRange(100, all.orders - 50));
      expect(all.cost.minor / all.sales.minor, inInclusiveRange(0.6, 0.85));
      for (final p in db.all(Col.products)) {
        final words = leftWords(p.price, cost: p.lastCost!, gstPercent: p.gstPercent);
        expect(words, startsWith('Leaves ₹'), reason: p.name);
      }
    });

    test('has reviews that sound like different people', () {
      final reviews = db.all(Col.reviews).toList();
      expect(reviews.length, inInclusiveRange(50, 75));
      expect({for (final r in reviews) r.text}, hasLength(reviews.length));
      expect({for (final r in reviews) r.stars}, {1, 2, 3, 4, 5});
      expect(reviews.map((r) => r.text.length).reduce(max), lessThan(90));
      expect(reviews.where((r) => r.hidden), hasLength(1));
      expect([
        for (final r in reviews)
          if (!db.get(Col.products, r.productId).mayPromote) r.text,
      ], isEmpty);
    });

    test('is written in plain words', () {
      final text = jsonEncode(db.toJson());
      expect(text, isNot(contains('—')));
      expect('!'.allMatches(text).length, lessThan(5));
    });

    test('has records that the app itself would accept', () {
      final e = engine();
      e.run(demoAdminId, 'saveSettings', db.shop.toJson());
      for (final a in db.all(Col.addresses).toList()) {
        e.run(a.userId, 'saveAddress', a.toJson());
        expect(db.get(Col.addresses, a.id).toJson(), a.toJson());
      }
      for (final u in db.all(Col.users).toList()) {
        for (final p in u.patients) {
          e.run(u.id, 'savePatient', p.toJson());
        }
        expect(db.get(Col.users, u.id).patients.length, u.patients.length);
      }
      for (final r in db.all(Col.reminders).toList()) {
        e.run(r.userId, 'saveReminder', r.toJson());
      }
      for (final r in db.all(Col.refills).toList()) {
        e.run(r.userId, 'saveRefill', r.toJson());
      }
      final awaited = db.all(Col.purchases).singleWhere((p) => !p.hasArrived);
      e.run(demoShopkeeperId, 'savePurchase', awaited.toJson());
      expect(db.get(Col.purchases, awaited.id).toJson(), awaited.toJson());
      final next = e.run(demoShopkeeperId, 'savePurchase', {...awaited.toJson(), 'id': ''});
      expect(asJson(next)['number'], 'S-119');
    });
  });

  group('the roads', () {
    test('are real ones to every address', () {
      final addresses = demoAddresses();
      expect(addresses.where((a) => a.userId == demoCustomerId), hasLength(3));
      expect(addresses.length, greaterThanOrEqualTo(9));
      for (final a in addresses) {
        final road = demoPlanner(demoShopAt, a.at);
        expect(road.length, inInclusiveRange(10, 60), reason: a.id);
        expect(road.first, demoShopAt);
        expect(road.last, a.at);
        expect(road, isNot(streetPath(demoShopAt, a.at)));
        final straight = demoShopAt.kmTo(a.at);
        expect(pathKm(road) / straight, inInclusiveRange(1, 2.6), reason: a.id);
        for (final p in road) {
          expect(p.lat, closeTo(double.parse(p.lat.toStringAsFixed(5)), 1e-9));
          expect(p.kmTo(demoShopAt), lessThan(9));
        }
      }
    });

    test('also serve a pin a few steps away, and nobody further off', () {
      final home = demoAddresses().first;
      final near = GeoPoint(home.at.lat + 0.0004, home.at.lng);
      expect(near.kmTo(home.at), lessThan(0.06));
      final road = demoPlanner(demoShopAt, near);
      expect(road.last, near);
      expect(road.take(road.length - 1), demoPlanner(demoShopAt, home.at));

      final far = GeoPoint(home.at.lat + 0.0007, home.at.lng);
      expect(far.kmTo(home.at), greaterThan(0.06));
      expect(demoPlanner(demoShopAt, far), streetPath(demoShopAt, far));
      final elsewhere = GeoPoint(demoShopAt.lat + 0.01, demoShopAt.lng);
      expect(demoPlanner(elsewhere, home.at), streetPath(elsewhere, home.at));
    });
  });

  test('an hour of play later the books still balance', () {
    var time = _evening;
    final world = buildDemoWorld(time);
    final db = world.db;
    final known = {for (final e in db.all(Col.ledger)) e.id};
    Set<String> titles(bool Function(LedgerEntry) test) => {
      for (final e in db.all(Col.ledger).where(test)) e.title.replaceAll(RegExp(r'P-\d+'), 'P'),
    };
    final before = titles((e) => true);
    final pilot = DemoAutopilot(
      Engine(db: db, vault: world.vault, clock: () => time, random: Random(3)),
      playing: () => Role.admin,
      random: Random(3),
    );
    for (var i = 0; i < 3600; i++) {
      time = time.add(const Duration(seconds: 1));
      pilot.step();
    }
    _books.forEach((what, check) => expect(check(db, time).toList(), isEmpty, reason: what));
    final fresh = titles((e) => !known.contains(e.id));
    expect(fresh, isNotEmpty);
    expect(before, containsAll(fresh), reason: 'the history is worded like new entries');
  });

  group('a demo nobody opened', () {
    const breaks = {
      'overnight': Duration(hours: 11),
      'for three days': Duration(days: 3, hours: 5),
      'for a month': Duration(days: 31),
      'for half a year': Duration(days: 180),
    };
    breaks.forEach((length, away) {
      late Db db;
      late DateTime now;

      setUp(() {
        db = Db.fromJson(jsonDecode(jsonEncode(buildDemoWorld(_evening).db.toJson())) as Json);
        now = _evening.add(away);
        carryOnDemo(db, now, seed: 3);
      });

      _books.forEach((what, check) {
        test('$length: $what', () => expect(check(db, now).toList(), isEmpty));
      });

      test('$length: has no gap and nothing left hanging', () {
        final before = {for (final o in buildDemoWorld(_evening).db.all(Col.orders)) o.id: o};
        final orders = db.all(Col.orders).toList();
        expect(orders.map((o) => o.id).toSet(), containsAll(before.keys));
        for (final o in orders) {
          expect(o.createdAt.isBefore(now), isTrue);
          expect(o.updatedAt.isAfter(now), isFalse, reason: o.number);
          if (o.status.isOpen) fail('${o.number} is still open');
        }
        // Every day of the last month and a half that lies in the break has sales.
        for (var day = 1; day < 45 && day < away.inDays; day++) {
          final date = DateTime(now.year, now.month, now.day - day);
          final sales = orders.where((o) => dayOf(o.createdAt) == date);
          expect(sales.length, greaterThan(3), reason: '$date');
        }
        final numbers = [for (final o in orders) int.parse(o.number.substring(2))];
        expect(numbers.toSet(), hasLength(numbers.length));
        expect(db.all(Col.doses).where((d) => d.dueAt.isAfter(_evening)), isNotEmpty);
      });
    });

    test('catches up once, however often it is opened', () {
      final db = buildDemoWorld(_evening).db;
      final night = DateTime(2026, 12, 28, 6);
      carryOnDemo(db, night);
      final text = jsonEncode(db.toJson());
      carryOnDemo(db, night.add(const Duration(minutes: 5)));
      expect(jsonEncode(db.toJson()), text);
    });

    test('is left alone when it was busy a moment ago', () {
      final db = buildDemoWorld(_evening).db;
      final text = jsonEncode(db.toJson());
      carryOnDemo(db, _evening.add(const Duration(hours: 2)));
      expect(jsonEncode(db.toJson()), text);
      // A clock that was set back is no reason to do anything either.
      carryOnDemo(db, _evening.subtract(const Duration(days: 9)));
      expect(jsonEncode(db.toJson()), text);
    });

    test('keeps what the person made', () {
      final db = buildDemoWorld(_evening).db;
      var clock = _evening;
      final engine = Engine(db: db, clock: () => clock, planner: demoPlanner, testMoney: true);
      Object? run(String userId, String method, Json args) => engine.run(userId, method, args);
      final home = db.all(Col.addresses).firstWhere((a) => a.userId == demoCustomerId);
      final placed = asJson(
        run(
          demoCustomerId,
          'placeOrder',
          OrderDraft(
            items: const [CartItem(productId: 'ors-orange', qty: 2)],
            addressId: home.id,
            slot: DeliverySlot(
              kind: SlotKind.express,
              start: clock,
              end: clock.add(const Duration(minutes: 30)),
            ),
            payMethod: PayMethod.cash,
          ).toJson(),
        ),
      ).str('id');
      run(demoAdminId, 'setUserStatus', {'id': 'usr_faizan', 'status': 'blocked'});
      final settings = db.shop.copyWith(deliveryFee: Money.of(40));
      run(demoAdminId, 'saveSettings', settings.toJson());
      run(demoShopkeeperId, 'setShopOpen', {'open': false});
      final products = {for (final p in db.all(Col.products)) p.id: p.price};
      final counted = db.all(Col.orders).length;

      clock = _evening.add(const Duration(days: 4));
      carryOnDemo(db, clock);
      expect(db.get(Col.orders, placed).status, OrderStatus.delivered);
      expect(db.shop.deliveryFee, Money.of(40));
      expect(db.shop.open, isFalse);
      expect(db.get(Col.users, 'usr_faizan').status, UserStatus.blocked);
      expect({for (final p in db.all(Col.products)) p.id: p.price}, products);
      // A shop that was left closed sold nothing.
      expect(db.all(Col.orders).length, counted);

      run(demoShopkeeperId, 'setShopOpen', {'open': true});
      clock = clock.add(const Duration(days: 4));
      carryOnDemo(db, clock);
      final later = db.all(Col.orders).skip(counted);
      expect(later, isNotEmpty);
      expect(later.any((o) => o.rider?.id == 'usr_faizan'), isFalse);
      expect(later.where((o) => !o.isCounter && o.bill.deliveryFee == Money.of(25)), isEmpty);
    });
  });

  test('survives being saved and loaded', () {
    final world = buildDemoWorld(_evening);
    final text = jsonEncode(world.db.toJson());
    final again = Db.fromJson(asJson(jsonDecode(text)));
    expect(jsonEncode(again.toJson()), text);
    _books.forEach((what, check) => expect(check(again, _evening).toList(), isEmpty, reason: what));
  });

  test('is the same shop every time', () {
    String shop(int seed) => jsonEncode(buildDemoWorld(_evening, seed: seed).db.toJson());
    expect(shop(7), shop(7));
    expect(shop(7), isNot(shop(8)));
  });

  test('opens quickly and stays small', () {
    final times = <int>[];
    for (var i = 0; i < 8; i++) {
      final watch = Stopwatch()..start();
      buildDemoWorld(_evening.add(Duration(minutes: i)));
      times.add(watch.elapsedMilliseconds);
    }
    final kb = utf8.encode(jsonEncode(buildDemoWorld(_evening).db.toJson())).length / 1024;
    print(
      'Demo world: $firstBuild ms to build before the code is warm, then ${times.reduce(min)} ms. '
      '${kb.round()} KB as JSON.',
    );
    expect(times.reduce(min), lessThan(300));
    expect(kb, lessThan(1536));
  });
}
