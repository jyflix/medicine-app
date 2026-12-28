// The drawn town that stands in for street tiles, and the flat plane in metres that all maps
// measure on.
//
// From the outside in: [DrawnMap] shows a [Town], which is a loose net of main roads. The ground
// between four of them is a [_Mesh], and a mesh is cut up into [_Plot]s for blocks and houses.
// What is in view is merged into one [_Sheet], and that is what gets painted.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_map/flutter_map.dart' show MapCamera;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show GeoPoint;

import '../theme/app_theme.dart';
import 'map_style.dart';

/// A made-up town to stand in for street tiles: no downloads, no empty grey squares.
///
/// Place it inside a `FlutterMap`. The streets are invented, but the same [area] always gets
/// the same town, and the town is laid out around [routes], so a real route runs along a
/// street and never through a house. `LiveMap` and `PlacePicker` use it by themselves.
class DrawnMap extends StatefulWidget {
  const DrawnMap({super.key, required this.area, this.routes = const [], this.places = const []});

  /// Decides which town is drawn. Use the shop, which never moves.
  final GeoPoint area;

  /// Real roads to build the town around.
  final List<List<GeoPoint>> routes;

  /// Spots that must be on dry land, such as the customer's door.
  final List<GeoPoint> places;

  @override
  State<DrawnMap> createState() => _DrawnMapState();
}

class _DrawnMapState extends State<DrawnMap> with SingleTickerProviderStateMixin {
  late Town _town;

  /// The town from before the routes changed. It stays until the new one has been laid out
  /// and has faded in over it.
  Town? _old;

  /// Fades the town in, the first one while its blocks are still being laid.
  late final _shown = AnimationController(vsync: this, duration: Motion.base);

  /// Once the map rests the whole town is flattened into one picture, so a rider can glide
  /// over it for the price of drawing a single image.
  final _flat = SnapshotController();
  late final AppLifecycleListener _life;
  Timer? _rest;
  Object? _drawn;
  bool _started = false;

  /// The frame that left some of the town for later, if the last one did.
  Duration? _unfinished;

  @override
  void initState() {
    super.initState();
    _town = _build();
    // Android may throw pictures away while the app is in the background.
    _life = AppLifecycleListener(onResume: _flat.clear);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also called whenever the camera moves.
    if (_started) return;
    _started = true;
    Motion.reduced(context) ? _shown.value = 1 : _shown.forward().ignore();
  }

  @override
  void didUpdateWidget(DrawnMap old) {
    super.didUpdateWidget(old);
    final same =
        old.area == widget.area &&
        listEquals(old.places, widget.places) &&
        old.routes.length == widget.routes.length &&
        old.routes.indexed.every((r) => listEquals(r.$2, widget.routes[r.$1]));
    if (same) return;
    if (old.area != widget.area) {
      _old = null;
    } else if (_unfinished == null) {
      _old = _town;
      _shown.value = 0;
    }
    _town = _build(like: _town);
  }

  Town _build({Town? like}) =>
      Town(area: widget.area, routes: widget.routes, places: widget.places, like: like);

  /// Brings in the new town over the old one.
  void _takeOver() {
    void done() => setState(() => _old = null);
    if (Motion.reduced(context)) {
      _shown.value = 1;
      done();
    } else {
      _shown.forward(from: 0).then<void>((_) => mounted ? done() : null).ignore();
    }
  }

  @override
  void dispose() {
    _rest?.cancel();
    _life.dispose();
    _flat.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), pal = context.pal;
    final origin = _town.plane.originIn(camera);
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    // The next slice follows a frame later. If that took this long nobody was watching.
    final late = _unfinished != null && now - _unfinished! > const Duration(milliseconds: 100);
    final ready = _town.prepare(camera.size, origin, camera.zoom, all: late);
    _unfinished = ready ? null : now;
    final old = _old?..prepare(camera.size, origin, camera.zoom);
    if (!ready || (old != null && _shown.isDismissed)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ready ? _takeOver() : setState(() {});
      });
    }
    final drawn = (_town, old, camera, pal);
    if (!ready || drawn != _drawn) {
      _drawn = drawn;
      _flat.allowSnapshotting = false;
      _rest?.cancel();
      if (old == null) _rest = Timer(Motion.base, () => _flat.allowSnapshotting = true);
    }
    return RepaintBoundary(
      child: SnapshotWidget(
        controller: _flat,
        mode: SnapshotMode.permissive,
        autoresize: true,
        child: CustomPaint(
          size: Size.infinite,
          painter: _TownPainter(_town, old, origin, camera.zoom, MapTones.of(pal), ready, _shown),
        ),
      ),
    );
  }
}

/// Paints [town]. While [shown] runs it fades in over [old], or over bare land if there is none.
class _TownPainter extends CustomPainter {
  const _TownPainter(
    this.town,
    this.old,
    this.origin,
    this.zoom,
    this.tones,
    this.ready,
    this.shown,
  ) : super(repaint: shown);

  final Town town;
  final Town? old;
  final Offset origin;
  final double zoom;
  final MapTones tones;
  final bool ready;
  final Animation<double> shown;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size, seen = Motion.out.transform(shown.value);
    if (old case final old?) {
      old.paint(canvas, size, origin, zoom, tones);
      if (seen == 0) return;
      canvas.saveLayer(screen, Paint()..color = Colors.black.withValues(alpha: seen));
      town.paint(canvas, size, origin, zoom, tones);
      canvas.restore();
      return;
    }
    town.paint(canvas, size, origin, zoom, tones);
    if (seen < 1) {
      canvas.drawRect(screen, Paint()..color = tones.land.withValues(alpha: 1 - seen));
    }
  }

  @override
  bool shouldRepaint(_TownPainter old) =>
      !ready ||
      !old.ready ||
      town != old.town ||
      this.old != old.old ||
      origin != old.origin ||
      zoom != old.zoom ||
      tones != old.tones;
}

/// A flat patch of the world, measured in metres east and south of [area]. It is the projection
/// of the street tiles, so both lie exactly on top of each other. Thirty kilometres out its
/// distances are still right to within one percent, which is good enough for a town.
final class MapPlane {
  MapPlane(this.area) : _squash = math.cos(area.lat * math.pi / 180);

  static const _earth = 6378137.0;

  final GeoPoint area;
  final double _squash;

  /// Where [p] is on this plane.
  Offset at(GeoPoint p) => Offset(
    (p.lng - area.lng) * math.pi / 180 * _earth * _squash,
    (_north(area.lat) - _north(p.lat)) * _earth * _squash,
  );

