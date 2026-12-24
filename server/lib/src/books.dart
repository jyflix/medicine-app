import 'package:pillion_core/pillion_core.dart';

import 'config.dart';
import 'journal.dart';
import 'sessions.dart';

/// A photo that somebody sent. The picture itself is a file named after [id].
final class Photo {
  const Photo({required this.id, required this.userId, required this.type, required this.at});

  factory Photo.fromJson(String id, Json j) =>
      Photo(id: id, userId: j.str('userId'), type: j.str('type'), at: j.date('at'));

  final String id;

  /// Who sent it. Until it is used somewhere, nobody else may see it.
  final String userId;

  /// Such as `image/jpeg`.
  final String type;
  final DateTime at;

  Json toJson() => {'userId': userId, 'type': type, 'at': at.millisecondsSinceEpoch};
}

/// Everything there is to know about one pharmacy, in memory.
final class Books {
  Books({Db? db, Map<String, String>? vault}) : db = db ?? Db(), vault = vault ?? {};

  /// Reads back what [tables] returned before it was saved.
  factory Books.read(Tables tables) {
    final books = Books();
    for (final MapEntry(key: table, value: rows) in tables.entries) {
      try {
        rows.forEach(books._reader(table));
      } on FormatException catch (e) {
        throw StartProblem.damaged('The saved $table cannot be read. ${e.message}');
      }
    }
    return books;
  }

  /// The shop's own records.
  final Db db;

  /// Password hashes by user id.
  final Map<String, String> vault;

  /// By a hash of the token.
  final Map<String, SignedIn> sessions = {};

  /// What calls with a key were answered, by who asked and the key.
  final Map<String, Json> answers = {};

  /// Photos by id.
  final Map<String, Photo> photos = {};

  void Function(String id, Object? row) _reader(String table) {
    for (final col in Col.values) {
      if (col.name == table) return (_, row) => db.put(col, col.read(asJson(row)));
    }
    T as<T>(Object? row) =>
        row is T ? row : throw const FormatException('A row has the wrong type.');
    return switch (table) {
      'counters' => (id, row) => db.counters[id] = as(row),
      'vault' => (id, row) => vault[id] = as(row),
      'sessions' => (id, row) => sessions[id] = SignedIn.fromJson(id, asJson(row)),
      'answers' => (id, row) => answers[id] = asJson(row),
      'photos' => (id, row) => photos[id] = Photo.fromJson(id, asJson(row)),
      _ => throw StartProblem.damaged(
        'The saved data has "$table", which this version does not know.',
      ),
    };
  }

  /// All of it as rows by id, by table. Rows are never changed, only replaced, so this stays
  /// as it is while the shop goes on.
  Map<String, Map<String, Object>> get tables => {
    for (final col in Col.values) col.name: {for (final row in db.all<Entity>(col)) row.id: row},
    'counters': {...db.counters},
    'vault': {...vault},
    'sessions': {...sessions},
    'answers': {...answers},
    'photos': {...photos},
  };
}
