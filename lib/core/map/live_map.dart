import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show Image, PointMode;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart' show GeoPoint;

import '../state/settings.dart';
import '../theme/app_theme.dart';
import '../widgets/motion.dart';
import '../widgets/pressable.dart';
import 'drawn_map.dart';
import 'map_style.dart';

/// Someone else on a [LiveMap], such as one of the riders in the admin's overview.
@immutable
final class MapPerson {
  const MapPerson({
    required this.id,
    required this.at,
    required this.name,
    this.heading,
    this.color,
    this.busy = true,
    this.path = const [],
    this.onTap,
  });

  /// Tells people apart between updates, so each one glides on instead of blinking.
  final String id;
  final GeoPoint at;
  final String name;

  /// Compass direction in degrees. Leave out to face the way they move.
  final double? heading;

  /// Their own colour. Null uses the role's main colour.
  final Color? color;

  /// People with nothing to do are shown in grey.
  final bool busy;

  /// The road they are following, drawn as a quiet line.
  final List<GeoPoint> path;
  final VoidCallback? onTap;
}

/// The map for anything on the move: order tracking, the rider's job, the admin's overview.
///
/// The route draws itself from the shop to the door, the scooter glides between position
/// updates, and the camera keeps the part that matters in view until the person takes over.
///
/// ```dart
/// LiveMap(shop: shop.at, home: order.address.at, path: order.path, rider: order.riderAt)
/// ```
class LiveMap extends ConsumerStatefulWidget {
  const LiveMap({
    super.key,
    required this.shop,
    this.home,
    this.path = const [],
    this.rider,
    this.heading,
    this.others = const [],
    this.height,
    this.padding = EdgeInsets.zero,
    this.follow = true,
    this.interactive = true,
  });

  final GeoPoint shop;

  /// The customer's door.
  final GeoPoint? home;

  /// The road from the shop to the door. Empty draws a straight line.
  final List<GeoPoint> path;

  /// Where the rider was last seen. Pass every new report: the map does the smoothing.
  final GeoPoint? rider;

  /// The rider's compass direction in degrees. Only needed away from the route.
  final double? heading;
  final List<MapPerson> others;

  /// Makes it a rounded card of this height. Null fills the parent, edge to edge.
  final double? height;

  /// The part of the map covered by bars and sheets. The route is framed in what is left.
  final EdgeInsets padding;

  /// Keep the rider and the door in view. When off, the whole route stays framed.
  final bool follow;

  /// Off for a small preview that sits inside something tappable.
  final bool interactive;