  /// The place in the world that is [p] on this plane, the reverse of [at].
  GeoPoint from(Offset p) => GeoPoint(
    (math.atan(math.exp(_north(area.lat) - p.dy / (_earth * _squash))) * 4 - math.pi) *
        90 /
        math.pi,
    area.lng + p.dx / (_earth * _squash) * 180 / math.pi,
  );

  static double _north(double lat) => math.log(math.tan(math.pi / 4 + lat * math.pi / 360));

  /// Pixels per metre.
  double scaleAt(double zoom) => _scale0 * math.pow(2, zoom);

  /// The zoom at which a metre takes [scale] pixels.
  double zoomFor(double scale) => math.log(scale / _scale0) / math.ln2;

  /// Pixels per metre at zoom 0, where the whole world is 256 pixels wide.
  double get _scale0 => 256 / (2 * math.pi * _earth * _squash);

  /// Where [area] is on the screen.
  Offset originIn(MapCamera camera) =>
      camera.projectAtZoom(LatLng(area.lat, area.lng)) - camera.pixelOrigin;
}

/// A line on the ground, such as the road from the shop to the door. Places on it are
/// given in metres from its start.
final class MapTrack {
  MapTrack(this.points) : assert(points.length > 1) {
    var before = 0.0;
    _marks.add(0);
    for (final (a, b) in legs) {
      before += (b - a).distance;
      _marks.add(before);
    }
  }

  /// On a [MapPlane], so in metres.
  final List<Offset> points;
  final _marks = <double>[];

  /// In metres.
  double get length => _marks.last;

  late final Path path = Path()..addPolygon(points, false);
  late final Rect bounds = path.getBounds().inflate(1);

  /// The straight pieces, each with its two ends.
  late final legs = [for (var k = 1; k < points.length; k++) (points[k - 1], points[k])];

  /// The leg that [along] falls on.
  int _leg(double along) {
    var low = 1, high = points.length - 1;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      _marks[middle] < along ? low = middle + 1 : high = middle;
    }
    return low;
  }

  /// The place [along] metres from the start. Before the start and past the end it stays there.
  Offset at(double along) {
    final k = _leg(along), long = _marks[k] - _marks[k - 1];
    final t = long == 0 ? 0.0 : ((along - _marks[k - 1]) / long).clamp(0.0, 1.0);
    return Offset.lerp(points[k - 1], points[k], t)!;
  }

  /// Which way the line runs, in radians clockwise from north. Looks a little way back and
  /// ahead, so corners are taken as a curve.
  double heading(double along, {double reach = 9}) {
    final way = at(math.min(along + reach, length)) - at(math.max(along - reach, 0));
    return way.direction + math.pi / 2;
  }

  /// The closest place on the line, and how far [p] is from it.
  ({Offset at, double along, double off}) nearest(Offset p) {
    var best = (at: points.first, along: 0.0, off: double.infinity);
    for (final (k, (a, b)) in legs.indexed) {
      final at = _closest(p, a, b), off = (at - p).distance;
      if (off < best.off) best = (at: at, along: _marks[k] + (at - a).distance, off: off);
    }
    return best;
  }

  /// The stretch between two places on it.
  Path stretch(double from, double to) {
    final first = _leg(from), last = _leg(to);
    return Path()
      ..addPolygon([at(from), for (var k = first; k < last; k++) points[k], at(to)], false);
  }

  /// Places on the line, [metres] apart.
  Iterable<Offset> every(double metres) sync* {
    for (var along = 0.0; along < length; along += metres) {
      yield at(along);
    }
  }
}

/// The town under [DrawnMap]. It has no edges: streets are laid out as they come into view.
///
/// Everything is in metres, east and south of [area]. A loose net of main roads is pulled
/// onto the real routes, each mesh of the net is cut into blocks along those routes, and
/// each block into lots with houses. All of it follows from the place on the map, so the
/// same corner looks the same every time.
///
/// Pass the town that was there before as `like` when the routes change. Then only the
/// streets around them do.
final class Town {
  Town({
    required this.area,
    Iterable<List<GeoPoint>> routes = const [],
    Iterable<GeoPoint> places = const [],
    Town? like,
  }) : plane = MapPlane(area),
       _seed = _mix((area.lat * 400).round(), (area.lng * 400).round()) {
    _routes = [
      for (final route in routes)
        // Bends smaller than a pavement only make the blocks beside the road ragged.
        if (route.length > 1) MapTrack(_simplify([for (final p in route) plane.at(p)], 4)),
    ];
    _places = [Offset.zero, for (final p in places) plane.at(p)];
    // Without a route the net lies any old way, which is not worth keeping.
    final before = like != null && like.area == area && like._routes.isNotEmpty ? like : null;
    _lean = before?._lean ?? _findLean();
    final random = math.Random(_seed);
    _shift = Offset(random.nextDouble(), random.nextDouble());
    _avenues = (random.nextInt(4), random.nextInt(4));
    _river = _findRiver(before?._river);
  }

  /// Distance between main roads, in metres.
  static const _span = 620.0;

  /// Blocks, and later houses, fade in between these zooms. They are laid out a little ahead.
  static const _blocksFrom = 13.1, _blocksTo = 13.7, _homesFrom = 14.9, _homesTo = 15.3;
  static const _ahead = 0.15;

  /// How much to lay out per frame. A block of houses is 5, the blocks of a mesh are 10.
  static const _pace = 130;

  /// The best height near [zoom] for a camera that is free to choose. Half way between two
  /// levels of detail the town looks hazy, so this stops a little short of it.
  static double settle(double zoom) =>
      zoom > _homesFrom - _ahead && zoom < _homesTo ? _homesFrom - _ahead - 0.01 : zoom;

  final GeoPoint area;
  final MapPlane plane;
  final int _seed;
  late final List<MapTrack> _routes;
  late final List<Offset> _places;
  late final double _lean;
  late final Offset _shift;
  late final (int, int) _avenues;
  late final _River? _river;

  final _corners = <(int, int), _Corner>{};
  final _meshes = <(int, int), _Mesh>{};
  _Sheet? _sheet;

  // Laying out ---------------------------------------------------------------------------

  /// Turns the street net the way most of the route runs. Rounded, so two orders from the
  /// same shop share one town.
  double _findLean() {
    var c = 0.0, s = 0.0;
    for (final route in _routes) {
      for (final (a, b) in route.legs) {
        final leg = b - a;
        c += leg.distance * math.cos(leg.direction * 4);
        s += leg.distance * math.sin(leg.direction * 4);
      }
    }
    if (c == 0 && s == 0) return (_luck(_seed, 1) - 0.5) * 0.7;
    const step = math.pi / 30;
    return (math.atan2(s, c) / 4 / step).round() * step;
  }

