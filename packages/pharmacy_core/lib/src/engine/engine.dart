import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../access.dart';
import '../api.dart';
import '../db.dart';
import '../drawer.dart';
import '../enums.dart';
import '../fault.dart';
import '../geo.dart';
import '../json.dart';
import '../manners.dart';
import '../models/care.dart';
import '../models/catalog.dart';
import '../models/orders.dart';
import '../models/people.dart';
import '../models/shop.dart';
import '../models/supply.dart';
import '../models/talk.dart';
import '../money.dart';
import '../paths.dart';
import '../pricing.dart';
import '../rules.dart';
import '../session.dart';
import '../supply.dart';
import '../text.dart';
import 'passwords.dart';

part 'account.dart';
part 'care.dart';
part 'drawer.dart';
part 'orders.dart';
part 'recall.dart';
part 'refunds.dart';
part 'shop.dart';
part 'staff.dart';
part 'supply.dart';
part 'talk.dart';

/// Which records a command changed.
typedef Touched = Map<Col<Entity>, Set<String>>;

/// Works out the road path between two places.
typedef RoutePlanner = List<GeoPoint> Function(GeoPoint from, GeoPoint to);

/// The work of a command. `me` is the person who asks, already checked, and `args` are as the app
/// sent them. Returns something that fits into JSON, or null when there is nothing to say.
typedef _Run = Object? Function(AppUser me, Json args);

/// A command, and who may use it.
final class _Command {
  const _Command(this.roles, this.run, {this.whilePending = false, this.whileBlocked = false});
  final Set<Role> roles;
  final _Run run;

  /// Allowed before an admin approves the account.
  final bool whilePending;

  /// Allowed after an admin has blocked the account.
  final bool whileBlocked;
}

const _everyone = {...Role.values};
const _staff = {Role.shopkeeper, Role.admin};

/// The shop's rulebook. Every change to the data goes through [run], which checks who
/// is asking, applies the rules, and either finishes completely or changes nothing.
///
/// The commands are in the part files of this library, one file for each side of the business.
/// Every file begins with a list of its commands and the roles that may use them.
///
/// The app runs an engine on the device in demo mode. The server runs one for everybody.
final class Engine {
  /// An engine for the shop in [db]. Without a [clock] it goes by the time of the device, without
  /// [random] by secure random numbers, and without a [planner] by [streetPath]. Tests and the
  /// demo bring their own.
  Engine({
    required this.db,
    Map<String, String>? vault,
    DateTime Function()? clock,
    Random? random,
    Passwords? passwords,
    RoutePlanner? planner,
    this.testMoney = false,
  }) : vault = vault ?? {},
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure(),
       _passwords = passwords ?? const Passwords(),
       _planner = planner ?? streetPath;

  /// How many days of finished work staff and riders carry on their phones. The `pastOrders`
  /// command has the rest.
  static const daysOnPhones = 100;

  /// Finished work from before this day stays off the phones of staff and riders.
  DateTime get phonesFrom => DateTime(now.year, now.month, now.day - daysOnPhones);

  /// How many notices each person keeps.
  static const noticesKept = 100;

  /// All records of the shop. Read them here, but leave it to the commands to change them: what is
  /// put into [db] directly is not checked, not undone after a fault and not announced to
  /// [changes].
  final Db db;

  /// Password hashes by user id. Kept apart from [db] so it can never be synced.
  final Map<String, String> vault;

  /// Lets customers top up with pretend money. Demo mode only.
  final bool testMoney;

  final DateTime Function() _clock;
  final Random _random;
  final Passwords _passwords;
  final RoutePlanner _planner;

  final _changes = StreamController<Touched>.broadcast(sync: true);
  final _news = Queue<Touched>();
  var _announcing = false;

  /// Fires after each command that changed something, with what it touched. Empty when only a
  /// password changed, which still needs saving. A listener may run more commands;
  /// everyone hears about those once they have heard about this one.
  Stream<Touched> get changes => _changes.stream;

  /// When the command that is running began.
  DateTime? _moment;

  /// The time now. It stands still while a command runs, or a sale at midnight could find a pack
  /// on the shelf and then leave it there because its last day is over.
  DateTime get now => _moment ?? _clock();

