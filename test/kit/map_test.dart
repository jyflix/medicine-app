import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/map/drawn_map.dart';
import 'package:pharmacy/core/map/live_map.dart';
import 'package:pharmacy/core/map/map_style.dart';
import 'package:pharmacy/core/map/place_picker.dart';
import 'package:pharmacy/core/services/launch.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';

const _shop = GeoPoint(12.9719, 77.6412);

/// East, south, then east again: about two kilometres with two sharp corners.
const _path = [
  _shop,
  GeoPoint(12.9719, 77.6480),
  GeoPoint(12.9650, 77.6480),
  GeoPoint(12.9650, 77.6530),
];
final GeoPoint _home = _path.last;

GeoPoint _on(double share) => pointAlong(_path, share).at;

Widget _app(Widget child, {Store? store, TileProvider Function()? tiles}) => ProviderScope(
  overrides: [
    storeProvider.overrideWithValue(store ?? MemoryStore()),
    if (tiles != null) mapTilesProvider.overrideWithValue(tiles),
  ],
  child: MaterialApp(
    theme: buildTheme(Role.customer, Brightness.light),
    home: Scaffold(body: child),
  ),
);

const _covered = EdgeInsets.only(top: 60, bottom: 300);

/// The map of one order, with a sheet over its lower part.
Widget _order({double? rider, GeoPoint? at, bool follow = true, EdgeInsets padding = _covered}) =>
    LiveMap(
      shop: _shop,
      home: _home,
      path: _path,
      rider: at ?? (rider == null ? null : _on(rider)),
      follow: follow,
      padding: padding,
    );

/// Lets time pass the way a phone would, frame by frame.
Future<void> _wait(WidgetTester tester, int ms, [void Function()? each]) async {
  for (var left = ms; left > 0; left -= 16) {
    await tester.pump(const Duration(milliseconds: 16));
    each?.call();
  }
}

void _calm(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    disableAnimations: true,
  );
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

MapCamera _camera(WidgetTester tester) => MapCamera.of(tester.element(find.byType(MapGround)));

/// Where a place is on the screen. The maps here fill it.
Offset _screen(WidgetTester tester, GeoPoint p) =>
    _camera(tester).latLngToScreenOffset(LatLng(p.lat, p.lng));

/// A canvas that only remembers what it was asked to draw.
final class _Notes implements Canvas {
  Offset at = Offset.zero;
  double turn = 0, size = 1;
  final shapes = <(int, Path)>[];
  final dots = <Float32List>[];
  final circles = <Offset>[];

  @override
  void translate(double dx, double dy) => at += Offset(dx, dy);
  @override
  void rotate(double radians) => turn += radians;
  @override
  void scale(double sx, [double? sy]) => size *= sx;
  @override
  void drawPath(Path path, Paint paint) => shapes.add((paint.color.toARGB32(), path));
  @override
  void drawCircle(Offset c, double radius, Paint paint) => circles.add(c);
  @override
  void drawRawPoints(ui.PointMode mode, Float32List points, Paint paint) => dots.add(points);
  @override
  Object? noSuchMethod(Invocation invocation) => null;

  Iterable<Path> of(Color color) => [
    for (final (value, path) in shapes)
      if (value == color.toARGB32()) path,
  ];
}

/// What one of the layers of a map is drawing now.
_Notes _layer(WidgetTester tester, String painter) {
  final notes = _Notes();
  final layer = find.byWidgetPredicate(
    (w) => w is CustomPaint && '${w.painter.runtimeType}' == painter,
  );
  tester.widget<CustomPaint>(layer).painter!.paint(notes, phone);
  return notes;
}

/// The delivery scooter as it is on the screen now.
_Notes _scooter(WidgetTester tester) => _layer(tester, '_RiderPainter');

/// One of the others, without their name.
Rect _person(WidgetTester tester, String name) =>
    tester.getRect(find.bySemanticsLabel(RegExp('^$name(, free)?\$')));

/// The name of one of the others, or null where it is left out.
Rect? _name(WidgetTester tester, String name) {
  final tag = find.ancestor(of: find.text(name), matching: find.byType(DecoratedBox)).first;
  return tag.hitTestable().evaluate().isEmpty ? null : tester.getRect(tag);
}

/// The angle between two directions, the short way round.
double _between(double a, double b) {
  final d = (a - b).abs() % (2 * math.pi);
  return math.min(d, 2 * math.pi - d);
}