  /// The first of a fixed list of rivers that keeps clear of every door and is crossed by
  /// the routes rather than swum along. The one from [before] stays if it can.
  _River? _findRiver(_River? before) {
    for (final river in [
      ?before,
      for (var k = 0; k < 16; k++) _River(math.Random(_mix(_seed, 700 + k)), 480.0 + k * 70),
    ]) {
      final wet = _places.any((p) => river.distance(p) < _River.halfWidth + 80);
      if (wet) continue;
      final fine = _routes.every((route) {
        var inside = 0, beside = 0;
        for (final p in route.every(15)) {
          final d = river.distance(p);
          if (d < _River.halfWidth) inside++;
          if (d < _River.halfWidth + 50) beside++;
        }
        return inside * 15 < _River.halfWidth * 5 && beside * 15 < _River.halfWidth * 12;
      });
      if (fine) return river;
    }
    return null;
  }

  /// Where two main roads meet. Corners close to a route move onto it.
  _Corner _corner(int i, int j) => _corners[(i, j)] ??= () {
    final base = _turned(Offset(i + _shift.dx, j + _shift.dy) * _span, _lean);
    _Corner? best;
    var reach = _span * 0.27;
    for (final route in _routes) {
      if (!route.bounds.inflate(reach).contains(base)) continue;
      final (:at, :along, :off) = route.nearest(base);
      if (off < reach) {
        reach = off;
        best = (at: at, route: route, along: along);
      }
    }
    if (best != null) return best;
    final random = math.Random(_mix(_mix(_seed, i), j));
    final nudge = Offset(random.nextDouble() - 0.5, random.nextDouble() - 0.5) * _span * 0.36;
    return (at: base + nudge, route: null, along: 0.0);
  }();

  /// The road along the top of mesh ([i], [j]), or down its left side. Every fourth line is
  /// an avenue. A few of the others are only streets, so the net never looks like a grid.
  _Way _way(int i, int j, {required bool down}) {
    final line = down ? i + _avenues.$1 : j + _avenues.$2;
    if (line % 4 == 0) return _Way.avenue;
    return _luck(_mix(_seed, down ? 21 : 22), _mix(i, j)) < 0.36 ? _Way.street : _Way.main;
  }

  /// Lays out the part of town that is in view, the middle first. Does a little per call, so
  /// no frame ever has to wait for it, or [all] of it. Returns false while there is more to
  /// do.
  bool prepare(Size size, Offset origin, double zoom, {bool all = false}) {
    final scale = plane.scaleAt(zoom);
    final view = Rect.fromLTWH(
      -origin.dx / scale,
      -origin.dy / scale,
      size.width / scale,
      size.height / scale,
    );
    final detail = zoom < _blocksFrom - _ahead
        ? _Detail.roads
        : zoom < _homesFrom - _ahead
        ? _Detail.blocks
        : _Detail.homes;
    var sheet = _sheet;
    final covered =
        sheet != null &&
        sheet.detail.index >= detail.index &&
        _within(view, sheet.window) &&
        sheet.window.width < view.width * 3.2;
    if (!covered) sheet = _open(view.inflate(view.longestSide * 0.14 + 60), detail);
    final budget = all ? 1 << 40 : _pace;
    var effort = budget;
    while (effort > 0 && sheet.todo.isNotEmpty) {
      final (spot, goal) = sheet.todo.last;
      final mesh = _meshes[spot] ??= _Mesh(this, spot.$1, spot.$2);
      effort--;
      if (mesh.reach.overlaps(sheet.window)) {
        while (effort > 0 && mesh.detail.index < goal.index) {
          effort -= mesh.grow();
        }
        if (mesh.detail.index < goal.index) break;
        sheet.take(mesh);
      }
      sheet.todo.removeLast();
    }
    if (!covered || effort < budget) sheet.seal();
    return sheet.todo.isEmpty;
  }

  /// Moves on to a new part of town. The old sheet grows while people pan. Once most of it
  /// is out of sight, a fresh one takes over.
  _Sheet _open(Rect window, _Detail detail) {
    final spots = _meshesIn(window);
    var sheet = _sheet;
    if (sheet == null || sheet.taken.length > spots.length * 2) sheet = _sheet = _Sheet();
    sheet
      ..window = window
      ..detail = detail
      ..river = _river?.within(window)
      ..todo.clear();
    if (_meshes.length > 900) {
      final keep = spots.toSet();
      _meshes.removeWhere((spot, _) => !keep.contains(spot));
    }
    // Whatever was laid out before goes straight on.
    for (final spot in spots) {
      if (_meshes[spot] case final mesh? when mesh.reach.overlaps(window)) sheet.take(mesh);
    }
    // Then all the roads, then all the blocks, then the houses.
    for (final goal in _Detail.values.take(detail.index + 1).toList().reversed) {
      for (final spot in spots) {
        if ((sheet.taken[spot]?.index ?? -1) < goal.index) sheet.todo.add((spot, goal));
      }
    }
    return sheet;
  }