  @override
  ConsumerState<LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends ConsumerState<LiveMap> with TickerProviderStateMixin {
  final _map = MapController();
  late final _mover = MapMover(vsync: this, map: _map);
  late final _intro = AnimationController(vsync: this, duration: Motion.scene)
    ..addStatusListener(_onIntro);
  late final Ticker _ticker = createTicker(_onTick);
  final _street = ValueNotifier(false);

  /// The person has moved the map themselves, so the camera leaves it alone.
  final _loose = ValueNotifier(false);

  /// Turns true once the scooter has come to a stop at the door.
  final _arrived = ValueNotifier(false);

  late MapPlane _plane;
  MapTrack? _track;
  _Glide? _rider;
  final _people = <String, _Glide>{};
  final _roads = <String, MapTrack>{};
  Size _size = Size.zero;
  bool _started = false;

  /// The view the map opens on. Kept, because new options make the whole map start over.
  ({LatLng center, double zoom})? _opening;

  @override
  void initState() {
    super.initState();
    _lay();
    if (widget.rider case final rider?) _rider = _meet(rider, widget.heading, _track);
    _layPeople();
    _meetPeople();
    _arrived.value = _atDoor;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    Motion.reduced(context) ? _intro.value = 1 : _intro.forward().ignore();
  }

  @override
  void didUpdateWidget(LiveMap old) {
    super.didUpdateWidget(old);
    final rerouted =
        old.shop != widget.shop || old.home != widget.home || !listEquals(old.path, widget.path);
    if (rerouted) {
      _lay();
      _rider?.join(_track);
      if (!Motion.reduced(context)) _intro.forward(from: 0).ignore();
    }
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final still = Motion.reduced(context);
    switch ((widget.rider, _rider)) {
      case (null, _):
        _rider = null;
      case (final at?, null):
        _rider = _meet(at, widget.heading, _track);
      case (final at?, final rider?):
        if (rerouted || at != old.rider || widget.heading != old.heading) {
          rider.report(now, _plane.at(at), heading: widget.heading, track: _track, still: still);
        }
    }
    _layPeople(old.others);
    for (final person in widget.others) {
      final glide = _people[person.id];
      if (glide == null) continue;
      final before = old.others.where((p) => p.id == person.id).firstOrNull;
      if (before?.at == person.at && before?.heading == person.heading) continue;
      glide.report(
        now,
        _plane.at(person.at),
        heading: person.heading,
        track: _roads[person.id],
        still: still,
      );
    }
    _meetPeople();
    if (!_ticker.isActive) _ticker.start();
    if (old.padding != widget.padding) {
      _follow(force: true, duration: Motion.slow, curve: Motion.out);
    } else {
      _follow(force: rerouted || old.follow != widget.follow);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _intro.dispose();
    _mover.dispose();
    _map.dispose();
    _street.dispose();
    _loose.dispose();
    _arrived.dispose();
    _rider?.dispose();
    for (final glide in _people.values) {
      glide.dispose();
    }
    super.dispose();
  }

  void _lay() {
    _plane = MapPlane(widget.shop);
    final home = widget.home;
    final path = widget.path.length > 1 ? widget.path : [widget.shop, ?home];
    final track = path.length < 2 ? null : MapTrack([for (final p in path) _plane.at(p)]);
    _track = track != null && track.length > 1 ? track : null;
  }

  void _layPeople([List<MapPerson> before = const []]) {
    for (final person in widget.others) {
      final old = before.where((p) => p.id == person.id).firstOrNull;
      if (old != null && listEquals(old.path, person.path)) continue;
      final track = person.path.length < 2
          ? null
          : MapTrack([for (final p in person.path) _plane.at(p)]);
      track == null ? _roads.remove(person.id) : _roads[person.id] = track;
    }
  }

  _Glide _meet(GeoPoint at, double? heading, MapTrack? track) =>
      _Glide(_plane.at(at), heading: heading, track: track);

  void _meetPeople() {
    final ids = {for (final p in widget.others) p.id};
    _roads.removeWhere((id, _) => !ids.contains(id));
    _people.removeWhere((id, glide) {
      final gone = !ids.contains(id);
      if (gone) glide.dispose();
      return gone;
    });
    for (final p in widget.others) {
      _people[p.id] ??= _meet(p.at, p.heading, _roads[p.id]);
    }
  }

  /// The opening shows the whole way. Once it has played the camera closes in on the part
  /// that is left.
  void _onIntro(AnimationStatus status) {
    if (status.isCompleted && mounted) _follow();
  }

  void _onTick(Duration _) {
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    var moving = false;
    for (final glide in [?_rider, ..._people.values]) {
      if (glide.step(now)) moving = true;
    }
    if (moving) return;
    _ticker.stop();
    _arrived.value = _atDoor;
  }

  bool get _atDoor => switch ((widget.rider, widget.home)) {
    (final rider?, final home?) => rider.kmTo(home) < 0.04,
    _ => false,
  };

  // Camera -------------------------------------------------------------------------------

  /// Everything that should be on screen right now, in metres.
  Iterable<Offset> _subjects() sync* {
    final rider = _rider, track = _track;
    final opening = _intro.value < 1;
    if (widget.follow && !opening && rider != null && widget.home != null && track != null) {
      yield rider.target;
      if (rider.onRoad) {
        final first = track.nearest(rider.target).along;
        for (var along = first; along < track.length; along += 40) {
          yield track.at(along);
        }
      }
      yield track.points.last;
      return;
    }
    yield Offset.zero;
    if (rider != null) yield rider.target;
    if (track != null) yield* track.points;
    for (final MapEntry(:key, value: glide) in _people.entries) {
      yield glide.target;
      if (_roads[key] case final road?) yield road.points.last;
    }
  }

  ({LatLng center, double zoom}) _frame(Size size) {
    var box = Rect.fromCenter(center: _subjects().first, width: 0, height: 0);
    for (final p in _subjects()) {
      box = Rect.fromLTRB(
        math.min(box.left, p.dx),
        math.min(box.top, p.dy),
        math.max(box.right, p.dx),
        math.max(box.bottom, p.dy),
      );
    }
    // Room for the pins, which stand above their spot.
    final open = _room.deflateRect(widget.padding.deflateRect(Offset.zero & size));
    final wide = math.max(open.width, 48.0), tall = math.max(open.height, 48.0);
    final scale = math.min(wide / math.max(box.width, 1), tall / math.max(box.height, 1));
    final zoom = Town.settle(_plane.zoomFor(scale).clamp(MapStyle.minZoom, 16.4));
    final middle = box.center - (open.center - size.center(Offset.zero)) / _plane.scaleAt(zoom);
    final center = _plane.from(middle);
    return (center: LatLng(center.lat, center.lng), zoom: zoom);
  }

  static const _room = EdgeInsets.fromLTRB(46, 76, 46, 44);

  /// Moves the camera only when it has to: when something is about to leave the screen, or
  /// when there is a clearly better view. Constant drifting makes people seasick.
  void _follow({
    bool force = false,
    Duration duration = Motion.scene,
    Curve curve = Motion.travel,
  }) {
    if (_loose.value || _size.isEmpty) return;
    final frame = _frame(_size);
    if (!force) {
      final (:center, :zoom) = _mover.aim;
      final scale = _plane.scaleAt(zoom);
      final middle = _plane.at(GeoPoint(center.latitude, center.longitude));
      final safe = widget.padding.deflateRect(Offset.zero & _size).deflate(26);
      final leaving = _subjects().any(
        (p) => !safe.contains((p - middle) * scale + _size.center(Offset.zero)),
      );
      if (!leaving && (frame.zoom - zoom).abs() < 0.5) return;
    }
    _mover.go(
      frame.center,
      frame.zoom,
      duration: duration,
      curve: curve,
      jump: Motion.reduced(context),
    );
  }

  void _onMoved(MapCamera camera, bool byHand) {
    if (!byHand) return;
    _mover.stop();
    _loose.value = true;
  }

  void _recentre() {
    _loose.value = false;
    _follow(force: true, duration: Motion.slow);
  }

  // Build --------------------------------------------------------------------------------

  String get _label {
    String km(double metres) => metres < 950
        ? '${(metres / 50).round() * 50} m'
        : '${(metres / 1000).toStringAsFixed(1)} km';
    final track = _track;
    return switch ((_rider, widget.home)) {
      (final rider?, _?) when track != null =>
        _atDoor
            ? 'Map. The rider is at the door.'
            : 'Map. The rider is about ${km(track.length - rider.aim)} from the door.',
      (_, _?) when track != null =>
        'Map of the way from the shop to the door, ${km(track.length)}.',
      _ when widget.others.isNotEmpty => 'Map with ${widget.others.length} people on it.',
      _ => 'Map of the shop.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, tones = MapTones.of(pal);
    final map = LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        if (_size != size && !_size.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _follow(force: true, duration: Motion.base, curve: Motion.out);
          });
        }
        _size = size;
        final start = _opening ??= _frame(size);
        return Stack(
          children: [
            IgnorePointer(
              ignoring: !widget.interactive,
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: start.center,
                  initialZoom: start.zoom,
                  minZoom: MapStyle.minZoom,
                  maxZoom: MapStyle.maxZoom,
                  backgroundColor: tones.land,
                  backgroundGridOptions: null,
                  onPositionChanged: _onMoved,
                  interactionOptions: MapStyle.touch,
                ),
                children: [
                  MapGround(
                    area: widget.shop,
                    street: _street,
                    routes: [
                      if (_track != null)
                        widget.path.length > 1 ? widget.path : [widget.shop, ?widget.home],
                      for (final person in widget.others)
                        if (person.path.length > 1) person.path,
                    ],
                    places: [?widget.home],
                  ),
                  _Trail(
                    plane: _plane,
                    track: _track,
                    drawn: _intro,
                    rider: _rider,
                    others: [
                      for (final person in widget.others)
                        if (_roads[person.id] case final road?)
                          (
                            road: road,
                            glide: _people[person.id]!,
                            color: person.color ?? pal.primary,
                          ),
                    ],
                  ),
                  MapSpots(
                    plane: _plane,
                    moves: Listenable.merge(_people.values),
                    spots: [
                      for (final person in widget.others)
                        (at: () => _people[person.id]!.at, foot: _PersonPin.box / 2),
                      (at: () => Offset.zero, foot: MapPin.foot),
                      if (widget.home case final home?)
                        (at: () => _plane.at(home), foot: MapPin.foot),
                    ],
                    children: [
                      for (final person in widget.others)
                        _PersonPin(
                          key: ValueKey(person.id),
                          person: person,
                          glide: _people[person.id]!,
                        ),
                      _Pin(
                        key: const ValueKey('shop'),
                        icon: Icons.local_pharmacy_rounded,
                        head: pal.primary,
                        ink: pal.onPrimary,
                        tip: pal.accent,
                        clock: _intro,
                        from: 0.02,
                      ),
                      if (widget.home != null)
                        _Pin(
                          key: const ValueKey('home'),
                          icon: Icons.home_rounded,
                          head: pal.accent,
                          ink: pal.onAccent,
                          tip: pal.primary,
                          clock: _intro,
                          from: _track == null ? 0.1 : 0.6,
                          cheer: _arrived,
                        ),
                    ],
                  ),
                  if (_rider case final rider?) _Rider(plane: _plane, glide: rider),
                ],
              ),
            ),
            MapFooter(
              street: _street,
              padding: widget.padding,
              button: !widget.interactive
                  ? null
                  : ValueListenableBuilder(
                      valueListenable: _loose,
                      builder: (context, loose, _) => MapPill(
                        shown: loose,
                        icon: Icons.filter_center_focus_rounded,
                        label: 'Recentre',
                        onTap: _recentre,
                      ),
                    ),
            ),
          ],
        );
      },
    );
    final whole = Semantics(container: true, label: _label, child: map);
    return widget.height == null
        ? whole
        : ClipRRect(
            borderRadius: Corner.large,
            child: SizedBox(height: widget.height, child: whole),
          );
  }
}

