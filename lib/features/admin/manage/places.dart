// Finds the place of the shop in what somebody copied from a map app: coordinates, or a link.

import 'package:pharmacy_core/pharmacy_core.dart' show GeoPoint;

/// Latitude and longitude as map apps write them, maybe with letters for the directions.
final _pair = RegExp(
  r'(?<![\d.])(-?\d{1,2}\.\d{2,})\s*°?\s*([NS]?)[\s,/]+(-?\d{1,3}\.\d{2,})\s*°?\s*([EW]?)',
  caseSensitive: false,
);

/// The marked place in a long link. The numbers before it are only the middle of the screen.
/// The empty groups stand where [_pair] has the letters, so that both are read alike.
final _marked = RegExp(r'!3d(-?\d{1,2}\.\d+)()!4d(-?\d{1,3}\.\d+)()');

/// Reads a place out of coordinates, or out of a link that has them in it.
GeoPoint? placeIn(String text) {
  final plain = text.replaceAll(RegExp('%2C', caseSensitive: false), ',');
  final found = _marked.firstMatch(plain) ?? _pair.firstMatch(plain);
  if (found == null) return null;
  double side(int at, String other) =>
      double.parse(found[at]!) * (found[at + 1]!.toUpperCase() == other ? -1 : 1);
  final lat = side(1, 'S'), lng = side(3, 'W');
  // The maps end a little before the poles.
  if (lat.abs() > 85 || lng.abs() > 180) return null;
  final place = GeoPoint(lat, lng);
  return place == const GeoPoint(0, 0) ? null : place;
}