  /// The meshes that may touch [window], furthest from its middle first.
  List<(int, int)> _meshesIn(Rect window) {
    final across = _turned(const Offset(_span, 0), _lean);
    final down = _turned(const Offset(0, _span), _lean);
    final net = [
      for (final p in [window.topLeft, window.topRight, window.bottomLeft, window.bottomRight])
        _turned(p, -_lean) / _span - _shift,
    ];
    final (left, right) = _span1(net.map((p) => p.dx));
    final (top, bottom) = _span1(net.map((p) => p.dy));
    final near = window.inflate(_span * 0.95), center = window.center;
    final found = <(double, int, int)>[];
    for (var j = (top - 0.4).floor(); j <= (bottom + 0.4).floor(); j++) {
      for (var i = (left - 0.4).floor(); i <= (right + 0.4).floor(); i++) {
        final middle = across * (i + 0.5 + _shift.dx) + down * (j + 0.5 + _shift.dy);
        if (near.contains(middle)) found.add(((middle - center).distanceSquared, i, j));
      }
    }
    found.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, i, j) in found) (i, j)];
  }

  // Painting -----------------------------------------------------------------------------

  void paint(Canvas canvas, Size size, Offset origin, double zoom, MapTones tones) {
    final sheet = _sheet;
    canvas.drawRect(Offset.zero & size, Paint()..color = tones.land);
    if (sheet == null) return;
    final scale = plane.scaleAt(zoom);
    double seen(double from, double to) => ((zoom - from) / (to - from)).clamp(0.0, 1.0);
    void fill(Path path, Color color, [double alpha = 1]) {
      if (alpha > 0) canvas.drawPath(path, Paint()..color = color.withValues(alpha: alpha));
    }

    void line(Path path, Color color, double width, [double alpha = 1]) {
      if (alpha <= 0) return;
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          // Roads grow a little slower than the ground, so they still read from far away.
          ..strokeWidth = width * math.pow(2, (zoom - 16) * 0.8) / scale,
      );
    }

    void dots(Float32List points, Color color, double metres, [double alpha = 1]) {
      if (alpha <= 0 || points.isEmpty) return;
      canvas.drawRawPoints(
        PointMode.points,
        points,
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = metres,
      );
    }

    final blocks = seen(_blocksFrom, _blocksTo), homes = seen(_homesFrom, _homesTo);
    canvas
      ..save()
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    fill(sheet.blocks, tones.block, blocks);
    fill(sheet.blocksAlt, tones.blockAlt, blocks);
    fill(sheet.plazas, tones.plaza, blocks);
    fill(sheet.parks, tones.park);
    fill(sheet.gardens, tones.park, blocks);
    line(sheet.walks, tones.street, 3.2, homes * 0.85);
    fill(sheet.lawns, tones.lawn, blocks);
    fill(sheet.beds, tones.plaza, blocks);
    fill(sheet.lakes, tones.water);
    line(sheet.lanes, tones.street, 4.2, homes);
    line(sheet.streets, tones.street, 7.4, blocks);
    // From far away these are what keeps the main roads from ending nowhere.
    line(sheet.byways, tones.street, 7.4, seen(11.6, 12.9));
    if (sheet.river case final river?) {
      fill(river.banks, tones.park);
      fill(river.water, tones.water);
    }
    if (homes > 0 && sheet.ripples.isNotEmpty) {
      canvas.drawRawPoints(
        PointMode.lines,
        sheet.ripples,
        Paint()
          ..color = tones.ripple.withValues(alpha: homes)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3.4,
      );
    }
    line(sheet.mains, tones.street, 11, seen(11.6, 12.6));
    line(sheet.avenues, tones.avenue, 14.5);
    fill(sheet.circles, tones.avenue, homes);
    for (final route in _routes) {
      line(route.path, tones.street, 13);
    }
    fill(sheet.islands, tones.park, homes);
    if (homes > 0) {
      // Roofs first and walls after, or half faded houses look like smudges.
      final walls = seen(_homesTo - 0.15, _homesTo + 0.25);
      canvas
        ..save()
        ..translate(1.3, 3.2);
      fill(sheet.houses, tones.wall, walls);
      fill(sheet.housesAlt, tones.wall, walls);
      canvas.restore();
      fill(sheet.houses, tones.roof, homes);
      fill(sheet.housesAlt, tones.roofAlt, homes);
    }
    canvas
      ..save()
      ..translate(0.8, 2);
    dots(sheet.trees, tones.treeShade, 13, homes);
    canvas.restore();
    dots(sheet.trees, tones.tree, 12, homes);
    canvas.restore();
  }
}

/// The kinds of road, with how far the blocks beside each keep from its centre line.
enum _Way {
  avenue(24),
  main(20),
  street(14.5),
  lane(8.5);

  const _Way(this.kerb);

  final double kerb;
}

/// One corner of the net, and where it sits on a route if it was pulled onto one.
typedef _Corner = ({Offset at, MapTrack? route, double along});

/// How far a part of town has been laid out.
enum _Detail { roads, blocks, homes }

/// Everything in view, merged into a handful of shapes so a frame costs a handful of draws.
final class _Sheet {
  /// The part of town it covers, and how finely.
  Rect window = Rect.zero;
  _Detail detail = _Detail.roads;

  /// The meshes on this sheet, and how much of each.
  final taken = <(int, int), _Detail>{};

  /// What is still to be laid out, the most urgent last.
  final todo = <((int, int), _Detail)>[];

  final avenues = Path(), mains = Path(), byways = Path(), streets = Path(), lanes = Path();
  final blocks = Path(), blocksAlt = Path(), plazas = Path();
  final houses = Path(), housesAlt = Path();
  final parks = Path(), gardens = Path(), lawns = Path(), beds = Path(), walks = Path();
  final lakes = Path(), circles = Path(), islands = Path();
  ({Path water, Path banks, List<double> ripples})? river;

  /// Trees are listed as x and y by turns, ripples as the two ends of each line.
  final _trees = <double>[], _ripples = <double>[];
  Float32List trees = Float32List(0), ripples = Float32List(0);

  /// Adds what [mesh] has to offer that is wanted and not here yet.
  void take(_Mesh mesh) {
    final spot = (mesh.i, mesh.j), had = taken[spot];
    if (had == null) {
      avenues.addPath(mesh.avenues, Offset.zero);
      mains.addPath(mesh.mains, Offset.zero);
      circles.addPath(mesh.circles, Offset.zero);
      islands.addPath(mesh.islands, Offset.zero);
      byways.addPath(mesh.byways, Offset.zero);
      if (mesh.park case final park?) {
        parks.addPath(park.ground, Offset.zero);
        lakes.addPath(park.lake, Offset.zero);
        walks.addPath(park.walks, Offset.zero);
        lawns.addPath(park.lawn, Offset.zero);
        beds.addPath(park.bed, Offset.zero);
        _trees.addAll(park.trees);
        _ripples.addAll(park.ripples);
      }
      taken[spot] = _Detail.roads;
    }
    bool gains(_Detail detail) =>
        mesh.detail.index >= detail.index &&
        this.detail.index >= detail.index &&
        taken[spot]!.index < detail.index;
    if (gains(_Detail.blocks)) {
      if (mesh.quarter case final quarter?) {
        blocks.addPath(quarter.blocks, Offset.zero);
        blocksAlt.addPath(quarter.blocksAlt, Offset.zero);
        plazas.addPath(quarter.plazas, Offset.zero);
        gardens.addPath(quarter.gardens, Offset.zero);
        streets.addPath(quarter.streets, Offset.zero);
      }
      taken[spot] = _Detail.blocks;
    }
    if (gains(_Detail.homes)) {
      lanes.addPath(mesh.lanes, Offset.zero);
      houses.addPath(mesh.houses, Offset.zero);
      housesAlt.addPath(mesh.housesAlt, Offset.zero);
      _trees.addAll(mesh.trees);
      taken[spot] = _Detail.homes;
    }
  }