// Movement ---------------------------------------------------------------------------------

/// Eases a map's camera from one view to another. A new move takes over from wherever the
/// last one had got to.
final class MapMover {
  MapMover({required TickerProvider vsync, required this.map})
    : _run = AnimationController(vsync: vsync) {
    _run.addListener(_step);
  }

  final MapController map;
  final AnimationController _run;
  late ({LatLng center, double zoom}) _from, _to;
  Curve _curve = Motion.travel;

  /// How many zoom levels to climb on the way.
  double _rise = 0;

  bool get moving => _run.isAnimating;

  /// Where the camera is, or where it is on its way to.
  ({LatLng center, double zoom}) get aim =>
      moving ? _to : (center: map.camera.center, zoom: map.camera.zoom);

  /// Heads for a new view. [then] is called on arrival, unless something else takes over.
  void go(
    LatLng center,
    double zoom, {
    Duration duration = Motion.scene,
    Curve curve = Motion.travel,
    bool jump = false,
    VoidCallback? then,
  }) {
    _run.stop();
    if (jump) {
      map.move(center, zoom);
      then?.call();
      return;
    }
    _from = (center: map.camera.center, zoom: map.camera.zoom);
    _to = (center: center, zoom: zoom);
    _curve = curve;
    // A long trip climbs until the way fits on the screen, so people see where they went.
    final apart = (_flat(center) - _flat(_from.center)).distance;
    final screens =
        apart * math.pow(2, math.min(_from.zoom, zoom)) / map.camera.nonRotatedSize.shortestSide;
    _rise = screens > 2 ? math.log(screens / 2) / math.ln2 + 0.4 : 0;
    _run
      ..duration = duration
      ..forward(from: 0).then<void>((_) => then?.call()).ignore();
  }

