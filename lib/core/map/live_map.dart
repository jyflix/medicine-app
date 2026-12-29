// The map for anything on the move, [LiveMap], and the parts of it that other maps use as well:
// [MapMover] eases the camera from view to view, [MapGround] shows the streets or the drawn town,
// and [MapSpots] stands widgets on places.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show Image, PointMode;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show Drag, VerticalDragGestureRecognizer;
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show GeoPoint;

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
/// LiveMap(shop: shop.at, home: order.address?.at, path: order.path, rider: order.riderAt)
/// ```
class LiveMap extends ConsumerStatefulWidget {
  const LiveMap({
    super.key,
    required this.shop,
    this.home,
    this.homeKey,
    this.path = const [],
    this.rider,
    this.heading,
    this.others = const [],
    this.doors = const [],
    this.height,
    this.padding = EdgeInsets.zero,
    this.follow = true,
    this.interactive = true,
    this.small = false,
    this.homeWithin = 0,
    this.corner,
  });

  final GeoPoint shop;

  /// The customer's door.
  final GeoPoint? home;

  /// Finds the pin of [home] on the screen, for a scene that begins there. The middle of its
  /// head is at [MapPin.headOf] its size.
  final Key? homeKey;

  /// The road from the shop to the door. Empty draws a straight line.
  final List<GeoPoint> path;

  /// Where the rider was last seen. Pass every new report: the map does the smoothing.
  final GeoPoint? rider;

  /// The rider's compass direction in degrees. Only needed away from the route.
  final double? heading;
  final List<MapPerson> others;

  /// Doors of orders that are still in the shop, shown as rings. The end of a road that
  /// somebody is following is a full dot.
  final List<GeoPoint> doors;

  /// Makes it a rounded card of this height. Null fills the parent, edge to edge.
  final double? height;

  /// The part of the map covered by bars and sheets. The route is framed in what is left.
  final EdgeInsets padding;

  /// Keep the rider and the door in view. When off, the whole route stays framed.
  final bool follow;

  /// Off for a small preview that sits inside something tappable.
  ///
  /// In a page that scrolls, a finger that goes up or down on the map moves the page either way.
  final bool interactive;

  /// For the picture of a trip inside a card. Pins and roads are smaller, and smaller still where
  /// the map is low, so that they leave room for the way between them.
  final bool small;

  /// How far off [home] may be, in metres. A soft disc shows where the door can be, for people
  /// who may only know it roughly.
  final double homeWithin;

  /// Takes the lower right corner of a map that is not [interactive]. It must not be larger than
  /// [cornerSize], or the pins may stand behind it.
  final Widget? corner;

  static const cornerSize = Size(96, 34);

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

