import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show GeoPoint;

import '../../../core/kit.dart';
import 'delivery_area.dart';

/// A map that moves under the pin of the shop. The pin is in the air while the map moves and
/// lands with a bounce. As long as nobody knows the place, it hovers over a town in the mist.
class PinMap extends StatefulWidget {
  const PinMap({
    super.key,
    required this.start,
    required this.radiusKm,
    required this.onMoved,
    this.padding = EdgeInsets.zero,
    this.button,
  });

  /// Where the map opens, if that is known. Later on [PinMapState.flyTo] moves it.
  final GeoPoint? start;
  final double radiusKm;

  /// Hears where the pin is going to stand, before it gets there.
  final ValueChanged<GeoPoint> onMoved;

  /// The part of the map that is covered.
  final EdgeInsets padding;
  final Widget? button;

  @override
  State<PinMap> createState() => PinMapState();
}

/// Moves the map and the pin. It is public, so that a page can call [flyTo] through a
/// [GlobalKey].
class PinMapState extends State<PinMap> with TickerProviderStateMixin {
  final _map = MapController();
  late final _mover = MapMover(vsync: this, map: _map);

  /// Whether real streets show instead of the drawn town, and whether the pin is in the air.
  final _street = ValueNotifier(false), _up = ValueNotifier(true);

  /// The drawn town is laid out around this place.
  late GeoPoint? _town = widget.start;

  /// Where the pin stands, or is going to.
  late GeoPoint? _spot = widget.start;

  /// Whether the map has been on the screen. It cannot fly before that.
  bool _there = false;
  Timer? _settle;
  int _fingers = 0;

  /// Close enough to tell one door from the next.
  static const _near = 16.5, _far = _near - 1.5;

  static LatLng _on(GeoPoint at) => LatLng(at.lat, at.lng);

  @override
  void initState() {
    super.initState();
    if (_spot != null) _flyWhenThere();
  }

  @override
  void dispose() {
    _settle?.cancel();
    _mover.dispose();
    _map.dispose();
    _street.dispose();
    _up.dispose();
    super.dispose();
  }

  /// Lifts the pin, takes it to [place] and sets it down there.
  void flyTo(GeoPoint place, {Duration duration = Motion.scene}) {
    _settle?.cancel();
    _up.value = true;
    final from = _spot;
    _tell(place);
    if (!_there) {
      setState(() => _town = place);
      if (from == null) _flyWhenThere();
      return;
    }
    // Between two towns there is nothing to see, so it goes on right above the place.
    if (from!.kmTo(place) > 20) {
      setState(() => _town = place);
      _map.move(_on(place), _far);
    }
    _mover.go(
      _on(place),
      math.max(_map.camera.zoom, _near),
      duration: duration,
      jump: Motion.reduced(context),
      then: _land,
    );
  }

