import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import 'delivery_area.dart';
import 'places.dart';

/// Asks where the shop stands. The ground moves under its pin, and the delivery area comes
/// along. Completes with null when nothing was chosen.
Future<GeoPoint?> pickShopPlace(BuildContext context, ShopSettings shop) => showAppSheet<GeoPoint>(
  context,
  title: 'Where is the shop?',
  tall: true,
  builder: (_) => _ShopPlace(start: shop.at.isSomewhere ? shop.at : null, radiusKm: shop.radiusKm),
);

class _ShopPlace extends StatefulWidget {
  const _ShopPlace({required this.start, required this.radiusKm});

  final GeoPoint? start;
  final double radiusKm;

  @override
  State<_ShopPlace> createState() => _ShopPlaceState();
}

class _ShopPlaceState extends State<_ShopPlace> {
  final _map = GlobalKey<_PinMapState>(), _form = GlobalKey<FormState>();

  /// Where the map opens. Null as long as nobody knows where to begin.
  late GeoPoint? _first = widget.start;

  /// The spot under the pin.
  late GeoPoint? _spot = widget.start;
  bool _finding = false;

  /// Somebody who is not at the shop takes its place from another map.
  bool _pasting = false;

  void _goTo(GeoPoint place) {
    _spot = place;
    final map = _map.currentState;
    map == null ? setState(() => _first = place) : map.flyTo(place);
  }

  Future<void> _findMe() async {
    if (_finding) return;
    setState(() => _finding = true);
    final here = await whereAmI(context);
    if (!mounted) return;
    setState(() => _finding = false);
    if (here != null) _goTo(here);
  }

  void _pasted(String text) {
    if (placeIn(text) case final place?) _goTo(place);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // With the keyboard open there is only room for the map and what is being typed. Every
      // piece keeps its number in the column, so the field keeps the keyboard.
      final tight = box.maxHeight < 430, first = _first;
      return MediaQuery.withClampedTextScaling(
        maxScaleFactor: tight ? 1.3 : double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Visibility(
              visible: !tight,
              child: Padding(
                padding: const EdgeInsets.only(bottom: Gap.m),
                child: Text(
                  first == null
                      ? 'Stand in the shop, and let the phone find it.'
                      : 'Move the map until the pin stands at the door. Riders start from here.',
                  style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                ),
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: Corner.medium,
                child: first == null
                    ? const Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(child: _Somewhere()),
                          _LookingPin(),
                        ],
                      )
                    : _PinMap(
                        key: _map,
                        first: first,
                        radiusKm: widget.radiusKm,
                        onMoved: (spot) => _spot = spot,
                        button: tight
                            ? null
                            : MapPill(
                                icon: Icons.my_location_rounded,
                                label: 'Use my location',
                                busy: _finding,
                                onTap: _findMe,
                              ),
                      ),
              ),
            ),
            Unfold(child: _pasting ? _paste() : null),
            Visibility(
              visible: !tight && !_pasting,
              child: Pressable(
                onTap: () => setState(() => _pasting = true),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(
                    child: Text(
                      'Not there? Take it from another map',
                      textAlign: TextAlign.center,
                      style: context.text.labelMedium!.copyWith(color: context.pal.primaryText),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: _pasting ? Gap.m : Gap.xs),
            first == null
                ? CapsuleButton(
                    key: const ValueKey('find'),
                    label: 'Use my location',
                    icon: Icons.my_location_rounded,
                    celebrate: false,
                    onPressed: _findMe,
                  )
                : CapsuleButton(
                    key: const ValueKey('here'),
                    label: 'The shop is here',
                    onPressed: () => Navigator.pop(context, _spot),
                  ),
          ],
        ),
      );
    },
  );

  Widget _paste() => Padding(
    padding: const EdgeInsets.only(top: Gap.m),
    child: Form(
      key: _form,
      child: AppField(
        label: 'Coordinates or a link',
        helper: 'From another map app, like 12.9716, 77.5946',
        icon: Icons.content_paste_rounded,
        autofocus: true,
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.done,
        validator: (text) => placeIn(text!) == null
            ? 'There is no place in it. Copy the coordinates, like 12.9716, 77.5946.'
            : null,
        onChanged: _pasted,
        onSubmitted: (_) => checkForm(_form),
      ),
    ),
  );
}