  /// The last rider, kept while the scooter shrinks away.
  _Glide? _gone;
  final _people = <String, _Glide>{};
  final _roads = <String, MapTrack>{};
  Size _size = Size.zero;
  bool _started = false;
  Duration? _ticked;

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
    _ticker.start();
    if (Motion.reduced(context)) {
      _intro.value = 1;
      return;
    }
    _intro.forward().ignore();
    for (final glide in _people.values) {
      glide.reveal();
    }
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
      case (null, final rider?):
        _gone?.dispose();
        _gone = rider;
        _rider = null;
      case (null, null):
        break;
      case (final at?, null):
        _rider = _meet(at, widget.heading, _track);
      case (final at?, final rider?):
        if (rerouted || at != old.rider || widget.heading != old.heading) {
          rider.report(now, _plane.at(at), heading: widget.heading, track: _track, still: still);
        }
    }
    final sent = _layPeople(old.others);
    for (final person in widget.others) {
      final glide = _people[person.id];
      if (glide == null) continue;
      final before = old.others.where((p) => p.id == person.id).firstOrNull;
      if (sent.contains(person.id)) {
        glide.join(_roads[person.id]);
        if (!still) glide.reveal();
      } else if (before?.at == person.at && before?.heading == person.heading) {
        continue;
      }
      glide.report(
        now,
        _plane.at(person.at),
        heading: person.heading,
        track: _roads[person.id],
        still: still,
      );
    }
    _meetPeople(reveal: !still);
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
    for (final glide in [?_rider, ?_gone, ..._people.values]) {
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

  /// Takes up the roads of the others, and returns who has a different one than [before].
  Set<String> _layPeople([List<MapPerson> before = const []]) {
    final sent = <String>{};
    for (final person in widget.others) {
      final old = before.where((p) => p.id == person.id).firstOrNull;
      if (old != null && listEquals(old.path, person.path)) continue;
      sent.add(person.id);
      final track = person.path.length < 2
          ? null
          : MapTrack([for (final p in person.path) _plane.at(p)]);
      track == null ? _roads.remove(person.id) : _roads[person.id] = track;
    }
    return sent;
  }

  _Glide _meet(GeoPoint at, double? heading, MapTrack? track) =>
      _Glide(_plane.at(at), heading: heading, track: track);

  void _meetPeople({bool reveal = false}) {
    final ids = {for (final p in widget.others) p.id};
    _roads.removeWhere((id, _) => !ids.contains(id));
    _people.removeWhere((id, glide) {
      final gone = !ids.contains(id);
      if (gone) glide.dispose();
      return gone;
    });
    for (final p in widget.others) {
      if (_people.containsKey(p.id)) continue;
      final glide = _people[p.id] = _meet(p.at, p.heading, _roads[p.id]);
      if (reveal) glide.reveal();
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
    if (_rider?.resting ?? true) _arrived.value = _atDoor;
    if (_opening != null) {
      final queues = _queues(_plane.scaleAt(_map.camera.zoom));
      final gap = (now - (_ticked ?? now)).inMicroseconds / 1e6;
      final still = _intro.value < 1 || Motion.reduced(context);
      for (final glide in _people.values) {
        if (glide.shuffle(queues[glide], still ? 1 : 1 - math.exp(-gap * 9))) moving = true;
      }
    }
    _ticked = moving ? now : null;
    if (!moving) _ticker.stop();
  }

  bool get _atDoor => switch ((widget.rider, widget.home)) {
    (final rider?, final home?) => rider.kmTo(home) < 0.04,
    _ => false,
  };

  /// How much larger than usual the text is.
  double get _textSize => MediaQuery.textScalerOf(context).scale(11) / 11;

  /// Where people stand who wait at the shop, or where somebody else waits too. They line up
  /// in short rows, so each can be seen and tapped, and at the shop they do so below its pin.
  /// People on a job stay exactly where they are.
  Map<_Glide, _Stand> _queues(double scale) {
    final queues = [(ground: Offset.zero, people: <_Glide>[], width: 0.0)];
    for (final person in widget.others) {
      final glide = _people[person.id];
      if (person.busy || glide == null) continue;
      final width = _PersonPin.artOf(person.name, _textSize).width + 4;
      final k = queues.indexWhere((q) => ((q.ground - glide.target) * scale).distance < 40);
      if (k < 0) {
        queues.add((ground: glide.target, people: [glide], width: width));
      } else {
        final (:ground, :people, width: widest) = queues[k];
        queues[k] = (ground: ground, people: [...people, glide], width: math.max(widest, width));
      }
    }
    return {
      for (final (q, (:ground, :people, :width)) in queues.indexed)
        if (q == 0 || people.length > 1)
          for (final (k, glide) in people.indexed)
            glide: () {
              final row = k ~/ 3, inRow = math.min(3, people.length - row * 3);
              final below = (q == 0 ? 30 : 0) + row * (52 + 22 * _textSize);
              return (ground: ground, place: Offset((k % 3 - (inRow - 1) / 2) * width, below));
            }(),
    };
  }

  // Camera -------------------------------------------------------------------------------

  /// How large pins and roads are, next to those of a map that fills a page.
  double get _art => widget.small ? (_size.height / 200).clamp(0.62, 0.74) : 1;

  /// How far the artwork reaches out around its spot, in pixels.
  Rect get _pinArt => Rect.fromLTRB(-22 * _art, -58 * _art, 22 * _art, 8 * _art);
  static const _riderArt = Rect.fromLTRB(-30, -30, 30, 30);
  static const _roadArt = Rect.fromLTRB(-10, -10, 10, 10);

  /// Space to leave around it all. The small print is at the bottom. A [LiveMap.corner] is higher
  /// than that, so everything has to be either above it or on its left.
  List<EdgeInsets> get _margins => widget.corner == null
      ? const [EdgeInsets.fromLTRB(16, 18, 16, 38)]
      : [
          EdgeInsets.fromLTRB(16, 10, 16, 12 + LiveMap.cornerSize.height),
          EdgeInsets.fromLTRB(16, 10, 14 + LiveMap.cornerSize.width, 33),
        ];

  /// How far up the camera goes. A small picture has to go higher to show a long trip.
  double get _highest => widget.small ? 10 : MapStyle.minZoom;

  /// Everything that should be on screen right now: the ground it covers in metres, and how
  /// far the artwork reaches beyond that in pixels.
  Iterable<({Rect ground, Rect art})> _subjects(double scale) sync* {
    Rect spot(Offset p) => p & Size.zero;
    final rider = _rider, track = _track, home = widget.home;
    if (rider != null) yield (ground: spot(rider.target), art: _riderArt);
    if (home != null) yield (ground: spot(_plane.at(home)), art: _pinArt);
    final opening = _intro.value < 1;
    if (widget.follow && !opening && rider != null && home != null && track != null) {
      if (rider.onRoad) {
        final left = track.stretch(track.nearest(rider.target).along, track.length);
        yield (ground: left.getBounds(), art: _roadArt);
      }
      // Until they are well away from the shop, its pin would only be half in view.
      if (rider.aim < track.length * 0.28) yield (ground: spot(Offset.zero), art: _pinArt);
      return;
    }
    yield (ground: spot(Offset.zero), art: _pinArt);
    if (track != null) yield (ground: track.bounds, art: _roadArt);
    for (final door in widget.doors) {
      yield (ground: spot(_plane.at(door)), art: _roadArt);
    }
    final queues = _queues(scale);
    for (final person in widget.others) {
      final glide = _people[person.id];
      if (glide == null) continue;
      final art = _PersonPin.artOf(person.name, _textSize), stand = queues[glide];
      yield (
        ground: spot(stand?.ground ?? glide.target),
        art: art.shift(stand?.place ?? Offset.zero),
      );
      if (_roads[person.id] case final road?) yield (ground: spot(road.points.last), art: _roadArt);
    }
  }

  /// All of that together at one height, in pixels from the shop.
  Rect _extent(double scale) => [
    for (final (:ground, :art) in _subjects(scale))
      Rect.fromLTRB(
        ground.left * scale + art.left,
        ground.top * scale + art.top,
        ground.right * scale + art.right,
        ground.bottom * scale + art.bottom,
      ),
  ].reduce((a, b) => a.expandToInclude(b));

  /// The part of the map that is not covered, but never too small to frame anything in.
  Rect _openIn(Size size) {
    final open = widget.padding.deflateRect(Offset.zero & size);
    return Rect.fromCenter(
      center: open.center,
      width: math.max(open.width, 200),
      height: math.max(open.height, widget.small ? 116 : 160),
    );
  }

  /// The closest view that has everything in it.
  ({LatLng center, double zoom}) _frame(Size size) =>
      [for (final margin in _margins) _frameIn(margin.deflateRect(_openIn(size)), size)]
          .reduce((a, b) => b.zoom > a.zoom ? b : a);

  /// The closest view that has everything in the [open] part of the map.
  ({LatLng center, double zoom}) _frameIn(Rect open, Size size) {
    var zoom = 16.4, all = _extent(_plane.scaleAt(zoom));
    while (zoom > _highest && (all.width > open.width || all.height > open.height)) {
      all = _extent(_plane.scaleAt(zoom -= 0.05));
    }
    zoom = Town.settle(math.max(zoom, _highest));
    final scale = _plane.scaleAt(zoom);
    final middle = _extent(scale).center - (open.center - size.center(Offset.zero));
    final center = _plane.from(middle / scale);
    return (center: LatLng(center.lat, center.lng), zoom: zoom);
  }

  /// Moves the camera only when it has to: when something is about to leave the screen, or
  /// when there is a clearly better view. Constant drifting makes people seasick.
  void _follow({
    bool force = false,
    Duration duration = Motion.scene,
    Curve curve = Motion.travel,
    bool jump = false,
  }) {
    if (_loose.value || _size.isEmpty) return;
    final frame = _frame(_size);
    if (!force) {
      final (:center, :zoom) = _mover.aim;
      final scale = _plane.scaleAt(zoom);
      final middle = _plane.at(GeoPoint(center.latitude, center.longitude));
      final all = _extent(scale).shift(_size.center(Offset.zero) - middle * scale);
      final inView = _openIn(_size).expandToInclude(all) == _openIn(_size);
      if (inView && (frame.zoom - zoom).abs() < 0.5) return;
    }
    _mover.go(
      frame.center,
      frame.zoom,
      duration: duration,
      curve: curve,
      jump: jump || Motion.reduced(context),
    );
  }

  void _onMoved(MapCamera camera, bool byHand) {
    // Who stands in whose way depends on the height.
    if (widget.others.isNotEmpty && !_ticker.isActive) _ticker.start();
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
    final people = widget.others.length == 1 ? '1 person' : '${widget.others.length} people';
    final way = switch ((_rider, widget.home)) {
      (final rider?, _?) when track != null =>
        _atDoor
            ? 'Map. The rider is at the door.'
            : 'Map. The rider is about ${km(track.length - rider.aim)} from the door.',
      // Whoever has a small one inside a card says how far it is beside it.
      (_, _?) when track != null =>
        'Map of the way from the shop to the door${widget.small ? '' : ', ${km(track.length)}'}.',
      _ when widget.others.isNotEmpty => 'Map',
      _ => 'Map of the shop.',
    };
    return [
      way,
      if (widget.others.isNotEmpty) way == 'Map' ? 'with $people on it.' : 'With $people on it.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, tones = MapTones.of(pal);
    final map = LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        if (_size != size && _opening != null) {
          // A map that had no room at first was not framed yet, so there is nothing to ease from.
          final jump = _size.isEmpty;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _follow(force: true, duration: Motion.base, curve: Motion.out, jump: jump);
            }
          });
        }
        _size = size;
        final start = _opening ??= _frame(size);
        return Stack(
          children: [
            // The words belong to the map alone, so the button and the small print stay apart.
            Semantics(
              container: true,
              label: _label,
              child: ExcludeFocus(
                excluding: !widget.interactive,
                child: IgnorePointer(
                  ignoring: !widget.interactive,
                  child: FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter: start.center,
                      initialZoom: start.zoom,
                      minZoom: _highest,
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
                        places: [?widget.home, ...widget.doors],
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
                        doors: [for (final door in widget.doors) _plane.at(door)],
                        art: _art,
                        rough: switch (widget.home) {
                          final home? when widget.homeWithin > 0 => (
                            at: _plane.at(home),
                            reach: widget.homeWithin,
                          ),
                          _ => null,
                        },
                      ),
                      MapSpots(
                        plane: _plane,
                        moves: Listenable.merge(_people.values),
                        spots: [
                          (at: () => Offset.zero, hold: MapPin.tipOf),
                          if (widget.home case final home?)
                            (at: () => _plane.at(home), hold: MapPin.tipOf),
                          for (final person in widget.others)
                            (
                              at: () => _people[person.id]!.shownAt,
                              hold: (size) => size.center(Offset.zero) - _people[person.id]!.aside,
                            ),
                        ],
                        children: [
                          _Pin(
                            key: const ValueKey('shop'),
                            icon: Icons.local_pharmacy_rounded,
                            head: pal.primary,
                            ink: pal.onPrimary,
                            tip: pal.accent,
                            size: _art,
                            clock: _intro,
                            from: 0.02,
                          ),
                          if (widget.home != null)
                            _Pin(
                              key: widget.homeKey ?? const ValueKey('home'),
                              icon: Icons.home_rounded,
                              head: pal.accent,
                              ink: pal.onAccent,
                              tip: pal.primary,
                              size: _art,
                              clock: _intro,
                              from: _track == null ? 0.1 : 0.6,
                              cheer: _arrived,
                            ),
                          for (final person in widget.others)
                            _PersonPin(
                              key: ValueKey(person.id),
                              person: person,
                              glide: _people[person.id]!,
                            ),
                        ],
                      ),
                      _Names(
                        plane: _plane,
                        people: [for (final person in widget.others) (person, _people[person.id]!)],
                        taken: [
                          (at: Offset.zero, art: _pinArt),
                          if (widget.home case final home?) (at: _plane.at(home), art: _pinArt),
                          for (final door in widget.doors) (at: _plane.at(door), art: _roadArt),
                          for (final road in _roads.values) (at: road.points.last, art: _roadArt),
                        ],
                      ),
                      if (_rider ?? _gone case final glide?)
                        _Rider(plane: _plane, glide: glide, shown: _rider != null),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.interactive && Scrollable.maybeOf(context, axis: Axis.vertical) != null)
              const Positioned.fill(child: _PageDrag()),
            MapFooter(
              street: _street,
              padding: widget.padding,
              button: !widget.interactive
                  ? widget.corner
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
    return widget.height == null
        ? map
        : ClipRRect(
            borderRadius: Corner.large,
            child: SizedBox(height: widget.height, child: map),
          );
  }
}

/// Lies over a map in a page that scrolls. A finger that goes up or down there moves the page,
/// so that nobody gets stuck in the map on the way past it. Taps, pinches and drags to the side
/// go through to the map, and a mouse keeps all of it, because it has a wheel for the page.
class _PageDrag extends StatefulWidget {
  const _PageDrag();

  @override
  State<_PageDrag> createState() => _PageDragState();
}

class _PageDragState extends State<_PageDrag> {
  ScrollHoldController? _hold;
  Drag? _drag;

  ScrollPosition get _page => Scrollable.of(context, axis: Axis.vertical).position;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    gestures: {
      VerticalDragGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
            () => VerticalDragGestureRecognizer(
              supportedDevices: ScrollConfiguration.of(context).dragDevices,
            ),
            (finger) => finger
              ..onDown = ((_) => _hold = _page.hold(() => _hold = null))
              ..onStart = ((details) => _drag = _page.drag(details, () => _drag = null))
              ..onUpdate = ((details) => _drag?.update(details))
              ..onEnd = ((details) => _drag?.end(details))
              ..onCancel = () {
                _hold?.cancel();
                _drag?.cancel();
              },
          ),
    },
  );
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

/// A place in a row of people who wait at the same spot. `ground` is that spot in metres from the
/// shop, and `place` is how many pixels away from it they stand.
typedef _Stand = ({Offset ground, Offset place});

/// Carries someone smoothly from one position report to the next.
///
/// Reports come every second or every few seconds. Each one is spread over the usual time
/// between two of them, so the scooter arrives when the next is due, and it leaves at the speed
/// it came in with. Near the route it follows the bends of the road instead of cutting the corner.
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

  /// How much of the road ahead shows, 0 to 1. The others' roads draw themselves this way.
  double drawn = 1;

  /// Their place in a row of people, and how much they have joined it, 0 to 1.
  _Stand _stand = (ground: Offset.zero, place: Offset.zero);
  double _joined = 0;

  /// Where to show them. In a row that is the spot they all wait at, give or take [aside].
  Offset get shownAt => Offset.lerp(at, _stand.ground, _joined)!;

  /// Pixels to one side of [shownAt].
  Offset get aside => _stand.place * _joined;

  /// The direction their name is in, kept as long as there is room, so that it does not hop.
  double named = math.pi / 2;

  /// Where they are going to be when this report has played out.
  late Offset target = at;

  /// The same, in metres along the route.
  double get aim => _toAlong;

  double? _reported;
  Duration? _drawnFrom;
  MapTrack? _road;
  late Offset _from = at;
  double _fromAlong = 0, _toAlong = 0;
  Duration? _begun, _stepped;
  Duration _time = const Duration(seconds: 1);

  /// Milliseconds between two reports, as a rule. Phones often hold one back and then send
  /// two at once, and the scooter should not race off when they do.
  double _usual = 1000;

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

  /// Draws the road ahead from scratch.
  void reveal() {
    drawn = 0;
    _drawnFrom = null;
  }

  /// Moves a [share] of the way to their place in a row, or back out when [to] is null.
  /// Returns whether there is more to go.
  bool shuffle(_Stand? to, double share) {
    final goal = to == null ? 0.0 : 1.0;
    if (_joined == goal && (to == null || to == _stand)) return false;
    if (to != null) {
      final near =
          (to.ground - _stand.ground).distance < 0.1 && (to.place - _stand.place).distance < 0.3;
      _stand = _joined == 0 || near
          ? to
          : (
              ground: Offset.lerp(_stand.ground, to.ground, share)!,
              place: Offset.lerp(_stand.place, to.place, share)!,
            );
    }
    _joined += (goal - _joined) * share;
    if ((goal - _joined).abs() < 0.004) _joined = goal;
    notifyListeners();
    return _joined != goal || (to != null && _stand != to);
  }

  /// Takes in where they were seen last, and sets off for it. When [still] they are there at once.
  void report(
    Duration now,
    Offset to, {
    required double? heading,
    MapTrack? track,
    required bool still,
  }) {
    if (_begun case final begun?) {
      final since = (now - begun).inMilliseconds.clamp(350, 4000);
      _usual += (since - _usual) * (since > _usual ? 0.5 : 0.3);
    }
    _begun = now;
    resting = false;
    _time = Duration(milliseconds: (_usual * 1.1).round());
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
      _from = at = target;
      _fromAlong = along = _toAlong;
      this.heading = _aim();
      _speed = 0;
      _begun = null;
      resting = true;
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

  /// Whether they have got to where they were last seen.
  bool resting = true;

  /// Moves on to [now]. Returns whether there is still something to do.
  bool step(Duration now) {
    final drawing = drawn < 1;
    if (drawing) {
      final since = now - (_drawnFrom ??= now);
      drawn = math.min(since.inMicroseconds / Motion.scene.inMicroseconds, 1);
    }
    final begun = _begun;
    if (begun == null) {
      if (drawing) notifyListeners();
      return drawing;
    }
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
    resting = t == 1;
    final moving = !resting || off.abs() > 0.01;
    if (!moving) _stepped = null;
    return moving || drawing;
  }

  /// How far along the stretch at [t], and how fast: a cubic curve and its slope. Leaves at the
  /// old speed and eases off only slightly at the end, because the next report is usually on its
  /// way.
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

  /// Shows the streets once 70 percent of the tiles in view have loaded. When more than 30
  /// percent have failed the drawn town comes back, and the tiles get another chance after 12
  /// seconds, then after 24, 48 and 96.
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

/// A place that is only known roughly, and how far off it may be. Both in metres.
typedef _Rough = ({Offset at, double reach});

/// The route, the capsules running along it, and the soft ping around the rider.
class _Trail extends StatelessWidget {
  const _Trail({
    required this.plane,
    required this.track,
    required this.drawn,
    required this.rider,
    required this.others,
    required this.doors,
    required this.art,
    required this.rough,
  });

  final MapPlane plane;
  final MapTrack? track;
  final Animation<double> drawn;
  final _Glide? rider;
  final List<_Errand> others;
  final List<Offset> doors;

  /// How wide the road is, next to that of a map that fills a page.
  final double art;
  final _Rough? rough;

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
            doors: doors,
            art: art,
            rough: rough,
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
    required this.doors,
    required this.art,
    required this.rough,
    required this.seconds,
    required this.pal,
  }) : super(repaint: Listenable.merge([drawn, ?rider, for (final o in others) o.glide]));

  final MapTrack? track;
  final Offset origin;
  final double scale;
  final Animation<double> drawn;
  final _Glide? rider;
  final List<_Errand> others;
  final List<Offset> doors;
  final double art;
  final _Rough? rough;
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
    if (rough case (:final at, :final reach)) {
      final wide = reach * Motion.out.transform((drawn.value * 4 - 2.4).clamp(0, 1));
      canvas.drawCircle(at, wide, Paint()..color = pal.accent.withValues(alpha: 0.38));
    }
    final ring = Motion.out.transform((drawn.value * 4 - 1).clamp(0, 1)) / scale;
    for (final door in doors) {
      canvas
        ..drawCircle(door, 9 * ring, Paint()..color = road)
        ..drawCircle(door, 6.5 * ring, Paint()..color = pal.primary)
        ..drawCircle(door, 3.5 * ring, Paint()..color = road);
    }
    // Only the way that is left, ending in a dot at the door.
    for (final (road: track, :glide, :color) in others) {
      if (glide.drawn == 0) continue;
      final show = Motion.travel.transform(glide.drawn);
      final left = track.stretch(glide.along, glide.along + (track.length - glide.along) * show);
      final dot = Motion.out.transform((glide.drawn * 4 - 3).clamp(0, 1)) / scale;
      line(left, road, 9);
      line(left, Color.lerp(road, color, 0.45)!, 5);
      canvas
        ..drawCircle(track.points.last, 9 * dot, Paint()..color = road)
        ..drawCircle(track.points.last, 6 * dot, Paint()..color = color);
    }
    final track = this.track;
    if (track == null) {
      canvas.restore();
    } else {
      final end = track.length * _reveal.transform(drawn.value);
      final done = math.min(rider?.along ?? 0.0, end);
      if (end > 0) {
        final ahead = track.stretch(done, end);
        line(end == track.length ? track.path : track.stretch(0, end), road, 13 * art);
        line(ahead, Color.lerp(road, pal.primary, pal.isDark ? 0.3 : 0.24)!, 7 * art);
        if (rider != null && done > 0) line(track.stretch(0, done), pal.primary, 7 * art);
      }
      canvas.restore();
      _capsules(canvas, size, track, done, end);
    }
    if (rider case final rider?) _ping(canvas, origin + rider.at * scale);
  }

  /// Little capsules running towards the door over the part still to come.
  void _capsules(Canvas canvas, Size size, MapTrack track, double from, double to) {
    final long = 8.0 * art, step = 21.0 * art, pace = 24.0 * art;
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
        ..strokeWidth = 5 * art,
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
      art != old.art ||
      rough != old.rough ||
      pal != old.pal ||
      !listEquals(doors, old.doors) ||
      !listEquals(others, old.others);
}

/// The scooter itself, above every pin.
class _Rider extends StatelessWidget {
  const _Rider({required this.plane, required this.glide, required this.shown});

  final MapPlane plane;
  final _Glide glide;
  final bool shown;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return RepaintBoundary(
      child: Springy(
        from: 0,
        target: shown ? 1 : 0,
        spring: shown ? Motion.bouncy : Motion.snappy,
        builder: (context, size, _) => CustomPaint(
          size: Size.infinite,
          painter: _RiderPainter(
            glide: glide,
            origin: plane.originIn(camera),
            scale: plane.scaleAt(camera.zoom),
            size: 50 * math.max(0, size),
            art: MapScooterPainter(pal: context.pal),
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
  final MapScooterPainter art;

  @override
  void paint(Canvas canvas, Size _) =>
      art.paint(canvas, origin + glide.at * scale, size, glide.heading);

  @override
  bool shouldRepaint(_RiderPainter old) => true;
}

/// A place on the ground, and the point of a widget of a given size that belongs there.
typedef MapSpot = ({Offset Function() at, Offset Function(Size size) hold});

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
      const BoxConstraints(maxWidth: _Names.widest);

  @override
  void paintChildren(FlowPaintingContext context) {
    for (final (i, spot) in spots.indexed) {
      final p = origin + spot.at() * scale - spot.hold(context.getChildSize(i)!);
      context.paintChild(i, transform: Matrix4.translationValues(p.dx, p.dy, 0));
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
    required this.size,
    required this.clock,
    required this.from,
    this.cheer,
  });

  final IconData icon;
  final Color head, ink, tip;

  /// Next to a pin on a map that fills a page.
  final double size;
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
        return Transform.scale(
          scale: widget.size,
          // It stays on its spot, whatever the size.
          origin: MapPin.tipOf(MapPinPainter.size) - MapPinPainter.size.center(Offset.zero),
          child: MapPin(
            icon: widget.icon,
            head: widget.head,
            ink: widget.ink,
            tip: widget.tip,
            lift: math.max(0, 1 - t) * 70 + jump,
            squash: math.max(0, t - 1) * 1.5,
            opacity: (t * 3).clamp(0, 1),
          ),
        );
      },
    ),
  );
}

/// One of the others: a small scooter that can be tapped.
class _PersonPin extends StatelessWidget {
  const _PersonPin({super.key, required this.person, required this.glide});

  /// Side of the square the scooter is drawn in, which is easy to hit.
  static const box = 48.0;

  /// About how much room this and the [name] below it take around the person.
  static Rect artOf(String name, double textSize) {
    final wide = (18 + name.length * 6.8 * textSize).clamp(box, _Names.widest) / 2;
    return Rect.fromLTRB(-wide, -box / 2, wide, box / 2 + 6 + 14 * textSize);
  }

  final MapPerson person;
  final _Glide glide;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final art = MapScooterPainter(pal: pal, color: person.busy ? person.color : pal.muted);
    return _PopIn(
      child: Pressable(
        onTap: person.onTap,
        shape: const CircleBorder(),
        label: person.busy ? person.name : '${person.name}, free',
        child: CustomPaint(size: const Size.square(box), painter: _PersonPainter(glide, art)),
      ),
    );
  }
}

