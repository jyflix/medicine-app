import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show GeoPoint;

import '../widgets/toast.dart';
import 'launch.dart';

/// Where the phone is, and how many metres that may be off.
typedef Whereabouts = ({GeoPoint at, double accuracy});

/// Asks the phone where it is, and before that for permission if it has to. When the phone cannot
/// tell, says why and what to do about it, and gives null.
///
/// [spot] is what the person is looking for, such as "your door": after a rough guess they are asked
/// to move the map there. [instead] is what they can do without the phone, such as "move the map to
/// your door".
Future<Whereabouts?> whereAmI(
  BuildContext context, {
  required String spot,
  required String instead,
}) async {
  void say(
    String words, {
    IconData icon = Icons.location_off_rounded,
    String? action,
    VoidCallback? onAction,
  }) {
    if (!context.mounted) return;
    Toast.show(
      context,
      words,
      tone: Tone.warn,
      icon: icon,
      action: action,
      onAction: onAction,
      stay: const Duration(seconds: 5),
    );
  }

  Whereabouts found(Position here) {
    if (here.accuracy > 120) {
      say(
        'This is only roughly where you are. Move the map to $spot.',
        icon: Icons.location_searching_rounded,
      );
    }
    return (at: GeoPoint(here.latitude, here.longitude), accuracy: here.accuracy);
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
        say('We need your permission to find you. You can also $instead.');
      case LocationPermission.deniedForever:
        if (context.mounted) sayLocationIsBlocked(context);
      case LocationPermission.whileInUse || LocationPermission.always:
        return found(
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(timeLimit: Duration(seconds: 12)),
          ),
        );
    }
  } on LocationServiceDisabledException {
    say('Location was turned off. Turn it on and try again.');
  } on PermissionRequestInProgressException {
    // The phone is already asking. The answer brings the person back here.
  } on Object {
    if (await _aMomentAgo() case final last?) return found(last);
    say('We could not find you. Try again, or $instead.');
  }
  return null;
}

/// For a phone that will not ask any more. Only its settings can change that.
void sayLocationIsBlocked(BuildContext context) => Toast.show(
  context,
  'Location is blocked for this app.',
  tone: Tone.warn,
  icon: Icons.location_off_rounded,
  action: 'Settings',
  onAction: () => context.mounted ? Launch.settings(context).ignore() : null,
  stay: const Duration(seconds: 5),
);

/// Where the phone was within the last five minutes, if it remembers.
Future<Position?> _aMomentAgo() async {
  try {
    final last = await Geolocator.getLastKnownPosition();
    final fresh =
        last != null && DateTime.now().difference(last.timestamp) < const Duration(minutes: 5);
    return fresh ? last : null;
  } on Object {
    return null;
  }
}