  void stop() => _run.stop();

  void _step() {
    if (!_run.isAnimating && !_run.isCompleted) return;
    final t = _curve.transform(_run.value);
    final zoom = _from.zoom + (_to.zoom - _from.zoom) * t - _rise * 4 * t * (1 - t);
    // Slides at the pace the ground appears to move, so zooming and panning end together.
    final a = math.pow(2, -_from.zoom), b = math.pow(2, -_to.zoom);
    final even = _rise > 0 || t == 1 || (a - b).abs() < 1e-9 * a;
    final k = even ? t : (math.pow(2, -zoom) - a) / (b - a);
    final at = Offset.lerp(_flat(_from.center), _flat(_to.center), k.toDouble())!;
    map.move(_crs.offsetToLatLng(at, 0), zoom);
  }

  static const _crs = Epsg3857();

  /// On the flat map of the whole world, 256 wide.
  static Offset _flat(LatLng at) => _crs.latLngToOffset(at, 0);

  void dispose() => _run.dispose();
}

/// Carries someone smoothly from one position report to the next.
///
/// Reports come about once a second. Each one is spread over the time since the last, so
/// the scooter arrives just as the next is due, and it leaves at the speed it came in with.
/// Near the route it follows the bends of the road instead of cutting the corner.
final class _Glide extends ChangeNotifier {
  _Glide(this.at, {required double? heading, required MapTrack? track}) {
    _reported = heading;
    if (heading != null) this.heading = heading * math.pi / 180;
    join(track);
    if (!onRoad) return;
    _from = target = at = track!.at(along);
    this.heading = track.heading(along);
  }

  /// Closer than this, in metres, counts as being on the route. Phones are often this far off.
  static const _near = 45.0;

  /// Further than this and the route says nothing about how far along they are.
  static const _far = 160.0;

  Offset at;

  /// Radians, clockwise from north.
  double heading = 0;

  /// Metres of the route behind them.
  double along = 0;
  bool onRoad = false;

  /// Where they are going to be when this report has played out.
  late Offset target = at;

  /// The same, in metres along the route.
  double get aim => _toAlong;

  double? _reported;
  MapTrack? _road;
  late Offset _from = at;
  double _fromAlong = 0, _toAlong = 0;
  Duration? _begun, _stepped;
  Duration _time = const Duration(seconds: 1);

  /// Starting speed, as a share of the average speed needed.
  double _push = 0;
  double _speed = 0;

  /// Takes up a new route from wherever they are. Follow it with a [report].
  void join(MapTrack? track) {
    final near = track?.nearest(at);
    onRoad = near != null && near.off < _near;
    along = _fromAlong = _toAlong = near != null && near.off < _far ? near.along : 0;
    _road = null;
    _from = target = at;
  }

