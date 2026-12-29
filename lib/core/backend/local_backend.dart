import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'backend.dart';
import 'files.dart';

/// Demo mode: the whole pharmacy runs on this phone.
///
/// The full data set lives in [engine]. The signed-in person only ever gets [db], a
/// copy fed through the same access rules a server uses.
final class LocalBackend implements Backend {
  LocalBackend(this._files, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// Starts from data that is already in memory and never writes to disk. For tests.
  LocalBackend.inMemory(Db all, Map<String, String> vault, {DateTime Function()? clock})
    : _files = null,
      _clock = clock ?? DateTime.now {
    _adopt(_World(db: all, vault: vault));
  }

  static const _file = 'demo.json';

  final Files? _files;
  final DateTime Function() _clock;
  final _memoryPhotos = MemoryFiles();

  /// The rules of the pharmacy together with all of its data. A server runs the same engine.
  late Engine engine;
  DemoAutopilot? _pilot;

  /// How long the others go on for whoever [awaitsNews] out of sight. An order comes to the door
  /// in that time. After it a demo that was put away has to be quiet.
  static const _encore = Duration(minutes: 5);
  Timer? _ending;
  StreamSubscription<Touched>? _feed;
  Timer? _ticks;

  /// The JSON of every row, so saving only re-encodes what changed.
  Map<String, Map<String, String>> _rows = {};
  Timer? _saveSoon;
  Future<void> _saving = Future.value();

  final _changes = StreamController<Set<Col<Entity>>>.broadcast(sync: true);
  final _session = ValueNotifier<Session?>(null);
  final _writers = ValueNotifier<Map<String, Writer>>(const {});

  @override
  final Db db = Db();
  @override
  bool get isDemo => true;
  @override
  Stream<Set<Col<Entity>>> get changes => _changes.stream;
  @override
  ValueListenable<Session?> get session => _session;
  @override
  final ValueListenable<Link> link = ValueNotifier(Link.online);

  /// Plays the other people in the shop, so one phone shows the whole story.
  bool get lively => _lively;
  bool _lively = false;
  set lively(bool on) {
    _lively = on;
    _pilot?.stop();
    if (!on) return;
    final pilot = _pilot ??= DemoAutopilot(
      engine,
      playing: () => _session.value?.role,
      onWriting: (now) => _writers.value = now,
    );
    pilot.start();
  }

  /// Which of them is writing in which conversation. Nobody is while they rest.
  ValueListenable<Map<String, Writer>> get writers => _writers;

  @override
  Future<void> open() async {
    final files = _files;
    if (files != null) {
      _adopt(await compute(_load, (await files.readText(_file), _clock())));
      await _tidyPhotos();
      _ticks = Timer.periodic(const Duration(minutes: 1), (_) => engine.tick());
      _saveSoon ??= Timer(const Duration(seconds: 1), _save);
    }
    engine.tick();
  }

  /// Throws the demo data away and starts again from the first day.
  Future<void> reset() async {
    final wasLively = _lively;
    lively = false;
    _saveSoon?.cancel();
    await _saving;
    await signOut();
    _adopt(await compute(_load, (null, _clock())));
    lively = wasLively;
    await _save();
    await _tidyPhotos(all: true);
  }

  void _adopt(_World world) {
    unawaited(_feed?.cancel());
    _pilot = null;
    _rows = world.rows;
    engine = Engine(
      db: world.db,
      vault: world.vault,
      clock: _clock,
      planner: demoPlanner,
      testMoney: true,
    );
    _feed = engine.changes.listen(_onTouched);
    final user = world.db.find(Col.users, world.userId);
    if (user != null && user.status != UserStatus.blocked) _begin(user);
  }

  void _onTouched(Touched touched) {
    if (_files != null) {
      touched.forEach((col, ids) {
        final rows = _rows[col.name] ??= {};
        for (final id in ids) {
          final row = engine.db.find<Entity>(col, id);
          row == null ? rows.remove(id) : rows[id] = jsonEncode(row.toJson());
        }
      });
      _saveSoon ??= Timer(const Duration(milliseconds: 1500), _save);
    }
    final me = _session.value;
    if (me == null) return;
    if (engine.db.find(Col.users, me.userId) == null) {
      unawaited(signOut());
      return;
    }
    final delta = engine.delta((id: me.userId, role: me.role), touched);
    if (!delta.isEmpty) _changes.add(db.apply(delta));
  }

  // ── Sessions ──────────────────────────────────────────────────────────────

  Session _begin(AppUser user) {
    final session = Session(userId: user.id, role: user.role, token: '');
    db.apply(engine.snapshot((id: user.id, role: user.role)));
    _session.value = session;
    _changes.add(Col.values.toSet());
    if (_files != null) _saveSoon ??= Timer(const Duration(milliseconds: 300), _save);
    return session;
  }

  /// The account that opens for [role]. Whoever has the number [phone] in that role goes first,
  /// otherwise it is the person that the demo has for it. Throws when that account cannot be opened
  /// any more, because somebody trying things out deleted or blocked it.
  AppUser demoAccount(Role role, {String phone = ''}) {
    final owner = engine.findByLogin(phone);
    final user = owner?.role == role ? owner : engine.db.find(Col.users, demoIds[role]!);
    if (user == null) {
      throw const AppFault('closed', 'This account was deleted. Reset the demo to bring it back.');
    }
    if (user.status == UserStatus.blocked) {
      throw const AppFault('blocked', 'This account is blocked. An admin can unblock it.');
    }
    return user;
  }

  /// Steps into the demo account of [role], whatever its password is by now.
  ///
  /// Any [phone] gets in. One that nobody has becomes the number of that account, so that people
  /// find the number they typed on their account page. One that somebody in another role has stays
  /// theirs.
  Future<Session> enter(Role role, {String phone = ''}) async {
    final user = demoAccount(role, phone: phone);
    final isNew = phone.isNotEmpty && engine.findByLogin(phone) == null;
    return _begin(isNew ? engine.renumber(user, phone) : user);
  }

  /// Whether [phone] belongs to somebody in the demo. People sign in with any number they like, so
  /// it may be one that a stranger answers.
  bool isSomebody(String phone) => engine.findByLogin(phone) != null;

  @override
  Future<Session> signIn(String login, String password) async =>
      _begin(engine.signIn(login, password));

  @override
  Future<Session> signUp(SignUp form) async => _begin(engine.signUp(form));

  @override
  Future<void> signOut() async {
    if (_session.value == null) return;
    _session.value = null;
    db.clear();
    _changes.add(Col.values.toSet());
    if (_files != null) _saveSoon ??= Timer(const Duration(milliseconds: 300), _save);
  }

  /// Deletes the account of whoever is here. The demo lets people in by their number alone, so
  /// nobody is asked for the password that the account has by now.
  Future<void> closeAccount() async {
    final me = _session.value ?? (throw const AppFault.signedOut());
    engine.vault[me.userId] = const Passwords().hash(demoPassword);
    engine.run(me.userId, 'deleteAccount', const {'password': demoPassword});
  }

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    final me = _session.value ?? (throw const AppFault.signedOut());
    return engine.run(me.userId, method, args);
  }

