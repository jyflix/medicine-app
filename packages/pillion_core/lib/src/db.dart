import 'fault.dart';
import 'json.dart';
import 'models/care.dart';
import 'models/catalog.dart';
import 'models/orders.dart';
import 'models/people.dart';
import 'models/shop.dart';
import 'models/talk.dart';

/// Every kind of record the app keeps.
enum Col<T extends Entity> {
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
  audit<AuditEntry>(AuditEntry.fromJson);

  const Col(this.read);

  final T Function(Json) read;
}

/// The records themselves, in memory. The engine owns the full set; each signed-in
/// device holds a copy of the part its user may see.
final class Db {
  Db();

  factory Db.fromJson(Json j) {
    final db = Db();
    for (final col in Col.values) {
      for (final row in (j[col.name] as List<Object?>? ?? const [])) {
        db.put(col, col.read(asJson(row)));
      }
    }
    db.counters.addAll(j.intMap('counters'));
    return db;
  }

  final Map<Col<Entity>, Map<String, Entity>> _rows = {
    for (final col in Col.values) col: <String, Entity>{},
  };

  /// Running numbers, such as the next order number. Never sent to devices.
  final Map<String, int> counters = {};

  Iterable<T> all<T extends Entity>(Col<T> col) => _rows[col]!.values.cast<T>();

  T? find<T extends Entity>(Col<T> col, String? id) => id == null ? null : _rows[col]![id] as T?;

  /// Like [find], but a missing record is a fault the user can read.
  T get<T extends Entity>(Col<T> col, String id) =>
      find(col, id) ?? (throw const AppFault.notFound());

  void put(Col<Entity> col, Entity row) => _rows[col]![row.id] = row;
  void remove(Col<Entity> col, String id) => _rows[col]!.remove(id);
  void clear() {
    for (final rows in _rows.values) {
      rows.clear();
    }
  }

  bool get hasShop => _rows[Col.settings]!.isNotEmpty;
  ShopSettings get shop => get(Col.settings, 'shop');

  Json toJson() => {
    for (final col in Col.values) col.name: [for (final e in _rows[col]!.values) e.toJson()],
    'counters': counters,
  };

  /// Applies changes sent by the engine or server and reports what they touched.
  Set<Col<Entity>> apply(Delta delta) {
    if (delta.reset) clear();
    delta.puts.forEach((col, rows) {
      for (final row in rows) {
        put(col, col.read(row));
      }
    });
    delta.removes.forEach((col, ids) => ids.forEach(_rows[col]!.remove));
    return delta.reset ? Col.values.toSet() : {...delta.puts.keys, ...delta.removes.keys};
  }
}

/// A set of changes on its way to a device.
final class Delta {
  const Delta({this.reset = false, this.puts = const {}, this.removes = const {}});

  factory Delta.fromJson(Json j) {
    Map<Col<Entity>, List<T>> read<T>(String key, List<T> Function(Object?) rows) => {
      for (final e in asJson(j[key] ?? const <String, Object?>{}).entries)
        for (final col in Col.values)
          if (col.name == e.key) col: rows(e.value),
    };
    return Delta(
      reset: j.flag('reset', or: false),
      puts: read('puts', (v) => [for (final r in v! as List<Object?>) asJson(r)]),
      removes: read('removes', (v) => (v! as List<Object?>).cast<String>()),
    );
  }

  /// Start again from nothing: this is everything the user may see.
  final bool reset;
  final Map<Col<Entity>, List<Json>> puts;
  final Map<Col<Entity>, List<String>> removes;

  bool get isEmpty => !reset && puts.isEmpty && removes.isEmpty;

  Json toJson() => {
    if (reset) 'reset': true,
    'puts': {for (final e in puts.entries) e.key.name: e.value},
    'removes': {for (final e in removes.entries) e.key.name: e.value},
  };
}
