import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../test/support/shots.dart' show grab;

/// Draws what the phone itself puts on every screen: the time, the signal and the battery on top,
/// and the line at the bottom that people swipe up from. Black or white, as the app asks for.
///
/// The [canvas] counts in the app's own points, of which there are [size]. The [symbols] can be told
/// how bright to be, for a screen that is no longer running.
void paintPhoneSymbols(Canvas canvas, Size size, DateTime time, {Brightness? symbols}) {
  // ignore: invalid_use_of_visible_for_testing_member, all of this only runs in tests
  final style = SystemChrome.latestStyle;
  final top = _ink(symbols ?? style?.statusBarIconBrightness);
  final low = _ink(symbols ?? style?.systemNavigationBarIconBrightness);
  const middle = 27.0;

  final clock = TextPainter(
    text: TextSpan(
      text: '${time.hour}:${'${time.minute}'.padLeft(2, '0')}',
      style: TextStyle(
        fontFamily: kDisplayFont,
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        color: top,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  clock.paint(canvas, Offset(52 - clock.width / 2, middle - clock.height / 2));

  final fill = Paint()..color = top;
  RRect bar(double x, double y, double width, double height, double corner) =>
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, width, height), Radius.circular(corner));
  final right = size.width - 30;
  // The battery, three quarters full.
  canvas
    ..drawRRect(
      bar(right - 25, middle - 6, 23, 12, 4),
      Paint()
        ..color = top.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke,
    )
    ..drawRRect(bar(right - 23, middle - 4, 14, 8, 2.2), fill)
    ..drawRRect(
      bar(right - 0.8, middle - 2, 1.6, 4, 0.8),
      Paint()..color = top.withValues(alpha: 0.5),
    );
  // Wireless: a dot with two waves.
  final from = Offset(right - 41, middle + 4.4);
  canvas.drawCircle(from, 1.7, fill);
  for (final reach in const [5.6, 9.8]) {
    canvas.drawArc(
      Rect.fromCircle(center: from, radius: reach),
      -2.32,
      1.5,
      false,
      Paint()
        ..color = top
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.2,
    );
  }
  // The signal.
  for (var i = 0; i < 4; i++) {
    final height = 4.0 + i * 2.6;
    canvas.drawRRect(bar(right - 73 + i * 4.8, middle + 6 - height, 3.2, height, 1), fill);
  }
  canvas.drawRRect(
    bar(size.width / 2 - 66, size.height - 13, 132, 4.6, 2.3),
    Paint()..color = low.withValues(alpha: 0.85),
  );
}

Color _ink(Brightness? symbols) =>
    symbols == Brightness.light ? Colors.white : const Color(0xFF0B1512);

/// [screen] with the phone's own symbols on it, and with a fingertip at [finger] that presses with
/// [press], from 0 to 1. The [scale] is how many pixels a point has.
Future<ui.Image> dressed(
  ui.Image screen, {
  required double scale,
  required DateTime time,
  Offset? finger,
  double press = 0,
  Brightness? symbols,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawImage(screen, Offset.zero, Paint())
    ..scale(scale);
  paintPhoneSymbols(
    canvas,
    Size(screen.width / scale, screen.height / scale),
    time,
    symbols: symbols,
  );
  if (finger != null && press > 0.02) {
    final radius = 30 - 8 * press;
    canvas
      ..drawCircle(finger, radius, Paint()..color = Color.fromRGBO(0, 0, 0, 0.22 * press))
      ..drawCircle(
        finger,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Color.fromRGBO(255, 255, 255, 0.85 * press),
      );
  }
  final done = await recorder.endRecording().toImage(screen.width, screen.height);
  screen.dispose();
  return done;
}

/// A phone from the outside, with a [screen] that is [width] wide.
class PhoneBody extends StatelessWidget {
  const PhoneBody({super.key, required this.width, required this.screen});

  final double width;

  /// Null as long as there is nothing to see.
  final ui.Image? screen;

  @override
  Widget build(BuildContext context) {
    final edge = width * 0.026, corner = width * 0.125;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF0B1512),
        borderRadius: BorderRadius.circular(corner + edge),
        // Without it a dark phone would melt into a dark wall.
        border: Border.all(color: const Color(0xFF55625D), width: width * 0.006),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: width * 0.12,
            offset: Offset(0, width * 0.05),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(edge),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(corner),
          child: SizedBox(
            width: width,
            height: width * 844 / 390,
            child: RawImage(
              image: screen,
              fit: BoxFit.cover,
              alignment: Alignment.topLeft,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ),
    );
  }
}

/// A wall in the colour of [role], with a big capsule on it, for phones to stand in front of. At
/// [night] it is nearly black.
class RoleWall extends StatelessWidget {
  const RoleWall(this.role, {super.key, this.corner = 40, this.night = false, required this.child});

  final Role role;
  final double corner;
  final bool night;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(corner),
    child: CustomPaint(
      painter: _WallPainter(
        night ? const Color(0xFF17251F) : Pal.of(role, Brightness.light).primary,
      ),
      child: child,
    ),
  );
}

class _WallPainter extends CustomPainter {
  const _WallPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final thick = size.shortestSide * 0.62;
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = color)
      ..translate(size.width / 2, size.height * 0.56)
      ..rotate(-0.62)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: size.longestSide * 1.25, height: thick),
          Radius.circular(thick / 2),
        ),
        Paint()..color = Color.lerp(color, Colors.black, 0.14)!,
      );
  }

  @override
  bool shouldRepaint(_WallPainter old) => old.color != color;
}

/// Saves what is on the screen as [path], in the format that keeps such pictures small.
Future<void> saveWebp(WidgetTester tester, String path, {int quality = 88}) async {
  final image = await grab(tester);
  await tester.runAsync(() async {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(path).parent.create(recursive: true);
    final ffmpeg = await Process.start('ffmpeg', [
      ...['-loglevel', 'error', '-y', '-f', 'png_pipe', '-i', 'pipe:0'],
      ...['-c:v', 'libwebp', '-quality', '$quality', '-compression_level', '6', path],
    ]);
    ffmpeg.stdout.drain<void>().ignore();
    ffmpeg.stderr.transform(utf8.decoder).listen(stdout.write);
    ffmpeg.stdin.add(bytes!.buffer.asUint8List());
    await ffmpeg.stdin.close();
    if (await ffmpeg.exitCode case final code when code != 0) fail('ffmpeg ended with $code');
  });
}

/// Saves what is on the screen as [path], without losing anything.
Future<void> savePng(WidgetTester tester, String path) async {
  final image = await grab(tester);
  await tester.runAsync(() async {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(path).parent.create(recursive: true);
    await File(path).writeAsBytes(bytes!.buffer.asUint8List());
  });
}