void main() {
  group('sums', () {
    test('metres and places agree both ways', () {
      final plane = MapPlane(_shop);
      const there = GeoPoint(13.05, 77.55);
      expect(plane.at(_shop), Offset.zero);
      expect(plane.from(plane.at(there)).kmTo(there), lessThan(0.0001));
      // West and north of the shop.
      expect(plane.at(there).dx, isNegative);
      expect(plane.at(there).dy, isNegative);
      expect(plane.at(there).distance / 1000, closeTo(_shop.kmTo(there), 0.05));
      expect(plane.zoomFor(plane.scaleAt(14.3)), closeTo(14.3, 1e-9));
    });

    test('a track knows its places, bends and nearest points', () {
      final track = MapTrack(const [Offset.zero, Offset(100, 0), Offset(100, 100)]);
      expect(track.length, 200);
      expect(track.at(50), const Offset(50, 0));
      expect(track.at(130), const Offset(100, 30));
      expect(track.at(-5), Offset.zero);
      expect(track.at(999), const Offset(100, 100));
      // Clockwise from north: east, then south, and half way at the corner.
      expect(track.heading(50), closeTo(math.pi / 2, 1e-9));
      expect(track.heading(150), closeTo(math.pi, 1e-9));
      expect(track.heading(100), closeTo(math.pi * 0.75, 1e-9));
      final (:at, :along, :off) = track.nearest(const Offset(110, 40));
      expect((at, along, off), (const Offset(100, 40), 140, 10));
      final stretch = track.stretch(50, 150).computeMetrics().single;
      expect(stretch.length, closeTo(100, 0.01));
    });

    test('the camera never rests where the town is half drawn', () {
      expect(Town.settle(13), 13);
      expect(Town.settle(16), 16);
      for (var zoom = 14.76; zoom < 15.3; zoom += 0.01) {
        expect(Town.settle(zoom), closeTo(14.74, 0.001));
      }
    });
  });

  group('town', () {
    const size = Size(900, 900);
    final tones = MapTones.of(Pal.of(Role.customer, Brightness.light));

    /// Four quite different places, each with its own route.
    final areas = [
      (_shop, _path),
      for (final (lat, lng) in const [(19.07, 72.87), (51.51, -0.12), (-33.86, 151.2)])
        (
          GeoPoint(lat, lng),
          [
            GeoPoint(lat, lng),
            GeoPoint(lat + 0.004, lng + 0.001),
            GeoPoint(lat + 0.005, lng + 0.007),
            GeoPoint(lat - 0.002, lng + 0.009),
          ],
        ),
    ];

    /// The part of town around [middle], in metres from the shop.
    _Notes draw(
      Town town, {
      Offset middle = const Offset(300, 150),
      double zoom = 15.6,
      bool all = true,
    }) {
      final origin = size.center(Offset.zero) - middle * town.plane.scaleAt(zoom);
      while (!town.prepare(size, origin, zoom, all: all)) {}
      final notes = _Notes();
      town.paint(notes, size, origin, zoom, tones);
      return notes;
    }

    test('no route runs through a house, and every door is on dry land', () {
      for (final (area, path) in areas) {
        final notes = draw(Town(area: area, routes: [path], places: [path.last]));
        final plane = MapPlane(area), road = MapTrack([for (final p in path) plane.at(p)]);
        final houses = [...notes.of(tones.roof), ...notes.of(tones.roofAlt)];
        expect(houses, isNotEmpty);
        for (final spot in road.every(5)) {
          expect(houses.any((h) => h.contains(spot)), isFalse, reason: '$area at $spot');
        }
        for (final water in notes.of(tones.water)) {
          expect(water.contains(Offset.zero), isFalse);
          expect(water.contains(plane.at(path.last)), isFalse);
        }
      }
    });

    test('the same place always gets the same town, whole or bit by bit', () {
      for (final (area, path) in areas) {
        Town town() => Town(area: area, routes: [path], places: [path.last]);
        final whole = draw(town()), slow = draw(town(), all: false);
        expect(slow.dots, whole.dots);
        expect(slow.shapes.map((s) => (s.$1, s.$2.getBounds())), [
          for (final (color, path) in whole.shapes) (color, path.getBounds()),
        ]);
      }
    });

    test('a new route only changes the streets around it', () {
      const other = [_shop, GeoPoint(12.9850, 77.6330), GeoPoint(12.9990, 77.6320)];
      final before = Town(area: _shop, routes: const [_path]);
      const far = Offset(1500, 3400);
      final kept = Town(area: _shop, routes: const [_path, other], like: before);
      expect(draw(kept, middle: far).dots, draw(before, middle: far).dots);
      expect(draw(kept, middle: const Offset(-300, -900)).dots, isNot(draw(before).dots));
      // Left to itself the whole town would turn to face the longer road.
      final fresh = Town(area: _shop, routes: const [_path, other]);
      expect(draw(fresh, middle: far).dots, isNot(draw(before, middle: far).dots));
    });

    test('lays out a little per frame and nothing at all when standing still', () {
      final town = Town(area: _shop), middle = size.center(Offset.zero);
      expect(town.prepare(size, middle, 15.6), isFalse);
      var frames = 1;
      while (!town.prepare(size, middle, 15.6)) {
        frames++;
      }
      expect(frames, greaterThan(3));
      expect(town.prepare(size, middle, 15.6), isTrue);
      expect(town.prepare(size, middle + const Offset(30, 0), 15.6), isTrue);
    });
  });

  group('live map', () {
    testWidgets('draws the town and never asks for tiles in tests', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_order(rider: 0.3)));
      await _wait(tester, 600);
      expect(find.byType(DrawnMap), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
      expect(find.text('Sketch map'), findsOneWidget);
    });

    testWidgets('frames the whole way first, then the part that is left', (tester) async {
      usePhone(tester);
      final open = _covered.deflateRect(Offset.zero & phone);
      await tester.pumpWidget(_app(_order(rider: 0.75)));
      await tester.pump();
      for (final p in _path) {
        expect(open.contains(_screen(tester, p)), isTrue);
      }
      final before = _camera(tester).zoom;
      await _wait(tester, 2600);
      expect(_camera(tester).zoom, greaterThan(before + 0.4));
      for (final p in [_on(0.75), _home]) {
        // Pins stand on their spot, so there has to be room above it.
        expect(open.contains(_screen(tester, p)), isTrue);
        expect(open.contains(_screen(tester, p) - const Offset(0, 54)), isTrue);
      }
    });

    testWidgets('keeps the whole way in view when it does not follow', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_order(rider: 0.1, follow: false)));
      await _wait(tester, 2600);
      final before = _camera(tester);
      await tester.pumpWidget(_app(_order(rider: 0.9, follow: false)));
      await _wait(tester, 2600);
      expect(_camera(tester).center, before.center);
      expect(_camera(tester).zoom, before.zoom);
    });

    testWidgets('the scooter glides along the road and never jumps or spins', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_order(rider: 0.3)));
      await _wait(tester, 2600);
      final plane = MapPlane(_shop);
      final road = MapTrack([for (final p in _path) plane.at(p)]);
      var share = 0.3, last = _scooter(tester), ground = plane.at(_on(share));
      var step = 0.0, turn = 0.0, stray = 0.0;
      Future<void> watch(int ms) => _wait(tester, ms, () {
        final now = _scooter(tester), camera = _camera(tester);
        final at = (now.at - plane.originIn(camera)) / plane.scaleAt(camera.zoom);
        step = math.max(step, (at - ground).distance);
        turn = math.max(turn, _between(now.turn, last.turn));
        stray = math.max(stray, road.nearest(at).off);
        (last, ground) = (now, at);
      });

      // Around both corners at a steady pace, with reports as uneven as they are in real life.
      const pace = 0.00005;
      for (final gap in [1000, 1000, 400, 1700, 1000, 900, 1100, 2600, 1000, 1000]) {
        await watch(gap);
        share += gap * pace;
        await tester.pumpWidget(_app(_order(rider: share)));
      }
      await watch(2400);
      expect((last.at - _screen(tester, _on(share))).distance, lessThan(1), reason: 'gets there');
      expect(step, lessThan(road.length * pace * 16 * 2), reason: 'metres in one frame');
      expect(turn, lessThan(0.2), reason: 'radians in one frame');
      expect(stray, lessThan(1), reason: 'metres off the road');
      expect(_between(last.turn, math.pi / 2), lessThan(0.05), reason: 'faces east at the end');
    });

    testWidgets('small slips in the signal do not send the scooter backwards', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_order(rider: 0.1)));
      await _wait(tester, 2600);
      final before = _scooter(tester);
      await tester.pumpWidget(_app(_order(rider: 0.095)));
      await _wait(tester, 1200, () {
        expect(_scooter(tester).at.dx, greaterThan(before.at.dx - 0.01));
        expect(_between(_scooter(tester).turn, before.turn), lessThan(0.01));
      });
    });

    testWidgets('away from the route it turns the short way round', (tester) async {
      usePhone(tester);
      Widget at(double heading) => _app(LiveMap(shop: _shop, rider: _shop, heading: heading));
      await tester.pumpWidget(at(350));
      await _wait(tester, 800);
      expect(_between(_scooter(tester).turn, 350 * math.pi / 180), lessThan(0.01));
      await tester.pumpWidget(at(20));
      await _wait(tester, 1600, () {
        expect(_between(_scooter(tester).turn, 0), lessThan(21 * math.pi / 180));
      });
      expect(_between(_scooter(tester).turn, 20 * math.pi / 180), lessThan(0.02));
    });

    testWidgets('the scooter shrinks away when there is no rider any more', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_order(rider: 0.3)));
      await _wait(tester, 2600);
      expect(_scooter(tester).size, closeTo(1, 0.01));
      await tester.pumpWidget(_app(_order()));
      await _wait(tester, 64);
      expect(_scooter(tester).size, inExclusiveRange(0.05, 0.95));
      await _wait(tester, 900);
      expect(_scooter(tester).size, closeTo(0, 0.01));
      // And comes back for the next one.
      await tester.pumpWidget(_app(_order(rider: 0.5)));
      await _wait(tester, 1200);
      expect(_scooter(tester).size, closeTo(1, 0.01));
    });

    testWidgets('leaves the camera alone after a pan, until asked back', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_order(rider: 0.3)));
      await _wait(tester, 2600);
      final back = find.text('Recentre');
      expect(back.hitTestable(), findsNothing);
      await tester.dragFrom(const Offset(200, 300), const Offset(150, 90));
      await _wait(tester, 900);
      expect(back.hitTestable(), findsOneWidget);
      final mine = _camera(tester).center;
      await tester.pumpWidget(_app(_order(rider: 0.8)));
      await _wait(tester, 1600);
      expect(_camera(tester).center, mine);
      await tester.tap(back);
      await _wait(tester, 1200);
      expect(back.hitTestable(), findsNothing);
      final open = _covered.deflateRect(Offset.zero & phone);
      expect(open.contains(_screen(tester, _on(0.8))), isTrue);
      expect(open.contains(_screen(tester, _home)), isTrue);
    });

    testWidgets('makes room when a sheet covers more of it', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_order(rider: 0.3, padding: EdgeInsets.zero)));
      await _wait(tester, 2600);
      const more = EdgeInsets.only(top: 60, bottom: 480);
      await tester.pumpWidget(_app(_order(rider: 0.3, padding: more)));
      await _wait(tester, 800);
      final open = more.deflateRect(Offset.zero & phone);
      expect(open.contains(_screen(tester, _on(0.3))), isTrue);
      expect(open.contains(_screen(tester, _home)), isTrue);
    });

    testWidgets('frames the way even if it had no room at first', (tester) async {
      usePhone(tester);
      Widget tall(double height) => _app(
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: height,
            child: const LiveMap(shop: _shop, home: GeoPoint(12.965, 77.653), path: _path),
          ),
        ),
      );
      await tester.pumpWidget(tall(0));
      await tester.pumpWidget(tall(400));
      await tester.pump();
      await tester.pump();
      const open = Rect.fromLTWH(0, 0, 390, 400);
      for (final p in _path) {
        expect(open.contains(_screen(tester, p)), isTrue);
      }
      expect((_screen(tester, _shop) - _screen(tester, _home)).distance, greaterThan(200));
    });

    testWidgets('says in words where the rider is', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(_app(_order()));
      await _wait(tester, 100);
      expect(find.bySemanticsLabel('Map of the way from the shop to the door, 2.0 km.'), findsOne);
      await tester.pumpWidget(_app(_order(rider: 0.5)));
      expect(find.bySemanticsLabel('Map. The rider is about 1.0 km from the door.'), findsOne);
      await tester.pumpWidget(_app(_order(rider: 0.9)));
      expect(find.bySemanticsLabel('Map. The rider is about 200 m from the door.'), findsOne);
      await tester.pumpWidget(_app(_order(rider: 1)));
      expect(find.bySemanticsLabel('Map. The rider is at the door.'), findsOne);
      await tester.pumpWidget(_app(const LiveMap(shop: _shop)));
      expect(find.bySemanticsLabel('Map of the shop.'), findsOne);
      final ravi = MapPerson(id: 'a', name: 'Ravi', at: _on(0.3), onTap: () {});
      await tester.pumpWidget(_app(LiveMap(shop: _shop, home: _home, path: _path, others: [ravi])));
      expect(
        find.bySemanticsLabel(
          'Map of the way from the shop to the door, 2.0 km. With 1 person on it.',
        ),
        findsOne,
      );
      await _wait(tester, 1300);
    });

    testWidgets('other people can be tapped, and come and go', (tester) async {
      usePhone(tester);
      final tapped = <String>[];
      Widget overview(List<String> names) => _app(
        LiveMap(
          shop: _shop,
          others: [
            for (final (k, name) in names.indexed)
              MapPerson(
                id: name,
                name: name,
                at: _on(0.3 + k * 0.4),
                busy: k == 0,
                path: k == 0 ? _path : const [],
                onTap: () => tapped.add(name),
              ),
          ],
        ),
      );
      await tester.pumpWidget(overview(['Ravi', 'Farida']));
      await _wait(tester, 1800);
      expect(find.bySemanticsLabel('Map with 2 people on it.'), findsOne);
      await tester.tap(find.text('Ravi'));
      await tester.tap(find.bySemanticsLabel('Farida, free'));
      expect(tapped, ['Ravi', 'Farida']);
      for (final name in tapped) {
        expect(_person(tester, name).shortestSide, greaterThanOrEqualTo(48));
      }
      await tester.pumpWidget(overview(['Farida']));
      await _wait(tester, 600);
      expect(find.text('Ravi'), findsNothing);
      expect(find.text('Farida'), findsOneWidget);
    });

    testWidgets('people who wait at the shop line up below its pin', (tester) async {
      usePhone(tester);
      const names = ['Santhosh', 'Faizan', 'Kiran', 'Meena'];
      final tapped = <String>[];
      // Everyone is at the shop but Meena, who is on her way back.
      Widget overview(double back) => _app(
        LiveMap(
          shop: _shop,
          others: [
            for (final name in names)
              MapPerson(
                id: name,
                name: name,
                at: name == 'Meena' ? _on(back) : _shop,
                busy: false,
                onTap: () => tapped.add(name),
              ),
          ],
        ),
      );
      Rect place(String name) =>
          _person(tester, name).expandToInclude(_name(tester, name) ?? Rect.zero);

      await tester.pumpWidget(overview(0.03));
      await _wait(tester, 1800);
      final before = place('Meena');
      await tester.pumpWidget(overview(0));
      await _wait(tester, 1400, () {
        final off = (place('Meena').center - before.center).distance;
        expect(off, lessThan(0.5), reason: 'stays in the row while her last report plays out');
      });
      for (final (k, name) in names.indexed) {
        expect(place(name).top, greaterThan(_screen(tester, _shop).dy), reason: '$name is below');
        for (final other in names.skip(k + 1)) {
          expect(place(name).overlaps(place(other)), isFalse, reason: '$name and $other');
        }
        await tester.tapAt(_person(tester, name).center);
      }
      expect(tapped, names);
    });

    group('names', () {
      const people = ['Santhosh', 'Faizan', 'Kiran'];

      /// One waits at the shop, one is just leaving and one is a little further on. The door
      /// of the newest order is right beside them.
      Widget overview({double going = 0.05, VoidCallback? onTap}) => _app(
        LiveMap(
          shop: _shop,
          home: const GeoPoint(12.9705, 77.6402),
          follow: false,
          others: [
            MapPerson(id: 'a', name: people[0], at: _shop, busy: false, onTap: onTap),
            MapPerson(id: 'b', name: people[1], at: _on(going), path: _path, onTap: onTap),
            MapPerson(id: 'c', name: people[2], at: _on(0.12), path: _path, onTap: onTap),
          ],
        ),
      );

      void expectClear(WidgetTester tester) {
        const pin = Rect.fromLTRB(-22, -58, 22, 8);
        final shown = [for (final name in people) (name, _name(tester, name))];
        for (final (k, (name, tag)) in shown.indexed) {
          if (tag == null) continue;
          expect(tag.overlaps(pin.shift(_screen(tester, _shop))), isFalse, reason: name);
          for (final other in people.where((o) => o != name)) {
            final scooter = Rect.fromCircle(center: _person(tester, other).center, radius: 19);
            expect(tag.overlaps(scooter), isFalse, reason: '$name and the scooter of $other');
          }
          for (final (other, second) in shown.skip(k + 1)) {
            expect(second != null && tag.overlaps(second), isFalse, reason: '$name and $other');
          }
        }
      }

      testWidgets('cover neither pins nor scooters nor each other', (tester) async {
        usePhone(tester);
        await tester.pumpWidget(overview());
        await _wait(tester, 1800);
        expect([for (final name in people) _name(tester, name)], everyElement(isNotNull));
        expectClear(tester);
        // Also on the way past somebody else.
        for (final going in [0.07, 0.09, 0.11, 0.13, 0.15, 0.17]) {
          await tester.pumpWidget(overview(going: going));
          await _wait(tester, 1000, () => expectClear(tester));
        }
      });

      testWidgets('are left out where there is no room, but not for those who listen', (
        tester,
      ) async {
        usePhone(tester, size: const Size(320, 240), text: 2);
        var taps = 0;
        await tester.pumpWidget(overview(onTap: () => taps++));
        await _wait(tester, 1800);
        expect([for (final name in people) _name(tester, name)], contains(isNull));
        expectClear(tester);
        for (final name in people) {
          await tester.tapAt(_person(tester, name).center);
        }
        expect(taps, people.length);
      });
    });

    testWidgets('doors that wait are in view, and drawn as rings', (tester) async {
      usePhone(tester);
      const doors = [GeoPoint(12.9850, 77.6300), GeoPoint(12.9600, 77.6550)];
      await tester.pumpWidget(_app(LiveMap(shop: _shop, doors: doors, others: const [])));
      await _wait(tester, 1800);
      for (final door in doors) {
        expect((Offset.zero & phone).contains(_screen(tester, door)), isTrue);
      }
      final plane = MapPlane(_shop);
      expect(_layer(tester, '_TrailPainter').circles.toSet(), {
        for (final door in doors) plane.at(door),
      });
    });

    testWidgets('sending someone out draws their road and never blanks the map', (tester) async {
      usePhone(tester);
      final tones = MapTones.of(Pal.of(Role.customer, Brightness.light));
      Widget overview({required bool sent}) => _app(
        LiveMap(
          shop: _shop,
          others: [
            const MapPerson(id: 'b', name: 'Farida', at: GeoPoint(12.9650, 77.6530)),
            MapPerson(id: 'a', name: 'Ravi', at: _shop, path: sent ? _path : const []),
          ],
        ),
      );
      double blocks() {
        final all = _layer(tester, '_TownPainter').of(tones.block);
        final box = all.map((p) => p.getBounds()).reduce((a, b) => a.expandToInclude(b));
        return box.width * box.height;
      }

      final tint = Color.lerp(tones.street, Pal.of(Role.customer, Brightness.light).primary, 0.45)!;
      double road() => _layer(
        tester,
        '_TrailPainter',
      ).of(tint).expand((p) => p.computeMetrics()).fold(0, (sum, part) => sum + part.length);

      await tester.pumpWidget(overview(sent: false));
      await _wait(tester, 1800);
      final before = blocks();
      expect(road(), 0);
      await tester.pumpWidget(overview(sent: true));
      var last = 0.0;
      final lengths = <double>{};
      await _wait(tester, 1400, () {
        expect(blocks(), greaterThan(before * 0.8));
        expect(road(), greaterThanOrEqualTo(last));
        lengths.add(last = road());
      });
      expect(lengths.length, greaterThan(30), reason: 'grows bit by bit');
      expect(last, closeTo(MapTrack([for (final p in _path) MapPlane(_shop).at(p)]).length, 1));
    });

    testWidgets('a preview lets drags and taps through', (tester) async {
      usePhone(tester);
      var taps = 0;
      await tester.pumpWidget(
        _app(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const LiveMap(shop: _shop, path: _path, height: 200, interactive: false),
          ),
        ),
      );
      await _wait(tester, 1800);
      final before = _camera(tester).center;
      await tester.dragFrom(const Offset(200, 100), const Offset(120, 0));
      await _wait(tester, 400);
      expect(_camera(tester).center, before);
      expect(find.text('Recentre'), findsNothing);
      await tester.tapAt(const Offset(200, 100));
      expect(taps, 1);
    });

    testWidgets('a small one shows the whole trip, clear of what stands on it', (tester) async {
      usePhone(tester);
      const time = Key('time');
      for (final home in const [
        GeoPoint(12.9600, 77.6400),
        GeoPoint(12.9790, 77.6180),
        GeoPoint(12.9840, 77.6440),
        GeoPoint(12.9660, 77.6650),
      ]) {
        for (final height in const [120.0, 155.0, 200.0]) {
          await tester.pumpWidget(
            _app(
              Align(
                child: SizedBox(
                  width: 320,
                  child: LiveMap(
                    key: ValueKey((home, height)),
                    height: height,
                    shop: _shop,
                    home: home,
                    path: streetPath(_shop, home),
                    small: true,
                    interactive: false,
                    corner: SizedBox.fromSize(key: time, size: LiveMap.cornerSize),
                  ),
                ),
              ),
            ),
          );
          await _wait(tester, 1800);
          final map = tester.getRect(find.byType(LiveMap)), pins = find.byType(MapPin);
          final where = '$home, $height high';
          expect(pins, findsNWidgets(2), reason: where);
          for (var i = 0; i < 2; i++) {
            final pin = tester.getRect(pins.at(i)).deflate(4);
            expect(map.expandToInclude(pin), map, reason: where);
            expect(pin.overlaps(tester.getRect(find.byKey(time))), isFalse, reason: where);
            expect(pin.overlaps(tester.getRect(find.text('Sketch map'))), isFalse, reason: where);
          }
        }
      }
    });

    testWidgets('in a page that scrolls, a drag up or down belongs to the page', (tester) async {
      usePhone(tester);
      final page = ScrollController();
      addTearDown(page.dispose);
      await tester.pumpWidget(
        _app(
          ListView(
            controller: page,
            children: [
              SizedBox(height: 260, child: _order(rider: 0.3, padding: EdgeInsets.zero)),
              const SizedBox(height: 3000),
            ],
          ),
        ),
      );
      await _wait(tester, 2600);
      final before = _camera(tester).center;
      const finger = Offset(200, 200);
      await tester.dragFrom(finger, const Offset(4, -90));
      await _wait(tester, 400);
      expect(page.offset, greaterThan(60));
      expect(_camera(tester).center, before);
      // A flick rolls on, and the next touch catches it, on the map as well as below it.
      await tester.flingFrom(const Offset(200, 150), const Offset(0, 60), 300);
      await _wait(tester, 32);
      final caught = page.offset;
      expect(caught, inExclusiveRange(0, 90));
      final touch = await tester.startGesture(const Offset(200, 100));
      final held = page.offset;
      await _wait(tester, 200);
      expect(page.offset, held);
      await touch.up();
      page.jumpTo(0);
      // Looking around still works: to the side, and with a mouse in every direction.
      await tester.dragFrom(finger, const Offset(120, 6));
      await _wait(tester, 400);
      expect(page.offset, 0);
      final aside = _camera(tester).center;
      expect(aside, isNot(before));
      await tester.dragFrom(finger, const Offset(0, -90), kind: PointerDeviceKind.mouse);
      await _wait(tester, 400);
      expect(page.offset, 0);
      expect(_camera(tester).center, isNot(aside));
    });

    testWidgets('shows the end state straight away when motion is reduced', (tester) async {
      usePhone(tester);
      _calm(tester);
      await tester.pumpWidget(_app(_order(rider: 0.3)));
      // Would never settle if anything kept looping.
      await tester.pumpAndSettle();
      expect((_scooter(tester).at - _screen(tester, _on(0.3))).distance, lessThan(1.5));
      await tester.pumpWidget(_app(_order(rider: 0.6)));
      await tester.pump();
      expect((_scooter(tester).at - _screen(tester, _on(0.6))).distance, lessThan(1.5));
      await tester.pumpAndSettle();
    });

    testWidgets('fits a small phone with text twice as large', (tester) async {
      usePhone(tester, size: const Size(320, 568), text: 2);
      await tester.pumpWidget(
        _app(
          LiveMap(
            shop: _shop,
            padding: const EdgeInsets.only(bottom: 200),
            others: [
              MapPerson(id: 'a', name: 'Venkataraghavan Subramanian', at: _on(0.4)),
              MapPerson(id: 'b', name: 'Al', at: _on(0.9)),
            ],
          ),
        ),
      );
      await _wait(tester, 1500);
      await tester.dragFrom(const Offset(160, 200), const Offset(80, 40));
      await _wait(tester, 700);
      final button = tester.getRect(
        find.ancestor(of: find.text('Recentre'), matching: find.byType(MapPill)),
      );
      expect(button.overlaps(tester.getRect(find.text('Sketch map'))), isFalse);
    });
  });

  group('street tiles', () {
    setUpAll(() async {
      _Tiles.paper = await createTestImage(width: 8, height: 8);
    });
    setUp(() => _Tiles.asked = 0);

    testWidgets('take over from the town once they are here', (tester) async {
      usePhone(tester);
      _Tiles.online = true;
      await tester.pumpWidget(_app(_order(rider: 0.3), tiles: _Tiles.new));
      expect(find.byType(DrawnMap), findsOneWidget);
      await _wait(tester, 1500);
      expect(find.byType(DrawnMap), findsNothing);
      expect(find.text(MapStyle.credit), findsOneWidget);
    });

    testWidgets('stay away when switched off, also while the map is open', (tester) async {
      usePhone(tester);
      _Tiles.online = true;
      // The settings stay as they are while the store does.
      final store = MemoryStore();
      Widget page(Widget child) => _app(child, store: store, tiles: _Tiles.new);
      await tester.pumpWidget(page(const Placeholder()));
      final scope = ProviderScope.containerOf(tester.element(find.byType(Placeholder)));
      void street(bool on) =>
          scope.read(settingsProvider.notifier).change((s) => s.copyWith(streetMap: on));
      street(false);
      await tester.pumpWidget(page(_order(rider: 0.3)));
      await _wait(tester, 1500);
      expect(find.byType(TileLayer), findsNothing);
      expect(_Tiles.asked, 0);

      street(true);
      await _wait(tester, 1500);
      expect(find.byType(DrawnMap), findsNothing);
      street(false);
      await _wait(tester, 1500);
      expect(find.byType(DrawnMap), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
      expect(find.text('Sketch map'), findsOneWidget);
    });

    testWidgets('leave the town standing when offline, and try again later', (tester) async {
      usePhone(tester);
      _Tiles.online = false;
      // The map package writes a line for every tile that fails.
      final was = debugPrint;
      debugPrint = (_, {wrapWidth}) {};
      await tester.pumpWidget(_app(_order(rider: 0.3), tiles: _Tiles.new));
      await _wait(tester, 2600);
      debugPrint = was;
      expect(_Tiles.asked, isPositive);
      expect(find.byType(DrawnMap), findsOneWidget);
      expect(find.text('Sketch map'), findsOneWidget);
      _Tiles.online = true;
      await tester.pump(const Duration(seconds: 12));
      await _wait(tester, 1500);
      expect(find.byType(DrawnMap), findsNothing);
      expect(find.text(MapStyle.credit), findsOneWidget);
    });

    testWidgets('come with a credit that opens the licence', (tester) async {
      usePhone(tester);
      final opened = <Uri>[];
      final was = Launch.opener;
      addTearDown(() => Launch.opener = was);
      Launch.opener = (uri, _) async {
        opened.add(uri);
        return true;
      };
      await tester.pumpWidget(_app(const Center(child: MapCredit(street: true))));
      expect(find.bySemanticsLabel('Map data ${MapStyle.credit}'), findsOne);
      expect(tester.getSize(find.byType(MapCredit)).height, greaterThanOrEqualTo(48));
      await tester.tapAt(tester.getCenter(find.byType(MapCredit)));
      expect(opened.single, Uri.parse('https://www.openstreetmap.org/copyright'));
      await tester.pumpWidget(_app(const Center(child: MapCredit(street: false))));
      await tester.tapAt(tester.getCenter(find.byType(MapCredit)));
      expect(opened, hasLength(1));
    });

    test('become a quiet backdrop with lettering that can still be read', () async {
      for (final mode in Brightness.values) {
        for (final role in Role.values) {
          final pal = Pal.of(role, mode), recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder), paint = Paint()..colorFilter = MapStyle.calm(pal);
          canvas
            ..drawRect(const Rect.fromLTWH(0, 0, 4, 4), paint..color = Colors.white)
            ..drawRect(const Rect.fromLTWH(4, 0, 4, 4), paint..color = Colors.black);
          final image = await recorder.endRecording().toImage(8, 4);
          final bytes = (await image.toByteData())!;
          Color at(int x) => Color.fromARGB(
            bytes.getUint8(x * 4 + 3),
            bytes.getUint8(x * 4),
            bytes.getUint8(x * 4 + 1),
            bytes.getUint8(x * 4 + 2),
          );
          final paper = at(1), print = at(6);
          expect(_contrast(paper, pal.bg), lessThan(1.15), reason: '$role $mode paper');
          expect(_contrast(paper, print), greaterThan(4.5), reason: '$role $mode lettering');
        }
      }
    });
  });

  test('every word on a map can be read, for every role in light and dark', () {
    for (final mode in Brightness.values) {
      for (final role in Role.values) {
        final pal = Pal.of(role, mode), tag = MapTones.of(pal).tag;
        for (final (name, ink, paper) in [
          ('credit', pal.muted, tag),
          ('names and buttons', pal.ink, tag),
          ('yes', pal.onPrimary, pal.primary),
          ('no', pal.bad, pal.badSoft),
        ]) {
          expect(_contrast(ink, paper), greaterThanOrEqualTo(4.5), reason: '$role $mode $name');
        }
      }
    }
  });

  group('place picker', () {
    late List<GeoPoint> chosen;
    setUp(() => chosen = []);

    const cover = EdgeInsets.only(top: 40, bottom: 240);
    Widget picker({GeoPoint start = _shop, double radiusKm = 3, EdgeInsets padding = cover}) =>
        _app(
          PlacePicker(
            start: start,
            shop: _shop,
            radiusKm: radiusKm,
            padding: padding,
            onChanged: chosen.add,
          ),
        );

    final pin = find.byWidgetPredicate((w) => w is MapPin && w.icon == Icons.home_rounded);
    double lift(WidgetTester tester) => tester.widget<MapPin>(pin).lift;

    /// The place under the tip of the pin.
    GeoPoint under(WidgetTester tester) {
      final tip = tester.getRect(pin).bottomCenter - const Offset(0, MapPin.foot);
      final at = _camera(tester).screenOffsetToLatLng(tip);
      return GeoPoint(at.latitude, at.longitude);
    }

    testWidgets('starts with the pin on the place, in the part that is not covered', (
      tester,
    ) async {
      usePhone(tester);
      await tester.pumpWidget(picker(start: _home));
      await _wait(tester, 400);
      expect(under(tester).kmTo(_home), lessThan(0.001));
      final open = cover.deflateRect(Offset.zero & phone);
      expect(open.contains(tester.getRect(pin).center), isTrue);
      expect(chosen, isEmpty);
    });

    testWidgets('lifts while the map moves, and lands on the new place once', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(picker());
      await _wait(tester, 400);
      final finger = await tester.startGesture(const Offset(200, 300));
      for (var k = 0; k < 10; k++) {
        await finger.moveBy(const Offset(-12, 5));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await _wait(tester, 300);
      expect(lift(tester), greaterThan(12));
      expect(chosen, isEmpty, reason: 'the finger is still down');
      await finger.up();
      var lowest = 0.0;
      await _wait(tester, 900, () {
        lowest = math.max(lowest, tester.widget<MapPin>(pin).squash);
      });
      expect(lift(tester), closeTo(0, 0.1));
      expect(lowest, greaterThan(0.02), reason: 'lands with a bounce');
      expect(chosen.single.kmTo(under(tester)), lessThan(0.001));
      expect(chosen.single.lng, greaterThan(_shop.lng));
    });

    testWidgets('the capsule flips at the edge of the delivery area', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(picker(radiusKm: 0.2));
      await _wait(tester, 400);
      expect(find.text('We deliver here'), findsOneWidget);
      Future<void> pull(double dx) async {
        await tester.dragFrom(const Offset(200, 300), Offset(dx, 0));
        await _wait(tester, 1500);
      }

      await pull(-180);
      expect(under(tester).kmTo(_shop), greaterThan(0.2));
      expect(find.text('We deliver here'), findsNothing);
      expect(find.bySemanticsLabel('Outside our delivery area'), findsOne);
      await pull(180);
      expect(find.text('We deliver here'), findsOneWidget);
    });

    testWidgets('the verdict is said by itself, not with the page around the map', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        _app(
          // Such as a panel with a question over the map.
          Semantics(
            container: true,
            child: Column(
              children: [
                const Text('Where do we go?'),
                Expanded(
                  child: PlacePicker(
                    start: _shop,
                    shop: _shop,
                    radiusKm: 3,
                    padding: EdgeInsets.zero,
                    onChanged: chosen.add,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await _wait(tester, 400);
      expect(tester.getSemantics(find.text('We deliver here')).label, 'We deliver here');
    });

    testWidgets('flies to a new start without calling it a choice', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(picker());
      await _wait(tester, 400);
      await tester.pumpWidget(picker(start: _home));
      await _wait(tester, 400);
      expect(lift(tester), greaterThan(10));
      await _wait(tester, 1600);
      expect(lift(tester), closeTo(0, 0.1));
      expect(under(tester).kmTo(_home), lessThan(0.001));
      expect(chosen, isEmpty);
    });

    testWidgets('a touch catches the map in the middle of a flight', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(picker());
      await _wait(tester, 400);
      await tester.pumpWidget(picker(start: _home));
      await _wait(tester, 500);
      final finger = await tester.startGesture(const Offset(200, 300));
      await tester.pump();
      final caught = under(tester);
      await _wait(tester, 400);
      expect(under(tester).kmTo(caught), lessThan(0.001));
      await finger.up();
      await _wait(tester, 900);
      expect(chosen.single.kmTo(caught), lessThan(0.001));
      expect(caught.kmTo(_home), greaterThan(0.05));
    });

    testWidgets('keeps the place under the pin when a sheet opens', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(picker(start: _home));
      await _wait(tester, 400);
      final before = tester.getRect(pin).top;
      await tester.pumpWidget(
        picker(start: _home, padding: const EdgeInsets.only(top: 40, bottom: 440)),
      );
      await _wait(tester, 400);
      expect(tester.getRect(pin).top, closeTo(before - 100, 0.5));
      expect(under(tester).kmTo(_home), lessThan(0.001));
      expect(chosen, isEmpty);
    });

    testWidgets('can be used without dragging', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(picker());
      await _wait(tester, 400);
      final map = find.semantics.byLabel('Map for choosing a place');
      for (final way in ['north', 'east']) {
        tester.semantics.customAction(
          map,
          CustomSemanticsAction(label: 'Move the pin 50 metres $way'),
        );
        await _wait(tester, 900);
      }
      expect(chosen, hasLength(2));
      final moved = MapPlane(_shop).at(chosen.last);
      expect(moved.dx, closeTo(50, 1));
      expect(moved.dy, closeTo(-50, 1));
    });

    testWidgets('rests completely when nobody touches it', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(picker());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('fits a small phone with text twice as large', (tester) async {
      usePhone(tester, size: const Size(320, 568), text: 2);
      await tester.pumpWidget(
        picker(start: _home, radiusKm: 0.5, padding: const EdgeInsets.only(bottom: 180)),
      );
      await _wait(tester, 800);
      expect(find.text('Outside our delivery area'), findsOneWidget);
      final screen = Offset.zero & const Size(320, 568);
      for (final words in ['Outside our delivery area', 'Use my location', 'Sketch map']) {
        final box = tester.getRect(find.text(words));
        expect(screen.contains(box.topLeft) && screen.contains(box.bottomRight), isTrue);
      }
    });

    group('use my location', () {
      late _Phone phone;
      const near = GeoPoint(12.9790, 77.6455);
      setUp(() {
        final was = GeolocatorPlatform.instance;
        addTearDown(() => GeolocatorPlatform.instance = was);
        GeolocatorPlatform.instance = phone = _Phone();
      });

      Future<void> ask(WidgetTester tester) async {
        usePhone(tester);
        await tester.pumpWidget(picker());
        await _wait(tester, 400);
        await tester.tap(find.text('Use my location'));
        await _wait(tester, 1700);
      }

      /// Toasts stay for a while.
      Future<void> clear(WidgetTester tester) => _wait(tester, 6500);

      testWidgets('flies there and chooses it', (tester) async {
        phone.answer = () async => phone.position(near);
        await ask(tester);
        expect(chosen.single.kmTo(near), lessThan(0.001));
        expect(under(tester).kmTo(near), lessThan(0.001));
        expect(phone.asked, 0, reason: 'already allowed');
      });

      testWidgets('asks for permission first', (tester) async {
        phone
          ..allowed = LocationPermission.denied
          ..afterAsking = LocationPermission.whileInUse
          ..answer = () async => phone.position(near);
        await ask(tester);
        expect(phone.asked, 1);
        expect(chosen.single.kmTo(near), lessThan(0.001));
      });

      testWidgets('shows that it is busy, and can only be pressed once', (tester) async {
        final found = Completer<Position>();
        phone.answer = () => found.future;
        await ask(tester);
        expect(tester.widget<MapPill>(find.byType(MapPill)).busy, isTrue);
        await tester.tap(find.text('Use my location'), warnIfMissed: false);
        await _wait(tester, 100);
        expect(phone.looked, 1);
        found.complete(phone.position(near));
        await _wait(tester, 1700);
        expect(tester.widget<MapPill>(find.byType(MapPill)).busy, isFalse);
        expect(chosen, hasLength(1));
      });

      testWidgets('says when it is only a rough guess', (tester) async {
        phone.answer = () async => phone.position(near, accuracy: 900);
        await ask(tester);
        expect(chosen, hasLength(1));
        expect(find.textContaining('only roughly where you are'), findsOneWidget);
        await clear(tester);
      });

      testWidgets('explains how to turn location on', (tester) async {
        phone.on = false;
        await ask(tester);
        expect(find.text('Location is turned off on this phone.'), findsOneWidget);
        await tester.tap(find.text('Turn on'));
        expect(phone.opened, ['location']);
        expect(chosen, isEmpty);
        await clear(tester);
      });

      testWidgets('takes no for an answer', (tester) async {
        phone.allowed = phone.afterAsking = LocationPermission.denied;
        await ask(tester);
        expect(find.textContaining('We need your permission to find you'), findsOneWidget);
        expect(tester.widget<MapPill>(find.byType(MapPill)).busy, isFalse);
        expect(chosen, isEmpty);
        await clear(tester);
      });

      testWidgets('leads to the settings when it is blocked for good', (tester) async {
        phone.allowed = LocationPermission.deniedForever;
        await ask(tester);
        expect(find.text('Location is blocked for this app.'), findsOneWidget);
        expect(phone.asked, 0);
        await tester.tap(find.text('Settings'));
        expect(phone.opened, ['app']);
        await clear(tester);
      });

      testWidgets('notices when location is turned off half way', (tester) async {
        phone.answer = () async => throw const LocationServiceDisabledException();
        await ask(tester);
        expect(find.textContaining('Location was turned off'), findsOneWidget);
        await clear(tester);
      });

      testWidgets('keeps quiet while the phone is already asking', (tester) async {
        phone.answer = () async => throw const PermissionRequestInProgressException('busy');
        await ask(tester);
        expect(find.byIcon(Icons.location_off_rounded), findsNothing);
        expect(tester.widget<MapPill>(find.byType(MapPill)).busy, isFalse);
      });

      testWidgets('falls back on where the phone was a moment ago', (tester) async {
        phone
          ..answer = (() async => throw TimeoutException('no signal'))
          ..last = phone.position(near);
        await ask(tester);
        expect(chosen.single.kmTo(near), lessThan(0.001));
      });

      testWidgets('but not on where it was this morning', (tester) async {
        phone
          ..answer = (() async => throw TimeoutException('no signal'))
          ..last = phone.position(near, age: const Duration(hours: 5));
        await ask(tester);
        expect(find.textContaining('We could not find you'), findsOneWidget);
        expect(chosen, isEmpty);
        await clear(tester);
      });

      testWidgets('survives being closed in the middle of it', (tester) async {
        final found = Completer<Position>();
        phone.answer = () => found.future;
        await ask(tester);
        await tester.pumpWidget(_app(const SizedBox()));
        found.complete(phone.position(near));
        await _wait(tester, 100);
        expect(chosen, isEmpty);
      });
    });
  });
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return math.max(x, y) / math.min(x, y);
}