  late final Map<String, _Command> _commands = {
    ..._accountCommands,
    ..._orderCommands,
    ..._recallCommands,
    ..._refundCommands,
    ..._shopCommands,
    ..._supplyCommands,
    ..._drawerCommands,
    ..._careCommands,
    ..._staffCommands,
    ..._talkCommands,
  };

  /// Commands that only look things up. Running one twice does no harm, and the answer may be
  /// too long to keep.
  static const lookups = {'pastOrders', 'whoGotBatch', 'addressesOf'};

  /// Every command name with the roles that may use it.
  Map<String, Set<Role>> get permissions => {
    for (final e in _commands.entries) e.key: e.value.roles,
  };

  /// Runs [method] as the user [userId].
  Object? run(String userId, String method, [Json args = const {}]) {
    final command = _commands[method] ?? (throw const AppFault('unknown', 'Unknown request.'));
    final me = db.find(Col.users, userId) ?? (throw const AppFault.signedOut());
    if (me.status == UserStatus.blocked && !command.whileBlocked) {
      throw const AppFault.blocked();
    }
    if (!command.roles.contains(me.role)) throw const AppFault.denied();
    if (me.status == UserStatus.pending && !command.whilePending) {
      throw const AppFault('pending', 'Your account is waiting for approval.');
    }
    return transact(() => command.run(me, args));
  }

  // ── Transactions ──────────────────────────────────────────────────────────

  /// What the running command changed, as it was before. A null row was not there. Null as a whole
  /// while no command runs.
  Map<Col<Entity>, Map<String, Entity?>>? _before;

  /// What the running command removed. The places stay empty until it is through, because one
  /// that is refused puts everything back, and order matters to whatever takes the first match.
  final _removed = <(Col<Entity>, String)>{};

  /// Runs [work] so that a fault part-way leaves the data exactly as it was. Inside another
  /// [transact] it becomes a part of that one.
  T transact<T>(T Function() work) {
    if (_before != null) return work();
    final before = _before = {};
    _moment = _clock();
    final counters = {...db.counters};
    final hashes = {...vault};
    final T result;
    try {
      result = work();
      for (final (col, id) in _removed) {
        // One that was written again since then counts as new, and goes to the end.
        final again = db.find<Entity>(col, id);
        db.remove(col, id);
        if (again != null) db.put(col, again);
      }
    } catch (error, stack) {
      before.forEach((col, rows) {
        rows.forEach((id, row) => row == null ? db.remove(col, id) : db.put(col, row));
      });
      db.counters
        ..clear()
        ..addAll(counters);
      vault
        ..clear()
        ..addAll(hashes);
      if (error is! FormatException) rethrow;
      // Only an app that is out of step with the shop sends something unreadable.
      final fault = AppFault(
        'bad-input',
        'The shop could not read that request (${error.message}). Update the app and try again.',
      );
      Error.throwWithStackTrace(fault, stack);
    } finally {
      _before = null;
      _removed.clear();
      _moment = null;
    }
    final touched = {for (final e in before.entries) e.key: e.value.keys.toSet()};
    final newHashes =
        vault.length != hashes.length || vault.entries.any((e) => hashes[e.key] != e.value);
    if (touched.isNotEmpty || newHashes) _announce(touched);
    return result;
  }

  /// Tells the listeners of [changes], about one change after the other. Without the queue, a
  /// command run by a listener would be saved and then fail, because a stream cannot fire while it
  /// is firing.
  void _announce(Touched touched) {
    _news.add(touched);
    if (_announcing) return;
    _announcing = true;
    try {
      while (_news.isNotEmpty) {
        _changes.add(_news.removeFirst());
      }
    } finally {
      _announcing = false;
    }
  }

  /// Stores [row], and remembers what was there before in case the command fails. Only inside
  /// [transact].
  T _put<T extends Entity>(Col<T> col, T row) {
    (_before![col] ??= {}).putIfAbsent(row.id, () => db.find<Entity>(col, row.id));
    db.put(col, row);
    return row;
  }

  /// Takes a record out in a way that can be undone. Only inside [transact].
  void _remove(Col<Entity> col, String id) {
    final row = db.find<Entity>(col, id);
    if (row == null) return;
    (_before![col] ??= {}).putIfAbsent(id, () => row);
    db.vacate(col, id);
    _removed.add((col, id));
  }

