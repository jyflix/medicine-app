import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pharmacy_core/pharmacy_core.dart';

import 'config.dart';
import 'disk.dart';

/// Rows by id, by table. A table is a kind of record, such as `orders`, or something that only
/// the server keeps, such as `sessions`.
typedef Tables = Map<String, Map<String, Object?>>;

/// Turns what was saved as the row [id] of [table] back into what it was.
typedef Reader = Object Function(String table, String id, Object row);

/// What one change did to the tables.
final class Patch {
  const Patch(this.seq, {required this.puts, required this.removes, this.soft = false});

  /// Counts the changes, without gaps.
  final int seq;

  /// The rows that were added or replaced.
  final Tables puts;

  /// The ids of the rows that are gone, by table.
  final Map<String, List<String>> removes;

  /// Not worth waiting for the disk, because the next one replaces it anyway.
  final bool soft;

  /// Without [soft], which is said once for a whole line of the journal.
  Json toJson() => {'seq': seq, 'puts': puts, 'removes': removes};
}

/// Keeps the tables on the disk, so that nothing is lost once it was confirmed to anybody.
///
/// Each change becomes a line at the end of a journal. When the journal is long, everything is
/// written to a snapshot and a new journal begins: `snapshot-7.jsonl` holds all that happened
/// before `journal-7.jsonl`. The snapshot before the newest and the journals since are kept. So if
/// the newest one is ever damaged, a person can take it out of the folder and nothing is lost.
///
/// Every line starts with a checksum. A power cut can only spoil the end of a journal, which
/// nobody was told about yet. Damage anywhere else means that the disk or a person did
/// something wrong, and is reported instead of being papered over.
final class Journal {
  Journal(this.folder, {required this.warn, this.longest = 16 << 20});

  /// Holds the journals, the snapshots and a lock. It is created when it is missing.
  final Directory folder;

  /// Is told about damage that does no harm.
  final void Function(String) warn;

  /// The size in bytes at which a new journal should begin.
  final int longest;

  static const _format = 1;

  RandomAccessFile? _file;
  RandomAccessFile? _lock;
  int _number = 0;
  int _size = 0;
  bool _hasUnflushed = false;
  bool _isRotating = false;

  /// The step that was asked for last. Each one starts when the one before it is done, and
  /// after one that failed none of the later ones run.
  Future<void> _last = Future.value();

  /// Changes waiting to be written together, which saves the disk some work when it is busy.
  List<Patch>? _batch;

  // ── Reading ───────────────────────────────────────────────────────────────

  /// Takes the folder for this program and reads what is in it: all tables and the number of
  /// the last change, or null when nothing was saved yet.
  ///
  /// Each row goes through [read] as soon as it is there. To have the whole shop in memory as it
  /// was saved, and only then turn it into records, would take three times the room.
  Future<({Tables tables, int seq})?> open(Reader read) async {
    await folder.create(recursive: true);
    _lock = await File('${folder.path}/lock').open(mode: FileMode.append);
    try {
      await _lock!.lock();
    } on FileSystemException {
      throw StartProblem('Another server is already using ${folder.path}.');
    }
    final snapshots = _numbers('snapshot');
    final journals = _numbers('journal');
    if (snapshots.isEmpty) {
      if (journals.isEmpty) return null;
      throw StartProblem.damaged(
        'The snapshot that belongs to ${_name('journal', journals.first)} is missing.',
      );
    }
    _number = max(snapshots.last, journals.lastOrNull ?? 0);
    final tables = <String, Map<String, Object?>>{};
    var seq = await _readSnapshot(snapshots.last, tables, read);
    for (var n = snapshots.last; n <= _number; n++) {
      seq = await _readJournal(n, tables, read, seq);
    }
    return (tables: tables, seq: seq);
  }

  String _name(String kind, int number) => '$kind-$number.jsonl';
  File _at(String name) => File('${folder.path}/$name');