/// Street tiles from memory.
final class _Tiles extends TileProvider {
  static late ui.Image paper;
  static bool online = true;
  static int asked = 0;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    asked++;
    return _Tile(online ? paper : null);
  }
}

final class _Tile extends ImageProvider<_Tile> {
  const _Tile(this.image);

  /// Null is a tile that did not get through.
  final ui.Image? image;

  @override
  Future<_Tile> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Tile key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        image == null
            ? Future.error(StateError('offline'))
            : SynchronousFuture(ImageInfo(image: image!.clone())),
      );
}

/// A phone whose answers about location can be chosen.
final class _Phone extends GeolocatorPlatform {
  bool on = true;
  LocationPermission allowed = LocationPermission.whileInUse;
  LocationPermission afterAsking = LocationPermission.whileInUse;
  Future<Position> Function() answer = () => throw UnimplementedError();
  Position? last;

  int asked = 0, looked = 0;
  final opened = <String>[];

  Position position(GeoPoint at, {double accuracy = 12, Duration age = Duration.zero}) => Position(
    latitude: at.lat,
    longitude: at.lng,
    timestamp: DateTime.now().subtract(age),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );

  @override
  Future<bool> isLocationServiceEnabled() async => on;

  @override
  Future<LocationPermission> checkPermission() async => allowed;

  @override
  Future<LocationPermission> requestPermission() async {
    asked++;
    return afterAsking;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    looked++;
    return answer();
  }

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => last;

  @override
  Future<bool> openLocationSettings() async {
    opened.add('location');
    return true;
  }

  @override
  Future<bool> openAppSettings() async {
    opened.add('app');
    return true;
  }
}
