import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart' show GeoPoint;

import '../../../core/kit.dart';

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
        say('Without your permission we cannot find you.');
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
    say('We could not find you. Go to a window and try again.');
    return null;
  }
}

/// Where a new shop begins: a spot in the sea, so that nobody can order before the owner has
/// put it on the map.
extension ShopPlace on GeoPoint {
  bool get isSomewhere => this != const GeoPoint(0, 0);
}

final _pair = RegExp(
  r'(-?\d{1,2}\.\d{2,})\s*°?\s*([NS]?)\s*[,\s]\s*(-?\d{1,3}\.\d{2,})\s*°?\s*([EW]?)',
  caseSensitive: false,
);

/// Reads a place out of coordinates, or out of a link that another map app has shared.
GeoPoint? placeIn(String text) {
  final found = _pair.firstMatch(text.replaceAll(RegExp('%2C', caseSensitive: false), ','));
  if (found == null) return null;
  double side(int at, String other) =>
      double.parse(found[at]!) * (found[at + 1]!.toUpperCase() == other ? -1 : 1);
  final lat = side(1, 'S'), lng = side(3, 'W');
  // The maps end a little before the poles.
  if (lat.abs() > 85 || lng.abs() > 180) return null;
  final place = GeoPoint(lat, lng);
  return place.isSomewhere ? place : null;
}