  void report(
    Duration now,
    Offset to, {
    required double? heading,
    MapTrack? track,
    required bool still,
  }) {
    final since = _begun == null ? const Duration(milliseconds: 1000) : now - _begun!;
    _begun = now;
    _time = Duration(milliseconds: (since.inMilliseconds * 1.1).round().clamp(350, 4000));
    _reported = heading;
    final near = track?.nearest(to);
    final wasOnRoad = onRoad;
    onRoad = near != null && near.off < _near;
    _from = at;
    _fromAlong = along;
    if (near != null && near.off < _far) {
      _toAlong = near.along;
      // A wobble in the signal should not send the scooter backwards.
      if (_toAlong < along && along - _toAlong < 18) _toAlong = along;
    } else {
      _toAlong = along;
    }
    _road = onRoad && wasOnRoad ? track : null;
    target = _road != null
        ? track!.at(_toAlong)
        : onRoad
        ? near!.at
        : to;
    if (still) {
      at = target;
      along = _toAlong;
      this.heading = _aim();
      _speed = 0;
      _from = at;
      _fromAlong = along;
      notifyListeners();
      return;
    }
    final distance = _distance;
    _push = distance < 0.5 ? 0 : (_speed * _time.inMicroseconds / 1e6 / distance).clamp(0.0, 2.6);
  }

  double get _distance => _road != null ? (_toAlong - _fromAlong).abs() : (target - _from).distance;

  /// The direction to face.
  double _aim() {
    if (_road case final road?) {
      final way = road.heading(along);
      return _toAlong < _fromAlong ? way + math.pi : way;
    }
    if (_reported case final degrees?) return degrees * math.pi / 180;
    final way = target - _from;
    return way.distance < 4 ? heading : way.direction + math.pi / 2;
  }

  /// Moves on to [now]. Returns whether there is still some way to go.
  bool step(Duration now) {
    final begun = _begun;
    if (begun == null) return false;
    final t = ((now - begun).inMicroseconds / _time.inMicroseconds).clamp(0.0, 1.0);
    final (done, pace) = _ease(t);
    if (_distance > 0.05) {
      along = _fromAlong + (_toAlong - _fromAlong) * done;
      at = _road?.at(along) ?? Offset.lerp(_from, target, done)!;
      _speed = t < 1 ? pace * _distance / (_time.inMicroseconds / 1e6) : 0;
    } else {
      _speed = 0;
    }
    final gap = ((now - (_stepped ?? now)).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _stepped = now;
    final off = _turn(heading, _aim());
    heading += off * (1 - math.exp(-gap * 9));
    notifyListeners();
    final moving = t < 1 || off.abs() > 0.01;
    if (!moving) _stepped = null;
    return moving;
  }

  /// How far along the stretch at [t], and how fast. Leaves at the old speed and eases off
  /// only slightly at the end, because the next report is usually on its way.
  (double, double) _ease(double t) {
    const end = 0.75;
    final t2 = t * t, t3 = t2 * t;
    return (
      (t3 - 2 * t2 + t) * _push + (3 * t2 - 2 * t3) + (t3 - t2) * end,
      (3 * t2 - 4 * t + 1) * _push + (6 * t - 6 * t2) + (3 * t2 - 2 * t) * end,
    );
  }

  /// The shorter way round from one direction to another.
  static double _turn(double from, double to) {
    final d = (to - from) % (2 * math.pi);
    return d > math.pi ? d - 2 * math.pi : d;
  }
}

// Ground -----------------------------------------------------------------------------------

/// The bottom layer of every map in the app. Shows the drawn town straight away and fades
/// over to real street tiles once enough of them have arrived. If tiles are switched off,
/// or stop loading, the town stays or comes back.
///
/// Place it first inside a `FlutterMap` that uses [MapTones.land] as its background.
class MapGround extends ConsumerStatefulWidget {
  const MapGround({
    super.key,
    required this.area,
    required this.street,
    this.routes = const [],
    this.places = const [],
  });

  /// See [DrawnMap].
  final GeoPoint area;
  final List<List<GeoPoint>> routes;
  final List<GeoPoint> places;

  /// Turns true while street tiles are showing, so the right [MapCredit] can be given.
  final ValueNotifier<bool> street;

  @override
  ConsumerState<MapGround> createState() => _MapGroundState();
}

class _MapGroundState extends ConsumerState<MapGround> with SingleTickerProviderStateMixin {
  late final _shown = AnimationController(
    vsync: this,
    duration: Motion.slow,
    reverseDuration: Motion.base,
  );
  final _tiles = Set<TileImage>.identity();
  final _again = StreamController<void>.broadcast();
  TileProvider? _source;
  Timer? _retry;
  Duration _patience = const Duration(seconds: 12);
  bool _counting = false;

  @override
  void dispose() {
    _retry?.cancel();
    _again.close().ignore();
    _shown.dispose();
    super.dispose();
  }

