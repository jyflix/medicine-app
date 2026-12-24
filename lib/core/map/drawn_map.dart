import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_map/flutter_map.dart' show MapCamera;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart' show GeoPoint;

import '../theme/app_theme.dart';
import 'map_style.dart';

/// A made-up town to stand in for street tiles: no downloads, no empty grey squares.
///
/// Place it inside a `FlutterMap`. The streets are invented, but the same [area] always gets
/// the same town, and the town is laid out around [routes], so a real route runs along a
/// street and never through a house. `LiveMap` and `PlacePicker` use it by themselves.
class DrawnMap extends StatefulWidget {
  const DrawnMap({
    super.key,
    required this.area,
    this.routes = const [],
    this.places = const [],
  });

  /// Decides which town is drawn. Use the shop, which never moves.
  final GeoPoint area;

  /// Real roads to build the town around.
  final List<List<GeoPoint>> routes;

  /// Spots that must be on dry land, such as the customer's door.
  final List<GeoPoint> places;

  @override
  State<DrawnMap> createState() => _DrawnMapState();
}

class _DrawnMapState extends State<DrawnMap> {
  late Town _town;

  /// Once the map rests the whole town is flattened into one picture, so a rider can glide
  /// over it for the price of drawing a single image.
  final _flat = SnapshotController();
  late final AppLifecycleListener _life;
  Timer? _rest;
  Object? _drawn;

  @override
  void initState() {
    super.initState();
    _build();
    // Android may throw pictures away while the app is in the background.
    _life = AppLifecycleListener(onResume: _flat.clear);
  }

  @override
  void didUpdateWidget(DrawnMap old) {
    super.didUpdateWidget(old);
    final same =
        old.area == widget.area &&
        listEquals(old.places, widget.places) &&
        old.routes.length == widget.routes.length &&
        old.routes.indexed.every((r) => listEquals(r.$2, widget.routes[r.$1]));
    if (!same) _build();
  }

  void _build() => _town = Town(area: widget.area, routes: widget.routes, places: widget.places);

  @override
  void dispose() {
    _rest?.cancel();
    _life.dispose();
    _flat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final pal = context.pal;
    final origin =
        camera.projectAtZoom(LatLng(widget.area.lat, widget.area.lng)) - camera.pixelOrigin;
    final ready = _town.prepare(camera.size, origin, camera.zoom);
    if (!ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    final drawn = (_town, camera, pal);
    if (!ready || drawn != _drawn) {
      _drawn = drawn;
      _flat.allowSnapshotting = false;
      _rest?.cancel();
      _rest = Timer(const Duration(milliseconds: 180), () => _flat.allowSnapshotting = true);
    }
    return RepaintBoundary(
      child: SnapshotWidget(
        controller: _flat,
        mode: SnapshotMode.permissive,
        autoresize: true,
        child: CustomPaint(
          size: Size.infinite,
          painter: _TownPainter(_town, origin, camera.zoom, MapTones.of(pal), ready),
        ),
      ),
    );
  }
}

class _TownPainter extends CustomPainter {
  const _TownPainter(this.town, this.origin, this.zoom, this.tones, this.ready);

  final Town town;
  final Offset origin;
  final double zoom;
  final MapTones tones;
  final bool ready;

  @override
  void paint(Canvas canvas, Size size) => town.paint(canvas, size, origin, zoom, tones);

  @override
  bool shouldRepaint(_TownPainter old) =>
      !ready ||
      !old.ready ||
      town != old.town ||
      origin != old.origin ||
      zoom != old.zoom ||
      tones != old.tones;
}

/// The town under [DrawnMap]. It has no edges: streets are laid out as they come into view.
///
/// Everything is in metres, east and south of [area]. A loose net of main roads is pulled
/// onto the real routes, each mesh of the net is cut into blocks along those routes, and
/// each block into lots with houses. All of it follows from the place on the map, so the
/// same corner looks the same every time.
final class Town {
  Town({
    required this.area,
    Iterable<List<GeoPoint>> routes = const [],
    Iterable<GeoPoint> places = const [],
  }) : _squash = math.cos(area.lat * math.pi / 180),
       _seed = _mix((area.lat * 400).round(), (area.lng * 400).round()) {
    _routes = [
      for (final route in routes)
        if (route.length > 1) _Road([for (final p in route) at(p)]),
    ];
    _places = [at(area), for (final p in places) at(p)];
    _lean = _findLean();
    final random = math.Random(_seed);
    _shift = Offset(random.nextDouble(), random.nextDouble());
    _avenues = (random.nextInt(4), random.nextInt(4));
    _river = _findRiver();
  }