  // ── Helpers shared by the command files ───────────────────────────────────

  String _newId(String prefix) {
    const letters = 'abcdefghjkmnpqrstuvwxyz23456789';
    final tail = List.generate(12, (_) => letters[_random.nextInt(letters.length)]).join();
    return '${prefix}_$tail';
  }

  /// Four digits that people read out to each other when a bag changes hands.
  String _newCode() => '${1000 + _random.nextInt(9000)}';

  /// The next number of a running [counter], which begins at [first].
  int _next(String counter, int first) =>
      db.counters.update(counter, (n) => n + 1, ifAbsent: () => first);

  static Never _refuse(String code, String message) => throw AppFault(code, message);

  /// Free text, [tidy] and not too long. [or] stands in for text that was not sent at all, and
  /// [need] is what to say when it may not be empty.
  static String _text(
    Json args,
    String key, {
    String? or,
    int max = 500,
    String? need,
    bool lines = false,
    bool code = false,
  }) {
    final text = tidy(
      args.str(key, or: or),
      max: max,
      lines: lines,
      code: code,
    );
    if (text == null) _refuse('bad-input', 'Please keep it to $max characters or fewer.');
    if (need != null && text.isEmpty) _refuse('bad-input', need);
    return text;
  }

  Product? _product(String id) => db.find(Col.products, id);

  Iterable<AppUser> _activeUsers(Role role) =>
      db.all(Col.users).where((u) => u.role == role && u.isActive).toList();

  /// Sends a notice. One with a name for [once] is not sent again while the first is there. One
  /// with a name for [instead] takes the place of the first, as unread news that comes last.
  void _notify(
    String userId,
    NoticeKind kind,
    String title, {
    String body = '',
    String route = '',
    String? once,
    String? instead,
  }) {
    if (userId.isEmpty || db.find(Col.users, userId) == null) return;
    final name = once ?? instead;
    final id = name == null ? _newId('ntc') : _onceId(name, userId);
    if (once != null && db.find(Col.notices, id) != null) return;
    if (instead != null) _remove(Col.notices, id);
    _put(
      Col.notices,
      Notice(id: id, userId: userId, kind: kind, title: title, body: body, route: route, at: now),
    );
  }

  /// Sends a notice to everybody who works here as [role], but not to the one with the id
  /// [except]. [once] and [instead] are names as in [_notify].
  void _notifyRole(
    Role role,
    NoticeKind kind,
    String title, {
    String body = '',
    String route = '',
    String except = '',
    String? once,
    String? instead,
  }) {
    final team = _activeUsers(role);
    // In a small shop the owner stands at the counter too.
    final alone = role == Role.shopkeeper && team.isEmpty;
    for (final u in alone ? _activeUsers(Role.admin) : team) {
      if (u.id == except) continue;
      _notify(u.id, kind, title, body: body, route: route, once: once, instead: instead);
    }
  }

  /// Takes back the notices that are no longer true, or lead to something that is gone.
  void _dropNotices(bool Function(Notice n) which) {
    for (final n in db.all(Col.notices).where(which).toList()) {
      _remove(Col.notices, n.id);
    }
  }

  /// "1 pack" or "3 packs".
  static String _count(int n, String thing) => '$n $thing${n == 1 ? '' : 's'}';

  /// Takes back what everybody was sent under one [name].
  void _takeBack(String name) => _dropNotices((n) => n.id == _onceId(name, n.userId));

  /// Adds a line to one of somebody's running balances. A negative [amount] takes away, and
  /// nothing is written for 0.
  void _enter(
    String userId,
    LedgerKind kind,
    int amount,
    String title, {
    String? orderId,
    PayMethod? paidBy,
  }) {
    if (amount == 0) return;
    _put(
      Col.ledger,
      LedgerEntry(
        id: _newId('led'),
        userId: userId,
        kind: kind,
        amount: amount,
        title: title,
        orderId: orderId,
        paidBy: paidBy,
        at: now,
      ),
    );
  }

  int _balance(String userId, LedgerKind kind) => balanceOf(db, userId, kind);

