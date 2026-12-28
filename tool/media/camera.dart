import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'phone.dart';

/// Films the running app into `build/media/<name>.mkv`, with a fingertip where it is touched.
///
/// A test decides itself how fast time goes by, so every frame is taken at exactly the right
/// moment, however long it takes to draw. The film is as smooth on a slow computer as on a fast one.
/// The frames go straight to ffmpeg, which has to be installed.
final class Camera {
  Camera(this.tester, this.name, {this.fps = 30, this.clock, this.before, this.format = lossless});

  final WidgetTester tester;
  final String name;
  final int fps;

  /// What the clock on top of the phone says. Without one there is no phone around the picture.
  final DateTime Function()? clock;

  /// Gets the next frame ready.
  final Future<void> Function()? before;

  /// How ffmpeg stores the film.
  final List<String> format;

  /// Keeps every pixel, and what is see-through.
  static const lossless = ['-c:v', 'ffv1', '-pix_fmt', 'bgra'];

  /// Much smaller, and as good as the original to the eye.
  static const compact = [
    ...['-vf', 'scale=out_color_matrix=bt709:out_range=tv'],
    ...['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '14', ...everywhere],
  ];

  /// What every phone and browser can play. The marks say which colours the numbers in the file
  /// stand for. Without them, some players show a slightly different green.
  static const everywhere = [
    ...['-pix_fmt', 'yuv420p', '-color_range', 'tv'],
    ...['-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709'],
  ];

  late final Process _film;
  late final Size _size;
  int _frames = 0;

  /// How many pixels a film has across and down.
  static (int, int) pixels(Size size) => (size.width.ceil(), size.height.ceil());

  Offset? _finger;
  double _press = 0;
  bool _down = false;

  /// Milliseconds on film so far.
  int get now => (_frames * 1000 / fps).round();

  Future<void> start() async {
    // Tests leave shadows out. They only come back when everything is painted again.
    debugDisableShadows = false;
    for (final box in tester.allRenderObjects.whereType<RenderBox>()) {
      box.markNeedsPaint();
    }
    _size = tester.view.physicalSize;
    final (width, height) = pixels(_size);
    await tester.runAsync(() async {
      await Directory('build/media').create(recursive: true);
      _film = await Process.start('ffmpeg', [
        ...['-loglevel', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba'],
        ...['-s', '${width}x$height', '-r', '$fps', '-i', 'pipe:0'],
        ...[...format, 'build/media/$name.mkv'],
      ]);
      _film.stdout.drain<void>().ignore();
      _film.stderr.transform(utf8.decoder).listen(stdout.write);
    });
  }

  Future<void> stop() async {
    debugDisableShadows = true;
    await tester.runAsync(() async {
      await _film.stdin.close();
      final code = await _film.exitCode;
      if (code != 0) fail('ffmpeg ended with $code');
    });
  }

  final _cues = <({int at, void Function() work})>[];
  final _hurries = <({int from, int to, int times})>[];

  /// Does [work] when the film has reached [ms], whatever the finger is doing then.
  void at(int ms, void Function() work) => _cues
    ..add((at: ms, work: work))
    ..sort((a, b) => a.at.compareTo(b.at));

  /// Lets time go by [times] as fast between [from] and [to].
  void hurry(int from, int to, {required int times}) =>
      _hurries.add((from: from, to: to, times: times));

  /// Lets [ms] go by on camera.
  Future<void> roll(int ms) => until(now + ms);

  /// Films until [ms] after the start.
  Future<void> until(int ms) async {
    while (now < ms) {
      while (_cues.isNotEmpty && _cues.first.at <= now) {
        _cues.removeAt(0).work();
      }
      await before?.call();
      final times = _hurries.where((h) => now >= h.from && now < h.to).firstOrNull?.times ?? 1;
      // Never bigger steps than those of a phone with 60 frames in a second.
      final parts = math.max(1, (60 / fps).round());
      for (var i = 0; i < parts * times; i++) {
        await tester.pump(Duration(microseconds: 1000000 ~/ fps ~/ parts));
      }
      _press += ((_down ? 1 : 0) - _press) * (1 - math.pow(0.3, 15 / fps));
      await _frame();
    }
  }

  Future<void> _frame() async {
    // ignore: invalid_use_of_protected_member, the layer is only reachable this way in tests
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    await tester.runAsync(() async {
      var image = await layer.toImage(Offset.zero & _size);
      if (clock case final clock?) {
        image = await dressed(
          image,
          scale: tester.view.devicePixelRatio,
          time: clock(),
          finger: _finger,
          press: _press,
        );
      }
      final bytes = await image.toByteData();
      image.dispose();
      _film.stdin.add(bytes!.buffer.asUint8List());
      await _film.stdin.flush();
    });
    _frames++;
  }

  /// How long the finger is seen before it does something.
  static const reach = 130;

  /// How long a tap takes.
  static const hold = 90;

  Future<void> _reach(Offset at) async {
    _finger = at;
    _down = true;
    await roll(reach);
  }

  /// Taps [what], then lets [then] milliseconds go by.
  Future<void> tap(Finder what, {int then = 500, Offset nudge = Offset.zero}) async {
    final at = tester.getCenter(what.first) + nudge;
    await _reach(at);
    final touch = await tester.startGesture(at);
    await roll(hold);
    await touch.up();
    _down = false;
    await roll(then);
  }

  /// Drags from [from] by [by] in [ms], lets go, and lets [then] milliseconds go by.
  Future<void> drag(Offset from, Offset by, {int ms = 500, int then = 600}) async {
    await _reach(from);
    final touch = await tester.startGesture(from);
    final steps = math.max(2, ms * fps ~/ 1000);
    var last = 0.0;
    for (var i = 1; i <= steps; i++) {
      final t = Curves.easeInOut.transform(i / steps);
      await touch.moveBy(by * (t - last), timeStamp: Duration(milliseconds: ms * i ~/ steps));
      last = t;
      _finger = from + by * t;
      await roll(1000 ~/ fps);
    }
    await touch.up();
    _down = false;
    await roll(then);
  }

  /// Types [text] letter by letter into [field].
  Future<void> type(Finder field, String text, {int then = 600}) async {
    for (var i = 1; i <= text.length; i++) {
      await tester.enterText(field, text.substring(0, i));
      await roll(70);
    }
    await roll(then);
  }
}

/// Turns the film [name] into the moving picture `docs/media/<name>.webp`, which starts over at the
/// end. GitHub shows one like any other picture, and no film from the repository.
///
/// The moment [still] is saved as `docs/media/<name>-still.webp` as well, for people whose phone or
/// computer asks for less motion.
Future<void> animate(
  WidgetTester tester,
  String name, {
  required int width,
  required Duration still,
  int fps = 20,
  int quality = 78,
}) async {
  // Shrinking leaves pixels along the edges that nobody can see through or see at all. A moving WebP
  // paints every frame on top of the last one, so that they would add up to a dark line.
  const clean = "format=bgra,lutrgb=a='if(lt(val,16),0,if(gt(val,239),255,val))'";
  Future<void> save(List<String> from, String look, List<String> how, String to) async {
    final done = await Process.run('ffmpeg', [
      ...['-nostdin', '-loglevel', 'error', '-y', ...from, '-i', 'build/media/$name.mkv'],
      ...['-vf', '${look}scale=$width:-2:flags=lanczos,$clean', ...how, 'docs/media/$to.webp'],
    ]);
    if (done.exitCode != 0) fail('${done.stderr}');
  }

  await tester.runAsync(() async {
    await Directory('docs/media').create(recursive: true);
    const same = ['-lossless', '0', '-compression_level', '5'];
    await save(const [], 'fps=$fps,', [
      '-c:v',
      'libwebp_anim',
      ...same,
      '-quality',
      '$quality',
      '-loop',
      '0',
    ], name);
    await save(
      ['-ss', '${still.inMilliseconds / 1000}'],
      '',
      ['-frames:v', '1', '-c:v', 'libwebp', ...same, '-quality', '90'],
      '$name-still',
    );
  });
}