  /// Opens the map and sets the pin down on it, wherever that is by then.
  void _flyWhenThere() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    _there = true;
    flyTo(_spot!);
  });

  void _tell(GeoPoint spot) {
    _spot = spot;
    widget.onMoved(spot);
  }

  void _land() {
    if (!_up.value) return;
    _up.value = false;
    Haptics.tap();
  }

  void _tellMiddle(MapCamera camera) =>
      _tell(GeoPoint(camera.center.latitude, camera.center.longitude));

  void _onMoved(MapCamera camera, bool byHand) {
    if (!byHand) return;
    _mover.stop();
    _tellMiddle(camera);
    _up.value = true;
    _wait();
  }

  /// Lands once the map has been still for a moment with no finger on it.
  void _wait() {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 100), () => _fingers == 0 ? _land() : null);
  }

  void _onDown(PointerDownEvent _, LatLng _) {
    _fingers++;
    if (!_mover.moving) return;
    // A touch catches the map in the middle of a flight, and the pin stays there.
    _mover.stop();
    _tellMiddle(_map.camera);
  }

  void _onUp(PointerEvent _, LatLng _) {
    _fingers = math.max(0, _fingers - 1);
    if (_fingers == 0 && _up.value) _wait();
  }

  void _nudge(Offset way) {
    if (_spot case final spot?) flyTo(MapPlane(spot).from(way), duration: Motion.base);
  }

  /// For people who cannot drag a map.
  late final _nudges = {
    for (final (name, way) in const [
      ('north', Offset(0, -50)),
      ('south', Offset(0, 50)),
      ('east', Offset(50, 0)),
      ('west', Offset(-50, 0)),
    ])
      CustomSemanticsAction(label: 'Move the shop 50 metres $name'): () => _nudge(way),
  };

  @override
  Widget build(BuildContext context) {
    final town = _town;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
          layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
          child: town == null
              ? const _Somewhere()
              : KeyedSubtree(key: const ValueKey('map'), child: _ground(town)),
        ),
        IgnorePointer(
          child: RepaintBoundary(
            child: ValueListenableBuilder(
              valueListenable: _up,
              builder: (context, up, _) => Center(
                child: Transform.translate(
                  // Its tip is what stands in the middle.
                  offset: Offset(0, MapPin.foot - MapPinPainter.size.height / 2),
                  child: ShopPin(looking: town == null, up: up),
                ),
              ),
            ),
          ),
        ),
        if (town != null)
          MapFooter(street: _street, padding: widget.padding, button: widget.button),
      ],
    );
  }

  Widget _ground(GeoPoint town) => Semantics(
    container: true,
    label: 'Map with the shop in the middle',
    customSemanticsActions: _nudges,
    child: FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: _on(town),
        initialZoom: _far,
        minZoom: MapStyle.minZoom,
        maxZoom: MapStyle.maxZoom,
        backgroundColor: MapTones.of(context.pal).land,
        backgroundGridOptions: null,
        interactionOptions: MapStyle.touch,
        onPositionChanged: _onMoved,
        onPointerDown: _onDown,
        onPointerUp: _onUp,
        onPointerCancel: _onUp,
      ),
      children: [
        MapGround(area: town, street: _street),
        IgnorePointer(child: ReachRing(radius: widget.radiusKm * 1000)),
      ],
    ),
  );
}

/// The pin of the shop. It sways while it is [looking] for its place, hangs in the air while
/// it is [up], and comes down with a bounce.
class ShopPin extends StatelessWidget {
  const ShopPin({super.key, this.looking = false, this.up = true});

  final bool looking, up;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Ambient(
      playing: looking,
      builder: (context, seconds, _) => Springy(
        target: looking ? 1 : 0,
        builder: (context, sway, _) => Springy(
          target: up ? 1 : 0,
          spring: up ? Motion.snappy : Motion.bouncy,
          builder: (context, t, _) => Transform.translate(
            offset: Offset(math.sin(seconds * 0.9) * 24, math.cos(seconds * 1.3) * 6 - 6) * sway,
            child: MapPin(
              icon: Icons.local_pharmacy_rounded,
              head: pal.primary,
              ink: pal.onPrimary,
              tip: pal.accent,
              lift: math.max(0, t) * (16 + 4 * math.sin(seconds * 2.4) * sway),
              squash: math.max(0, -t) * 1.4,
            ),
          ),
        ),
      ),
    );
  }
}

/// Stands where the map will be while the shop has no place on it yet.
class NotOnMap extends StatelessWidget {
  const NotOnMap({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: Corner.medium,
    child: Stack(
      children: [
        const Positioned.fill(child: _Somewhere()),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 34, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const RepaintBoundary(child: Center(child: ShopPin(looking: true))),
              const SizedBox(height: Gap.m),
              Text(
                'Where is the shop?',
                textAlign: TextAlign.center,
                style: context.text.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                'Nobody can order until it is on the map.',
                textAlign: TextAlign.center,
                style: context.text.bodySmall!.copyWith(color: context.pal.ink),
              ),
              const SizedBox(height: Gap.l),
              CapsuleButton(
                label: 'Put it on the map',
                icon: Icons.add_location_alt_rounded,
                onPressed: onTap,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A town in the mist, which could be any.
class _Somewhere extends StatelessWidget {
  const _Somewhere();

  static const _anywhere = GeoPoint(12.9716, 77.5946);

  @override
  Widget build(BuildContext context) {
    final land = MapTones.of(context.pal).land;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            FlutterMap(
              options: MapOptions(
                initialCenter: LatLng(_anywhere.lat, _anywhere.lng),
                initialZoom: 15,
                backgroundColor: land,
                backgroundGridOptions: null,
                interactionOptions: stillMap,
              ),
              children: const [DrawnMap(area: _anywhere)],
            ),
            ColoredBox(color: land.withValues(alpha: 0.6)),
          ],
        ),
      ),
    );
  }
}