/// A map that moves under the pin of the shop. The pin is in the air while the map moves,
/// and lands with a bounce.
class _PinMap extends StatefulWidget {
  const _PinMap({
    super.key,
    required this.first,
    required this.radiusKm,
    required this.onMoved,
    this.button,
  });

  final GeoPoint first;
  final double radiusKm;

  /// Hears of every spot that comes under the pin.
  final ValueChanged<GeoPoint> onMoved;
  final Widget? button;

  @override
  State<_PinMap> createState() => _PinMapState();
}

class _PinMapState extends State<_PinMap> with TickerProviderStateMixin {
  final _map = MapController();
  late final _mover = MapMover(vsync: this, map: _map);
  final _street = ValueNotifier(false), _up = ValueNotifier(true);

  /// The drawn town is laid out around this place.
  late GeoPoint _town = widget.first;
  late GeoPoint _spot = widget.first;
  Timer? _settle;
  int _fingers = 0;

  /// Close enough to tell one door from the next.
  static const _near = 16.5, _far = _near - 1.5;

  static LatLng _on(GeoPoint at) => LatLng(at.lat, at.lng);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? flyTo(_spot) : null);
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
    // Between two towns there is nothing to see, so it goes on right above the place.
    if (_spot.kmTo(place) > 20) {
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

  void _land() {
    if (!_up.value) return;
    _up.value = false;
    Haptics.tap();
  }

  void _onMoved(MapCamera camera, bool byHand) {
    _spot = GeoPoint(camera.center.latitude, camera.center.longitude);
    widget.onMoved(_spot);
    if (!byHand) return;
    _mover.stop();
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
    // A touch catches the map in the middle of a flight.
    _mover.stop();
  }

  void _onUp(PointerEvent _, LatLng _) {
    _fingers = math.max(0, _fingers - 1);
    if (_fingers == 0 && _up.value) _wait();
  }

  /// For people who cannot drag a map.
  late final _nudges = {
    for (final (name, way) in const [
      ('north', Offset(0, -50)),
      ('south', Offset(0, 50)),
      ('east', Offset(50, 0)),
      ('west', Offset(-50, 0)),
    ])
      CustomSemanticsAction(label: 'Move the shop 50 metres $name'): () =>
          flyTo(MapPlane(_spot).from(way), duration: Motion.base),
  };

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          container: true,
          label: 'Map with the shop in the middle',
          customSemanticsActions: _nudges,
          child: FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _on(widget.first),
              initialZoom: _far,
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
              MapGround(area: _town, street: _street),
              IgnorePointer(child: ReachRing(radius: widget.radiusKm * 1000)),
            ],
          ),
        ),
        IgnorePointer(
          child: Center(
            // Its tip is what stands in the middle.
            child: Transform.translate(
              offset: Offset(0, MapPin.foot - MapPinPainter.size.height / 2),
              child: ValueListenableBuilder(
                valueListenable: _up,
                builder: (context, up, _) => Springy(
                  from: 1,
                  target: up ? 1 : 0,
                  spring: up ? Motion.snappy : Motion.bouncy,
                  builder: (context, t, _) =>
                      _ShopPin(lift: math.max(0, t) * 18, squash: math.max(0, -t) * 1.4),
                ),
              ),
            ),
          ),
        ),
        MapFooter(street: _street, button: widget.button),
      ],
    );
  }
}

class _ShopPin extends StatelessWidget {
  const _ShopPin({this.lift = 0, this.squash = 0});

  final double lift, squash;

  @override
  Widget build(BuildContext context) => MapPin(
    icon: Icons.local_pharmacy_rounded,
    head: context.pal.primary,
    ink: context.pal.onPrimary,
    tip: context.pal.accent,
    lift: lift,
    squash: squash,
  );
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
              const Center(child: _LookingPin()),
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

/// Hovers from side to side, as if it looked for the right spot.
class _LookingPin extends StatelessWidget {
  const _LookingPin();

  @override
  Widget build(BuildContext context) => Ambient(
    builder: (context, seconds, _) => Transform.translate(
      offset: Offset(math.sin(seconds * 0.9) * 24, math.cos(seconds * 1.3) * 6 - 6),
      child: _ShopPin(lift: 11 + 5 * math.sin(seconds * 2.4)),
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
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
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