  List<int> _numbers(String kind) {
    final name = RegExp('/$kind-(\\d+)\\.jsonl\$');
    return [
      for (final file in folder.listSync())
        if (name.firstMatch(file.uri.path) case final match?) int.parse(match[1]!),
    ]..sort();
  }

  Future<int> _readSnapshot(int number, Tables tables, Reader read) async {
    final name = _name('snapshot', number);
    int? seq;
    var rows = 0;
    var isComplete = false;
    var line = 0;
    await for (final data in _linesOf(name)) {
      line++;
      switch (data) {
        case {'format': final int format, 'seq': final int last}:
          if (format > _format) throw StartProblem('$name needs a newer version of this server.');
          seq = last;
        case [final String table, final String id, final Object row]:
          (tables[table] ??= {})[id] = read(table, id, row);
          rows++;
        case {'rows': final int count}:
          isComplete = count == rows;
        default:
          throw StartProblem.damaged('$name is damaged in line $line.');
      }
    }
    if (seq == null || !isComplete) throw StartProblem.damaged('$name is not complete.');
    return seq;
  }

  /// Applies a journal to [tables], which hold everything up to the change [seq].
  Future<int> _readJournal(int number, Tables tables, Reader read, int seq) async {
    final name = _name('journal', number);
    if (!_at(name).existsSync()) throw StartProblem.damaged('$name is missing.');
    var line = 0;
    int? damaged;
    await for (final data in _linesOf(name)) {
      line++;
      if (data is! Json) {
        damaged ??= line;
      } else if (damaged == null) {
        for (final patch in data.list('changes', (j) => j)) {
          if (patch['seq'] != seq + 1) {
            throw StartProblem.damaged(
              '$name continues with change ${patch['seq']} after change $seq.',
            );
          }
          _apply(patch, tables, read);
          seq++;
        }
      } else if (data['soft'] != true) {
        // This one was only written once everything before it was safe on the disk.
        throw StartProblem.damaged('$name is damaged in line $damaged.');
      }
    }
    if (damaged != null) {
      warn(
        'The end of $name was cut off, most likely by a power cut. '
        'Nobody was told about the change that was being saved, so it is left out.',
      );
    }
    return seq;
  }

  static void _apply(Json patch, Tables tables, Reader read) {
    asJson(patch['puts']).forEach((table, rows) {
      final all = tables[table] ??= {};
      asJson(rows).forEach((id, row) => all[id] = read(table, id, row!));
    });
    asJson(patch['removes']).forEach((table, ids) {
      (ids! as List<Object?>).forEach((tables[table] ??= {}).remove);
    });
  }

  /// The lines of a file, with null for each one that is not as it was written.
  Stream<Object?> _linesOf(String name) => _at(name)
      .openRead()
      // Damage can hit in the middle of a letter. The checksum finds it, so it may pass here.
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .map((line) {
        if (line.length <= _sumLength) return null;
        final json = line.substring(_sumLength + 1);
        final isIntact = line.startsWith('${_sumOf(utf8.encode(json))} ');
        return isIntact ? jsonDecode(json) : null;
      });

  // ── Writing ───────────────────────────────────────────────────────────────

  static const _sumLength = 16;

  /// 64-bit FNV-1a. It only has to notice damage, not a forger, and is many times as fast as
  /// something that would.
  static String _sumOf(Uint8List bytes) {
    var sum = 0xcbf29ce484222325;
    // Counting along is much faster here than for-in.
    for (var i = 0; i < bytes.length; i++) {
      sum = (sum ^ bytes[i]) * 0x100000001b3;
    }
    String half(int bits) => (bits & 0xffffffff).toRadixString(16).padLeft(8, '0');
    return half(sum >>> 32) + half(sum);
  }

