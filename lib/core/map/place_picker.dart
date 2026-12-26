import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show GeoPoint;

import '../services/haptics.dart';
import '../services/launch.dart';
import '../theme/app_theme.dart';
import '../widgets/motion.dart';
import '../widgets/toast.dart';
import 'drawn_map.dart';
import 'live_map.dart';
import 'map_style.dart';

/// Lets someone show exactly where their door is by moving the map under a pin.
///
/// The pin lifts while the map moves and lands with a bounce. A capsule above it says
/// whether the shop delivers there and flips over as the pin crosses the edge.
///
/// ```dart
/// PlacePicker(
///   start: address?.at ?? shop.at,
///   shop: shop.at,
///   radiusKm: shop.radiusKm,
///   onChanged: (at) => setState(() => _at = at),
/// )
/// ```
class PlacePicker extends StatefulWidget {
  const PlacePicker({
    super.key,
    required this.start,
    required this.shop,
    required this.radiusKm,
    required this.onChanged,
    this.padding = EdgeInsets.zero,
    this.findsMe = true,
  });

  /// Where the pin stands to begin with. Pass a different place later, such as a search
  /// result, and the map flies there.
  final GeoPoint start;
  final GeoPoint shop;

  /// How far from the shop orders are delivered.
  final double radiusKm;

  /// Called each time the pin lands. Not called for [start].
  final ValueChanged<GeoPoint> onChanged;

  /// The part of the map covered by bars and sheets. The pin stands in the middle of what
  /// is left.
  final EdgeInsets padding;

  /// Offers to fly to where this phone is. Pointless for a door that somebody describes on the
  /// phone.
  final bool findsMe;

