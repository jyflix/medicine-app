import 'db.dart';
import 'enums.dart';
import 'geo.dart';
import 'json.dart';
import 'models/catalog.dart';
import 'models/orders.dart';
import 'models/people.dart';
import 'models/talk.dart';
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
      return !r.hidden || r.userId == me || isAdmin || isShop ? r : null;

    case final Order o:
      return _orderFor(who, o);

    case final Prescription p:
      return p.userId == me || isShop ? p : null;

    case final ChatThread t:
      final open =
          t.members.contains(me) || isSupport || isAdmin || (isShop && t.kind == ThreadKind.order);
      return open ? t : null;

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
  switch (who.role) {
    case Role.customer:
      return o.customer.id == who.id ? o.copyWith(pickupCode: () => null) : null;
    case Role.shopkeeper:
      return o.copyWith(deliveryCode: () => null);
    case Role.admin || Role.support:
      return o.copyWith(pickupCode: () => null, deliveryCode: () => null);
    case Role.rider:
      final hidden = o.copyWith(
        pickupCode: () => null,
        deliveryCode: () => null,
        prescriptionId: () => null,
      );
      if (o.rider?.id == who.id) {
        // Once the job is over the rider keeps the record, not the contact details.
        return o.status.isOpen ? hidden : _withoutContact(hidden);
      }
      final offered = o.isOpenJob && !o.declinedBy.contains(who.id);
      return offered ? _withoutContact(hidden) : null;
  }
}

/// Keeps the area so a rider can judge the trip, and drops the name, phone and door.
Order _withoutContact(Order o) {
  final a = o.address;
  double near(double v) => (v * 500).round() / 500;
  return o.copyWith(
    customer: Contact(id: '', name: o.customer.name.split(' ').first, phone: ''),
    customerNote: '',
    address: a == null
        ? null
        : () => a.copyWith(
            userId: '',
            recipient: '',
            phone: '',
            line1: '',
            landmark: '',
            at: GeoPoint(near(a.at.lat), near(a.at.lng)),
          ),
    path: const [],
  );
}

/// Everything [who] may see, for a device that has just signed in.
Delta snapshotFor(Actor who, Db db) {
  final puts = <Col<Entity>, List<Json>>{};
  for (final col in Col.values) {
    final rows = [
      for (final row in db.all<Entity>(col))
        if (viewOf(who, col, row) case final seen?) seen.toJson(),
    ];
    if (rows.isNotEmpty) puts[col] = rows;
  }
  return Delta(reset: true, puts: puts);
}

/// The part of a change that [who] may see. A record they can no longer see is removed.
Delta deltaFor(Actor who, Db db, Map<Col<Entity>, Set<String>> touched) {
  final puts = <Col<Entity>, List<Json>>{};
  final removes = <Col<Entity>, List<String>>{};
  touched.forEach((col, ids) {
    for (final id in ids) {
      final row = db.find<Entity>(col, id);
      final seen = row == null ? null : viewOf(who, col, row);
      if (seen == null) {
        (removes[col] ??= []).add(id);
      } else {
        (puts[col] ??= []).add(seen.toJson());
      }
    }
  });
  return Delta(puts: puts, removes: removes);
}
