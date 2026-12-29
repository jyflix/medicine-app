// Who sees what. Every record goes through [viewOf] on its way to a phone, in the demo and on the
// server. The one exception is the command `addressesOf`, with which the shop looks up where somebody
// lives who orders by phone. The rest works out what a phone gets when it starts, and after each change.

import 'dart:math';

import 'db.dart';
import 'enums.dart';
import 'geo.dart';
import 'json.dart';
import 'models/care.dart';
import 'models/catalog.dart';
import 'models/drawer.dart';
import 'models/orders.dart';
import 'models/people.dart';
import 'models/shop.dart';
import 'models/supply.dart';
import 'models/talk.dart';
import 'money.dart';
import 'rules.dart';

/// The signed-in person a request comes from.
typedef Actor = ({String id, Role role});

/// What [who] may see of [row]: the row, a copy with private parts removed, or null.
///
/// This is the only place that decides who sees what. Demo mode and the server both
/// send every record through it.
Entity? viewOf(Actor who, Col<Entity> col, Entity row) {
  final me = who.id;
  final role = who.role;
  final isAdmin = role == Role.admin;
  final isShop = role == Role.shopkeeper;
  final isSupport = role == Role.support;

  switch (row) {
    case AppUser():
      final u = row.copyWith(past: const []);
      if (u.id == me) return u;
      // Allergies matter to whoever hands out medicines, which is the pharmacist and, at the
      // till, also the owner. Nobody else sees them.
      if (isAdmin) return u.copyWith(favourites: []);
      // The licence is between the rider and the admin who checks it.
      final rider = u.rider?.copyWith(licenceNo: '', at: isShop ? null : () => null);
      final shown = u.copyWith(favourites: [], rider: () => rider);
      if (isShop) return u.role == Role.customer || u.role == Role.rider ? shown : null;
      return isSupport && u.role != Role.admin ? shown.copyWith(patients: []) : null;

    case final Product p:
      if (isShop || isAdmin) return p;
      // Riders and support have no use for the shelves, and what just left them would tell a
      // rider what is in the bag.
      return role == Role.customer && p.active ? _onSale(p) : null;
    case final Coupon c:
      if (isShop || isAdmin) return c;
      return c.active ? c.copyWith(used: 0) : null;
    case final Promo p:
      return p.active || isAdmin ? p : null;
    case Review():
      if (isAdmin) return row;
      // Whoever reported it has read enough of it, and nobody else has to know that they did.
      if (row.reportedBy.contains(me)) return null;
      final r = row.copyWith(reportedBy: const []);
      if (r.userId == me || isShop) return r;
      if (r.hidden) return null;
      // In a neighbourhood shop a full name beside a medicine says too much, and the id
      // would let anyone gather everything one person has reviewed.
      return isSupport ? r : r.copyWith(userId: '', userName: publicName(r.userName));

    case final Order o:
      return _orderFor(who, o);

    case final Prescription p:
      return p.userId == me || isShop ? p : null;

    case final ChatThread t:
      final isForTeam =
          isSupport && !t.isReport || isShop && (t.kind == ThreadKind.order || t.isForPharmacist);
      if (!t.members.contains(me) && !isAdmin && !isForTeam) return null;
      // How urgent the team finds a question is for the team.
      final answers = isAdmin || isForTeam && t.customerId != me;
      final priority = answers ? null : TicketPriority.normal;
      final since = t.joinedAt[me];
      if (since == null) return t.copyWith(priority: priority);
      return t.copyWith(
        priority: priority,
        messages: [
          for (final m in t.messages)
            if (m.at.millisecondsSinceEpoch >= since) m,
        ],
      );

    case final LedgerEntry e:
      final riderMoney = e.kind == LedgerKind.earning || e.kind == LedgerKind.cash;
      final open =
          e.userId == me || isAdmin || (isShop && riderMoney) || (isSupport && !riderMoney);
      return open ? e : null;

    case final ShopSettings s:
      // What the shop pays its riders is between them.
      return isAdmin ? s : s.copyWith(riderBase: Money.zero, riderPerKm: Money.zero);
    case Category():
      return row;
    case AuditEntry():
      return isAdmin ? row : null;
    case Purchase() || DayClose():
      return isShop || isAdmin ? row : null;

    // The rest belongs to one person.
    case Address(:final userId) ||
        Reminder(:final userId) ||
        DoseLog(:final userId) ||
        RefillPlan(:final userId) ||
        Notice(:final userId):
      return userId == me ? row : null;
    default:
      throw ArgumentError.value(row, 'row', 'Nobody decided who may see ${col.name}');
  }
}

