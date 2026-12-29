import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/figures.dart';
import '../../staff/pulse.dart';
import 'rider_sheet.dart';

/// The pharmacy from above: who is on the road, and a ring for every door that somebody waits
/// behind. When an order comes in a scooter sets off to its door, to show where it will go.
/// For a day that is over it shows where the orders of that day went.
class PulseMap extends ConsumerStatefulWidget {
  const PulseMap({super.key, required this.height, this.past});

  final double height;

  /// The day on show when it is over. Null shows what is going on right now.
  final Figures? past;

  @override
  ConsumerState<PulseMap> createState() => _PulseMapState();
}

class _PulseMapState extends ConsumerState<PulseMap> with SingleTickerProviderStateMixin {
  /// Shows the way to a new order.
  late final _ride = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))
    ..addListener(_onRide);

  /// The order that has just come in, and where the scooter on its road is.
  Order? _news;
  GeoPoint? _scooter;

  /// How far along the road it is after each part of the ride. The map fills in what lies between,
  /// and it waits at the door for a moment.
  static const _stops = [0.0, 0.0, 0.34, 0.67, 1.0, 1.0, 1.0, 1.0, null];

  @override
  void dispose() {
    _ride.dispose();
    super.dispose();
  }

  void _onRide() {
    final path = _news?.path ?? const [];
    final stop = _stops[(_ride.value * (_stops.length - 1)).floor()];
    final at = stop == null || path.length < 2 ? null : pointAlong(path, stop).at;
    if (at != _scooter) setState(() => _scooter = at);
  }

  void _announce(Order? old, Order? now) {
    // When the newest order leaves the shop an older one takes its place. That is no news.
    final fresh = now != null && now.id != old?.id && !now.createdAt.isBefore(_after(old));
    if (!fresh || Motion.reduced(context)) return;
    _news = now;
    _ride.forward(from: 0).ignore();
  }

  static DateTime _after(Order? old) => old?.createdAt ?? DateTime(0);

  /// The pin of the pharmacy, measured from its tip.
  static const _pin = Rect.fromLTRB(-26, -60, 26, 9);

  /// How much room a ring and a scooter with its name take.
  static const _ring = 20.0, _scooterWide = 60.0;

  /// How many pixels a metre gets, or a few fewer, on a map that shows all of [places]. They are
  /// given on the ground around the pharmacy, with the room they take.
  double _scaleFor(MapPlane ground, List<(Offset, double)> places) {
    // What the map keeps free at its edges, and the page below covers.
    final width = MediaQuery.sizeOf(context).width - 32;
    final height = math.max(widget.height - MapHero.lip, 160) - 56;
    bool fits(double scale) {
      var all = _pin;
      for (final (at, room) in places) {
        all = all.expandToInclude(Rect.fromCenter(center: at * scale, width: room, height: room));
      }
      return all.width <= width && all.height <= height;
    }

    var zoom = 16.0;
    while (zoom > MapStyle.minZoom && !fits(ground.scaleAt(zoom))) {
      zoom -= 0.1;
    }
    return ground.scaleAt(math.max(zoom, MapStyle.minZoom));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Order?>(newestWaitingProvider, _announce);
    final shop = ref.watch(shopProvider.select((s) => s.at)), past = widget.past;
    final duty = past == null ? ref.watch(ridersOnDutyProvider) : const <RiderOnDuty>[];
    final open = past == null ? ref.watch(openOrdersProvider) : past.orders;
    final doors = {
      for (final o in open)
        if (o.address?.at case final at? when !o.status.isFailed) o.id: at,
    };
    final ground = MapPlane(shop);
    final scale = _scaleFor(ground, [
      for (final at in doors.values) (ground.at(at), _ring),
      for (final d in duty)
        if (d.at case final at?) (ground.at(at), _scooterWide),
    ]);
    // Whoever is at its door would cover the pharmacy, and a ring would lie half behind its pin.
    bool covers(GeoPoint at, double reach) {
      final spot = ground.at(at) * scale;
      // The pin is wide at its head and narrows down to the tip.
      final up = (-spot.dy / MapPinPainter.iconAt).clamp(0.0, 1.0);
      return spot.translate(0, MapPinPainter.iconAt * up).distance < 8 + 14 * up + reach;
    }

    final riders = [
      for (final d in duty)
        if (d.at case final at? when !covers(at, _scooterWide / 3)) d,
    ];
    final riding = _scooter == null || past != null ? null : _news;
    // Where a road ends there is a dot already.
    final led = {riding?.id, for (final d in riders) d.carrying.firstOrNull?.id};
    return SizedBox(
      height: widget.height,
      child: Stack(
        children: [
          Positioned.fill(
            child: LiveMap(
              shop: shop,
              doors: [
                for (final MapEntry(key: id, value: at) in doors.entries)
                  if (!led.contains(id) && !covers(at, _ring / 2)) at,
              ],
              follow: false,
              padding: const EdgeInsets.only(bottom: MapHero.lip),
              others: [
                for (final d in riders)
                  MapPerson(
                    id: d.rider.id,
                    name: d.rider.firstName,
                    at: d.at!,
                    heading: d.rider.rider?.heading,
                    busy: d.jobs.isNotEmpty,
                    path: d.carrying.firstOrNull?.path ?? const [],
                    onTap: () => showRiderSheet(context, d.rider.id),
                  ),
                if ((riding, _scooter) case (final order?, final at?))
                  MapPerson(id: order.id, name: 'New order', at: at, path: order.path),
              ],
            ),
          ),
          Positioned(
            top: Gap.m,
            left: pageInset(MediaQuery.sizeOf(context).width) - 4,
            child: past != null
                ? _Badge(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: MediaQuery.withClampedTextScaling(
                      // It names what is on the map, and must not cover it.
                      maxScaleFactor: 1.15,
                      child: Text(
                        count(doors.length, 'delivery', 'deliveries'),
                        style: context.text.labelSmall!.copyWith(color: context.pal.ink),
                      ),
                    ),
                  )
                : duty.isEmpty
                ? const SizedBox.shrink()
                : _RidersPill(duty),
          ),
        ],
      ),
    );
  }
}

