import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/backend/backend.dart';
import '../../core/state/mine.dart';
import '../../core/state/reads.dart';

/// Whether customers can follow the rider, and what stands in the way if they cannot.
enum RideShare {
  /// Nothing is on its way, so where the rider is concerns nobody.
  off,

  /// The demo rides by itself.
  demo,

  /// Customers see the scooter move.
  on,

  /// The rider has yet to read what happens to their location, and the phone to ask for it.
  ask,

  /// The rider said no for good. Only the phone's settings can change that.
  blocked,

  /// Location is turned off for the whole phone.
  noLocation;

  /// Whether the rider has to do something before customers can see them.
  bool get needsHelp => this == ask || this == blocked || this == noLocation;
}

/// Moves the rider on the map while an order is on its way, and only then.
///
/// Against a real pharmacy it follows the phone, also while the rider reads directions in
/// another app. In the demo nobody is really riding, so it drives along the road by itself.
///
/// Watch it from any screen a rider may have open during a delivery.
final rideTrackerProvider = NotifierProvider.autoDispose<RideTracker, RideShare>(RideTracker.new);

/// Follows one order at a time: the one on the scooter that was collected first. Its state says
/// whether the customer sees the rider, and what the rider can do about it if not.
final class RideTracker extends Notifier<RideShare> {
  /// The shortest time between two reports of the position.
  static const every = Duration(seconds: 4);

  /// How far the rider has to move before the phone says so, in metres.
  static const metres = 25;

  /// How long a whole trip takes in the demo.
  static const demoTrip = Duration(seconds: 60);
  static const _demoStep = Duration(seconds: 2);

  /// What this phone keeps once the rider has read what happens to their location.
  static const _told = 'told-about-location';

  late Backend _backend;

  /// The order that is being followed, and what follows it.
  String? _following;
  StreamSubscription<Position>? _positions;
  Timer? _demo;

  /// The latest position that the pharmacy has not been told.
  Position? _latest;

  /// Which way the scooter points, in degrees clockwise from north.
  double _heading = 0;

  /// Whether a report is on its way.
  bool _telling = false;

  /// The pause of [every] after a report, and the wait before another look after trouble.
  Timer? _breath, _again;

  /// Whether the phone is being asked if it may tell where it is.
  bool _checking = false;

  /// Whether the rider still owes the phone an answer to its question.
  bool _asking = false;

  @override
  RideShare build() {
    _backend = ref.watch(backendProvider);
    // Not through a provider: those rest while their screen is covered, and this must stop the
    // moment the job ends, whatever is on the screen.
    final changes = _backend.changes.listen((cols) {
      if (cols.contains(Col.orders)) _look();
    });
    final life = AppLifecycleListener(onResume: _look, onHide: _onHide);
    ref.onDispose(() {
      changes.cancel().ignore();
      life.dispose();
      _stop();
    });
    scheduleMicrotask(_look);
    return RideShare.off;
  }

  /// The order on the scooter. With several, the one that was collected first.
  Order? get _carried {
    final me = _backend.session.value?.userId;
    final all = [
      for (final o in _backend.db.all(Col.orders))
        if (o.status == OrderStatus.pickedUp && o.rider?.id == me) o,
    ]..sort((a, b) => a.timeOf(a.status)!.compareTo(b.timeOf(b.status)!));
    return all.firstOrNull;
  }

  static bool get _appIsOpen => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

  /// Starts, stops or leaves things as they are.
  void _look() {
    if (!ref.mounted) return;
    final order = _carried;
    if (order == null) {
      _stop();
      state = RideShare.off;
      return;
    }
    // The phone only lets an app that is open start following. What already runs goes on.
    if (!_appIsOpen) return;
    if (_following != order.id) _stop();
    _following = order.id;
    if (_backend.isDemo) {
      _demo ??= _rideAlong(order);
      state = RideShare.demo;
    } else if (_positions == null && !_checking) {
      unawaited(_share(order));
    }
  }

  void _onHide() {
    _demo?.cancel();
    _demo = null;
  }

  void _stop() {
    _positions?.cancel().ignore();
    for (final timer in [_demo, _breath, _again]) {
      timer?.cancel();
    }
    _positions = null;
    _demo = _breath = _again = null;
    _latest = null;
    _following = null;
  }

  // ── A real ride ───────────────────────────────────────────────────────────

  /// Asks the phone for permission and gives its answer. Say on the screen what happens to the
  /// location before calling this. Null when there is no answer, as after a look at the settings.
  ///
  /// This may never complete, because an iPhone that is locked while it asks takes its question
  /// back and says nothing. Whoever asks again in the meantime gets null at once: a second question
  /// would lose the answer to the first.
  Future<LocationPermission?> allow() async {
    LocationPermission? answer;
    try {
      if (state == RideShare.noLocation) {
        await Geolocator.openLocationSettings();
      } else if (!_asking) {
        ref.read(myStoreProvider).write(_told, 'yes');
        _asking = true;
        answer = await Geolocator.requestPermission().whenComplete(() => _asking = false);
      }
    } on Object catch (e) {
      debugPrint('Could not ask for the location: $e');
    }
    _look();
    return answer;
  }