  /// Packs the lists for drawing. Due whenever something was taken or the window has moved.
  void seal() {
    if (trees.length != _trees.length) trees = Float32List.fromList(_trees);
    ripples = Float32List.fromList([..._ripples, ...?river?.ripples]);
  }
}

typedef _Park = ({
  Path ground,
  Path lake,
  Path walks,
  Path lawn,
  Path bed,
  List<double> trees,
  List<double> ripples,
});

typedef _Quarter = ({
  Path blocks,
  Path blocksAlt,
  Path plazas,
  Path gardens,
  Path streets,
  List<_Plot> built,
  List<_Plot> green,
});

/// The ground between four main roads. Drawn in more and more detail as people zoom in.
final class _Mesh {
  _Mesh(this.town, this.i, this.j) {
    final a = town._corner(i, j), b = town._corner(i + 1, j);
    final c = town._corner(i + 1, j + 1), d = town._corner(i, j + 1);
    top = town._way(i, j, down: false);
    left = town._way(i, j, down: true);
    plot = _Plot(
      [a.at, b.at, c.at, d.at],
      [
        top.kerb,
        town._way(i + 1, j, down: true).kerb,
        town._way(i, j + 1, down: false).kerb,
        left.kerb,
      ],
    );
    // Each mesh draws the roads along its top and left, so no road is drawn twice.
    for (final (way, from, to) in [(top, a, b), (left, a, d)]) {
      if (_sameRoad(from, to)) continue;
      final roads = switch (way) {
        _Way.avenue => avenues,
        _Way.main => mains,
        _ => byways,
      };
      _line(roads, from.at, to.at);
    }
    if (top == _Way.avenue && left == _Way.avenue) {
      circles.addOval(Rect.fromCircle(center: a.at, radius: 33));
      islands.addOval(Rect.fromCircle(center: a.at, radius: 17));
    }
    final bounds = plot.bounds.inflate(30);
    legs = [
      for (final route in town._routes)
        if (route.bounds.overlaps(bounds))
          for (final (p, q) in route.legs)
            if (Rect.fromPoints(p, q).inflate(1).overlaps(bounds)) (p, q),
    ];
    final river = town._river;
    final touched =
        legs.any((leg) => plot.chord(leg.$1, leg.$2) != null) ||
        town._places.any(plot.contains) ||
        (river != null && river.distance(plot.center) < _River.halfWidth + Town._span * 0.5);
    if (!touched && _luck(_mix(town._seed, 11), _mix(i, j)) < 0.13) park = _layPark();
  }

  final Town town;
  final int i, j;
  late final _Way top, left;
  late final _Plot plot;
  late final List<(Offset, Offset)> legs;
  final avenues = Path(), mains = Path(), byways = Path();
  final circles = Path(), islands = Path();

  /// Everything this mesh may draw on.
  late final reach = plot.bounds.inflate(24);

  _Detail detail = _Detail.roads;
  _Park? park;
  _Quarter? quarter;

  final lanes = Path(), houses = Path(), housesAlt = Path();
  final trees = <double>[];
  late final _homeLuck = _random(3);
  late final List<_Plot> _toBuild = quarter!.built.reversed.toList();

  math.Random _random(int salt) => math.Random(_mix(_mix(_mix(town._seed, salt), i), j));

  static bool _sameRoad(_Corner a, _Corner b) =>
      a.route != null &&
      identical(a.route, b.route) &&
      (a.along - b.along).abs() < (a.at - b.at).distance * 1.03;

  /// Does the next bit of work, and returns roughly how much that was.
  int grow() {
    if (park != null) {
      detail = _Detail.homes;
      return 1;
    }
    if (detail == _Detail.roads) {
      quarter = _layBlocks();
      detail = _Detail.blocks;
      return 10;
    }
    if (_toBuild.isNotEmpty) {
      final lots = <_Plot>[];
      _divide(_toBuild.removeLast(), _homeLuck, 12500, _Way.lane.kerb, lots, lanes);
      for (final lot in lots) {
        _build(lot);
      }
      return 5;
    }
    for (final green in quarter!.green) {
      _scatter(green, _homeLuck, 16, trees);
    }
    _boulevard();
    detail = _Detail.homes;
    return 5;
  }

  /// A mesh without houses: a lake or a lawn, a path that loops around it, and trees.
  _Park _layPark() {
    final random = _random(1);
    final edge = plot.inset(8)!;
    final ground = Path(), lake = Path(), walks = Path(), lawn = Path(), bed = Path();
    edge.round(ground, 100);
    final center = edge.center, room = edge.innerRadius;
    final long = edge.long, side = Offset(-long.dy, long.dx);
    final trees = <double>[], ripples = <double>[];
    final kind = random.nextDouble();
    double keep;
    if (kind < 0.5) {
      keep = room * 0.62;
      final wobble = random.nextDouble() * 6;
      _smooth(lake, [
        for (var k = 0; k < 14; k++)
          center +
              _turned(long, k / 14 * 2 * math.pi) *
                  room *
                  (0.5 + 0.09 * math.sin(k / 14 * 4 * math.pi + wobble) + 0.05 * math.sin(k * 1.9)),
      ]);
      for (var k = 0; k < 6; k++) {
        final p =
            center +
            long * (random.nextDouble() - 0.5) * room * 0.6 +
            side * (random.nextDouble() - 0.5) * room * 0.6;
        final half = 5 + random.nextDouble() * 7;
        ripples.addAll([p.dx - half, p.dy, p.dx + half, p.dy]);
      }
    } else {
      // A lawn in the shape the whole app is made of.
      keep = room * 0.7;
      final half = room * 0.66, r = room * 0.3;
      final turn = Matrix4.rotationZ(long.direction)..setTranslationRaw(center.dx, center.dy, 0);
      lawn.addPath(
        (Path()..addRRect(
              RRect.fromLTRBAndCorners(
                -half,
                -r,
                -3,
                r,
                topLeft: Radius.circular(r),
                bottomLeft: Radius.circular(r),
              ),
            ))
            .transform(turn.storage),
        Offset.zero,
      );
      bed.addPath(
        (Path()..addRRect(
              RRect.fromLTRBAndCorners(
                3,
                -r,
                half,
                r,
                topRight: Radius.circular(r),
                bottomRight: Radius.circular(r),
              ),
            ))
            .transform(turn.storage),
        Offset.zero,
      );
    }
    // A path that loops around the middle and leads out to two sides.
    final loop = [
      for (var k = 0; k < 12; k++)
        center + _turned(long, k / 12 * 2 * math.pi) * room * (kind < 0.5 ? 0.74 : 0.82),
    ];
    _smooth(walks, loop);
    for (final dir in [side, -side]) {
      _line(walks, center + dir * room * 0.78, center + dir * room * 1.25);
    }
    _scatter(edge, random, 70, trees, clear: (p) => (p - center).distance > keep + 26);
    return (
      ground: ground,
      lake: lake,
      walks: walks,
      lawn: lawn,
      bed: bed,
      trees: trees,
      ripples: ripples,
    );
  }