  @override
  Future<String> privacyUrl() async => engine.db.shop.privacyUrl;

  // ── Photos ────────────────────────────────────────────────────────────────

  @override
  Future<String> putPhoto(Uint8List bytes) async {
    final random = Random.secure();
    final id = 'pic_${List.generate(16, (_) => random.nextInt(36).toRadixString(36)).join()}';
    await _photos.writeBytes('photos/$id', bytes);
    return id;
  }

  @override
  Future<Uint8List?> photo(String id) =>
      RegExp(r'^pic_[a-z0-9]+$').hasMatch(id) ? _photos.readBytes('photos/$id') : Future.value();

  Files get _photos => _files ?? _memoryPhotos;

  /// Deletes photos that nothing shows any more, as the shop's server does. One of today may
  /// still be in a message that somebody has not sent. With [all] every photo goes.
  Future<void> _tidyPhotos({bool all = false}) async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final data = engine.db;
    final shown = {
      for (final p in data.all(Col.products)) ?p.photo,
      for (final p in data.all(Col.prescriptions)) ...p.photos,
      for (final t in data.all(Col.threads))
        for (final m in t.messages) ?m.photo,
    };
    try {
      for (final MapEntry(key: id, value: at) in (await _photos.list('photos')).entries) {
        if (all || at.isBefore(yesterday) && !shown.contains(id)) {
          await _photos.delete('photos/$id');
        }
      }
    } on Object catch (e) {
      debugPrint('Could not delete old photos: $e');
    }
  }

  // ── Saving ────────────────────────────────────────────────────────────────

  Future<void> _save() {
    _saveSoon?.cancel();
    _saveSoon = null;
    final files = _files;
    if (files == null) return Future.value();
    final text = _World(
      db: engine.db,
      vault: engine.vault,
      rows: _rows,
      userId: _session.value?.userId,
    ).encode();
    // One write at a time, in order.
    return _saving = _saving.then((_) => files.writeText(_file, text)).catchError((Object e) {
      debugPrint('Could not save demo data: $e');
    });
  }

  @override
  void setActive(bool active) {
    _ending?.cancel();
    if (active) {
      engine.tick();
      if (_lively) _pilot?.start();
    } else {
      if (_lively && awaitsNews(db, _session.value, _clock())) {
        _ending = Timer(_encore, () => _pilot?.stop());
      } else {
        _pilot?.stop();
      }
      if (_saveSoon != null) unawaited(_save());
    }
  }

  @override
  Future<void> dispose() async {
    _ending?.cancel();
    _pilot?.stop();
    _ticks?.cancel();
    if (_saveSoon != null) await _save();
    await _saving;
    await _feed?.cancel();
    await _changes.close();
    _session.dispose();
    _writers.dispose();
  }
}