  @override
  State<PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends State<PlacePicker> with TickerProviderStateMixin {
  final _map = MapController();
  late final _mover = MapMover(vsync: this, map: _map);
  final _street = ValueNotifier(false);
  final _lifted = ValueNotifier(false);
  late final ValueNotifier<bool> _inside;

  /// The drawn town is laid out around the first place and stays as it is.
  late final GeoPoint _first;

  /// The place under the pin.
  late GeoPoint _spot;
  late MapPlane _plane;
  ({GeoPoint at, double accuracy})? _me;
  Timer? _settle;
  int _fingers = 0;
  bool _finding = false;
  Size _size = Size.zero;
  LatLng? _opening;

  static const _startZoom = 16.2;

  bool _delivers(GeoPoint at) => widget.shop.kmTo(at) <= widget.radiusKm;

  /// Where on the screen the tip of the pin is.
  Offset _tipIn(Size size) =>
      widget.padding.deflateRect(Offset.zero & size).center + const Offset(0, 24);

  @override
  void initState() {
    super.initState();
    _spot = _first = widget.start;
    _plane = MapPlane(widget.shop);
    _inside = ValueNotifier(_delivers(_spot));
  }

  @override
  void didUpdateWidget(PlacePicker old) {
    super.didUpdateWidget(old);
    if (old.shop != widget.shop) _plane = MapPlane(widget.shop);
    _inside.value = _delivers(_spot);
    final moved = old.start != widget.start && widget.start != _spot;
    if (!moved && old.padding == widget.padding) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (moved) return _flyTo(widget.start);
      // Keeps the chosen place under the pin while a sheet opens or closes.
      final zoom = _map.camera.zoom;
      _mover.stop();
      _map.move(_centerFor(_spot, zoom), zoom);
    });
  }

  @override
  void dispose() {
    _settle?.cancel();
    _mover.dispose();
    _map.dispose();
    _street.dispose();
    _lifted.dispose();
    _inside.dispose();
    super.dispose();
  }

  /// The camera that puts [at] under the pin.
  LatLng _centerFor(GeoPoint at, double zoom) {
    final aside = (_tipIn(_size) - _size.center(Offset.zero)) / _plane.scaleAt(zoom);
    final center = _plane.from(_plane.at(at) - aside);
    return LatLng(center.lat, center.lng);
  }

  /// Lifts the pin, takes it to [at] and sets it down there.
  void _flyTo(GeoPoint at, {double? zoom, Duration duration = Motion.scene, VoidCallback? then}) {
    final height = zoom ?? _map.camera.zoom;
    _settle?.cancel();
    _lifted.value = true;
    _mover.go(
      _centerFor(at, height),
      height,
      duration: duration,
      jump: Motion.reduced(context),
      then: () {
        _lifted.value = false;
        Haptics.tap();
        then?.call();
      },
    );
  }

  void _onMoved(MapCamera camera, bool byHand) {
    final at = camera.screenOffsetToLatLng(_tipIn(camera.nonRotatedSize));
    _spot = GeoPoint(at.latitude, at.longitude);
    final inside = _delivers(_spot);
    if (inside != _inside.value) {
      _inside.value = inside;
      Haptics.tick();
    }
    if (!byHand) return;
    _mover.stop();
    _lifted.value = true;
    _wait();
  }

  /// Lands once the map has been still for a moment with no finger on it.
  void _wait() {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 100), () {
      if (_fingers == 0) _land();
    });
  }

  void _land() {
    if (!_lifted.value) return;
    _lifted.value = false;
    Haptics.tap();
    widget.onChanged(_spot);
  }

  void _onDown(PointerDownEvent _, LatLng _) {
    _fingers++;
    // A touch catches the map in the middle of a flight.
    _mover.stop();
  }

  void _onUp(PointerEvent _, LatLng _) {
    if (_fingers > 0) _fingers--;
    if (_fingers == 0 && _lifted.value) _wait();
  }

  // Finding the person -------------------------------------------------------------------

  Future<void> _locate() async {
    if (_finding) return;
    setState(() => _finding = true);
    try {
      final here = await _whereAmI();
      if (here == null || !mounted) return;
      final at = GeoPoint(here.latitude, here.longitude);
      setState(() => _me = (at: at, accuracy: here.accuracy));
      _flyTo(
        at,
        zoom: math.max(_map.camera.zoom, 16.5),
        duration: at.kmTo(_spot) < 0.15 ? Motion.slow : Motion.scene,
        then: () => widget.onChanged(_spot),
      );
      if (here.accuracy > 120) {
        _say(
          'This is only roughly where you are. Move the map to your door.',
          icon: Icons.location_searching_rounded,
        );
      }
    } finally {
      if (mounted) setState(() => _finding = false);
    }
  }

  /// Asks the phone. When it cannot tell, says why and what to do about it.
  Future<Position?> _whereAmI() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _say(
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
          _say('We need your permission to find you. You can also move the map to your door.');
          return null;
        case LocationPermission.deniedForever:
          _say(
            'Location is blocked for this app.',
            action: 'Settings',
            onAction: () => mounted ? Launch.settings(context).ignore() : null,
          );
          return null;
        case LocationPermission.whileInUse || LocationPermission.always:
          return await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(timeLimit: Duration(seconds: 12)),
          );
      }
    } on LocationServiceDisabledException {
      _say('Location was turned off. Turn it on and try again.');
    } on PermissionRequestInProgressException {
      // The phone is already asking. The answer brings the person back here.
    } on Object {
      final last = await _lastSeen();
      if (last != null) return last;
      _say('We could not find you. Try again, or move the map to your door.');
    }
    return null;
  }

  static Future<Position?> _lastSeen() async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      final fresh =
          last != null && DateTime.now().difference(last.timestamp) < const Duration(minutes: 5);
      return fresh ? last : null;
    } on Object {
      return null;
    }
  }

  void _say(
    String message, {
    IconData icon = Icons.location_off_rounded,
    String? action,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    Toast.show(
      context,
      message,
      tone: Tone.warn,
      icon: icon,
      action: action,
      onAction: onAction,
      stay: const Duration(seconds: 5),
    );
  }

  /// For people who cannot drag a map: moves the pin a short way in one direction.
  void _nudge(Offset way) => _flyTo(
    _plane.from(_plane.at(_spot) + way * 50),
    duration: Motion.base,
    then: () => widget.onChanged(_spot),
  );

  late final _nudges = {
    for (final (name, way) in const [
      ('north', Offset(0, -1)),
      ('south', Offset(0, 1)),
      ('east', Offset(1, 0)),
      ('west', Offset(-1, 0)),
    ])
      CustomSemanticsAction(label: 'Move the pin 50 metres $name'): () => _nudge(way),
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _size = box.biggest;
      final pal = context.pal, tip = _tipIn(_size);
      return Stack(
        children: [
          Semantics(
            container: true,
            label: 'Map for choosing a place',
            customSemanticsActions: _nudges,
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _opening ??= _centerFor(widget.start, _startZoom),
                initialZoom: _startZoom,
                minZoom: MapStyle.minZoom,
                maxZoom: MapStyle.maxZoom,
                backgroundColor: MapTones.of(pal).land,
                backgroundGridOptions: null,
                interactionOptions: MapStyle.touch,
                onPositionChanged: _onMoved,
                onPointerDown: _onDown,
                onPointerUp: _onUp,
                onPointerCancel: _onUp,
              ),
              children: [
                MapGround(area: widget.shop, street: _street, places: [_first]),
                _Area(plane: _plane, radius: widget.radiusKm * 1000),
                if (_me case (:final at, :final accuracy)) _Me(_plane, _plane.at(at), accuracy),
                MapSpots(
                  plane: _plane,
                  spots: [(at: () => Offset.zero, hold: MapPin.tipOf)],
                  children: [
                    MapPin(
                      icon: Icons.local_pharmacy_rounded,
                      head: pal.primary,
                      ink: pal.onPrimary,
                      tip: pal.accent,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            left: widget.padding.left + 12,
            right: widget.padding.right + 12,
            bottom: _size.height - tip.dy - MapPin.foot,
            child: IgnorePointer(
              child: _Chosen(lifted: _lifted, inside: _inside),
            ),
          ),
          MapFooter(
            street: _street,
            padding: widget.padding,
            button: widget.findsMe
                ? MapPill(
                    icon: Icons.my_location_rounded,
                    label: 'Use my location',
                    busy: _finding,
                    onTap: _locate,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      );
    },
  );
}

/// The delivery area: clear inside, misty outside, with capsules marking the edge.
class _Area extends StatelessWidget {
  const _Area({required this.plane, required this.radius});

  final MapPlane plane;

  /// In metres.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), pal = context.pal;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _AreaPainter(
            center: plane.originIn(camera),
            radius: radius * plane.scaleAt(camera.zoom),
            mist: MapTones.of(pal).land.withValues(alpha: 0.62),
            edge: pal.primary,
          ),
        ),
      ),
    );
  }
}