/// What a customer sees of a product. How much the shop has and sells is its own business. An
/// order only needs to know that there is enough, and the shelves what sells best.
Product _onSale(Product p) {
  final enough = max(20, p.maxPerOrder);
  var tens = 1;
  while (p.sold >= tens * 10) {
    tens *= 10;
  }
  return p.copyWith(
    batches: [
      for (final b in p.batches)
        if (b.recalled == null) b.copyWith(qty: min(b.qty, enough), cost: () => null),
    ],
    lastCost: () => null,
    lastCostBatch: '',
    lowAt: 0,
    sold: p.sold ~/ tens * tens,
  );
}

/// Without what the shop paid for the goods.
List<OrderLine> _withoutCost(Order o) => [
  for (final l in o.lines)
    l.copyWith(batches: [for (final b in l.batches) b.copyWith(cost: () => null)]),
];

/// What each role sees of an order. Customers see their own, the shop and its admins all, support
/// all but counter sales, and riders their own jobs and those that they can take.
Order? _orderFor(Actor who, Order o) {
  // The road matters to the customer, who may look at the map again. Staff have thousands of
  // finished orders on their phones.
  if (who.role != Role.customer && !o.status.isOpen) o = o.copyWith(path: const []);
  switch (who.role) {
    case Role.customer:
      if (o.customer.id != who.id) return null;
      // Nothing was sold in the end. It may even have been somebody else at the counter.
      if (o.isCounter && o.status.isFailed) return null;
      return o.copyWith(
        lines: _withoutCost(o),
        pickupCode: () => null,
        // What the shop pays its riders is between them, and so is who said no and who waits.
        riderPay: Money.zero,
        declinedBy: const [],
        riderHereAt: () => null,
        comingBack: false,
        backAt: () => null,
        tillCash: () => null,
        // The rider can be called while they are on the job, not for ever after.
        rider: o.status.isOpen ? null : () => o.rider?.copyWith(phone: ''),
        // They hear from the pharmacy, whoever of it that was.
        refunds: [for (final r in o.refunds) r.copyWith(byUserId: '', byName: '')],
      );
    case Role.shopkeeper || Role.admin:
      // Admins can run the counter too, and the rider needs this code from whoever does. The
      // other one is for the customer, whom the shop has to tell if they ordered by phone.
      return o.byPhone ? o : o.copyWith(deliveryCode: () => null);
    case Role.support:
      // At the counter the buyer is the patient, and whatever is wrong is put right there.
      if (o.isCounter) return null;
      return _withoutRegister(o).copyWith(
        lines: _withoutCost(o),
        pickupCode: () => null,
        deliveryCode: () => null,
        declinedBy: const [],
        riderPay: Money.zero,
      );
    case Role.rider:
      final hidden = _withoutRegister(o).copyWith(
        lines: _withoutCost(o),
        pickupCode: () => null,
        deliveryCode: () => null,
        prescriptionId: () => null,
        declinedBy: const [],
        offer: () => null,
        tillCash: () => null,
      );
      if (o.rider?.id == who.id) {
        // Once the job is over the rider keeps the record of the trip and nothing more.
        return o.status.isOpen ? hidden : _tripOnly(hidden, who.id);
      }
      final offered = o.isOpenJob && !o.declinedBy.contains(who.id);
      return offered ? _tripOnly(hidden, who.id) : null;
  }
}

/// The register names patients and their doctors, for the pharmacy alone.
Order _withoutRegister(Order o) =>
    o.copyWith(patientName: '', doctorName: '', doctorAddress: '', checkedBy: '');

