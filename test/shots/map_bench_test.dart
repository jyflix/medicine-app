import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/map/map_style.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion_core/pillion_core.dart';
import 'bench_town.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bench', () {
    final tones = MapTones.of(Pal.of(Role.customer, Brightness.light));
    const size = Size(390, 844);
    for (var round = 0; round < 4; round++) {
      final shop = GeoPoint(12.9719 + round * 0.02, 77.6412);
      for (final zoom in [12.6, 13.0, 13.5, 14.0, 14.56, 15.0, 15.5, 16.0, 17.0]) {
        final town = Town(area: shop);
        final ws=[w1,w2,w3,w4,w5,w6];
        for (final w in ws) w.reset();
        final watch = Stopwatch()..start();
        var frames = 0, slow = 0, total = 0;
        for (var ready = false; !ready;) {
          watch.reset();
          ready = town.prepare(size, size.center(Offset.zero), zoom);
          frames++;
          total += watch.elapsedMicroseconds;
          if (watch.elapsedMicroseconds > slow) slow = watch.elapsedMicroseconds;
        }
        final first = total;
        final pans = <int>[];
        var more = 0;
        for (var k = 1; k <= 200; k++) {
          watch.reset();
          final ready = town.prepare(size, size.center(Offset(-14.0 * k, 5.0 * k)), zoom);
          pans.add(watch.elapsedMicroseconds);
          if (!ready) more++;
        }
        pans.sort();
        watch.reset();
        for (var k = 0; k < 20; k++) {
          final r = ui.PictureRecorder();
          town.paint(Canvas(r), size, size.center(Offset.zero), zoom, tones);
          r.endRecording().dispose();
        }
        if (round == 3) {
          print(' '+ws.map((w)=>(w.elapsedMicroseconds/1000).toStringAsFixed(1)).join(' '));
          // ignore: avoid_print
          print(
            'z$zoom first ${(first / 1000).toStringAsFixed(1)} ms in $frames frames (worst ${slow / 1000}), '
            'pan p50 ${pans[100] / 1000} p90 ${pans[180] / 1000} max ${pans.last / 1000} ms, '
            'not ready $more/200, record ${watch.elapsedMicroseconds / 20000} ms',
          );
        }
      }
    }
  });
}