  void _count() {
    if (_counting) return;
    _counting = true;
    // Tiles come and go while the layer builds. Judge them once the frame is done.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _counting = false;
        if (mounted) _judge();
      })
      ..ensureVisualUpdate();
  }

  void _judge() {
    if (_source == null) {
      _retry?.cancel();
      _show(false);
      return;
    }
    if (_tiles.isEmpty) return;
    final loaded = _tiles.where((t) => t.imageInfo != null).length;
    final failed = _tiles.where((t) => t.loadError).length;
    if (loaded >= _tiles.length * 0.7) {
      _patience = const Duration(seconds: 12);
      _show(true);
    } else if (failed > _tiles.length * 0.3) {
      _show(false);
      if (_retry?.isActive ?? false) return;
      _retry = Timer(_patience, () => _again.add(null));
      if (_patience.inSeconds < 90) _patience *= 2;
    }
  }

  void _show(bool street) {
    widget.street.value = street;
    street ? _shown.forward().ignore() : _shown.reverse().ignore();
  }

  @override
  Widget build(BuildContext context) {
    final make = ref.watch(mapTilesProvider);
    final wanted = ref.watch(settingsProvider.select((s) => s.streetMap)) && make != null;
    if (wanted != (_source != null)) {
      // The tile layer closes its source when it goes away, so each one gets a fresh one.
      _source = wanted ? make() : null;
      _count();
    }
    final filter = MapStyle.calm(context.pal);
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _shown,
          builder: (context, town) => _shown.isCompleted ? const SizedBox() : town!,
          child: DrawnMap(area: widget.area, routes: widget.routes, places: widget.places),
        ),
        if (_source case final source?)
          TileLayer(
            urlTemplate: MapStyle.tiles,
            userAgentPackageName: MapStyle.userAgent,
            tileProvider: source,
            tileDisplay: const TileDisplay.fadeIn(duration: Motion.quick),
            evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
            reset: _again.stream,
            tileBuilder: (context, _, tile) =>
                _QuietTile(tile: tile, filter: filter, shown: _shown, ground: this),
          ),
      ],
    );
  }
}

/// One street tile in the app's own colours. The filter is applied while the picture is
/// drawn, which spares the phone a second full-screen pass on every frame.
class _QuietTile extends StatefulWidget {
  const _QuietTile({
    required this.tile,
    required this.filter,
    required this.shown,
    required this.ground,
  });

  final TileImage tile;
  final ColorFilter filter;
  final Animation<double> shown;
  final _MapGroundState ground;

  @override
  State<_QuietTile> createState() => _QuietTileState();
}

class _QuietTileState extends State<_QuietTile> {
  @override
  void initState() {
    super.initState();
    _join(widget.tile);
  }

  @override
  void didUpdateWidget(_QuietTile old) {
    super.didUpdateWidget(old);
    if (identical(old.tile, widget.tile)) return;
    _leave(old.tile);
    _join(widget.tile);
  }

  @override
  void dispose() {
    _leave(widget.tile);
    super.dispose();
  }

  void _join(TileImage tile) {
    tile.addListener(widget.ground._count);
    widget.ground._tiles.add(tile);
    widget.ground._count();
  }

  void _leave(TileImage tile) {
    tile.removeListener(widget.ground._count);
    widget.ground._tiles.remove(tile);
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _TilePainter(widget.tile.imageInfo?.image, widget.filter, [
      widget.shown,
      ?widget.tile.animation,
    ]),
  );
}

class _TilePainter extends CustomPainter {
  _TilePainter(this.image, this.filter, this.fades) : super(repaint: Listenable.merge(fades));

  final ui.Image? image;
  final ColorFilter filter;
  final List<Animation<double>> fades;

  @override
  void paint(Canvas canvas, Size size) {
    final image = this.image;
    final alpha = fades.fold(1.0, (all, fade) => all * fade.value);
    if (image == null || alpha == 0) return;
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()
        ..color = Colors.black.withValues(alpha: alpha)
        ..colorFilter = filter
        ..filterQuality = FilterQuality.medium
        // Soft edges would leave hairline gaps between neighbours.
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(_TilePainter old) =>
      image != old.image || filter != old.filter || !listEquals(fades, old.fades);
}

// Layers -----------------------------------------------------------------------------------

/// What one of the others is doing: the road they are on and how far along they are.
typedef _Errand = ({MapTrack road, _Glide glide, Color color});

/// The route, the capsules running along it, and the soft ping around the rider.
class _Trail extends StatelessWidget {
  const _Trail({
    required this.plane,
    required this.track,
    required this.drawn,
    required this.rider,
    required this.others,
  });