class _AreaPainter extends CustomPainter {
  const _AreaPainter({
    required this.center,
    required this.radius,
    required this.mist,
    required this.edge,
  });

  final Offset center;
  final double radius;
  final Color mist, edge;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size, circle = Rect.fromCircle(center: center, radius: radius);
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(screen)
          ..addOval(circle),
        Paint()..color = mist,
      )
      ..drawOval(circle, Paint()..color = edge.withValues(alpha: 0.05));
    // Doubles or halves with the zoom, so in between the capsules stay put on the ground.
    final count = math.pow(2, (math.log(2 * math.pi * radius / 22) / math.ln2).round());
    final step = 2 * math.pi / count;
    // Only the part of the edge that can be on screen.
    final away = screen.center - center, reach = screen.longestSide;
    final wide = away.distance > reach ? math.asin(reach / away.distance) : math.pi;
    final first = ((away.direction - wide) / step).floor(), dashes = (2 * wide / step).ceil();
    final points = <double>[];
    for (var k = first; k < first + dashes; k++) {
      final a = center + Offset.fromDirection((k - 0.2) * step, radius);
      final b = center + Offset.fromDirection((k + 0.2) * step, radius);
      points.addAll([a.dx, a.dy, b.dx, b.dy]);
    }
    canvas.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(points),
      Paint()
        ..color = edge.withValues(alpha: 0.6)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4.5,
    );
  }

  @override
  bool shouldRepaint(_AreaPainter old) =>
      center != old.center || radius != old.radius || mist != old.mist || edge != old.edge;
}

/// A dot where the phone says the person is, to line the pin up with.
class _Me extends StatelessWidget {
  const _Me(this.plane, this.at, this.accuracy);

