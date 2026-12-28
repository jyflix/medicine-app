import 'package:pharmacy_core/pharmacy_core.dart';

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

  /// When it arrived. A photo that nothing uses is deleted a day later.
  final DateTime at;

  /// Without the id, which is the key of its row.
  Json toJson() => {'userId': userId, 'type': type, 'at': at.millisecondsSinceEpoch};
}

/// Everything there is to know about one pharmacy, in memory.
final class Books {
  Books({Db? db, Map<String, String>? vault}) : db = db ?? Db(), vault = vault ?? {};

  /// Takes over [tables], whose rows have been through [read].
  factory Books.of(Tables tables) {
    Map<String, T> table<T>(String name) => tables[name]?.cast() ?? {};
    final books = Books(vault: {...table('vault')});
    for (final col in Col.values) {
      table<Entity>(col.name).values.forEach((row) => books.db.put(col, row));
    }
    books.db.counters.addAll(table('counters'));
    books.sessions.addAll(table('sessions'));
    books.answers.addAll(table('answers'));
    books.photos.addAll(table('photos'));
    return books;
  }

  /// Turns the saved [row] called [id] in one of the [tables] back into what it was.
  static Object read(String table, String id, Object row) {
    T as<T extends Object>() =>
        row is T ? row : throw const FormatException('A row has the wrong type.');
    try {
      return switch (table) {
        'counters' => as<int>(),
        'vault' => as<String>(),
        'sessions' => SignedIn.fromJson(id, asJson(row)),
        'answers' => asJson(row),
        'photos' => Photo.fromJson(id, asJson(row)),
        _ =>
          _cols[table]?.read(asJson(row)) ??
              (throw StartProblem.damaged(
                'The saved data has "$table", which this version does not know.',
              )),
      };
    } on FormatException catch (e) {
      throw StartProblem.damaged('The saved $table cannot be read, see "$id". ${e.message}');
    }
  }

  static final _cols = {for (final col in Col.values) col.name: col};

  /// The shop's own records.
  final Db db;

  /// Password hashes by user id.
  final Map<String, String> vault;

  /// Who is signed in, by a hash of the token.
  final Map<String, SignedIn> sessions = {};

  /// What calls with a key were answered, by who asked and the key.
  final Map<String, Json> answers = {};

  /// Photos by id.
  final Map<String, Photo> photos = {};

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
