import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Plays a film that a `Camera` made, picture by picture.
final class Film {
  Film._(this._ffmpeg, this._bytes, this._width, this._height);

  final Process _ffmpeg;
  final StreamIterator<List<int>> _bytes;
  final int _width, _height;
  var _rest = Uint8List(0);

  static Future<Film> open(String name, {required (int, int) pixels}) async {
    final ffmpeg = await Process.start('ffmpeg', [
      ...['-nostdin', '-loglevel', 'error', '-i', 'build/media/$name.mkv'],
      ...['-f', 'rawvideo', '-pix_fmt', 'rgba', 'pipe:1'],
    ]);
    ffmpeg.stderr.drain<void>().ignore();
    return Film._(ffmpeg, StreamIterator(ffmpeg.stdout), pixels.$1, pixels.$2);
  }

  /// The next picture, or null at the end.
  Future<ui.Image?> next() async {
    final size = _width * _height * 4;
    final all = BytesBuilder(copy: false)..add(_rest);
    while (all.length < size) {
      if (!await _bytes.moveNext()) return null;
      all.add(_bytes.current as Uint8List);
    }
    final bytes = all.takeBytes();
    _rest = Uint8List.sublistView(bytes, size);
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      Uint8List.sublistView(bytes, 0, size),
      _width,
      _height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  void close() => _ffmpeg.kill();
}