  final MapPlane plane;

  /// In metres, like [accuracy].
  final Offset at;
  final double accuracy;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), scale = plane.scaleAt(camera.zoom);
    return IgnorePointer(
      child: Springy(
        from: 0,
        target: 1,
        spring: Motion.bouncy,
        builder: (context, size, _) => CustomPaint(
          size: Size.infinite,
          painter: _MePainter(
            at: plane.originIn(camera) + at * scale,
            halo: math.max(16, math.min(accuracy, 400) * scale) * size,
            size: size,
            color: context.pal.info,
            ring: context.pal.surface,
          ),
        ),
      ),
    );
  }
}

class _MePainter extends CustomPainter {
  const _MePainter({
    required this.at,
    required this.halo,
    required this.size,
    required this.color,
    required this.ring,
  });

  final Offset at;
  final double halo, size;
  final Color color, ring;

  @override
  void paint(Canvas canvas, Size _) => canvas
    ..drawCircle(at, halo, Paint()..color = color.withValues(alpha: 0.14))
    ..drawCircle(at, 9 * size, Paint()..color = ring)
    ..drawCircle(at, 6 * size, Paint()..color = color);

  @override
  bool shouldRepaint(_MePainter old) =>
      at != old.at || halo != old.halo || color != old.color || ring != old.ring;
}

/// The pin in the middle, with the verdict standing on its head.
class _Chosen extends StatelessWidget {
  const _Chosen({required this.lifted, required this.inside});

  final ValueNotifier<bool> lifted, inside;

  static const _rise = 16.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return ListenableBuilder(
      listenable: Listenable.merge([lifted, inside]),
      builder: (context, _) => Springy(
        target: lifted.value ? 1 : 0,
        // Up quickly under the finger, down with a bounce.
        spring: lifted.value ? Motion.snappy : Motion.bouncy,
        builder: (context, up, _) => Springy(
          target: inside.value ? 0 : 1,
          spring: Motion.bouncy,
          builder: (context, over, _) {
            final lift = math.max(0.0, up) * _rise, squash = math.max(0.0, -up) * 1.4;
            final grey = over.clamp(0.0, 1.0);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.translate(
                  offset: Offset(0, -lift + squash * 40),
                  child: _Verdict(over: over),
                ),
                const SizedBox(height: 2),
                MapPin(
                  icon: Icons.home_rounded,
                  head: Color.lerp(pal.accent, pal.muted, grey)!,
                  ink: Color.lerp(pal.onAccent, pal.surface, grey)!,
                  tip: Color.lerp(pal.primary, Color.lerp(pal.muted, pal.surface, 0.45), grey)!,
                  lift: lift,
                  squash: squash,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A capsule with a yes on one side and a no on the other. [over] turns it, 0 to 1.
class _Verdict extends StatelessWidget {
  const _Verdict({required this.over});

  final double over;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, still = Motion.reduced(context);
    final back = over > 0.5;
    final face = back
        ? _face(
            context,
            'Outside our delivery area',
            Icons.close_rounded,
            pal.badSoft,
            pal.bad,
            pal.bad,
            pal.badSoft,
          )
        : _face(
            context,
            'We deliver here',
            Icons.check_rounded,
            pal.primary,
            pal.onPrimary,
            pal.accent,
            pal.onAccent,
          );
    return Semantics(
      // Only this is said as it changes, and not all of the page around the map.
      container: true,
      liveRegion: true,
      child: still
          ? face
          : Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.004)
                ..rotateX(math.pi * (back ? over - 1 : over)),
              child: face,
            ),
    );
  }

  Widget _face(
    BuildContext context,
    String words,
    IconData icon,
    Color body,
    Color ink,
    Color cap,
    Color capInk,
  ) => ClipPath(
    clipper: const ShapeBorderClipper(shape: StadiumBorder()),
    child: ColoredBox(
      color: body,
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: cap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(11, 9, 8, 9),
                child: Icon(icon, size: 18, color: capInk),
              ),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 16, 9),
                child: Text(
                  words,
                  textAlign: TextAlign.center,
                  style: context.text.labelMedium!.copyWith(color: ink),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