  static const _earth = 6378137.0;

  /// Distance between main roads.
  static const _span = 620.0;

  /// How far a road's edge, plus its pavement, is from its centre line.
  static const _avenueKerb = 24.0, _mainKerb = 20.0, _streetKerb = 14.5, _laneKerb = 8.5;

  final GeoPoint area;
  final double _squash;
  final int _seed;
  late final List<_Road> _routes;
  late final List<Offset> _places;
  late final double _lean;
  late final Offset _shift;
  late final (int, int) _avenues;
  late final _River? _river;

  final _corners = <(int, int), _Corner>{};
  final _meshes = <(int, int), _Mesh>{};
  _Sheet? _sheet;

  /// Metres east and south of [area].
  Offset at(GeoPoint p) => Offset(
    (p.lng - area.lng) * math.pi / 180 * _earth * _squash,
    (_north(area.lat) - _north(p.lat)) * _earth * _squash,
  );

  static double _north(double lat) => math.log(math.tan(math.pi / 4 + lat * math.pi / 360));

  /// Pixels per metre.
  double scaleAt(double zoom) => 256 * math.pow(2, zoom) / (2 * math.pi * _earth * _squash);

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
  /// the routes rather than swum along.
  _River? _findRiver() {
    for (var k = 0; k < 16; k++) {
      final river = _River(math.Random(_mix(_seed, 700 + k)), 480.0 + k * 70);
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
      final (:at, :along, :distance) = route.nearest(base);
      if (distance < reach) {
        reach = distance;
        best = (at: at, route: route, along: along);
      }
    }
    if (best != null) return best;
    final random = math.Random(_mix(_mix(_seed, i), j));
    final nudge = Offset(random.nextDouble() - 0.5, random.nextDouble() - 0.5) * _span * 0.36;
    return (at: base + nudge, route: null, along: 0.0);
  }();

  bool _isAvenue(int line, int first) => (line + first) % 4 == 0;

  /// Lays out the part of town that is in view. Once the town is on screen it only does a
  /// little per frame, so panning never waits. Returns false while there is more to do.
  bool prepare(Size size, Offset origin, double zoom) {
    final scale = scaleAt(zoom);
    final view = Rect.fromLTWH(
      -origin.dx / scale,
      -origin.dy / scale,
      size.width / scale,
      size.height / scale,
    );
    final level = zoom < 12.7
        ? 0
        : zoom < 14.4
        ? 1
        : 2;
    final old = _sheet;
    final covered = old != null && _within(view, old.window);
    if (covered && old.done && old.level >= level && old.window.width < view.width * 3.2) {
      return true;
    }
    final window = covered && !old.done && old.level == level
        ? old.window
        : view.inflate(view.longestSide * 0.14 + 60);
    var budget = old == null ? 1 << 20 : const [160, 24, 4][level];
    final sheet = _Sheet(window, level);
    final spots = _meshesIn(window);
    for (final (i, j) in spots) {
      final mesh = _meshes[(i, j)] ??= _Mesh(this, i, j);
      if (mesh.level < level) {
        if (budget == 0) {
          sheet.done = false;
        } else {
          budget--;
          mesh.build(level);
        }
      }
      sheet.add(mesh);
    }
    for (final route in _routes) {
      if (route.bounds.overlaps(window)) sheet.routes.addPath(route.path, Offset.zero);
    }
    if (_river case final river?) sheet.river = river.within(window);
    sheet.seal();
    _sheet = sheet;
    if (_meshes.length > 1200 || (level == 2 && _meshes.length > 240)) {
      final keep = spots.toSet();
      _meshes.removeWhere((spot, _) => !keep.contains(spot));
    }
    return sheet.done;
  }

