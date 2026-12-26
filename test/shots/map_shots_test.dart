import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/map/drawn_map.dart';
import 'package:pharmacy/core/map/live_map.dart';
import 'package:pharmacy/core/map/place_picker.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';

const _shop = GeoPoint(12.9719, 77.6412);

/// Real roads near the shop, as encoded polylines.
final _home = _decode(r'kqdnAoh{xM?GhIQOiJBIYqYzHy@@cAz@uJl@mDn@aFpBgWn@eKxAJGnAJ@');
final _domlur = _decode(r'kqdnAoh{xM?GtSc@|@xXnGb@pIzKfVuSrAaA^BOfC_@zEEA');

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

Widget _app(Widget child, {Role role = Role.customer, Brightness mode = Brightness.light}) =>
    ProviderScope(
      key: ValueKey((role, mode)),
      overrides: [storeProvider.overrideWithValue(MemoryStore())],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(role, mode),
        home: Scaffold(body: child),
      ),
    );

/// The map with a sheet over its lower part, as on a tracking screen.
class _Tracking extends StatelessWidget {
  const _Tracking({required this.path, this.rider});

  final List<GeoPoint> path;
  final GeoPoint? rider;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      LiveMap(
        shop: _shop,
        home: path.last,
        path: path,
        rider: rider,
        padding: const EdgeInsets.only(top: 47, bottom: 320),
      ),
      Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          height: 320,
          width: double.infinity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.pal.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.sheet)),
            ),
          ),
        ),
      ),
    ],
  );
}

/// A phone that always knows where it is.
class _Phone extends GeolocatorPlatform {
  _Phone(this.at, this.accuracy);