  /// Pulling corners onto a route can leave a mesh with a dent. A street from the dent to
  /// the far corner makes two plots without one.
  List<_Plot> _whole(Path streets) {
    final _Plot(:corners, :kerbs) = plot;
    for (var k = 0; k < 4; k++) {
      final [a, b, c, d] = [for (var n = 0; n < 4; n++) corners[(k + n) % 4]];
      if (_cross(a - d, b - a) > 1) continue;
      _line(streets, a, c);
      final across = _Way.street.kerb;
      return [
        _Plot([a, b, c], [kerbs[k], kerbs[(k + 1) % 4], across]),
        _Plot([a, c, d], [across, kerbs[(k + 2) % 4], kerbs[(k + 3) % 4]]),
      ].where((half) => half.area > 0).toList();
    }
    return [plot];
  }

  /// Cuts the ground into blocks, first along the routes and then into halves until each is small
  /// enough. Here and there one becomes a garden or a square.
  _Quarter _layBlocks() {
    final random = _random(2);
    final streets = Path();
    var plots = _whole(streets);
    // Real routes come first, so their streets shape the blocks around them.
    final byLength = [...legs]
      ..sort((a, b) => (b.$2 - b.$1).distance.compareTo((a.$2 - a.$1).distance));
    for (final (from, to) in byLength) {
      plots = [
        for (final piece in plots) ..._along(piece, from, to, streets) ?? [piece],
      ];
    }
    final pieces = <_Plot>[];
    for (final piece in plots) {
      _divide(piece, random, 50000, _Way.street.kerb, pieces, streets);
    }
    final blocks = Path(), blocksAlt = Path(), plazas = Path(), gardens = Path();
    final built = <_Plot>[], green = <_Plot>[];
    for (final piece in pieces) {
      final block = piece.inset(0);
      final luck = random.nextDouble();
      if (block == null || block.innerRadius < 9) {
        // Too thin to build on, so it is left as a green verge.
        piece.inset(-8)?.round(gardens, 8);
      } else if (luck < 0.075 && block.innerRadius > 24) {
        block.round(gardens, 26);
        green.add(block);
      } else {
        block.round(luck < 0.11 ? plazas : (luck < 0.6 ? blocks : blocksAlt), 17);
        built.add(piece);
      }
    }
    return (
      blocks: blocks,
      blocksAlt: blocksAlt,
      plazas: plazas,
      gardens: gardens,
      streets: streets,
      built: built,
      green: green,
    );
  }

  /// Cuts [piece] along a leg of the route, if that leaves two usable parts.
  static List<_Plot>? _along(_Plot piece, Offset from, Offset to, Path streets) {
    final inside = piece.chord(from, to);
    if (inside == null || (inside.$2 - inside.$1).distance < 45) return null;
    final (a, b) = piece.split(from, (to - from) / (to - from).distance, _Way.street.kerb);
    if (a == null || b == null || a.innerRadius < 26 || b.innerRadius < 26) return null;
    _line(streets, a.cut!.$1, a.cut!.$2);
    return [a, b];
  }

  /// Halves [piece] again and again until every part is about [size] square metres.
  static void _divide(
    _Plot piece,
    math.Random random,
    double size,
    double kerb,
    List<_Plot> into,
    Path streets,
  ) {
    final area = piece.area;
    if (area < size || (area < size * 1.7 && random.nextDouble() < 0.2)) {
      into.add(piece);
      return;
    }
    final long = piece.long, side = Offset(-long.dy, long.dx);
    final (left, right) = piece.extent(long);
    final (top, bottom) = piece.extent(side);
    final share = 0.4 + random.nextDouble() * 0.2;
    final across = right - left >= (bottom - top) * 0.9;
    final (a, b) = across
        ? piece.split(long * (left + (right - left) * share), side, kerb)
        : piece.split(side * (top + (bottom - top) * share), long, kerb);
    if (a == null || b == null) {
      into.add(piece);
      return;
    }
    _line(streets, a.cut!.$1, a.cut!.$2);
    _divide(a, random, size, kerb, into, streets);
    _divide(b, random, size, kerb, into, streets);
  }

  /// Two rows of houses, back to back, along the longer side of the lot.
  void _build(_Plot lot) {
    final yard = lot.inset(5), random = _homeLuck;
    if (yard == null) return;
    final long = yard.long, side = Offset(-long.dy, long.dx);
    final (left, right) = yard.extent(long);
    final (top, bottom) = yard.extent(side);
    const gap = 7.0;
    final rows = math.max(1, ((bottom - top + gap) / (30 + gap)).round());
    final depth = (bottom - top - gap * (rows - 1)) / rows;
    if (depth < 10) return;
    for (var row = 0; row < rows; row++) {
      final y = top + row * (depth + gap);
      var x = left;
      while (x < right - 12) {
        var width = 22 + random.nextDouble() * 20;
        if (right - x - width < 20) width = right - x;
        final inner = random.nextDouble() * 3;
        final corners = [
          long * x + side * (y + inner),
          long * (x + width) + side * (y + inner),
          long * (x + width) + side * (y + depth - inner),
          long * x + side * (y + depth - inner),
        ];
        final middle = (corners[0] + corners[2]) / 2;
        final reach = math.sqrt(width * width + depth * depth) / 2;
        x += width + gap - 1 + random.nextDouble() * 3;
        if (!_clear(middle, reach * 0.8 + 11)) continue;
        final house = _Plot(corners, const [0, 0, 0, 0]).within(yard);
        final planted = random.nextDouble() < 0.1;
        if (!planted && house != null && house.area > 260 && house.innerRadius > 7) {
          house.round(random.nextDouble() < 0.09 ? housesAlt : houses, 3.4);
        } else if (yard.contains(middle)) {
          trees.addAll([middle.dx, middle.dy]);
        }
      }
    }
  }