/// Everybody on duty, also those who wait at the pharmacy and would only cover it on the map. Opens
/// the list of them.
class _RidersPill extends StatelessWidget {
  const _RidersPill(this.duty);

  final List<RiderOnDuty> duty;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => showRidersSheet(context).ignore(),
    label: count(duty.length, 'rider'),
    shape: const StadiumBorder(),
    child: _Badge(
      padding: const EdgeInsets.all(6),
      child: AvatarStack(
        size: 32,
        max: 3,
        people: [for (final d in duty) (name: d.rider.name, tint: d.rider.tint)],
      ),
    ),
  );
}

/// Something small that lies on the map.
class _Badge extends StatelessWidget {
  const _Badge({required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      color: MapTones.of(context.pal).tag,
      shadows: context.pal.lift,
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// A map at the top of a page, with the page's own background reaching over its lower edge.
/// That is where [child] begins.
class MapHero extends StatelessWidget {
  const MapHero({super.key, required this.map, required this.height, required this.child});

  /// How far the page reaches over the map.
  static const lip = Corner.l;

  /// Leaves room for the sales and what there is to do, so that a phone shows all of it at once.
  static double heightOn(BuildContext context) {
    final room = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).vertical;
    return (room - 525).clamp(200.0, 400.0);
  }

  /// As high as [height].
  final Widget map;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = pageInset(box.maxWidth);
      return Stack(
        children: [
          map,
          Padding(
            padding: EdgeInsets.only(top: height - lip),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.pal.bg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(lip)),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(side, Gap.l, side, Gap.s),
                child: SizedBox(width: double.infinity, child: child),
              ),
            ),
          ),
        ],
      );
    },
  );
}