  final GeoPoint at;
  final double accuracy;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async => Position(
    latitude: at.lat,
    longitude: at.lng,
    timestamp: DateTime.now(),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

/// Lets time pass the way a phone would, frame by frame.
Future<void> _wait(WidgetTester tester, int ms) async {
  for (var left = ms; left > 0; left -= 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Widget _picker({required double radiusKm, double cover = 260, ValueChanged<GeoPoint>? onChanged}) =>
    PlacePicker(
      start: _home.last,
      shop: _shop,
      radiusKm: radiusKm,
      padding: EdgeInsets.only(top: 47, bottom: cover),
      onChanged: onChanged ?? (_) {},
    );

void main() {
  setUpAll(loadFonts);

  for (final mode in Brightness.values) {
    testWidgets('intro ${mode.name}', (tester) async {
      usePhone(tester);
      final rider = pointAlong(_home, 0.25).at;
      await tester.pumpWidget(
        _app(
          _Tracking(path: _home, rider: rider),
          mode: mode,
        ),
      );
      await filmstrip(
        tester,
        'map_intro_${mode.name}',
        [0, 120, 240, 400, 560, 720, 880, 1040, 1300, 2300],
        columns: 5,
        crop: const Rect.fromLTWH(0, 0, 390, 540),
      );
    });

    testWidgets('tracking ${mode.name}', (tester) async {
      usePhone(tester, scale: 2);
      final rider = pointAlong(_home, 0.3).at;
      await tester.pumpWidget(
        _app(
          _Tracking(path: _home, rider: rider),
          mode: mode,
        ),
      );
      await _wait(tester, 3000);
      await shot(tester, 'map_tracking_${mode.name}');
    });

    testWidgets('overview ${mode.name}', (tester) async {
      usePhone(tester, scale: 2);
      final pal = Pal.of(Role.admin, mode);
      final people = [
        MapPerson(
          id: 'a',
          name: 'Ravi',
          at: pointAlong(_home, 0.6).at,
          path: _home,
          color: pal.good,
        ),
        MapPerson(
          id: 'b',
          name: 'Farida',
          at: pointAlong(_domlur, 0.5).at,
          path: _domlur,
          color: pal.info,
        ),
        const MapPerson(
          id: 'c',
          name: 'Joseph',
          at: GeoPoint(12.9745, 77.6472),
          busy: false,
          heading: 210,
        ),
      ];
      await tester.pumpWidget(
        _app(
          LiveMap(shop: _shop, padding: const EdgeInsets.only(top: 47, bottom: 40), others: people),
          role: Role.admin,
          mode: mode,
        ),
      );
      await _wait(tester, 1800);
      await shot(tester, 'map_overview_${mode.name}');
    });

    testWidgets('sent out ${mode.name}', (tester) async {
      usePhone(tester);
      final pal = Pal.of(Role.admin, mode);
      Widget overview({required bool sent}) => _app(
        LiveMap(
          shop: _shop,
          padding: const EdgeInsets.only(top: 47, bottom: 40),
          others: [
            MapPerson(
              id: 'b',
              name: 'Farida',
              at: pointAlong(_domlur, 0.4).at,
              path: _domlur,
              color: pal.info,
            ),
            MapPerson(
              id: 'a',
              name: 'Ravi',
              at: _shop,
              path: sent ? _home : const [],
              busy: sent,
              color: pal.good,
            ),
          ],
        ),
        role: Role.admin,
        mode: mode,
      );
      const crop = Rect.fromLTWH(0, 200, 390, 440);
      await tester.pumpWidget(overview(sent: false));
      await filmstrip(
        tester,
        'map_overview_intro_${mode.name}',
        [0, 200, 400, 700, 1200],
        columns: 5,
        crop: crop,
      );
      await _wait(tester, 1000);
      await tester.pumpWidget(overview(sent: true));
      await filmstrip(
        tester,
        'map_sent_${mode.name}',
        [0, 100, 200, 300, 400, 500, 650, 800, 1000, 1400],
        columns: 5,
        crop: crop,
      );
    });

    testWidgets('waiting at the shop ${mode.name}', (tester) async {
      usePhone(tester);
      final pal = Pal.of(Role.admin, mode);
      // The last one comes back from the south while the others stand around.
      Widget overview(double back) => _app(
        LiveMap(
          shop: _shop,
          padding: const EdgeInsets.only(top: 47, bottom: 40),
          others: [
            const MapPerson(
              id: 'a',
              name: 'Santhosh',
              at: GeoPoint(12.97212, 77.64127),
              busy: false,
            ),
            const MapPerson(id: 'b', name: 'Faizan', at: _shop, busy: false),
            MapPerson(
              id: 'c',
              name: 'Kiran',
              at: pointAlong(_home, 0.55).at,
              path: _home,
              color: pal.good,
            ),
            MapPerson(
              id: 'd',
              name: 'Meena',
              at: pointAlong(_domlur, back).at,
              path: _domlur,
              busy: false,
            ),
          ],
        ),
        role: Role.admin,
        mode: mode,
      );
      await tester.pumpWidget(overview(0.4));
      await _wait(tester, 1800);
      for (final back in [0.3, 0.2, 0.1]) {
        await tester.pumpWidget(overview(back));
        await _wait(tester, 1000);
      }
      await tester.pumpWidget(overview(0));
      await filmstrip(
        tester,
        'map_queue_${mode.name}',
        [0, 250, 500, 750, 1000, 1400],
        columns: 6,
        crop: const Rect.fromLTWH(0, 200, 390, 400),
      );
    });

    testWidgets('across town ${mode.name}', (tester) async {
      usePhone(tester, scale: 2);
      final pal = Pal.of(Role.admin, mode);
      final colors = [pal.good, pal.info, pal.warn, pal.primary, pal.bad];
      const spots = [
        GeoPoint(12.9921, 77.6262),
        GeoPoint(12.9630, 77.6631),
        GeoPoint(12.9485, 77.6318),
        GeoPoint(12.9801, 77.6550),
        GeoPoint(12.9652, 77.6195),
      ];
      await tester.pumpWidget(
        _app(
          LiveMap(
            shop: _shop,
            padding: const EdgeInsets.only(top: 47, bottom: 40),
            others: [
              for (final (k, name) in ['Ravi', 'Farida', 'Joseph', 'Meena', 'Arun'].indexed)
                MapPerson(
                  id: name,
                  name: name,
                  at: spots[k],
                  color: colors[k],
                  busy: k != 2,
                  heading: k * 70,
                ),
            ],
          ),
          role: Role.admin,
          mode: mode,
        ),
      );
      await _wait(tester, 1800);
      await shot(tester, 'map_across_${mode.name}');
    });

    testWidgets('picker ${mode.name}', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_picker(radiusKm: 2.2), mode: mode));
      await _wait(tester, 600);
      await shot(tester, 'map_picker_${mode.name}');
      final finger = await tester.startGesture(const Offset(200, 300));
      for (var k = 0; k < 14; k++) {
        await finger.moveBy(const Offset(-16, 6));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await shot(tester, 'map_picker_lifted_${mode.name}');
      const middle = Rect.fromLTWH(45, 170, 300, 200);
      for (var k = 0; k < 3; k++) {
        await finger.moveBy(const Offset(-16, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await filmstrip(
        tester,
        'map_picker_flip_${mode.name}',
        [0, 32, 64, 96, 128, 160, 208, 256, 320, 480],
        columns: 5,
        crop: middle,
      );
      await finger.up();
      await filmstrip(
        tester,
        'map_picker_land_${mode.name}',
        [0, 120, 160, 200, 240, 280, 340, 420, 520, 700],
        columns: 5,
        crop: middle,
      );
    });
  }

  testWidgets('every role', (tester) async {
    for (final role in Role.values) {
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          _Tracking(path: _home, rider: pointAlong(_home, 0.45).at),
          role: role,
        ),
      );
      await _wait(tester, 2600);
      await shot(tester, 'map_role_${role.name}');
    }
  });

  testWidgets('glide', (tester) async {
    usePhone(tester);
    final share = ValueNotifier(0.22);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder(
          valueListenable: share,
          builder: (context, t, _) => _Tracking(path: _home, rider: pointAlong(_home, t).at),
        ),
        role: Role.rider,
      ),
    );
    await _wait(tester, 2400);
    for (var second = 0; second < 4; second++) {
      share.value += 0.045;
      await filmstrip(tester, 'map_glide_$second', [
        0,
        200,
        400,
        600,
        800,
        984,
      ], crop: const Rect.fromLTWH(0, 100, 390, 340));
    }
  });

  testWidgets('arrival', (tester) async {
    usePhone(tester);
    final share = ValueNotifier(0.93);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder(
          valueListenable: share,
          builder: (context, t, _) => _Tracking(path: _home, rider: pointAlong(_home, t).at),
        ),
      ),
    );
    await _wait(tester, 2600);
    share.value = 1;
    await filmstrip(
      tester,
      'map_arrival',
      [0, 300, 600, 900, 1200, 1300, 1400, 1550, 1750, 2000],
      columns: 5,
      crop: const Rect.fromLTWH(75, 130, 240, 260),
    );
  });

  testWidgets('no rider yet', (tester) async {
    usePhone(tester, scale: 2);
    await tester.pumpWidget(_app(_Tracking(path: _domlur)));
    await _wait(tester, 2600);
    await shot(tester, 'map_waiting');
  });

  testWidgets('cards with large text', (tester) async {
    usePhone(tester, scale: 2, text: 2);
    await tester.pumpWidget(
      _app(
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
          child: Column(
            spacing: 16,
            children: [
              LiveMap(shop: _shop, home: _home.last, path: _home, height: 200, interactive: false),
              LiveMap(shop: _shop, home: _home.last, height: 220),
              const LiveMap(shop: _shop, height: 160),
            ],
          ),
        ),
      ),
    );
    await _wait(tester, 1800);
    await tester.drag(find.byType(LiveMap).at(1), const Offset(60, 30));
    await _wait(tester, 1200);
    await shot(tester, 'map_cards_text2');
  });

  testWidgets('picker with large text', (tester) async {
    usePhone(tester, scale: 2, text: 2);
    await tester.pumpWidget(_app(_picker(radiusKm: 1.6, cover: 200)));
    await _wait(tester, 600);
    await shot(tester, 'map_picker_text2');
  });

  testWidgets('use my location', (tester) async {
    usePhone(tester);
    GeolocatorPlatform.instance = _Phone(const GeoPoint(12.9838, 77.6339), 45);
    await tester.pumpWidget(_app(_picker(radiusKm: 2.2)));
    await _wait(tester, 600);
    await tester.tap(find.text('Use my location'));
    await tester.pump();
    await filmstrip(
      tester,
      'map_picker_fly',
      [0, 160, 320, 480, 640, 800, 960, 1120, 1300, 1700],
      columns: 5,
      crop: const Rect.fromLTWH(0, 0, 390, 600),
    );
    await tester.drag(find.byType(PlacePicker), const Offset(60, 40));
    await _wait(tester, 800);
    await shot(tester, 'map_picker_me');
  });

  final middle = pointAlong(_home, 0.5).at;
  for (final mode in Brightness.values) {
    for (final zoom in [12.0, 13.0, 14.0, 15.0, 16.0, 17.0]) {
      testWidgets('town ${mode.name} $zoom', (tester) async {
        usePhone(tester, size: const Size(640, 640), scale: 1.5);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(Role.customer, mode),
            home: FlutterMap(
              options: MapOptions(
                initialCenter: LatLng(middle.lat, middle.lng),
                initialZoom: zoom,
                backgroundGridOptions: null,
              ),
              children: [
                DrawnMap(area: _shop, routes: [_home], places: [_home.last]),
              ],
            ),
          ),
        );
        await _wait(tester, 400);
        await shot(tester, 'map_town_${mode.name}_${zoom.round()}');
      });
    }
  }
}