  /// Tries to plant a tree in as many places as [tries], clear of roads, water and other trees.
  void _scatter(
    _Plot ground,
    math.Random random,
    int tries,
    List<double> trees, {
    bool Function(Offset p)? clear,
  }) {
    final yard = ground.inset(ground.kerbs.first == 0 ? 11 : 13);
    if (yard == null) return;
    final box = yard.bounds, mine = <Offset>[];
    for (var k = 0; k < tries; k++) {
      final p = Offset(
        box.left + random.nextDouble() * box.width,
        box.top + random.nextDouble() * box.height,
      );
      if (!yard.contains(p) || !(clear?.call(p) ?? true) || !_clear(p, 16)) continue;
      if (mine.any((q) => (q - p).distance < 17)) continue;
      mine.add(p);
      trees.addAll([p.dx, p.dy]);
    }
  }

  /// Trees down both sides of an avenue.
  void _boulevard() {
    for (final (road, a, b) in [
      (top, plot.corners[0], plot.corners[1]),
      (left, plot.corners[0], plot.corners[3]),
    ]) {
      if (road != _Way.avenue) continue;
      final way = (b - a) / (b - a).distance, side = Offset(-way.dy, way.dx);
      for (var d = 58.0; d < (b - a).distance - 50; d += 34) {
        for (final s in const [-21.0, 21.0]) {
          final p = a + way * d + side * s;
          if (_clear(p, 14)) trees.addAll([p.dx, p.dy]);
        }
      }
    }
  }

  /// Whether nothing is in the way: no route and no river within [reach] metres.
  bool _clear(Offset p, double reach) {
    if (town._river case final river? when river.distance(p) < _River.halfWidth + 8 + reach) {
      return false;
    }
    for (final (a, b) in legs) {
      if ((_closest(p, a, b) - p).distanceSquared < reach * reach) return false;
    }
    return true;
  }
}

/// A slow, wide river that wanders about a straight line.
final class _River {
  _River(math.Random random, double away)
    : _way = Offset.fromDirection(random.nextDouble() * math.pi),
      _off = (away + random.nextDouble() * 260) * (random.nextBool() ? 1 : -1),
      _phase = random.nextDouble() * 6;

  static const halfWidth = 52.0;

  final Offset _way;
  final double _off, _phase;

  Offset get _side => Offset(-_way.dy, _way.dx);

  double _bend(double t) =>
      _off + 150 * math.sin(t / 620 + _phase) + 60 * math.sin(t / 260 + _phase * 2.3);

  double _slope(double t) =>
      150 / 620 * math.cos(t / 620 + _phase) + 60 / 260 * math.cos(t / 260 + _phase * 2.3);

  /// Metres from the middle of the river, near enough.
  double distance(Offset p) {
    final t = p.dx * _way.dx + p.dy * _way.dy, across = p.dx * _side.dx + p.dy * _side.dy;
    final slope = _slope(t);
    return (across - _bend(t)).abs() / math.sqrt(1 + slope * slope);
  }

  /// The stretch that may show in [window], as shapes to paint.
  ({Path water, Path banks, List<double> ripples})? within(Rect window) {
    const step = 62.0;
    final corners = [window.topLeft, window.topRight, window.bottomLeft, window.bottomRight];
    final (from, to) = _span1(corners.map((p) => p.dx * _way.dx + p.dy * _way.dy));
    final spots = [
      for (var k = (from / step).floor() - 2; k <= (to / step).ceil() + 2; k++) k * step,
    ];
    Offset place(double t, double out) {
      final slope = _slope(t), long = math.sqrt(1 + slope * slope);
      return _way * (t - slope / long * out) + _side * (_bend(t) + out / long);
    }

    Path ribbon(double extra) {
      double half(double t) => halfWidth + 9 * math.sin(t / 410 + _phase) + extra;
      return _smooth(Path(), [
        for (final t in spots) place(t, half(t)),
        for (final t in spots.reversed) place(t, -half(t)),
      ]);
    }

    return (
      water: ribbon(0),
      banks: ribbon(24),
      ripples: [
        for (final t in spots)
          for (var k = 0; k < 2; k++)
            if (_luck((t / step).round(), 50 + k) case final luck when luck < 0.7) ...[
              for (final end in [-1, 1])
                ...() {
                  final p = place(t + luck * 40, (luck * 7 % 1 - 0.5) * halfWidth * 1.3);
                  final half = 5 + luck * 9;
                  return [p.dx + end * half, p.dy];
                }(),
            ],
      ],
    );
  }
}

/// A patch of ground with straight sides and no dents. [kerbs] holds, for the side that
/// starts at each corner, how much of the edge is taken up by the road.
final class _Plot {
  _Plot(this.corners, this.kerbs, [this.cut]);

  /// Clockwise as seen on screen.
  final List<Offset> corners;
  final List<double> kerbs;

  /// The new side, if this came from a [split].
  final (Offset, Offset)? cut;

  Offset _next(int k) => corners[(k + 1) % corners.length];

  /// The point it would balance on.
  Offset get center {
    final from = corners.first;
    var sum = Offset.zero, twice = 0.0;
    for (var k = 1; k < corners.length - 1; k++) {
      final a = corners[k] - from, b = corners[k + 1] - from;
      final part = _cross(a, b);
      twice += part;
      sum += (a + b) * part;
    }
    return twice.abs() < 0.01 ? from : from + sum / (twice * 3);
  }

  Rect get bounds {
    final (left, right) = _span1(corners.map((p) => p.dx));
    final (top, bottom) = _span1(corners.map((p) => p.dy));
    return Rect.fromLTRB(left, top, right, bottom);
  }

  double get area {
    var twice = 0.0;
    for (var k = 0; k < corners.length; k++) {
      twice += _cross(corners[k], _next(k));
    }
    return twice / 2;
  }

  /// Direction of the longest side.
  Offset get long {
    var best = _next(0) - corners[0];
    for (var k = 1; k < corners.length; k++) {
      final side = _next(k) - corners[k];
      if (side.distanceSquared > best.distanceSquared) best = side;
    }
    return best / best.distance;
  }

  /// From the middle to the nearest side.
  double get innerRadius {
    final middle = center;
    var least = double.infinity;
    for (var k = 0; k < corners.length; k++) {
      final side = _next(k) - corners[k];
      least = math.min(least, _cross(side, middle - corners[k]) / side.distance);
    }
    return least;
  }

  /// How far it reaches in the direction [way], as the least and the greatest distance from 0.
  (double, double) extent(Offset way) => _span1(corners.map((p) => p.dx * way.dx + p.dy * way.dy));

  bool contains(Offset p) {
    for (var k = 0; k < corners.length; k++) {
      if (_cross(_next(k) - corners[k], p - corners[k]) < 0) return false;
    }
    return true;
  }