/// What [rider] sees of a job that is not theirs at the moment: how far, how much, roughly where
/// and the first name of the customer, but not the full name, the number or which medicines are in
/// the bag.
///
/// That also drops where the rider stood when they arrived, whatever anybody else wrote about
/// it, and ids that would show which jobs are for the same person.
Order _tripOnly(Order o, String rider) {
  final a = o.address;
  double near(double v) => (v * 500).round() / 500;
  return o.copyWith(
    customer: Contact(id: '', name: givenNameOf(o.customer.name), phone: ''),
    lines: [for (final l in o.lines) _unnamed(l)],
    // What to collect and what they get. The other sums would tell a medicine by its price.
    bill: Bill(mrpTotal: Money.zero, subtotal: Money.zero, tip: o.bill.tip, total: o.bill.payable),
    payWith: () => null,
    customerNote: '',
    shopNote: '',
    refunded: Money.zero,
    refunds: const [],
    // Why it failed is their own story only if they told it.
    cancelReason: o.events.lastOrNull?.byUserId == rider ? null : '',
    events: [for (final e in o.events) e.copyWith(byUserId: '', note: '')],
    rating: () => o.rating?.copyWith(comment: ''),
    riderAt: () => null,
    riderHeading: 0,
    address: a == null
        ? null
        : () => a.copyWith(
            id: '',
            userId: '',
            label: '',
            recipient: '',
            phone: '',
            line1: '',
            landmark: '',
            at: GeoPoint(near(a.at.lat), near(a.at.lng)),
          ),
    path: const [],
  );
}

/// "Syrup" instead of the medicine. The product list is public, so an id, a price or the
/// colours of the pack would give the name away.
OrderLine _unnamed(OrderLine l) => OrderLine(
  productId: '',
  name: l.form.label,
  pack: '',
  form: l.form,
  colorA: 0xFFB8C4C2,
  colorB: 0xFFE8EDEC,
  qty: l.qty,
  price: Money.zero,
  mrp: Money.zero,
  packed: l.packed,
);

/// [viewOf] for [user] as their account stands today.
///
/// Anybody can sign up as a shopkeeper, so until an admin approves an account, and once one is
/// blocked, it gets its own profile and notices and the shop's details. Medicine reminders stay
/// too, with the doses taken: nobody should miss a dose over a quarrel with the shop.
Entity? seenBy(AppUser user, Col<Entity> col, Entity row) {
  final isOpen =
      user.isActive ||
      row.id == user.id ||
      switch (row) {
        ShopSettings() || Reminder() || DoseLog() => true,
        // News from work names patients and repeats what they wrote.
        Notice(:final kind) =>
          user.role == Role.customer || kind == NoticeKind.account || kind == NoticeKind.system,
        _ => false,
      };
  return isOpen ? viewOf((id: user.id, role: user.role), col, row) : null;
}

/// [seenBy] for whoever [who] is in [db]. An account that is not there gets nothing.
Entity? Function(Col<Entity> col, Entity row) _eyesOf(Actor who, Db db) {
  final me = db.find(Col.users, who.id);
  return me == null ? (_, _) => null : (col, row) => seenBy(me, col, row);
}

/// Decides which of the records that somebody may see go on their phone when it starts from
/// nothing: all but the work that was finished before a certain day. Years of that would not fit
/// on the phones of a busy shop. Customers always get all of theirs, which is not much.
final class FirstLoad {
  /// Among [threads] are the reports. An admin also gets the chats that those are about.
  FirstLoad(Role role, DateTime? from, {Iterable<ChatThread> threads = const []})
    : _from = role == Role.customer ? null : from {
    if (_from == null || role != Role.admin) return;
    for (final t in threads) {
      if (t.isReport && !_isOver(t, _from)) _reported.add(t.reportedIn);
    }
  }

  final DateTime? _from;
  final _before = <(String, LedgerKind), int>{};

  /// Ids of the prescriptions that the orders on the phone were filled with.
  final _needed = <String?>{};

  /// Ids of the chats with a message that a report on the phone is about.
  final _reported = <String?>{};

  /// Whether nobody has written in [t] since [from], and nobody waits for an answer.
  static bool _isOver(ChatThread t, DateTime from) =>
      t.updatedAt.isBefore(from) &&
      (t.kind == ThreadKind.order || t.status == TicketStatus.resolved);

  /// Ask this once about every record, in the order of [Col.values].
  bool takes(Entity row) {
    final from = _from;
    if (from == null) return true;
    final isOld = switch (row) {
      final Order o => !o.status.isOpen && !o.comingBack && o.updatedAt.isBefore(from),
      final LedgerEntry e => e.at.isBefore(from),
      final AuditEntry a => a.at.isBefore(from),
      final Purchase p => p.arrivedAt?.isBefore(from) ?? false,
      final DayClose c => c.at.isBefore(from),
      final ChatThread t => _isOver(t, from) && !_reported.contains(t.id),
      final Prescription p =>
        p.status != RxStatus.pending &&
            (p.validUntil ?? p.createdAt).isBefore(from) &&
            !_needed.contains(p.id),
      _ => false,
    };
    if (!isOld && row is Order) _needed.add(row.prescriptionId);
    if (isOld && row is LedgerEntry) {
      _before.update((row.userId, row.kind), (n) => n + row.amount, ifAbsent: () => row.amount);
    }
    return !isOld;
  }

