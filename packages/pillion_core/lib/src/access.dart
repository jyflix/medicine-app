import 'db.dart';
import 'enums.dart';
import 'geo.dart';
import 'json.dart';
import 'models/catalog.dart';
import 'models/orders.dart';
import 'models/people.dart';
import 'models/shop.dart';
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
    case final AppUser u:
      if (u.id == me) return u;
      // Allergies matter to the pharmacist who dispenses, and to nobody else.
      if (isShop) {
        return u.role == Role.customer || u.role == Role.rider ? u.copyWith(favourites: []) : null;
      }
      if (isAdmin) return u.copyWith(patients: [], favourites: []);
      if (isSupport && u.role != Role.admin) return u.copyWith(patients: [], favourites: []);
      return null;

    case final Product p:
      return p.active || isShop || isAdmin ? p : null;
    case final Coupon c:
      return c.active || isShop || isAdmin ? c : null;
    case final Promo p:
      return p.active || isAdmin ? p : null;
    case final Review r:
      if (r.userId == me || isAdmin || isShop) return r;
      if (r.hidden) return null;
      // In a neighbourhood shop a full name beside a medicine says too much, and the id
      // would let anyone gather everything one person has reviewed.
      return isSupport ? r : r.copyWith(userId: '', userName: publicName(r.userName));

    case final Order o:
      return _orderFor(who, o);

    case final Prescription p:
      return p.userId == me || isShop ? p : null;

    case final ChatThread t:
      final open =
          t.members.contains(me) || isSupport || isAdmin || (isShop && t.kind == ThreadKind.order);
      if (!open) return null;
      final since = t.joinedAt[me];
      if (since == null) return t;
      return t.copyWith(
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

    default:
      return switch (col) {
        Col.settings || Col.categories => row,
        Col.audit => isAdmin ? row : null,
        // Addresses, reminders, doses, refills and notices belong to one person.
        _ => (row.toJson()['userId'] == me) ? row : null,
      };
  }
}

Order? _orderFor(Actor who, Order o) {
  // The road matters to the customer, who may look at the map again. Staff have thousands of
  // finished orders on their phones.
  if (who.role != Role.customer && !o.status.isOpen) o = o.copyWith(path: const []);
  switch (who.role) {
    case Role.customer:
      if (o.customer.id != who.id) return null;
      return o.copyWith(
        pickupCode: () => null,
        // What the shop pays its riders is between them.
        riderPay: Money.zero,
        // The rider can be called while they are on the job, not for ever after.
        rider: o.status.isOpen ? null : () => o.rider?.copyWith(phone: ''),
      );
    case Role.shopkeeper || Role.admin:
      // Admins can run the counter too, and the rider needs this code from whoever does.
      return o.copyWith(deliveryCode: () => null);
    case Role.support:
      return _withoutRegister(o).copyWith(pickupCode: () => null, deliveryCode: () => null);
    case Role.rider:
      final hidden = _withoutRegister(
        o,
      ).copyWith(pickupCode: () => null, deliveryCode: () => null, prescriptionId: () => null);
      if (o.rider?.id == who.id) {
        // Once the job is over the rider keeps the record of the trip and nothing more.
        return o.status.isOpen ? hidden : _tripOnly(hidden);
      }
      final offered = o.isOpenJob && !o.declinedBy.contains(who.id);
      return offered ? _tripOnly(hidden) : null;
  }
}

/// The register names patients and their doctors, for the pharmacy alone.
Order _withoutRegister(Order o) => o.copyWith(patientName: '', doctorName: '', checkedBy: '');

/// What a rider sees of a job that is not theirs at the moment: how far, how much and
/// roughly where, but not who it is for or what is in the bag.
///
/// That also drops where the rider stood when they arrived, notes that may repeat any of
/// it, and ids that would show which jobs are for the same person.
Order _tripOnly(Order o) {
  final a = o.address;
  double near(double v) => (v * 500).round() / 500;
  return o.copyWith(
    customer: Contact(id: '', name: o.customer.name.split(' ').first, phone: ''),
    lines: [for (final l in o.lines) _unnamed(l)],
    customerNote: '',
    shopNote: '',
    events: [for (final e in o.events) e.copyWith(byUserId: '')],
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
  const always = {Col.settings, Col.notices, Col.reminders, Col.doses};
  final isOpen = user.isActive || always.contains(col) || row.id == user.id;
  return isOpen ? viewOf((id: user.id, role: user.role), col, row) : null;
}

/// [seenBy] for whoever [who] is in [db]. An account that no longer exists gets nothing.
Entity? Function(Col<Entity> col, Entity row) _eyesOf(Actor who, Db db) {
  final me = db.find(Col.users, who.id);
  return me == null ? (_, _) => null : (col, row) => seenBy(me, col, row);
}

/// Decides which of the records that somebody with [role] may see go on their phone when it
/// starts from nothing: all but the work that was finished before [from]. Years of that would
/// not fit on the phones of a busy shop. Customers always get all of theirs, which is not much.
final class FirstLoad {
  FirstLoad(Role role, DateTime? from) : _from = role == Role.customer ? null : from;

  final DateTime? _from;
  final _before = <(String, LedgerKind), int>{};

  /// Ask this once about every record.
  bool takes(Entity row) {
    final from = _from;
    if (from == null) return true;
    final isOld = switch (row) {
      final Order o => !o.status.isOpen && o.updatedAt.isBefore(from),
      final LedgerEntry e => e.at.isBefore(from),
      final AuditEntry a => a.at.isBefore(from),
      final ChatThread t =>
        t.updatedAt.isBefore(from) &&
            (t.kind == ThreadKind.order || t.status == TicketStatus.resolved),
      final Prescription p =>
        p.status != RxStatus.pending && (p.validUntil ?? p.createdAt).isBefore(from),
      _ => false,
    };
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
  final first = FirstLoad(db.find(Col.users, who.id)?.role ?? who.role, from);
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

/// The part of a change that [who] may see. A record they can no longer see is removed.
Delta deltaFor(Actor who, Db db, Map<Col<Entity>, Set<String>> touched, {DateTime? from}) {
  // Approving, blocking or deleting an account changes what every record looks like to its
  // owner, so their device starts again. Changing someone's access is the only thing that
  // touches both a person and the audit log.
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
      } else if (row == null || _mayHaveSeen(who.role, col)) {
        (removes[col] ??= []).add(id);
      }
    }
  });
  return Delta(puts: puts, removes: removes);
}

/// Whether a record that [role] cannot see now could have been on their device before.
///
/// The shop can hide things from the catalogue, and a rider sees a job until somebody else
/// takes it. Everything else belongs to the same people for good, so there is nothing to
/// remove, and other people's devices need not hear that it changed.
bool _mayHaveSeen(Role role, Col<Entity> col) => switch (col) {
  Col.products || Col.coupons || Col.promos || Col.reviews => true,
  Col.orders || Col.threads => role == Role.rider,
  _ => false,
};