  /// The part of the line from [a] to [b] that is inside.
  (Offset, Offset)? chord(Offset a, Offset b) {
    var from = 0.0, to = 1.0;
    final way = b - a;
    for (var k = 0; k < corners.length; k++) {
      final side = _next(k) - corners[k];
      final start = _cross(side, a - corners[k]), rate = _cross(side, way);
      if (rate == 0) {
        if (start < 0) return null;
      } else if (rate > 0) {
        from = math.max(from, -start / rate);
      } else {
        to = math.min(to, -start / rate);
      }
    }
    return from < to ? (a + way * from, a + way * to) : null;
  }

  /// What is left on the right-hand side of the line through [p] going [way].
  _Plot? _keep(Offset p, Offset way, double kerb) {
    final kept = <Offset>[], kerbs = <double>[];
    Offset? into, out;
    for (var k = 0; k < corners.length; k++) {
      final a = corners[k], b = _next(k);
      final da = _cross(way, a - p), db = _cross(way, b - p);
      if (da >= 0) {
        kept.add(a);
        kerbs.add(this.kerbs[k]);
      }
      if ((da >= 0) == (db >= 0)) continue;
      // Where the line crosses this side. Never adds a corner on top of another one.
      final edge = Offset.lerp(a, b, da / (da - db))!;
      if (da >= 0) {
        out = edge;
        if ((edge - a).distance < 0.01) {
          kerbs.last = kerb;
        } else {
          kept.add(edge);
          kerbs.add(kerb);
        }
      } else {
        into = edge;
        if ((edge - b).distance < 0.01) continue;
        kept.add(edge);
        kerbs.add(this.kerbs[k]);
      }
    }
    if (kept.length < 3) return null;
    return _Plot(kept, kerbs, into == null || out == null ? null : (out, into));
  }

  /// Cuts in two along the line through [p] going [way], with a road [kerb] wide between.
  (_Plot?, _Plot?) split(Offset p, Offset way, double kerb) {
    final a = _keep(p, way, kerb), b = _keep(p, -way, kerb);
    return a?.cut == null || b?.cut == null ? (null, null) : (a, b);
  }

  /// The ground left once roads and [extra] metres of pavement are taken off every side.
  _Plot? inset(double extra) {
    _Plot? left = this;
    for (var k = 0; k < corners.length && left != null; k++) {
      final side = _next(k) - corners[k], way = side / side.distance;
      left = left._keep(corners[k] + Offset(-way.dy, way.dx) * (kerbs[k] + extra), way, 0);
    }
    return left == null ? null : _Plot(left.corners, List.filled(left.corners.length, 0));
  }

  /// The part of this that lies inside [other].
  _Plot? within(_Plot other) {
    _Plot? left = this;
    for (var k = 0; k < other.corners.length && left != null; k++) {
      final from = other.corners[k], way = other._next(k) - from;
      if (left.corners.any((p) => _cross(way, p - from) < 0)) left = left._keep(from, way, 0);
    }
    return left;
  }

  void round(Path path, double radius) => _round(path, corners, radius);
}

// Small sums ------------------------------------------------------------------------------

/// Above 0 when [b] points clockwise from [a] on the screen, below 0 when the other way round.
double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

Offset _turned(Offset p, double angle) {
  final c = math.cos(angle), s = math.sin(angle);
  return Offset(p.dx * c - p.dy * s, p.dx * s + p.dy * c);
}

bool _within(Rect inner, Rect outer) =>
    inner.left >= outer.left &&
    inner.top >= outer.top &&
    inner.right <= outer.right &&
    inner.bottom <= outer.bottom;

/// The least and the greatest of [values].
(double, double) _span1(Iterable<double> values) {
  var least = double.infinity, most = double.negativeInfinity;
  for (final v in values) {
    least = math.min(least, v);
    most = math.max(most, v);
  }
  return (least, most);
}

/// The place closest to [p] on the straight line from [a] to [b].
Offset _closest(Offset p, Offset a, Offset b) {
  final way = b - a, length = way.distanceSquared;
  if (length == 0) return a;
  final t = ((p.dx - a.dx) * way.dx + (p.dy - a.dy) * way.dy) / length;
  return a + way * t.clamp(0.0, 1.0);
}

/// Drops points that sit within [slack] of the line between their neighbours.
List<Offset> _simplify(List<Offset> points, double slack) {
  if (points.length < 3) return points;
  var far = 0, most = slack;
  for (var k = 1; k < points.length - 1; k++) {
    final d = (_closest(points[k], points.first, points.last) - points[k]).distance;
    if (d > most) {
      most = d;
      far = k;
    }
  }
  if (far == 0) return [points.first, points.last];
  return [
    ..._simplify(points.sublist(0, far + 1), slack),
    ..._simplify(points.sublist(far), slack).skip(1),
  ];
}

void _line(Path path, Offset from, Offset to) => path
  ..moveTo(from.dx, from.dy)
  ..lineTo(to.dx, to.dy);

/// Adds a closed shape with its corners rounded off.
void _round(Path path, List<Offset> corners, double radius) {
  for (var k = 0; k < corners.length; k++) {
    final at = corners[k];
    final back = corners[(k + corners.length - 1) % corners.length] - at;
    final on = corners[(k + 1) % corners.length] - at;
    final from = at + back * math.min(0.5, radius / back.distance);
    final to = at + on * math.min(0.5, radius / on.distance);
    k == 0 ? path.moveTo(from.dx, from.dy) : path.lineTo(from.dx, from.dy);
    path.quadraticBezierTo(at.dx, at.dy, to.dx, to.dy);
  }
  path.close();
}

/// Adds a closed shape that flows past every point without a corner.
Path _smooth(Path path, List<Offset> points) {
  final start = (points.last + points.first) / 2;
  path.moveTo(start.dx, start.dy);
  for (var k = 0; k < points.length; k++) {
    final at = points[k], to = (at + points[(k + 1) % points.length]) / 2;
    path.quadraticBezierTo(at.dx, at.dy, to.dx, to.dy);
  }
  return path..close();
}

/// Scrambles two whole numbers into one. Unlike [Object.hash] it gives the same answer
/// every time the app starts, which is what keeps the town the same.
int _mix(int a, int b) {
  var h = (a ^ (b * 0x9E3779B1)) & 0xFFFFFFFF;
  h = ((h ^ (h >> 16)) * 0x45D9F3B) & 0xFFFFFFFF;
  h = ((h ^ (h >> 16)) * 0x45D9F3B) & 0xFFFFFFFF;
  return h ^ (h >> 16);
}

/// A steady "random" number from 0 to 1.
double _luck(int a, int b) => _mix(a, b) / 0x100000000;