  final MapPlane plane;
  final MapTrack? track;
  final Animation<double> drawn;
  final _Glide? rider;
  final List<_Errand> others;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), pal = context.pal;
    return RepaintBoundary(
      child: Ambient(
        playing: track != null || rider != null,
        rest: 0.55,
        builder: (context, seconds, _) => CustomPaint(
          size: Size.infinite,
          painter: _TrailPainter(
            track: track,
            origin: plane.originIn(camera),
            scale: plane.scaleAt(camera.zoom),
            drawn: drawn,
            rider: rider,
            others: others,
            seconds: seconds,
            pal: pal,
          ),
        ),
      ),
    );
  }
}

class _TrailPainter extends CustomPainter {
  _TrailPainter({
    required this.track,
    required this.origin,
    required this.scale,
    required this.drawn,
    required this.rider,
    required this.others,
    required this.seconds,
    required this.pal,
  }) : super(repaint: Listenable.merge([drawn, ?rider, for (final o in others) o.glide]));

  final MapTrack? track;
  final Offset origin;
  final double scale;
  final Animation<double> drawn;
  final _Glide? rider;
  final List<_Errand> others;
  final double seconds;
  final Pal pal;

  static const _reveal = Interval(0.06, 0.72, curve: Motion.travel);

  @override
  void paint(Canvas canvas, Size size) {
    final road = MapTones.of(pal).street;
    canvas
      ..save()
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    void line(Path path, Color color, double width) => canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = width / scale,
    );
    // Only the way that is left, ending in a dot at the door.
    for (final (road: track, :glide, :color) in others) {
      final left = track.stretch(glide.along, track.length), tint = Color.lerp(road, color, 0.45)!;
      line(left, road, 9);
      line(left, tint, 5);
      canvas
        ..drawCircle(track.points.last, 9 / scale, Paint()..color = road)
        ..drawCircle(track.points.last, 6 / scale, Paint()..color = color);
    }
    final track = this.track;
    if (track == null) {
      canvas.restore();
    } else {
      final end = track.length * _reveal.transform(drawn.value);
      final done = math.min(rider?.along ?? 0.0, end);
      if (end > 0) {
        final ahead = track.stretch(done, end);
        line(end == track.length ? track.path : track.stretch(0, end), road, 13);
        line(ahead, Color.lerp(road, pal.primary, pal.isDark ? 0.3 : 0.24)!, 7);
        if (rider != null && done > 0) line(track.stretch(0, done), pal.primary, 7);
      }
      canvas.restore();
      _capsules(canvas, size, track, done, end);
    }
    if (rider case final rider?) _ping(canvas, origin + rider.at * scale);
  }

  /// Little capsules running towards the door over the part still to come.
  void _capsules(Canvas canvas, Size size, MapTrack track, double from, double to) {
    const long = 8.0, step = 21.0, pace = 24.0;
    final gap = step / scale, body = long / scale;
    final screen = (Offset.zero & size).inflate(20);
    final points = <double>[];
    for (var head = from + (seconds * pace / scale) % gap; head < to + body; head += gap) {
      final a = math.max(from, head - body), b = math.min(to, head);
      if (b - a < body * 0.25) continue;
      final p = origin + track.at(a) * scale, q = origin + track.at(b) * scale;
      if (!screen.contains(p)) continue;
      points.addAll([p.dx, p.dy, q.dx, q.dy]);
    }
    canvas.drawRawPoints(
      ui.PointMode.lines,
      Float32List.fromList(points),
      Paint()
        ..color = pal.primary
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5,
    );
  }

  void _ping(Canvas canvas, Offset at) {
    final t = (seconds / 2.4) % 1;
    final here = Motion.out.transform(math.min(1, drawn.value * 4));
    canvas
      ..drawCircle(
        at,
        (24 + 22 * Motion.out.transform(t)) * here,
        Paint()..color = pal.primary.withValues(alpha: 0.16 * (1 - t)),
      )
      ..drawCircle(at, 24 * here, Paint()..color = pal.primary.withValues(alpha: 0.18));
  }

  @override
  bool shouldRepaint(_TrailPainter old) =>
      seconds != old.seconds ||
      origin != old.origin ||
      scale != old.scale ||
      track != old.track ||
      rider != old.rider ||
      pal != old.pal ||
      !listEquals(others, old.others);
}

/// The scooter itself, above every pin.
class _Rider extends StatelessWidget {
  const _Rider({required this.plane, required this.glide});

  final MapPlane plane;
  final _Glide glide;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return RepaintBoundary(
      child: Springy(
        from: 0,
        target: 1,
        spring: Motion.bouncy,
        builder: (context, size, _) => CustomPaint(
          size: Size.infinite,
          painter: _RiderPainter(
            glide: glide,
            origin: plane.originIn(camera),
            scale: plane.scaleAt(camera.zoom),
            size: 50 * size,
            art: ScooterPainter(pal: context.pal),
          ),
        ),
      ),
    );
  }
}

class _RiderPainter extends CustomPainter {
  _RiderPainter({
    required this.glide,
    required this.origin,
    required this.scale,
    required this.size,
    required this.art,
  }) : super(repaint: glide);

