import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pillion/core/map/drawn_map.dart';
import 'package:pillion/core/theme/app_theme.dart';
import 'package:pillion_core/pillion_core.dart';

import '../support/shots.dart';

const _shop = GeoPoint(12.9719, 77.6412);

/// Real roads near the shop, as encoded polylines.
const _roads = {
  'home': r'kqdnAoh{xM?GhIQOiJBIYqYzHy@@cAz@uJl@mDn@aFpBgWn@eKxAJGnAJ@',
  'domlur': r'kqdnAoh{xM?GtSc@|@xXnGb@pIzKfVuSrAaA^BOfC_@zEEA',
};

List<GeoPoint> _decode(String line) {
  final out = <GeoPoint>[];
  var at = 0, lat = 0, lng = 0;
  int next() {
    var shift = 0, value = 0, b = 0;
    do {
      b = line.codeUnitAt(at++) - 63;
      value |= (b & 31) << shift;
      shift += 5;
    } while (b >= 32);
    return value.isOdd ? ~(value >> 1) : value >> 1;
  }

  while (at < line.length) {
    lat += next();
    lng += next();
    out.add(GeoPoint(lat / 1e5, lng / 1e5));
  }
  return out;
}

void main() {
  setUpAll(loadFonts);

  Future<void> town(
    WidgetTester tester,
    String name, {
    required double zoom,
    Brightness mode = Brightness.light,
    GeoPoint center = _shop,
    List<GeoPoint> route = const [],
    Size size = const Size(640, 640),
  }) async {
    usePhone(tester, size: size, scale: 1.5);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Role.customer, mode),
        home: FlutterMap(
          options: MapOptions(
            initialCenter: LatLng(center.lat, center.lng),
            initialZoom: zoom,
            backgroundGridOptions: null,
          ),
          children: [
            DrawnMap(area: _shop, routes: [if (route.isNotEmpty) route], places: [_shop, ...route.reversed.take(1)]),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, name);
  }

  final home = _decode(_roads['home']!);
  final middle = pointAlong(home, 0.5).at;
  for (final mode in Brightness.values) {
    for (final zoom in [12.0, 13.0, 14.0, 15.0, 16.0, 17.0]) {
      testWidgets('town ${mode.name} $zoom', (tester) async {
        await town(tester, 'map_town_${mode.name}_${zoom.round()}', zoom: zoom, mode: mode, center: middle, route: home);
      });
    }
  }
}
