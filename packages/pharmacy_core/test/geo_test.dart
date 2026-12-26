import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

void main() {
  const shop = GeoPoint(12.97, 77.64);
  const home = GeoPoint(12.98, 77.645);

  group('distance', () {
    test('matches known places', () {
      const delhi = GeoPoint(28.6139, 77.2090), mumbai = GeoPoint(19.0760, 72.8777);
      expect(delhi.kmTo(mumbai), closeTo(1148, 5));
      // One degree of latitude is the same everywhere.
      expect(const GeoPoint(10, 20).kmTo(const GeoPoint(11, 20)), closeTo(111.2, 0.1));
      expect(shop.kmTo(shop), 0);
      expect(shop.kmTo(home), closeTo(home.kmTo(shop), 1e-9));
    });

    test('is a real number for every pair of places, even opposite ones', () {
      final random = Random(3);
      for (var i = 0; i < 50000; i++) {
        final a = GeoPoint(random.nextDouble() * 180 - 90, random.nextDouble() * 360 - 180);
        final b = i.isEven
            ? GeoPoint(-a.lat, a.lng > 0 ? a.lng - 180 : a.lng + 180)
            : GeoPoint(random.nextDouble() * 180 - 90, random.nextDouble() * 360 - 180);
        final km = a.kmTo(b);
        expect(km, inInclusiveRange(0, 20015.1), reason: '$a to $b');
        if (i.isEven) expect(km, closeTo(20015, 1));
      }
    });

    test('works across the date line', () {
      expect(const GeoPoint(0, 179.9).kmTo(const GeoPoint(0, -179.9)), closeTo(22.2, 0.1));
    });
  });

  test('bearings follow the compass', () {
    expect(shop.bearingTo(GeoPoint(shop.lat + 1, shop.lng)), closeTo(0, 0.01));
    expect(shop.bearingTo(GeoPoint(shop.lat, shop.lng + 0.01)), closeTo(90, 0.01));
    expect(shop.bearingTo(GeoPoint(shop.lat - 1, shop.lng)), closeTo(180, 0.01));
    expect(shop.bearingTo(GeoPoint(shop.lat, shop.lng - 0.01)), closeTo(270, 0.01));
  });

  group('along a path', () {
    const path = [
      GeoPoint(12, 77),
      GeoPoint(12, 77.01),
      GeoPoint(12, 77.01),
      GeoPoint(12.01, 77.01),
    ];

    test('starts at the start, ends at the end and heads the right way', () {
      expect(pointAlong(path, 0).at, path.first);
      expect(pointAlong(path, 0).heading, closeTo(90, 0.01));
      final end = pointAlong(path, 1).at;
      expect(end.kmTo(path.last), lessThan(0.001));
      expect(pointAlong(path, 0.9).heading, closeTo(0, 0.01));
    });

    test('moves forward steadily and stays on the path outside 0 to 1', () {
      var gone = 0.0;
      for (var t = 0.1; t <= 1; t += 0.1) {
        final now = pathKm([path.first, pointAlong(path, t).at]);
        expect(now, greaterThan(gone));
        gone = now;
      }
      expect(pointAlong(path, -5).at, path.first);
      expect(pointAlong(path, 7).at.kmTo(path.last), lessThan(0.001));
    });

    test('copes with a path of one place, or that goes nowhere', () {
      expect(pointAlong(const [shop], 0.5), (at: shop, heading: 0.0));
      expect(pointAlong(const [shop, shop], 0.5).at, shop);
      expect(pathKm(const [shop]), 0);
      expect(pathKm(const []), 0);
    });
  });

  test('what is left of a road starts where somebody joins it', () {
    const a = GeoPoint(12.97, 77.60), b = GeoPoint(12.97, 77.62), c = GeoPoint(12.99, 77.62);
    final whole = pathKm(const [a, b, c]);
    expect(pathKm(roadLeft(const [a, b, c], a)), closeTo(whole, 0.001));
    expect(pathKm(roadLeft(const [a, b, c], c)), closeTo(0, 0.001));
    const onTheWay = GeoPoint(12.97, 77.61);
    expect(pathKm(roadLeft(const [a, b, c], onTheWay)), closeTo(whole - a.kmTo(onTheWay), 0.01));
    // Beside the road the way back to it counts too.
    const beside = GeoPoint(12.971, 77.61);
    expect(roadLeft(const [a, b, c], beside), hasLength(4));
  });

  test('coordinates off the map are turned down', () {
    expect(GeoPoint.fromJson(home.toJson()), home);
    expect(GeoPoint.fromJson(const {'lat': -90, 'lng': 180}), const GeoPoint(-90, 180));
    for (final bad in const [
      {'lat': 91, 'lng': 0},
      {'lat': 0, 'lng': -181},
      {'lat': double.nan, 'lng': 0},
      {'lat': double.infinity, 'lng': 0},
      {'lat': '12', 'lng': 0},
      {'lat': 12},
    ]) {
      expect(() => GeoPoint.fromJson(bad), throwsFormatException, reason: '$bad');
    }
  });

  group('the street path', () {
    test('joins the two places, never as the crow flies, and is the same every time', () {
      final path = streetPath(shop, home);
      expect(path.first, shop);
      expect(path.last, home);
      expect(streetPath(shop, home), path);
      expect(pathKm(path), greaterThan(shop.kmTo(home)));
    });

    test('is never a wild detour', () {
      final random = Random(5);
      for (var i = 0; i < 2000; i++) {
        final to = GeoPoint(
          shop.lat + random.nextDouble() * 0.14 - 0.07,
          shop.lng + random.nextDouble() * 0.14 - 0.07,
        );
        final path = streetPath(shop, to);
        expect(path.first, shop);
        expect(path.last, to);
        // City blocks: at most the two sides of the square, plus the wobble in the turns.
        expect(pathKm(path), inInclusiveRange(shop.kmTo(to) - 1e-9, shop.kmTo(to) * 2.2));
      }
    });
  });
}
