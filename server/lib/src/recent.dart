import 'package:pharmacy_core/pharmacy_core.dart';

/// Where to find a record.
typedef Place = (Col<Entity>, String id);

/// Remembers which records changed lately, so that a phone that was away for a while only has
/// to be sent those.
final class Recent {
  Recent(this._since, {this.most = 20000});

  /// How many records it remembers.
  final int most;

  /// It knows of everything that happened after this change.
  int _since;

  /// The number of the last change to each record, from the lowest to the highest.
  final _changes = <Place, int>{};

  /// Notes that the change [seq], which is the latest one, was to the record at [place].
  void add(Place place, int seq) {
    _changes
      ..remove(place)
      ..[place] = seq;
    if (_changes.length <= most) return;
    // Many at once, because each time it takes a while to find the oldest ones.
    final oldest = _changes.entries.take(most ~/ 4 + 1).toList();
    for (final MapEntry(key: place) in oldest) {
      _changes.remove(place);
    }
    _since = oldest.last.value;
  }

  /// The records that changed after the change [seq], or null when that is too long ago.
  List<Place>? after(int seq) {
    if (seq < _since) return null;
    return [
      for (final MapEntry(key: place, value: last) in _changes.entries)
        if (last > seq) place,
    ];
  }
}
