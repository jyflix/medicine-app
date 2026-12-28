import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';

import 'books.dart';
import 'disk.dart';
import 'sessions.dart';
import 'shop.dart';

/// Keeps the photos that people send, and decides who may see which.
final class Photos {
  Photos(Directory data, this._shop, {required this._warn, required this._room})
    : _folder = Directory('${data.path}/photos') {
    _folder.createSync(recursive: true);
  }

  /// The size of the largest photo that is taken, in bytes.
  static const largest = 6 << 20;

  /// How many photos that nothing uses are kept, for one person and for all of them together.
  /// Anybody can open an account and send some, so there has to be an end to it.
  static const _mostOfOne = 20, _mostOfAll = 200;

  /// What photos leave free on the disk, in bytes. Without any room the shop would have to stop.
  static const _spare = 512 << 20;

  final Directory _folder;
  final Shop _shop;
  final void Function(String) _warn;

  /// How many bytes are left on the disk, or null when nobody knows.
  final int? Function(Directory) _room;
  final _random = Random.secure();
  bool _isFull = false;

  /// Keeps the picture that [me] sends and returns its id.
  Future<String> add(SignedIn me, Stream<List<int>> picture) async {
    _checkRoom();
    const letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final id = 'pic_${List.generate(16, (_) => letters[_random.nextInt(letters.length)]).join()}';
    var file = File('${_folder.path}/$id.part');
    final List<String> dropped;
    try {
      final type = await _write(file, picture);
      file = await file.rename('${_folder.path}/$id');
      syncFolder(_folder);
      final change = await _shop.change(() {
        if (!_shop.sessions.has(me)) throw const AppFault.signedOut();
        _shop.books.photos[id] = Photo(id: id, userId: me.userId, type: type, at: _shop.now());
        return _dropUnused(me.userId);
      });
      dropped = change.result;
    } catch (_) {
      _delete(file);
      rethrow;
    }
    for (final id in dropped) {
      _delete(File('${_folder.path}/$id'));
    }
    return id;
  }

  /// Files can be missing when somebody restored a backup without its photos.
  static void _delete(File file) {
    if (file.existsSync()) file.deleteSync();
  }

  /// Writes [picture] to [file], and says what kind it is.
  Future<String> _write(File file, Stream<List<int>> picture) async {
    final out = await file.open(mode: FileMode.write);
    try {
      await for (final some in picture) {
        // Many can be on their way at the same time, so asking once at the start is not enough.
        _checkRoom();
        await out.writeFrom(some);
      }
      await out.setPosition(0);
      final type = _typeOf(await out.read(12));
      if (type == null) {
        throw const AppFault('bad-input', 'Please choose a JPEG, PNG or WebP photo.');
      }
      await out.flush();
      return type;
    } finally {
      await out.close();
    }
  }

  /// Refuses photos while there is little room left on the disk, and says so once to whoever
  /// runs the server.
  void _checkRoom() {
    final wasFull = _isFull;
    _isFull = (_room(_folder) ?? _spare) < _spare;
    if (!_isFull) return;
    if (!wasFull) _warn('The disk is almost full, so no more photos are taken. Please make room.');
    throw const AppFault(
      'no-room',
      'The pharmacy has no room for more photos right now. Please tell the shop.',
    );
  }

  /// Forgets the oldest photos that nothing uses when [userId] or everybody together has too
  /// many of them, and returns their ids.
  List<String> _dropUnused(String userId) {
    final photos = _shop.books.photos, used = _used;
    // In the order in which they came.
    final unused = [...photos.keys.where((id) => !used.contains(id))];
    final mine = [...unused.where((id) => photos[id]!.userId == userId)];
    final old = mine.length > _mostOfOne
        ? mine.sublist(0, mine.length - _mostOfOne)
        : unused.sublist(0, max(0, unused.length - _mostOfAll));
    old.forEach(photos.remove);
    return old;
  }

  /// Goes by what is in the file, because anything can be called a photo.
  static String? _typeOf(List<int> start) {
    final text = latin1.decode(start);
    if (text.startsWith('\xFF\xD8\xFF')) return 'image/jpeg';
    if (text.startsWith('\x89PNG\r\n\x1A\n')) return 'image/png';
    return RegExp('^RIFF.{4}WEBP', dotAll: true).hasMatch(text) ? 'image/webp' : null;
  }

  /// The photo [id] if it is there and [who] may see it, otherwise null.
  ({File file, String type})? open(AppUser who, String id) {
    if (!canSee(who, id)) return null;
    final file = File('${_folder.path}/$id');
    // Missing when somebody restored a backup without its photos.
    return file.existsSync() ? (file: file, type: _shop.books.photos[id]!.type) : null;
  }

  static const _placesWithPhotos = <Col<Entity>>[Col.products, Col.prescriptions, Col.threads];

  /// Ids of all photos that some record shows.
  Set<String> get _used => {
    for (final col in _placesWithPhotos)
      for (final row in _shop.db.all(col)) ..._photosIn(row),
  };

  static Iterable<String> _photosIn(Entity row) => switch (row) {
    Product(:final photo?) => [photo],
    Prescription(:final photos) => photos,
    ChatThread(:final messages) => messages.map((m) => m.photo).nonNulls,
    _ => const [],
  };

  /// Whether [who] may see the photo [id]. A photo is for whoever may see a record that shows
  /// it. While it is not used anywhere yet, it is for whoever sent it.
  bool canSee(AppUser who, String id) {
    final photo = _shop.books.photos[id];
    if (photo == null) return false;
    var isUsed = false;
    for (final col in _placesWithPhotos) {
      for (final row in _shop.db.all(col).where((r) => _photosIn(r).contains(id))) {
        // Old orders show products that are no longer for sale.
        if (row is Product || seenBy(who, col, row) != null) return true;
        isUsed = true;
      }
    }
    return !isUsed && photo.userId == who.id;
  }

  /// Deletes photos that were sent more than a day ago and are not used anywhere, for example
  /// because the prescription they belonged to was deleted.
  Future<void> tidy() async {
    final yesterday = _shop.now().subtract(const Duration(days: 1));
    await _shop.change(() {
      final used = _used;
      _shop.books.photos.removeWhere((id, p) => p.at.isBefore(yesterday) && !used.contains(id));
    });
    await for (final file in _folder.list()) {
      final isKept = _shop.books.photos.containsKey(file.uri.pathSegments.last);
      if (!isKept && (await file.stat()).modified.isBefore(yesterday)) await file.delete();
    }
  }
}
