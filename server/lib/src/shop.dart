import 'dart:async';
import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';

import 'books.dart';
import 'journal.dart';
import 'passwords.dart';
import 'sessions.dart';

/// A record that a change touched. Null means that it was not there, or is not any more.
typedef Touch = ({Col<Entity> col, String id, Entity? was, Entity? now});

/// What a call was answered, and the number of the change that it made.
typedef Reply<T> = ({T result, int seq});

/// One change, for telling the phones that are connected.
final class News {
  const News({
    required this.seq,
    required this.touches,
    required this.ended,
    required this.by,
    required this.saved,
  });

  /// The number of the latest change.
  final int seq;

  /// The records it changed. None when it was only about passwords, sessions or photos, or when
  /// somebody only looked something up.
  final List<Touch> touches;

  /// Ids of sessions that are over.
  final Set<String> ended;

  /// Whose call this was. They hear of it even if nothing changed that they can see.
  final SignedIn? by;

  /// Until this completes, nobody may be told.
  final Future<void> saved;
}

/// The pharmacy, and the only way to change it.
///
/// A change is made in memory in one go, so two of them never mix. Then it is written to the
/// disk, and once it is safe there, people are told. This way nobody ever sees or relies on
/// anything that a power cut could undo. The one exception is where a rider is (`soft`): that is
/// told without waiting for the disk, because the next position replaces it.
final class Shop {
  Shop(
    this.books,
    this._journal, {
    required this.now,
    required this._warn,
    this._seq = 0,
    RoutePlanner? planner,
  }) : _saved = books.tables,
       sessions = Sessions(books.sessions, now),
       engine = Engine(
         db: books.db,
         vault: books.vault,
         clock: now,
         passwords: quickPasswords,
         planner: planner,
       ) {
    engine.changes.listen(
      (touched) => touched.forEach((col, ids) => (_touched[col] ??= {}).addAll(ids)),
    );
  }

  /// Everything the shop knows. It is changed inside of [change], which saves what is different
  /// afterwards. What may get lost, such as when a session was used last, can change outside of it
  /// and is saved with the next change.
  final Books books;

  /// The rules of the shop. Commands run inside of [change], or of [look] when they only read.
  final Engine engine;
  final Sessions sessions;

  /// The clock. Tests bring their own.
  final DateTime Function() now;

  /// Called for every change, in order.
  void Function(News)? onNews;

  final Journal _journal;
  final void Function(String) _warn;

  /// Everything as it was last handed to the journal.
  final Map<String, Map<String, Object>> _saved;

  /// What the engine touched since then.
  final Touched _touched = {};
  int _seq;

  Future<void>? _rotation;
  final _broken = Completer<Object>();

  Db get db => books.db;

  /// The number of the latest change.
  int get seq => _seq;

  /// Completes when everything up to now is safe on the disk.
  Future<void> get settled => _journal.settled;

  /// Completes with the reason when something could not be saved. Memory is then ahead of the
  /// disk for good, so the only way on is to stop and start again from what is on the disk.
  Future<Object> get broken => _broken.future;

  /// Whose [session] it is. There always is somebody, because sessions end with their account.
  AppUser userOf(SignedIn session) => db.get(Col.users, session.userId);

  /// Writes the first snapshot. Until this completes, nothing can be changed.
  Future<void> start() => _journal.rotate(_copy(), _seq);

  /// Waits until everything is saved, and lets go of the folder.
  Future<void> close() async {
    await _rotation;
    await _journal.close();
  }

  /// Runs [work] and saves what it changed: records, passwords, sessions, photos. If anything
  /// did change, [also] may add to it. Completes when all of it is safe on the disk.
  Future<Reply<T>> change<T>(
    T Function() work, {
    SignedIn? by,
    bool soft = false,
    void Function(T result, int seq)? also,
  }) async {
    final result = work();
    _publish(by: by, soft: soft, also: (seq) => also?.call(result, seq));
    final seq = _seq;
    await _journal.settled;
    return (result: result, seq: seq);
  }

  /// Runs [work], which only looks something up, for [by]. Completes when all that it may have
  /// come across is safe on the disk.
  Future<Reply<T>> look<T>(T Function() work, {required SignedIn by}) async {
    final reply = (result: work(), seq: _seq);
    final saved = _journal.settled;
    onNews?.call(News(seq: _seq, touches: const [], ended: const {}, by: by, saved: saved));
    await saved;
    return reply;
  }

  /// Finds out what is different from what was saved last, hands it to the journal, and passes the
  /// news on. [also] may write something down when there is a change, under its number.
  void _publish({required SignedIn? by, required bool soft, required void Function(int seq) also}) {
    final Tables puts = {};
    final removes = <String, List<String>>{};

    void check(String table, String id, Object? now) {
      final saved = _saved[table]!;
      if (saved[id] == now) return;
      if (now == null) {
        saved.remove(id);
        (removes[table] ??= []).add(id);
      } else {
        (puts[table] ??= {})[id] = saved[id] = now;
      }
    }

    void checkAll(String table, Map<String, Object> rows) {
      rows.forEach((id, row) => check(table, id, row));
      if (_saved[table]!.length == rows.length) return;
      for (final id in _saved[table]!.keys.toList()) {
        if (!rows.containsKey(id)) check(table, id, null);
      }
    }

    final touches = <Touch>[];
    _touched.forEach((col, ids) {
      for (final id in ids) {
        final was = _saved[col.name]![id] as Entity?;
        final now = db.find<Entity>(col, id);
        if (identical(was, now)) continue;
        touches.add((col: col, id: id, was: was, now: now));
        check(col.name, id, now);
      }
    });
    _touched.clear();

    // Whoever was removed or given another password is signed out, except on the device that
    // the password was changed with. Whoever was blocked is not: there is little they can still
    // see or do, but they need to hear when that is over.
    final hashes = _saved['vault']!;
    sessions.endWhere((s) {
      if (db.find(Col.users, s.userId) == null) return true;
      final hash = hashes[s.userId];
      return hash != null && hash != books.vault[s.userId] && s.id != by?.id;
    });

    checkAll('counters', db.counters);
    checkAll('vault', books.vault);
    checkAll('sessions', books.sessions);
    checkAll('photos', books.photos);
    if (puts.isNotEmpty || removes.isNotEmpty) {
      also(++_seq);
      checkAll('answers', books.answers);
      _journal
          .save(Patch(_seq, puts: puts, removes: removes, soft: soft))
          .catchError((Object error) => _broken.isCompleted ? null : _broken.complete(error));
      if (_journal.isLong) _rotation = _rotate();
    }

    onNews?.call(
      News(
        seq: _seq,
        touches: touches,
        ended: {...?removes['sessions']},
        by: by,
        saved: _journal.settled,
      ),
    );
  }

  Tables _copy() => {
    for (final MapEntry(:key, :value) in _saved.entries) key: {...value},
  };

  Future<void> _rotate() async {
    try {
      await _journal.rotate(_copy(), _seq);
    } on FileSystemException catch (e) {
      _warn('Could not write a snapshot: ${e.osError?.message ?? e.message}. Is the disk full?');
    }
  }
}