  List<(int, int)> _meshesIn(Rect window) {
    final net = [
      for (final p in [window.topLeft, window.topRight, window.bottomLeft, window.bottomRight])
        _turned(p, -_lean) / _span - _shift,
    ];
    final (left, right) = _span1(net.map((p) => p.dx));
    final (top, bottom) = _span1(net.map((p) => p.dy));
    final near = window.inflate(_span * 0.95);
    return [
      for (var j = (top - 0.4).floor(); j <= (bottom + 0.4).floor(); j++)
        for (var i = (left - 0.4).floor(); i <= (right + 0.4).floor(); i++)
          if (near.contains(
            _turned(Offset(i + 0.5 + _shift.dx, j + 0.5 + _shift.dy) * _span, _lean),
          ))
            (i, j),
    ];
  }

  // Painting -----------------------------------------------------------------------------

  void paint(Canvas canvas, Size size, Offset origin, double zoom, MapTones tones) {
    final sheet = _sheet;
    canvas.drawRect(Offset.zero & size, Paint()..color = tones.land);
    if (sheet == null) return;
    final scale = scaleAt(zoom);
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

    final blocks = seen(12.8, 13.6), streets = seen(12.9, 13.7);
    final lanes = seen(14.7, 15.4), houses = seen(15, 15.8), trees = seen(14.4, 15.1);
    canvas
      ..save()
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    fill(sheet.blocks, tones.block, blocks);
    fill(sheet.blocksAlt, tones.blockAlt, blocks);
    fill(sheet.plazas, tones.plaza, blocks);
    fill(sheet.parks, tones.park);
    fill(sheet.gardens, tones.park, blocks);
    line(sheet.walks, tones.street, 3.2, trees * 0.85);
    fill(sheet.lawns, tones.lawn, blocks);
    fill(sheet.beds, tones.plaza, blocks);
    fill(sheet.lakes, tones.water);
    line(sheet.lanes, tones.street, 4.2, lanes);
    line(sheet.streets, tones.street, 7.4, streets);
    if (sheet.river case final river?) {
      fill(river.banks, tones.park);
      fill(river.water, tones.water);
    }
    if (trees > 0 && sheet.ripples.isNotEmpty) {
      canvas.drawRawPoints(
        PointMode.lines,
        sheet.ripples,
        Paint()
          ..color = tones.ripple.withValues(alpha: trees)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3.4,
      );
    }
    line(sheet.mains, tones.street, 11, seen(11.6, 12.6));
    line(sheet.avenues, tones.avenue, 14.5);
    line(sheet.routes, tones.street, 13);
    if (houses > 0) {
      canvas
        ..save()
        ..translate(1.3, 3.2);
      fill(sheet.houses, tones.wall, houses);
      canvas.restore();
      fill(sheet.houses, tones.roof, houses);
    }
    canvas
      ..save()
      ..translate(0.8, 2);
    dots(sheet.trees, tones.treeShade, 13, trees);
    canvas.restore();
    dots(sheet.trees, tones.tree, 12, trees);
    canvas.restore();
  }
}

/// One corner of the net, and where it sits on a route if it was pulled onto one.
typedef _Corner = ({Offset at, _Road? route, double along});

/// Everything in view, merged into a handful of shapes so a frame costs a handful of draws.
final class _Sheet {
  _Sheet(this.window, this.level);

  final Rect window;
  final int level;
  bool done = true;

  final avenues = Path(), mains = Path(), routes = Path(), streets = Path(), lanes = Path();
  final blocks = Path(), blocksAlt = Path(), plazas = Path(), houses = Path();
  final parks = Path(), gardens = Path(), lawns = Path(), beds = Path(), walks = Path();
  final lakes = Path();
  ({Path water, Path banks, List<double> ripples})? river;
  final _trees = <double>[], _ripples = <double>[];
  late final Float32List trees, ripples;

