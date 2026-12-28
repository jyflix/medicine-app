import 'fault.dart';
import 'json.dart';
import 'models/care.dart';
import 'models/catalog.dart';
import 'models/drawer.dart';
import 'models/orders.dart';
import 'models/people.dart';
import 'models/shop.dart';
import 'models/supply.dart';
import 'models/talk.dart';

/// Every kind of record the app keeps. The names are the keys in files and on the wire, so they
/// have to stay as they are.
enum Col<T extends Entity> {
  /// Exactly one, with the id `shop`.
  settings<ShopSettings>(ShopSettings.fromJson),
  users<AppUser>(AppUser.fromJson),
  addresses<Address>(Address.fromJson),
  categories<Category>(Category.fromJson),
  products<Product>(Product.fromJson),
  coupons<Coupon>(Coupon.fromJson),
  promos<Promo>(Promo.fromJson),
  reviews<Review>(Review.fromJson),
  orders<Order>(Order.fromJson),
  prescriptions<Prescription>(Prescription.fromJson),
  reminders<Reminder>(Reminder.fromJson),
  doses<DoseLog>(DoseLog.fromJson),
  refills<RefillPlan>(RefillPlan.fromJson),
  notices<Notice>(Notice.fromJson),
  threads<ChatThread>(ChatThread.fromJson),
  ledger<LedgerEntry>(LedgerEntry.fromJson),
  audit<AuditEntry>(AuditEntry.fromJson),
  purchases<Purchase>(Purchase.fromJson),
  dayCloses<DayClose>(DayClose.fromJson);

  const Col(this.read);

  /// Makes a record of this kind from its JSON.
  final T Function(Json) read;
}

/// The records themselves, in memory. The engine owns the full set; each signed-in
/// device holds a copy of the part its user may see.
final class Db {
  Db();

  factory Db.fromJson(Json j) {
    final db = Db();
    for (final col in Col.values) {
      for (final row in j.list(col.name, (row) => row)) {
        try {
          db.put(col, col.read(row));
        } on FormatException catch (e) {
          throw FormatException('Cannot read ${row['id']} in "${col.name}". ${e.message}');
        }
      }
    }
    db.counters.addAll(j.intMap('counters'));
    return db;
  }

  /// By kind and id, in the order they came. Null marks the place of a record that is out, see
  /// [vacate].
  final Map<Col<Entity>, Map<String, Entity?>> _rows = {
    for (final col in Col.values) col: <String, Entity?>{},
  };

  /// Running numbers, such as the next order number. Never sent to devices.
  final Map<String, int> counters = {};

  /// The records of a kind, in the order they came.
  Iterable<T> all<T extends Entity>(Col<T> col) => _rows[col]!.values.whereType<T>();

  /// Null when there is no such record, or no [id].
  T? find<T extends Entity>(Col<T> col, String? id) => id == null ? null : _rows[col]![id] as T?;

  /// Like [find], but a missing record is a fault the user can read.
  T get<T extends Entity>(Col<T> col, String id) =>
      find(col, id) ?? (throw const AppFault.notFound());

  /// Adds [row], or puts it in the place of the one with the same id.
  void put(Col<Entity> col, Entity row) => _rows[col]![row.id] = row;
  void remove(Col<Entity> col, String id) => _rows[col]!.remove(id);

  /// Takes a record out but keeps its place, so that [put] can bring it back to where it was.
  /// Use [remove] once it is gone for good.
  void vacate(Col<Entity> col, String id) => _rows[col]![id] = null;

  /// Takes out all records. The [counters] stay.
  void clear() {
    for (final rows in _rows.values) {
      rows.clear();
    }
  }

  /// Whether [shop] is there. A phone has nothing until the first [Delta] has come.
  bool get hasShop => _rows[Col.settings]!.isNotEmpty;
  ShopSettings get shop => get(Col.settings, 'shop');

  Json toJson() => {
    for (final col in Col.values) col.name: [for (final e in all<Entity>(col)) e.toJson()],
    'counters': {...counters},
  };

  /// Applies changes sent by the engine or server and reports what they touched.
  Set<Col<Entity>> apply(Delta delta) {
    // Everything is read before anything is stored, so one bad row cannot leave half a
    // change behind.
    final rows = [
      for (final MapEntry(key: col, value: all) in delta.puts.entries)
        for (final row in all) (col, col.read(row)),
    ];
    if (delta.reset) clear();
    final changed = delta.reset ? Col.values.toSet() : <Col<Entity>>{};
    for (final (col, row) in rows) {
      put(col, row);
      changed.add(col);
    }
    delta.removes.forEach((col, ids) {
      for (final id in ids) {
        if (_rows[col]!.remove(id) != null) changed.add(col);
      }
    });
    return changed;
  }
}

/// A set of changes on its way to a device.
final class Delta {
  const Delta({this.reset = false, this.puts = const {}, this.removes = const {}});

  factory Delta.fromJson(Json j) {
    // Kinds this version of the app does not know yet are skipped.
    Map<Col<Entity>, T> read<T>(String key, T Function(Json all, String col) rows) {
      final all = asJson(j[key] ?? const <String, Object?>{}, key);
      return {
        for (final col in Col.values)
          if (all.containsKey(col.name)) col: rows(all, col.name),
      };
    }

    return Delta(
      reset: j.flag('reset', or: false),
      puts: read('puts', (all, col) => all.list(col, (row) => row)),
      removes: read('removes', (all, col) => all.strings(col)),
    );
  }

  /// Start again from nothing: this is everything the user may see.
  final bool reset;

  /// The records to add or to replace, as JSON.
  final Map<Col<Entity>, List<Json>> puts;

  /// The ids of the records to take out.
  final Map<Col<Entity>, List<String>> removes;

  bool get isEmpty => !reset && puts.isEmpty && removes.isEmpty;

  Json toJson() => {
    if (reset) 'reset': true,
    'puts': {for (final e in puts.entries) e.key.name: e.value},
    'removes': {for (final e in removes.entries) e.key.name: e.value},
  };
}
