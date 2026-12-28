import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show GeoPoint;

import '../../../core/kit.dart';

// Two ways to find the place of the shop without looking for it on the map: asking the phone, and
// reading coordinates or the link of a map app.

/// Asks the phone where it is. When it cannot tell, says why and what to do about it.
Future<GeoPoint?> whereAmI(BuildContext context) async {
  void say(String words, {String? action, VoidCallback? onAction}) {
    if (!context.mounted) return;
    Toast.show(
      context,
      words,
      tone: Tone.warn,
      icon: Icons.location_off_rounded,
      action: action,
      onAction: onAction,
      stay: const Duration(seconds: 5),
    );
  }

  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      say(
        'Location is turned off on this phone.',
        action: 'Turn on',
        onAction: () => Geolocator.openLocationSettings().ignore(),
      );
      return null;
    }
    var allowed = await Geolocator.checkPermission();
    if (allowed == LocationPermission.denied) allowed = await Geolocator.requestPermission();
    switch (allowed) {
      case LocationPermission.denied || LocationPermission.unableToDetermine:
        say('We need your permission to find you. You can also take the place from another map.');
        return null;
      case LocationPermission.deniedForever:
        say(
          'Location is blocked for this app.',
          action: 'Settings',
          onAction: () => context.mounted ? Launch.settings(context).ignore() : null,
        );
        return null;
      case LocationPermission.whileInUse || LocationPermission.always:
        final here = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(timeLimit: Duration(seconds: 12)),
        );
        if (here.accuracy > 120) {
          say('This is only roughly where you are. Move the map to the shop.');
        }
        return GeoPoint(here.latitude, here.longitude);
    }
  } on PermissionRequestInProgressException {
    // The phone is already asking. The answer brings the person back here.
    return null;
  } on Object {
    say('We could not find you. Try again, or take the place from another map.');
    return null;
  }
}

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