  /// Send these after the ledger. Each stands for all the entries of one person and kind that
  /// were left out, so the balances on the phone still add up.
  List<LedgerEntry> get carriedForward => [
    for (final MapEntry(key: (userId, kind), value: amount) in _before.entries)
      if (amount != 0)
        LedgerEntry(
          id: 'led_before_${userId}_${kind.name}',
          userId: userId,
          kind: kind,
          amount: amount,
          title: 'Carried forward',
          at: _from!,
        ),
  ];
}

/// Everything [who] may see, for a device that has just signed in, as [FirstLoad] picks it.
Delta snapshotFor(Actor who, Db db, {DateTime? from}) {
  final view = _eyesOf(who, db);
  final role = db.find(Col.users, who.id)?.role ?? who.role;
  final first = FirstLoad(role, from, threads: db.all(Col.threads));
  final puts = <Col<Entity>, List<Json>>{};
  for (final col in Col.values) {
    final rows = [
      for (final row in db.all<Entity>(col))
        if (view(col, row) case final seen? when first.takes(seen)) seen.toJson(),
      if (col == Col.ledger)
        for (final entry in first.carriedForward) entry.toJson(),
    ];
    if (rows.isNotEmpty) puts[col] = rows;
  }
  return Delta(reset: true, puts: puts);
}

/// The part of a change that [who] may see. [touched] has the ids of what was changed or removed.
/// A record that stops being theirs to see goes on the list of what their phone has to remove.
Delta deltaFor(Actor who, Db db, Map<Col<Entity>, Set<String>> touched, {DateTime? from}) {
  // Approving, blocking or deleting an account changes what every record looks like to its
  // owner, so their device starts again. Apart from a new name or licence, or a number that the
  // shop has confirmed, this is the only thing that touches both a person and the audit log.
  if (touched[Col.users]?.contains(who.id) ?? false) {
    final active = db.find(Col.users, who.id)?.isActive ?? false;
    if (!active || touched.containsKey(Col.audit)) return snapshotFor(who, db, from: from);
  }
  final view = _eyesOf(who, db);
  // Their device has money of long ago only as a sum. Next to that, an entry that is sent on
  // its own would count twice.
  final first = FirstLoad(who.role, from);
  bool isInSum(LedgerEntry e) => view(Col.ledger, e) != null && !first.takes(e);
  final entries = [
    for (final id in touched[Col.ledger] ?? const <String>{}) db.find(Col.ledger, id),
  ];
  if (entries.nonNulls.any(isInSum)) return snapshotFor(who, db, from: from);

  final puts = <Col<Entity>, List<Json>>{};
  final removes = <Col<Entity>, List<String>>{};
  touched.forEach((col, ids) {
    for (final id in ids) {
      final row = db.find<Entity>(col, id);
      final seen = row == null ? null : view(col, row);
      if (seen != null) {
        (puts[col] ??= []).add(seen.toJson());
      } else if (row == null ? _mayHaveHad(who, col, id) : _mayHaveSeen(who, row)) {
        (removes[col] ??= []).add(id);
      }
    }
  });
  return Delta(puts: puts, removes: removes);
}

/// Whether a record that is gone could have been on the device of [who]. Nobody can look up any
/// more whose it was, but a notice that was sent under a name has the reader's id at the end.
bool _mayHaveHad(Actor who, Col<Entity> col, String id) =>
    col != Col.notices || id.split('_').length < 3 || id.endsWith('_${who.id}');

/// Whether [row], which [who] may not see, could be on their device from before.
///
/// The shop can hide things from the catalogue, a rider sees a job until somebody else takes it,
/// a customer sees a sale at the counter until it is undone, and a question for the pharmacist can
/// become one for support. Everything else belongs to the same people for good, so there is
/// nothing to remove, and other people's devices need not hear that it changed.
bool _mayHaveSeen(Actor who, Entity row) => switch (row) {
  Product() => who.role == Role.customer,
  Coupon() || Promo() || Review() => true,
  final Order o => who.role == Role.rider || o.customer.id == who.id,
  final ChatThread t =>
    who.role == Role.rider || who.role == Role.shopkeeper && t.kind == ThreadKind.support,
  _ => false,
};
