import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:pillion_core/pillion_core.dart';

import 'books.dart';
import 'disk.dart';
import 'sessions.dart';
import 'shop.dart';

/// Keeps the photos that people send, and decides who may see which.
final class Photos {
  Photos(Directory data, this._shop) : _folder = Directory('${data.path}/photos') {
    _folder.createSync(recursive: true);
  }

  /// In bytes.
  static const largest = 6 << 20;

  final Directory _folder;
  final Shop _shop;
  final _random = Random.secure();

  /// Keeps the picture that [me] sends and returns its id.
  Future<String> add(SignedIn me, Stream<List<int>> picture) async {
    const letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final id = 'pic_${List.generate(16, (_) => letters[_random.nextInt(letters.length)]).join()}';
    final part = File('${_folder.path}/$id.part');
    final file = await part.open(mode: FileMode.write);
    final String type;
    try {
      await for (final some in picture) {
        await file.writeFrom(some);
      }
      await file.setPosition(0);
      type =
          _typeOf(await file.read(12)) ??
          (throw const AppFault('bad-input', 'Please choose a JPEG, PNG or WebP photo.'));
      await file.flush();
    } catch (_) {
      await part.delete();
      rethrow;
    } finally {
      await file.close();
    }
    await part.rename('${_folder.path}/$id');
    syncFolder(_folder);
    await _shop.change(() {
      if (!_shop.sessions.has(me)) throw const AppFault.signedOut();
      _shop.books.photos[id] = Photo(id: id, userId: me.userId, type: type, at: _shop.now());
    });
    return id;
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
      final used = {
        for (final col in _placesWithPhotos)
          for (final row in _shop.db.all(col)) ..._photosIn(row),
      };
      _shop.books.photos.removeWhere((id, p) => p.at.isBefore(yesterday) && !used.contains(id));
    });
    await for (final file in _folder.list()) {
      final isKept = _shop.books.photos.containsKey(file.uri.pathSegments.last);
      if (!isKept && (await file.stat()).modified.isBefore(yesterday)) await file.delete();
    }
  }
}