  final _Glide glide;
  final Offset origin;
  final double scale, size;
  final ScooterPainter art;

  @override
  void paint(Canvas canvas, Size _) =>
      art.paint(canvas, origin + glide.at * scale, size, glide.heading);

  @override
  bool shouldRepaint(_RiderPainter old) => true;
}

/// A place on the ground, and how far above its lower edge a widget touches it.
typedef MapSpot = ({Offset Function() at, double foot});

/// Stands widgets on spots of ground, inside a `FlutterMap`. When a spot moves only the
/// painting is redone, so a dozen riders can be on the move at once.
class MapSpots extends StatelessWidget {
  const MapSpots({
    super.key,
    required this.plane,
    required this.spots,
    required this.children,
    this.moves,
  });

  final MapPlane plane;
  final List<MapSpot> spots;

  /// One for each of [spots]. Later ones are drawn on top.
  final List<Widget> children;

  /// Tells it to look at [spots] again.
  final Listenable? moves;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return Flow(
      delegate: _SpotsDelegate(plane.originIn(camera), plane.scaleAt(camera.zoom), spots, moves),
      children: children,
    );
  }
}

class _SpotsDelegate extends FlowDelegate {
  _SpotsDelegate(this.origin, this.scale, this.spots, Listenable? moves) : super(repaint: moves);

  final Offset origin;
  final double scale;
  final List<MapSpot> spots;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints(maxWidth: 160);

  @override
  void paintChildren(FlowPaintingContext context) {
    for (final (i, spot) in spots.indexed) {
      final p = origin + spot.at() * scale, size = context.getChildSize(i)!;
      context.paintChild(
        i,
        transform: Matrix4.translationValues(
          p.dx - size.width / 2,
          p.dy - size.height + spot.foot,
          0,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_SpotsDelegate old) => true;
}

/// A pin that drops in with a bounce once the opening reaches [from], and hops when there
/// is something to [cheer] about.
class _Pin extends StatefulWidget {
  const _Pin({
    super.key,
    required this.icon,
    required this.head,
    required this.ink,
    required this.tip,
    required this.clock,
    required this.from,
    this.cheer,
  });

  final IconData icon;
  final Color head, ink, tip;
  final Animation<double> clock;
  final double from;
  final ValueNotifier<bool>? cheer;

  @override
  State<_Pin> createState() => _PinState();
}

class _PinState extends State<_Pin> with SingleTickerProviderStateMixin {
  late final _hop = AnimationController(vsync: this, duration: Motion.scene);

  @override
  void initState() {
    super.initState();
    widget.cheer?.addListener(_onCheer);
  }

  void _onCheer() {
    if (widget.cheer!.value && !Motion.reduced(context)) _hop.forward(from: 0).ignore();
  }

  @override
  void dispose() {
    widget.cheer?.removeListener(_onCheer);
    _hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.clock, _hop]),
    builder: (context, _) => Springy(
      from: 0,
      target: widget.clock.value >= widget.from ? 1 : 0,
      spring: Motion.bouncy,
      builder: (context, t, _) {
        final hop = _hop.value;
        final jump = (math.sin(hop * math.pi * 3)).abs() * 20 * (1 - hop) * (1 - hop);
        return MapPin(
          icon: widget.icon,
          head: widget.head,
          ink: widget.ink,
          tip: widget.tip,
          lift: math.max(0, 1 - t) * 70 + jump,
          squash: math.max(0, t - 1) * 1.5,
          opacity: (t * 3).clamp(0, 1),
        );
      },
    ),
  );
}

/// One of the others: a small scooter with a name tag that can be tapped.
class _PersonPin extends StatelessWidget {
  const _PersonPin({super.key, required this.person, required this.glide});

  /// Side of the square the scooter is drawn in.
  static const box = 46.0;

  final MapPerson person;
  final _Glide glide;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final art = ScooterPainter(pal: pal, color: person.busy ? person.color : pal.muted);
    return Springy(
      from: 0,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, t, child) => Transform.scale(scale: t, child: child),
      child: Pressable(
        onTap: person.onTap,
        shape: const StadiumBorder(),
        label: person.busy ? person.name : '${person.name}, free',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: MapTones.of(pal).tag,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                child: Text(
                  person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelSmall!.copyWith(color: pal.ink),
                ),
              ),
            ),
            CustomPaint(size: const Size.square(box), painter: _PersonPainter(glide, art)),
          ],
        ),
      ),
    );
  }
}

class _PersonPainter extends CustomPainter {
  _PersonPainter(this.glide, this.art) : super(repaint: glide);

  final _Glide glide;
  final ScooterPainter art;

  @override
  void paint(Canvas canvas, Size size) =>
      art.paint(canvas, size.center(Offset.zero), 40, glide.heading);

  @override
  bool shouldRepaint(_PersonPainter old) => art != old.art || glide != old.glide;
}
