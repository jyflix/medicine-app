import 'dart:io';
import 'dart:typed_data';

/// Small named files, private to the app. A name can lead into a folder, such as `photos/pic_1`.
/// Reading a file that is not there gives null.
abstract interface class Files {
  Future<String?> readText(String name);
  Future<void> writeText(String name, String text);
  Future<Uint8List?> readBytes(String name);
  Future<void> writeBytes(String name, Uint8List bytes);
  Future<void> delete(String name);

  /// What lies in [folder], and when it was written.
  Future<Map<String, DateTime>> list(String folder);
}

/// Keeps the files on the phone, in the folder [root].
final class DiskFiles implements Files {
  const DiskFiles(this.root);

  final String root;

  File _file(String name) => File('$root/$name');

  @override
  Future<String?> readText(String name) async {
    final file = _file(name);
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<Uint8List?> readBytes(String name) async {
    final file = _file(name);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> writeText(String name, String text) => _swap(name, (f) => f.writeAsString(text));

  @override
  Future<void> writeBytes(String name, Uint8List bytes) =>
      _swap(name, (f) => f.writeAsBytes(bytes));

  /// Writes beside the old file and swaps, so a crash never leaves half a file.
  Future<void> _swap(String name, Future<File> Function(File) write) async {
    final draft = _file('$name.new');
    await draft.parent.create(recursive: true);
    await write(draft);
    await draft.rename(_file(name).path);
  }

  @override
  Future<void> delete(String name) async {
    final file = _file(name);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<Map<String, DateTime>> list(String folder) async {
    final place = Directory('$root/$folder');
    if (!await place.exists()) return const {};
    return {
      await for (final file in place.list())
        file.uri.pathSegments.last: (await file.stat()).modified,
    };
  }
}

/// For tests and the web preview, where nothing needs to outlive the page.
final class MemoryFiles implements Files {
  final Map<String, Object> _all = {};

  @override
  Future<String?> readText(String name) async => _all[name] as String?;
  @override
  Future<Uint8List?> readBytes(String name) async => _all[name] as Uint8List?;
  @override
  Future<void> writeText(String name, String text) async => _all[name] = text;
  @override
  Future<void> writeBytes(String name, Uint8List bytes) async => _all[name] = bytes;
  @override
  Future<void> delete(String name) async => _all.remove(name);

  /// Nothing in here ever gets old.
  @override
  Future<Map<String, DateTime>> list(String folder) async => {
    for (final name in _all.keys)
      if (name.startsWith('$folder/')) name.substring(folder.length + 1): DateTime.now(),
  };
}
