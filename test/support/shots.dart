import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Renders the running widget tree to PNG files in `build/shots`, so layout and motion
/// can be checked by eye. Run with `flutter test <file>` and open the images.

/// Logical size of the pretend phone.
const phone = Size(390, 844);

/// Draws everything with this many times the pixels, for pictures that people will look at:
/// `flutter test test/shots --dart-define=SHOT_SCALE=2`.
const _finer = int.fromEnvironment('SHOT_SCALE', defaultValue: 1);

bool _fontsReady = false;

/// Loads the app's real fonts and icons. Tests otherwise draw boxes for letters.
Future<void> loadFonts() async {
  if (_fontsReady) return;
  _fontsReady = true;
  final families = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<Object?>;
  for (final family in families.cast<Map<String, Object?>>()) {
    final loader = FontLoader(family['family']! as String);
    for (final font in (family['fonts']! as List<Object?>).cast<Map<String, Object?>>()) {
      loader.addFont(rootBundle.load(font['asset']! as String));
    }
    await loader.load();
  }
}

/// Gives the test a phone-sized screen with a status bar and home indicator, or with the three
/// [buttons] that many Android phones have instead.
void usePhone(
  WidgetTester tester, {
  Size size = phone,
  double scale = 1,
  double text = 1,
  bool buttons = false,
}) {
  final pixels = scale * _finer;
  final edges = FakeViewPadding(top: 47 * pixels, bottom: (buttons ? 48 : 28) * pixels);
  tester.view
    ..devicePixelRatio = pixels
    ..physicalSize = size * pixels
    ..padding = edges
    ..viewPadding = edges;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

/// The whole screen as it looks right now.
Future<ui.Image> grab(WidgetTester tester) async {
  debugDisableShadows = false;
  try {
    // Shadows only change when boxes repaint.
    for (final box in tester.allRenderObjects.whereType<RenderBox>()) {
      box.markNeedsPaint();
    }
    await tester.pump();
    final view = tester.binding.renderViews.first;
    // ignore: invalid_use_of_protected_member, the layer is only reachable this way in tests
    final layer = view.debugLayer! as OffsetLayer;
    final size = view.size * tester.view.devicePixelRatio;
    return (await tester.runAsync(() => layer.toImage(Offset.zero & size)))!;
  } finally {
    debugDisableShadows = true;
  }
}

/// The colour of the screen at [at].
Future<Color> look(WidgetTester tester, Offset at) async {
  // ignore: invalid_use_of_protected_member, the layer is only reachable this way in tests
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final bytes = await tester.runAsync(() async {
    final image = await layer.toImage(at & const Size(1, 1));
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  return Color.fromARGB(255, bytes![0], bytes[1], bytes[2]);
}

/// How much of the phone's clock and battery cannot be told from what is behind them, 0 to 1.
Future<double> hiddenClock(WidgetTester tester) async {
  final behind = await _brightness(tester, Offset.zero & _edge(tester, tester.view.padding.top));
  final symbols = _luminance(SystemChrome.latestStyle!.statusBarIconBrightness!);
  var all = 0, hidden = 0;
  for (var x = 0.04; x < 0.96; x += 0.01) {
    if (x > 0.26 && x < 0.74) continue; // The middle stays empty for the camera.
    for (var y = 0.3; y < 0.75; y += 0.05) {
      all++;
      if (_contrast(symbols, behind(x, y)) < 3) hidden++;
    }
  }
  return hidden / all;
}

/// How much of the row with the phone's own buttons has words or pictures behind it, or a colour
/// that the buttons cannot be told from, 0 to 1.
Future<double> busyButtons(WidgetTester tester) async {
  final row = _edge(tester, tester.view.viewPadding.bottom);
  final screen = tester.view.physicalSize;
  final behind = await _brightness(tester, Offset(0, screen.height - row.height) & row);
  final symbols = _luminance(SystemChrome.latestStyle!.systemNavigationBarIconBrightness!);
  final seen = [
    for (var x = 0.02; x < 0.98; x += 0.005)
      for (var y = 0.2; y < 0.8; y += 0.05) behind(x, y),
  ];
  final ground = ([...seen]..sort())[seen.length ~/ 2];
  final busy = seen.where((at) => _contrast(symbols, at) < 3 || _contrast(ground, at) > 1.2);
  return busy.length / seen.length;
}

Size _edge(WidgetTester tester, double height) => Size(tester.view.physicalSize.width, height);

/// How bright a [part] of the screen is, asked with 0 to 1 across and down.
Future<double Function(double x, double y)> _brightness(WidgetTester tester, Rect part) async {
  // ignore: invalid_use_of_protected_member, the layer is only reachable this way in tests
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final (pixels, width) = (await tester.runAsync(() async {
    final image = await layer.toImage(part);
    final bytes = await image.toByteData(), width = image.width;
    image.dispose();
    return (bytes!, width);
  }))!;
  return (double x, double y) {
    final at = ((y * part.height).floor() * width + (x * part.width).floor()) * 4;
    final (r, g, b) = (pixels.getUint8(at), pixels.getUint8(at + 1), pixels.getUint8(at + 2));
    return Color.fromARGB(255, r, g, b).computeLuminance();
  };
}

/// The phone draws its symbols in black or white.
double _luminance(Brightness symbols) => symbols == Brightness.dark ? 0 : 1;

double _contrast(double a, double b) => (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);

/// Colours on the screen are rounded to whole steps.
Matcher isColor(Color color) => within<Color>(distance: 0.02, from: color);

/// Saves one picture as `build/shots/<name>.png`.
Future<void> shot(WidgetTester tester, String name) async =>
    _save(tester, name, [await grab(tester)], columns: 1);

/// Steps through an animation and saves the moments side by side. [at] lists the
/// milliseconds since now.
Future<void> filmstrip(
  WidgetTester tester,
  String name,
  List<int> at, {
  int columns = 6,
  Rect? crop,
}) async {
  final frames = <ui.Image>[];
  var now = 0;
  for (final ms in at) {
    // Small steps, the way a real phone would draw it.
    while (now < ms) {
      final step = math.min(16, ms - now);
      await tester.pump(Duration(milliseconds: step));
      now += step;
    }
    frames.add(await grab(tester));
  }
  await _save(tester, name, frames, columns: columns, crop: crop, labels: at);
}

Future<void> _save(
  WidgetTester tester,
  String name,
  List<ui.Image> frames, {
  required int columns,
  Rect? crop,
  List<int>? labels,
}) => tester.runAsync(() async {
  final scale = tester.view.devicePixelRatio;
  final from = crop == null
      ? Offset.zero & Size(frames.first.width.toDouble(), frames.first.height.toDouble())
      : Rect.fromLTRB(crop.left * scale, crop.top * scale, crop.right * scale, crop.bottom * scale);
  const gap = 10.0;
  final header = labels == null ? 0.0 : 20.0;
  final across = math.min(columns, frames.length);
  final down = (frames.length / across).ceil();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final size = Size(across * (from.width + gap) - gap, down * (from.height + gap + header) - gap);
  canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF8A9490));
  for (final (i, frame) in frames.indexed) {
    final at = Offset(
      (i % across) * (from.width + gap),
      (i ~/ across) * (from.height + gap + header),
    );
    if (labels != null) {
      TextPainter(
          text: TextSpan(
            text: '${labels[i]} ms',
            style: const TextStyle(fontFamily: 'Lexend', fontSize: 13, color: Colors.black),
          ),
          textDirection: TextDirection.ltr,
        )
        ..layout()
        ..paint(canvas, at + const Offset(6, 1));
    }
    canvas.drawImageRect(frame, from, at.translate(0, header) & from.size, Paint());
  }
  final image = await recorder.endRecording().toImage(size.width.ceil(), size.height.ceil());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('build/shots/$name.png');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(png!.buffer.asUint8List());
});