/// Everything demo mode keeps on disk.
final class _World {
  _World({
    required this.db,
    required this.vault,
    this.userId,
    Map<String, Map<String, String>>? rows,
  }) : rows = rows ?? {};

  /// Reads what was saved. With [now] the demo also catches up on the days it was closed.
  factory _World.decode(String text, {DateTime? now}) {
    final j = asJson(jsonDecode(text));
    final db = Db.fromJson(j);
    if (now != null) carryOnDemo(db, now);
    return _World(
      db: db,
      vault: {for (final e in asJson(j['vault']).entries) e.key: e.value! as String},
      userId: j.strOrNull('userId'),
      rows: _encodeRows(db),
    );
  }

  final Db db;

  /// The password hashes, by the id of the account.
  final Map<String, String> vault;

  /// Who was signed in. Null for nobody.
  final String? userId;

  /// The records of [db] once more as JSON, by collection and id.
  final Map<String, Map<String, String>> rows;

  static Map<String, Map<String, String>> _encodeRows(Db db) => {
    for (final col in Col.values)
      col.name: {for (final e in db.all<Entity>(col)) e.id: jsonEncode(e.toJson())},
  };

  String encode() {
    final out = StringBuffer('{"counters":${jsonEncode(db.counters)},"vault":${jsonEncode(vault)}');
    if (userId != null) out.write(',"userId":${jsonEncode(userId)}');
    rows.forEach((col, byId) {
      out
        ..write(',"$col":[')
        ..writeAll(byId.values, ',')
        ..write(']');
    });
    out.write('}');
    return out.toString();
  }
}

/// Runs away from the UI thread: reads the saved world, or builds a new one.
_World _load((String?, DateTime) input) {
  final (text, now) = input;
  if (text != null) {
    try {
      return _World.decode(text, now: now);
    } on Object catch (e) {
      debugPrint('The demo could not catch up: $e');
    }
    try {
      return _World.decode(text);
    } on Object catch (e) {
      debugPrint('Saved demo data was unreadable, starting again: $e');
    }
  }
  final demo = buildDemoWorld(now);
  return _World(db: demo.db, vault: demo.vault, rows: _World._encodeRows(demo.db));
}