/// Lets something appear with a bounce.
class _PopIn extends StatelessWidget {
  const _PopIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Springy(
    from: 0,
    target: 1,
    spring: Motion.bouncy,
    builder: (context, t, child) => Transform.scale(scale: t, child: child),
    child: child,
  );
}

/// The names of the others, each where it covers nothing: below its scooter if there is room,
/// because the shop's pin stands above the place where most of them wait, and otherwise in
/// the next direction that is free. In a crowd a name is left out. A tap still tells who it is.
class _Names extends StatelessWidget {
  const _Names({required this.plane, required this.people, required this.taken});

  static const widest = 132.0;

  final MapPlane plane;
  final List<(MapPerson, _Glide)> people;

  /// Everything but the scooters that must stay in view: its spot on the ground, and how far
  /// it reaches around that in pixels.
  final List<({Offset at, Rect art})> taken;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), pal = context.pal;
    // The scooters say the names already.
    return ExcludeSemantics(
      child: Flow(
        delegate: _NamesDelegate(
          origin: plane.originIn(camera),
          scale: plane.scaleAt(camera.zoom),
          glides: [for (final (_, glide) in people) glide],
          taken: taken,
        ),
        children: [
          for (final (person, _) in people)
            _PopIn(
              key: ValueKey(person.id),
              child: GestureDetector(
                onTap: person.onTap,
                child: DecoratedBox(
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
              ),
            ),
        ],
      ),
    );
  }
}

