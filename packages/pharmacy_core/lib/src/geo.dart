import 'dart:math' as math;

import 'json.dart';

/// A place on the map, in degrees of latitude and longitude.
final class GeoPoint {
  const GeoPoint(this.lat, this.lng);

  factory GeoPoint.fromJson(Json j) {
    final lat = j.number('lat'), lng = j.number('lng');
    if (lat.abs() > 90 || lng.abs() > 180) throw const FormatException('Bad coordinates');
    return GeoPoint(lat, lng);
  }

  final double lat;
  final double lng;

  Json toJson() => {'lat': lat, 'lng': lng};

  /// Straight-line distance in kilometres.
  double kmTo(GeoPoint other) {
    const earthKm = 6371.0;
    final dLat = _rad(other.lat - lat), dLng = _rad(other.lng - lng);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(_rad(lat)) * math.cos(_rad(other.lat)) * math.pow(math.sin(dLng / 2), 2);
    // Rounding can push `a` just past 1 for places on opposite sides of the globe.
    return earthKm * 2 * math.atan2(math.sqrt(a), math.sqrt(math.max(0, 1 - a)));
  }

  /// Compass direction to [other] in degrees, 0 = north, 90 = east.
  double bearingTo(GeoPoint other) {
    final dLng = _rad(other.lng - lng);
    final y = math.sin(dLng) * math.cos(_rad(other.lat));
    final x =
        math.cos(_rad(lat)) * math.sin(_rad(other.lat)) -
        math.sin(_rad(lat)) * math.cos(_rad(other.lat)) * math.cos(dLng);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  /// The point a fraction [t] of the way to [to], in a straight line.
  GeoPoint lerp(GeoPoint to, double t) =>
      GeoPoint(lat + (to.lat - lat) * t, lng + (to.lng - lng) * t);

  static double _rad(double deg) => deg * math.pi / 180;

  @override
  bool operator ==(Object other) => other is GeoPoint && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);

  @override
  String toString() => '$lat,$lng';
}

/// Total length of [path] in kilometres.
double pathKm(List<GeoPoint> path) {
  var km = 0.0;
  for (var i = 1; i < path.length; i++) {
    km += path[i - 1].kmTo(path[i]);
  }
  return km;
}

/// What is left of [path] for someone at [at]: over to the nearest spot on the road, and
/// from there to its end.
List<GeoPoint> roadLeft(List<GeoPoint> path, GeoPoint at) {
  var best = double.infinity, next = path.length, join = at;
  for (var i = 1; i < path.length; i++) {
    final spot = _nearest(path[i - 1], path[i], at), away = spot.kmTo(at);
    if (away >= best) continue;
    (best, next, join) = (away, i, spot);
  }
  return [at, if (best > 0.001) join, ...path.skip(next)];
}

/// The spot between [a] and [b] that is closest to [to]. A street is short enough to treat
/// the earth as flat.
GeoPoint _nearest(GeoPoint a, GeoPoint b, GeoPoint to) {
  final narrow = math.cos(a.lat * math.pi / 180);
  final x = (b.lng - a.lng) * narrow, y = b.lat - a.lat;
  final long = x * x + y * y;
  if (long == 0) return a;
  final t = ((to.lng - a.lng) * narrow * x + (to.lat - a.lat) * y) / long;
  return a.lerp(b, t.clamp(0, 1));
}

/// The point a fraction [t] (0 to 1) of the way along [path], with its heading.
({GeoPoint at, double heading}) pointAlong(List<GeoPoint> path, double t) {
  assert(path.isNotEmpty);
  if (path.length == 1) return (at: path.first, heading: 0);
  var left = pathKm(path) * t.clamp(0.0, 1.0);
  for (var i = 1; i < path.length; i++) {
    final a = path[i - 1], b = path[i];
    final step = a.kmTo(b);
    if (left <= step && step > 0) return (at: a.lerp(b, left / step), heading: a.bearingTo(b));
    left -= step;
  }
  return (at: path.last, heading: path[path.length - 2].bearingTo(path.last));
}