  /// Whether the rider knows that their location is collected on the way. A phone may have been
  /// allowed to tell it for less, such as a pin at their own door. What an iPhone shows when it
  /// asks speaks of riders too, so there nobody has to be told twice.
  bool get _knows =>
      defaultTargetPlatform == TargetPlatform.iOS || ref.read(myStoreProvider).read(_told) != null;

  /// Starts to follow the phone, or finds out what stands in the way.
  Future<void> _share(Order order) async {
    _checking = true;
    var problem = await _problem();
    _checking = false;
    if (!ref.mounted) return;
    if (_following != order.id) return _look();
    if (!_knows) problem ??= RideShare.ask;
    if (problem == null) {
      _positions = Geolocator.getPositionStream(locationSettings: followSettings(order.number))
          .listen(_onPosition, onError: _onTrouble, cancelOnError: true);
    }
    state = problem ?? RideShare.on;
  }

  /// What keeps the phone from telling where it is. Null when nothing does.
  static Future<RideShare?> _problem() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return RideShare.noLocation;
      return switch (await Geolocator.checkPermission()) {
        LocationPermission.whileInUse || LocationPermission.always => null,
        LocationPermission.deniedForever => RideShare.blocked,
        LocationPermission.denied || LocationPermission.unableToDetermine => RideShare.ask,
      };
    } on Object {
      return RideShare.ask;
    }
  }

  /// Location was turned off or permission was taken away on the way. Looks again after a
  /// moment, as there is nothing for the rider to do if it comes back by itself.
  void _onTrouble(Object error) {
    _positions = null;
    _again?.cancel();
    _again = Timer(const Duration(seconds: 5), _look);
    _problem().then((problem) {
      if (ref.mounted && _positions == null && _following != null) state = problem ?? state;
    }).ignore();
  }

  void _onPosition(Position p) {
    // A guess this rough would put the scooter in the next street.
    if (p.accuracy > 100) return;
    _latest = p;
    _tell();
  }

  /// Reports the latest position, one at a time. One that does not get through is dropped:
  /// by the time it would, the rider is somewhere else.
  void _tell() {
    final p = _latest;
    if (p == null || _telling || (_breath?.isActive ?? false)) return;
    _latest = null;
    // The compass turns every way while the scooter stands still.
    if (p.speed > 1 && p.heading.isFinite) _heading = p.heading;
    _telling = true;
    _breath = Timer(every, _tell);
    ref
        .read(apiProvider)
        .moveRider(GeoPoint(p.latitude, p.longitude), heading: _heading)
        .catchError((Object _) {})
        .whenComplete(() {
          _telling = false;
          if (ref.mounted) _tell();
        })
        .ignore();
  }

  // ── The demo ride ─────────────────────────────────────────────────────────

  /// Rides from wherever the scooter is to the door. Null when it is there already.
  Timer? _rideAlong(Order order) {
    final from = order.riderAt, door = order.address?.at;
    if (from == null || door == null) return null;
    // Without a road it flies. That still shows the customer something coming.
    final whole = order.path.length < 2 ? [from, door] : order.path;
    final road = roadLeft(whole, from), km = pathKm(road);
    if (km < 0.005) return null;
    final step = pathKm(whole) * _demoStep.inMilliseconds / demoTrip.inMilliseconds;
    var ridden = 0.0;
    return Timer.periodic(_demoStep, (timer) {
      ridden += step;
      if (ridden >= km) timer.cancel();
      final (:at, :heading) = pointAlong(road, ridden / km);
      ref.read(apiProvider).moveRider(at, heading: heading).ignore();
    });
  }
}

/// How the phone follows a ride. On Android a notice stays in the bar for as long as it does,
/// which also keeps it going behind a maps app.
@visibleForTesting
LocationSettings followSettings(String orderNumber) => switch (defaultTargetPlatform) {
  TargetPlatform.android => AndroidSettings(
    accuracy: LocationAccuracy.bestForNavigation,
    distanceFilter: RideTracker.metres,
    intervalDuration: RideTracker.every,
    foregroundNotificationConfig: ForegroundNotificationConfig(
      notificationTitle: 'Sharing your location for $orderNumber',
      notificationText: 'The customer sees you coming. It stops when you arrive.',
      notificationChannelName: 'Deliveries under way',
      notificationIcon: const AndroidResource(name: 'ic_notification', defType: 'drawable'),
      enableWakeLock: true,
      setOngoing: true,
    ),
  ),
  TargetPlatform.iOS => AppleSettings(
    accuracy: LocationAccuracy.bestForNavigation,
    distanceFilter: RideTracker.metres,
    activityType: ActivityType.automotiveNavigation,
    pauseLocationUpdatesAutomatically: false,
    showBackgroundLocationIndicator: true,
    allowBackgroundLocationUpdates: true,
  ),
  _ => const LocationSettings(
    accuracy: LocationAccuracy.bestForNavigation,
    distanceFilter: RideTracker.metres,
  ),
};