  void add(_Mesh mesh) {
    avenues.addPath(mesh.avenues, Offset.zero);
    mains.addPath(mesh.mains, Offset.zero);
    if (mesh.park case final park?) {
      parks.addPath(park.ground, Offset.zero);
      lakes.addPath(park.lake, Offset.zero);
      if (level > 0) {
        walks.addPath(park.walks, Offset.zero);
        lawns.addPath(park.lawn, Offset.zero);
        beds.addPath(park.bed, Offset.zero);
      }
      if (level > 1) {
        _trees.addAll(park.trees);
        _ripples.addAll(park.ripples);
      }
    }
    if (level > 0) {
      if (mesh.quarter case final quarter?) {
        blocks.addPath(quarter.blocks, Offset.zero);
        blocksAlt.addPath(quarter.blocksAlt, Offset.zero);
        plazas.addPath(quarter.plazas, Offset.zero);
        gardens.addPath(quarter.gardens, Offset.zero);
        streets.addPath(quarter.streets, Offset.zero);
      }
    }
    if (level > 1) {
      if (mesh.homes case final homes?) {
        lanes.addPath(homes.lanes, Offset.zero);
        houses.addPath(homes.houses, Offset.zero);
        _trees.addAll(homes.trees);
      }
    }
  }

  void seal() {
    trees = Float32List.fromList(_trees);
    ripples = Float32List.fromList([..._ripples, if (level > 1) ...?river?.ripples]);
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

typedef _Homes = ({Path lanes, Path houses, List<double> trees});

/// The ground between four main roads. Drawn in more and more detail as people zoom in.
final class _Mesh {
  _Mesh(this.town, this.i, this.j) {
    final a = town._corner(i, j), b = town._corner(i + 1, j);
    final c = town._corner(i + 1, j + 1), d = town._corner(i, j + 1);
    final (across, down) = town._avenues;
    double kerb(int line, int first) =>
        town._isAvenue(line, first) ? Town._avenueKerb : Town._mainKerb;
    plot = _Plot(
      [a.at, b.at, c.at, d.at],
      [kerb(j, across), kerb(i + 1, down), kerb(j + 1, across), kerb(i, down)],
    );
    // Each mesh draws the roads along its top and left, so no road is drawn twice.
    for (final (from, to, wide) in [
      (a, b, town._isAvenue(j, across)),
      (a, d, town._isAvenue(i, down)),
    ]) {
      if (_sameRoad(from, to)) continue;
      (wide ? avenues : mains)
        ..moveTo(from.at.dx, from.at.dy)
        ..lineTo(to.at.dx, to.at.dy);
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
  late final _Plot plot;
  late final List<(Offset, Offset)> legs;
  final avenues = Path(), mains = Path();

  int level = 0;
  _Park? park;
  _Quarter? quarter;
  _Homes? homes;

  math.Random _random(int salt) => math.Random(_mix(_mix(_mix(town._seed, salt), i), j));

  static bool _sameRoad(_Corner a, _Corner b) =>
      a.route != null &&
      identical(a.route, b.route) &&
      (a.along - b.along).abs() < (a.at - b.at).distance * 1.03;

  void build(int to) {
    level = to;
    if (park != null) return;
    if (to > 0) quarter ??= _layBlocks();
    if (to > 1) homes ??= _layHomes(quarter!);
  }

  _Park _layPark() {
    final random = _random(1);
    final edge = plot.inset(8)!;
    final ground = Path(), lake = Path(), walks = Path(), lawn = Path(), bed = Path();
    edge.round(ground, 46);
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
      final from = center + dir * room * 0.78, to = center + dir * room * 1.25;
      walks
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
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

  _Quarter _layBlocks() {
    final random = _random(2);
    final streets = Path();
    var plots = [plot];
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
      _divide(piece, random, 36000, Town._streetKerb, pieces, streets);
    }
    final blocks = Path(), blocksAlt = Path(), plazas = Path(), gardens = Path();
    final built = <_Plot>[], green = <_Plot>[];
    for (final piece in pieces) {
      final block = piece.inset(0);
      final luck = random.nextDouble();
      if (block == null || block.innerRadius < 9) continue;
      if (luck < 0.075 && block.innerRadius > 24) {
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
    final (a, b) = piece.split(from, (to - from) / (to - from).distance, Town._streetKerb);
    if (a == null || b == null || a.innerRadius < 26 || b.innerRadius < 26) return null;
    streets
      ..moveTo(a.cut!.$1.dx, a.cut!.$1.dy)
      ..lineTo(a.cut!.$2.dx, a.cut!.$2.dy);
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
    streets
      ..moveTo(a.cut!.$1.dx, a.cut!.$1.dy)
      ..lineTo(a.cut!.$2.dx, a.cut!.$2.dy);
    _divide(a, random, size, kerb, into, streets);
    _divide(b, random, size, kerb, into, streets);
  }

  _Homes _layHomes(_Quarter quarter) {
    final random = _random(3);
    final lanes = Path(), houses = Path();
    final trees = <double>[];
    for (final block in quarter.built) {
      final lots = <_Plot>[];
      _divide(block, random, 12500, Town._laneKerb, lots, lanes);
      for (final lot in lots) {
        _build(lot, random, houses, trees);
      }
    }
    for (final green in quarter.green) {
      _scatter(green, random, 16, trees);
    }
    _boulevard(trees);
    return (lanes: lanes, houses: houses, trees: trees);
  }

  /// Two rows of houses, back to back, along the longer side of the lot.
  void _build(_Plot lot, math.Random random, Path houses, List<double> trees) {
    final yard = lot.inset(5);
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
        if (random.nextDouble() < 0.1) {
          if (yard.contains(middle)) trees.addAll([middle.dx, middle.dy]);
        } else if (corners.every(yard.contains)) {
          _round(houses, corners, 3.4);
        } else if (yard.contains(middle)) {
          trees.addAll([middle.dx, middle.dy]);
        }
      }
    }
  }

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
  void _boulevard(List<double> trees) {
    final (across, down) = town._avenues;
    for (final (on, a, b) in [
      (town._isAvenue(j, across), plot.corners[0], plot.corners[1]),
      (town._isAvenue(i, down), plot.corners[0], plot.corners[3]),
    ]) {
      if (!on) continue;
      final way = (b - a) / (b - a).distance, side = Offset(-way.dy, way.dx);
      for (var d = 34.0; d < (b - a).distance - 30; d += 30) {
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

/// A real route, in metres.
final class _Road {
  _Road(List<Offset> points) {
    // Bends smaller than a pavement only make the blocks beside the road ragged.
    final kept = _simplify(points, 4);
    legs = [for (var k = 1; k < kept.length; k++) (kept[k - 1], kept[k])];
    path = Path()..addPolygon(kept, false);
    bounds = path.getBounds().inflate(1);
  }

  late final List<(Offset, Offset)> legs;
  late final Path path;
  late final Rect bounds;

  ({Offset at, double along, double distance}) nearest(Offset p) {
    var best = (at: legs.first.$1, along: 0.0, distance: double.infinity);
    var before = 0.0;
    for (final (a, b) in legs) {
      final at = _closest(p, a, b), distance = (at - p).distance;
      if (distance < best.distance) {
        best = (at: at, along: before + (at - a).distance, distance: distance);
      }
      before += (b - a).distance;
    }
    return best;
  }

  Iterable<Offset> every(double metres) sync* {
    for (final (a, b) in legs) {
      final n = math.max(1, ((b - a).distance / metres).round());
      for (var k = 0; k < n; k++) {
        yield Offset.lerp(a, b, k / n)!;
      }
    }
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

  Offset get center => corners.reduce((a, b) => a + b) / corners.length.toDouble();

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
      if ((da >= 0) != (db >= 0)) {
        final edge = Offset.lerp(a, b, da / (da - db))!;
        kept.add(edge);
        kerbs.add(da >= 0 ? kerb : this.kerbs[k]);
        da >= 0 ? out = edge : into = edge;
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

  void round(Path path, double radius) => _round(path, corners, radius);
}

// Small sums ------------------------------------------------------------------------------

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

(double, double) _span1(Iterable<double> values) {
  var least = double.infinity, most = double.negativeInfinity;
  for (final v in values) {
    least = math.min(least, v);
    most = math.max(most, v);
  }
  return (least, most);
}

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