  /// Writes down that [actor] did something. Give the id of the account or the order it was done
  /// to as [subjectId] whenever [details] name one.
  void _log(AppUser actor, String action, [String details = '', String? subjectId]) {
    _put(
      Col.audit,
      AuditEntry(
        id: _newId('aud'),
        actorId: actor.id,
        actorName: actor.name,
        actorRole: actor.role,
        action: action,
        details: details,
        subjectId: subjectId,
        at: now,
      ),
    );
  }

  /// Housekeeping that depends on the time: refills that fall due, questions that nobody answered,
  /// orders that are stuck, and old news. Call it at start-up and every minute. It changes nothing
  /// when nothing is due.
  void tick() => transact(() {
    _readOldPapers();
    _dropPraise();
    _remindRefills();
    _closeOffers();
    _dropOldNews(still: _remindShop());
  });

  /// Writes down how far the clock here is ahead of UTC, for phones in another time zone. A server
  /// calls it before every [tick], because in many places clocks are put forward and back.
  void noteClock() => transact(() {
    final shop = db.shop, offset = now.timeZoneOffset.inMinutes;
    if (shop.utcOffset != offset) _put(Col.settings, shop.copyWith(utcOffset: () => offset));
  });

  /// Everybody keeps their latest notices, and those that are [still] true. Nobody scrolls back
  /// through a year of them, and a phone that starts from nothing gets them all.
  void _dropOldNews({required Set<String> still}) {
    final everyone = <String, List<Notice>>{};
    for (final n in db.all(Col.notices)) {
      (everyone[n.userId] ??= []).add(n);
    }
    for (final MapEntry(key: userId, value: news) in everyone.entries) {
      if (news.length <= noticesKept) continue;
      final kept = {for (final once in still) _onceId(once, userId)};
      news.sort((a, b) => b.at.compareTo(a.at));
      for (final n in news.skip(noticesKept)) {
        if (!kept.contains(n.id)) _remove(Col.notices, n.id);
      }
    }
  }

  /// The id of a notice with a name. It ends with the id of the reader, which is how the access
  /// rules can tell whose it was after it is gone.
  static String _onceId(String once, String userId) => 'ntc_${once}_$userId';

  /// Everything [who] may see, for a phone that starts from nothing. Staff and riders get finished
  /// work from [phonesFrom] on only.
  Delta snapshot(Actor who) => snapshotFor(who, db, from: phonesFrom);

  /// What [who] has to hear after a command that changed [touched].
  Delta delta(Actor who, Touched touched) => deltaFor(who, db, touched, from: phonesFrom);
}

/// A user's running balance: minor units, or a count for points.
int balanceOf(Db db, String userId, LedgerKind kind) => db
    .all(Col.ledger)
    .where((e) => e.userId == userId && e.kind == kind)
    .fold(0, (t, e) => t + e.amount);

/// A believable street path when no routing service is available: city blocks, not a
/// straight line across rooftops. The same two places always give the same path.
List<GeoPoint> streetPath(GeoPoint from, GeoPoint to) {
  final dLat = to.lat - from.lat, dLng = to.lng - from.lng;
  if (from.kmTo(to) < 0.05) return [from, to];
  final shape = Random((from.lat * 1e5).round() ^ (to.lng * 1e5).round());
  // A staircase of uneven steps. Each step begins in the direction in which the last one ended.
  final blocks = 3 + shape.nextInt(3);
  final path = [from];
  var lat = 0.0, lng = 0.0;
  for (var i = 1; i <= blocks; i++) {
    final t = i == blocks ? 1.0 : (i + shape.nextDouble() * 0.5 - 0.25) / blocks;
    final u = i == blocks ? 1.0 : (i + shape.nextDouble() * 0.5 - 0.25) / blocks;
    if (i.isOdd) {
      path.add(GeoPoint(from.lat + dLat * t, from.lng + dLng * lng));
      path.add(GeoPoint(from.lat + dLat * t, from.lng + dLng * u));
    } else {
      path.add(GeoPoint(from.lat + dLat * lat, from.lng + dLng * u));
      path.add(GeoPoint(from.lat + dLat * t, from.lng + dLng * u));
    }
    lat = t;
    lng = u;
  }
  return path..last = to;
}
