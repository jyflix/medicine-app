import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

// The area the shop delivers to, on a map and in words. The doors of the last 30 days show what
// a larger or a smaller area would change.

/// The doors that orders went to in the last 30 days, one for each order.
final recentDoorsProvider = Provider.autoDispose.family<List<GeoPoint>, DateTime>((ref, today) {
  final since = DateTime(today.year, today.month, today.day - 30);
  return [
    for (final o in ref.watch(ordersProvider))
      if (!o.status.isFailed && !o.createdAt.isBefore(since)) ?o.address?.at,
  ];
});

/// Says what an area of [radiusKm] around [shop] means for the orders of late.
String reachWords(GeoPoint shop, double radiusKm, List<GeoPoint> doors) {
  final out = doors.where((door) => shop.kmTo(door) > radiusKm).length;
  if (doors.isEmpty) return 'Nobody outside this area can order.';
  if (out == 0) return 'Every order of the last 30 days came from inside it.';
  return out == doors.length
      ? 'All orders of the last 30 days came from farther away.'
      : '$out of ${doors.length} orders of the last 30 days came from farther away.';
}

/// "8 km", "2.5 km".
String kmWords(double km) =>
    '${km == km.roundToDouble() ? km.round() : double.parse(km.toStringAsFixed(1))} km';

/// A small map of everywhere the shop delivers to. The area grows and shrinks with
/// [radiusKm], the doors it reaches light up, and the map steps back when it needs room.
class DeliveryArea extends StatefulWidget {
  const DeliveryArea({
    super.key,
    required this.shop,
    required this.radiusKm,
    this.doors = const [],
  });

  final GeoPoint shop;
  final double radiusKm;
  final List<GeoPoint> doors;

  @override
  State<DeliveryArea> createState() => _DeliveryAreaState();
}

class _DeliveryAreaState extends State<DeliveryArea> with SingleTickerProviderStateMixin {
  final _map = MapController();
  late final _mover = MapMover(vsync: this, map: _map);
  final _street = ValueNotifier(false);
  late MapPlane _plane = MapPlane(widget.shop);
  Size _size = Size.zero;

  /// Farther out than this the streets are too many to draw, and too small to see.
  static const _leastZoom = 10.4;

  LatLng get _center => LatLng(widget.shop.lat, widget.shop.lng);

  /// The camera that shows the whole area with a little room around it.
  double _zoomFor(double km) => _plane.zoomFor((_size.shortestSide / 2 - 18) / (km * 1000));

  @override
  void didUpdateWidget(DeliveryArea old) {
    super.didUpdateWidget(old);
    if (old.shop != widget.shop) _plane = MapPlane(widget.shop);
    if (old.shop == widget.shop && old.radiusKm == widget.radiusKm) return;
    // On a long way there is nothing to see but sea and hills.
    final far = old.shop.kmTo(widget.shop) > 2 * widget.radiusKm;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _mover.go(
        _center,
        _zoomFor(widget.radiusKm),
        duration: Motion.scene,
        curve: Motion.out,
        jump: far || Motion.reduced(context),
      );
    });
  }

  @override
  void dispose() {
    _mover.dispose();
    _map.dispose();
    _street.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Map of the delivery area, ${kmWords(widget.radiusKm)} around the shop',
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          _size = box.biggest;
          final pal = context.pal;
          final doors = [for (final door in widget.doors) _plane.at(door)];
          return Springy(
            target: widget.radiusKm,
            builder: (context, km, _) => Stack(
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: _center,
                    initialZoom: _zoomFor(widget.radiusKm),
                    minZoom: 2,
                    maxZoom: MapStyle.maxZoom,
                    backgroundColor: MapTones.of(pal).land,
                    backgroundGridOptions: null,
                    // It scrolls with the page. The slider is what changes it.
                    interactionOptions: stillMap,
                  ),
                  children: [
                    if (_zoomFor(widget.radiusKm) > _leastZoom)
                      MapGround(area: widget.shop, street: _street),
                    ReachRing(plane: _plane, radius: math.max(0.1, km) * 1000, doors: doors),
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
                MapFooter(street: _street),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// For a map that is only looked at. It leaves the keyboard to the fields around it too.
const stillMap = InteractionOptions(
  flags: InteractiveFlag.none,
  keyboardOptions: KeyboardOptions.disabled(),
);

/// The delivery area on a map: clear inside, misty outside, with capsules marking the edge.
class ReachRing extends StatelessWidget {
  const ReachRing({super.key, this.plane, required this.radius, this.doors = const []});

  /// The ground around the shop. Without it the shop is wherever the middle of the map is.
  final MapPlane? plane;

  /// In metres, like [doors].
  final double radius;
  final List<Offset> doors;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), pal = context.pal;
    final middle = camera.center;
    final plane = this.plane ?? MapPlane(GeoPoint(middle.latitude, middle.longitude));
    final scale = plane.scaleAt(camera.zoom);
    return CustomPaint(
      size: Size.infinite,
      painter: _ReachPainter(
        center: plane.originIn(camera),
        radius: radius * scale,
        doors: doors,
        scale: scale,
        pal: pal,
        mist: MapTones.of(pal).land.withValues(alpha: 0.62),
      ),
    );
  }
}

class _ReachPainter extends CustomPainter {
  const _ReachPainter({
    required this.center,
    required this.radius,
    required this.doors,
    required this.scale,
    required this.pal,
    required this.mist,
  });

  final Offset center;
  final double radius, scale;
  final List<Offset> doors;
  final Pal pal;
  final Color mist;

  @override
  void paint(Canvas canvas, Size size) {
    final circle = Rect.fromCircle(center: center, radius: radius), edge = pal.primary;
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addOval(circle),
        Paint()..color = mist,
      )
      ..drawOval(circle, Paint()..color = edge.withValues(alpha: 0.07));
    // Close up the edge is far outside of the picture.
    if (radius > size.longestSide * 1.5) return;

    // Doubles or halves with the size, so in between the capsules only slide apart.
    final count = math.pow(2, (math.log(2 * math.pi * radius / 20) / math.ln2).round()).toInt();
    final step = 2 * math.pi / count, points = <double>[];
    for (var k = 0; k < count; k++) {
      final a = center + Offset.fromDirection((k - 0.2) * step, radius);
      final b = center + Offset.fromDirection((k + 0.2) * step, radius);
      points.addAll([a.dx, a.dy, b.dx, b.dy]);
    }
    canvas.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(points),
      Paint()
        ..color = edge.withValues(alpha: 0.75)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4.5,
    );

    for (final door in doors) {
      final at = door * scale;
      // Lights up while the edge passes over it.
      final reached = ((radius - at.distance) / 10 + 0.5).clamp(0.0, 1.0);
      canvas
        ..drawCircle(center + at, 3.4 + 1.6 * reached, Paint()..color = pal.surface)
        ..drawCircle(
          center + at,
          2 + 1.6 * reached,
          Paint()..color = Color.lerp(pal.muted, edge, reached)!,
        );
    }
  }

  @override
  bool shouldRepaint(_ReachPainter old) =>
      center != old.center ||
      radius != old.radius ||
      scale != old.scale ||
      doors != old.doors ||
      pal != old.pal;
}
