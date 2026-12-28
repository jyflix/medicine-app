import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/files.dart';
import 'package:pharmacy/core/state/store.dart';

/// Files on a phone where writing takes until the test says so, or fails.
final class _SlowFiles implements Files {
  final _files = MemoryFiles();
  final waiting = <Completer<void>>[];
  bool full = false;

  @override
  Future<String?> readText(String name) => _files.readText(name);

  @override
  Future<void> writeText(String name, String text) async {
    if (full) throw StateError('No space left on this phone');
    final turn = Completer<void>();
    waiting.add(turn);
    await turn.future;
    await _files.writeText(name, text);
  }

  /// A store needs nothing else.
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('what was kept is there the next time the app opens', () async {
    final files = MemoryFiles();
    final store = await FileStore.open(files);
    expect(store.keys, isEmpty);
    store
      ..write('settings', '{"theme":"dark"}')
      ..write('person.u1.cart', 'soap')
      ..write('person.u1.draft', 'Is this gluten free? “₹10”')
      ..write('person.u1.cart', null);
    await pumpEventQueue();

    final again = await FileStore.open(files);
    expect(again.keys, unorderedEquals(['settings', 'person.u1.draft']));
    expect(again.read('settings'), '{"theme":"dark"}');
    expect(again.read('person.u1.draft'), 'Is this gluten free? “₹10”');
    expect(again.read('person.u1.cart'), isNull);
  });

  test('a file that cannot be read counts as none', () async {
    for (final damaged in ['', '{"settings"', '[]', '{"settings": 5}']) {
      final files = MemoryFiles();
      await files.writeText('settings.json', damaged);
      final store = await FileStore.open(files);
      expect(store.keys, isEmpty, reason: damaged);
      store.write('settings', '{}');
      await pumpEventQueue();
      expect((await FileStore.open(files)).read('settings'), '{}', reason: damaged);
    }
  });

  test('writes one at a time, and the last word counts', () async {
    final files = _SlowFiles();
    final store = await FileStore.open(files);
    store.write('draft', 'H');
    await pumpEventQueue();
    for (final typed in ['He', 'Hel', 'Hell', 'Hello']) {
      store.write('draft', typed);
    }
    await pumpEventQueue();
    expect(files.waiting, hasLength(1), reason: 'the first write is not over yet');
    files.waiting.last.complete();
    await pumpEventQueue();
    expect(files.waiting, hasLength(2), reason: 'all of the others go into one');
    files.waiting.last.complete();
    await pumpEventQueue();
    expect(files.waiting, hasLength(2));
    expect((await FileStore.open(files)).read('draft'), 'Hello');

    store.write('draft', 'Hello');
    await pumpEventQueue();
    expect(files.waiting, hasLength(2), reason: 'nothing changed');
  });

  test('a full phone loses nothing while the app is open', () async {
    final files = _SlowFiles()..full = true;
    final store = await FileStore.open(files);
    store.write('settings', '{}');
    await pumpEventQueue();
    expect(store.read('settings'), '{}');
    files.full = false;
    store.write('draft', 'Hello');
    await pumpEventQueue();
    files.waiting.single.complete();
    await pumpEventQueue();
    expect((await FileStore.open(files)).keys, unorderedEquals(['settings', 'draft']));
  });
}