class _NamesDelegate extends FlowDelegate {
  _NamesDelegate({
    required this.origin,
    required this.scale,
    required this.glides,
    required this.taken,
  }) : super(repaint: Listenable.merge(glides));

  final Offset origin;
  final double scale;
  final List<_Glide> glides;
  final List<({Offset at, Rect art})> taken;

  /// Where to look for room, in sixteenths of a full turn: below, beside and above first.
  static const _ways = [4, 0, 8, 12, 2, 6, 14, 10, 3, 5, 1, 7, 15, 9, 13, 11];

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints(maxWidth: _Names.widest);

  @override
  void paintChildren(FlowPaintingContext context) {
    final riders = [for (final g in glides) origin + g.shownAt * scale + g.aside];
    final taken = [for (final (:at, :art) in this.taken) art.shift(origin + at * scale)];
    final screen = Offset.zero & context.size;
    for (final (i, glide) in glides.indexed) {
      final size = context.getChildSize(i)!;
      bool free(Rect spot) =>
          screen.expandToInclude(spot) == screen &&
          !taken.any(spot.overlaps) &&
          !riders.indexed.any((r) => r.$1 != i && _around(r.$2).overlaps(spot));
      for (final way in [glide.named, for (final w in _ways) w * math.pi / 8]) {
        final spot = _place(size, way).shift(riders[i]);
        if (!free(spot)) continue;
        glide.named = way;
        taken.add(spot.inflate(2));
        context.paintChild(i, transform: Matrix4.translationValues(spot.left, spot.top, 0));
        break;
      }
    }
  }

  /// The ground a scooter covers, whichever way it faces.
  static Rect _around(Offset middle) => Rect.fromCircle(center: middle, radius: 19);

  /// Where a name of this [size] goes, seen from the middle of its scooter: as close to it as
  /// it can be without a part of it being covered.
  static Rect _place(Size size, double way) {
    final step = Offset.fromDirection(way, 2);
    var spot = Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height);
    double apart() => Offset(
      math.max(0, math.max(spot.left, -spot.right)),
      math.max(0, math.max(spot.top, -spot.bottom)),
    ).distance;
    while (apart() < 23) {
      spot = spot.shift(step);
    }
    return spot;
  }

  @override
  bool shouldRepaint(_NamesDelegate old) => true;
}

class _PersonPainter extends CustomPainter {
  _PersonPainter(this.glide, this.art) : super(repaint: glide);

  final _Glide glide;
  final MapScooterPainter art;

  @override
  void paint(Canvas canvas, Size size) =>
      art.paint(canvas, size.center(Offset.zero), 40, glide.heading);

  @override
  bool shouldRepaint(_PersonPainter old) => art != old.art || glide != old.glide;
}