  static Uint8List _line(Object data) {
    final json = utf8.encode(jsonEncode(data));
    final line = BytesBuilder(copy: false)
      ..add(ascii.encode('${_sumOf(json)} '))
      ..add(json)
      ..addByte(10);
    return line.takeBytes();
  }

  /// Everything handed to [save] so far is on the disk once this completes.
  Future<void> get settled => _last;

  /// Whether it is time for [rotate].
  bool get isLong => _size > longest && !_isRotating;

  /// Adds [patch] to the journal, and completes when it is safe on the disk.
  Future<void> save(Patch patch) {
    if (_batch case final waiting?) {
      waiting.add(patch);
      return _last;
    }
    final batch = _batch = [patch];
    return _last = _last.then((_) {
      if (identical(_batch, batch)) _batch = null;
      return _write(batch);
    });
  }

  Future<void> _write(List<Patch> batch) async {
    final file = _file!;
    final isSoft = batch.every((p) => p.soft);
    // Whatever was not flushed goes first. If this line could reach the disk before that one,
    // a power cut could leave a hole that looks like damage.
    if (_hasUnflushed && !isSoft) await file.flush();
    final line = _line({'changes': batch, if (isSoft) 'soft': true});
    await file.writeFrom(line);
    if (!isSoft) await file.flush();
    _hasUnflushed = isSoft;
    _size += line.length;
  }

  /// Begins a new journal, and writes [tables], which hold everything up to the change [seq],
  /// to a snapshot. Changes that come in meanwhile do not wait for the snapshot.
  Future<void> rotate(Tables tables, int seq) async {
    _isRotating = true;
    _batch = null; // What comes now belongs in the new journal.
    final number = ++_number;
    try {
      await (_last = _last.then((_) => _begin(number)));
      await _writeSnapshot(number, tables, seq);
      _dropOld();
    } finally {
      _isRotating = false;
    }
  }

  Future<void> _begin(int number) async {
    await _file?.flush();
    await _file?.close();
    _file = await _at(_name('journal', number)).open(mode: FileMode.append);
    syncFolder(folder);
    _size = 0;
    _hasUnflushed = false;
  }

  Future<void> _writeSnapshot(int number, Tables tables, int seq) async {
    // Only a complete snapshot gets its real name.
    final file = _at('snapshot-$number.new');
    final out = await file.open(mode: FileMode.write);
    try {
      final chunk = BytesBuilder(copy: false)..add(_line({'format': _format, 'seq': seq}));
      var count = 0;
      for (final MapEntry(key: table, value: rows) in tables.entries) {
        for (final MapEntry(key: id, value: row) in rows.entries) {
          chunk.add(_line([table, id, row]));
          count++;
          // Waiting for the disk now and then also lets the phones have a turn.
          if (chunk.length > 1 << 16) await out.writeFrom(chunk.takeBytes());
        }
      }
      chunk.add(_line({'rows': count}));
      await out.writeFrom(chunk.takeBytes());
      await out.flush();
    } catch (_) {
      // The disk may be full, and the journal needs the room more.
      await file.delete();
      rethrow;
    } finally {
      await out.close();
    }
    await file.rename(_at(_name('snapshot', number)).path);
    syncFolder(folder);
  }

  /// Deletes what neither the newest snapshot nor the one before it needs.
  void _dropOld() {
    final snapshots = _numbers('snapshot');
    final oldest = snapshots[max(0, snapshots.length - 2)];
    for (final kind in ['snapshot', 'journal']) {
      for (final number in _numbers(kind).where((n) => n < oldest)) {
        _at(_name(kind, number)).deleteSync();
      }
    }
    // A snapshot that was being written when the server stopped.
    for (final file in folder.listSync()) {
      if (file.path.endsWith('.new')) file.deleteSync();
    }
  }

  /// Waits for what is being saved and lets go of the folder.
  Future<void> close() async {
    try {
      await _last;
      await _file?.flush();
    } finally {
      await _file?.close();
      await _lock?.close();
    }
  }
}
