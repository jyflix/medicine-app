import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/pulse.dart';
import 'rider_sheet.dart';

/// The pharmacy from above: every rider where they are, and the road to the newest order.
/// When an order comes in a scooter sets off along its road, to show where it will go. Tap a
/// rider to see what they carry.
class PulseMap extends ConsumerStatefulWidget {
  const PulseMap({super.key, required this.height});

  final double height;

  @override
  ConsumerState<PulseMap> createState() => _PulseMapState();
}

class _PulseMapState extends ConsumerState<PulseMap> with SingleTickerProviderStateMixin {
  /// Shows the way to a new order, once the road has been drawn.
  late final _ride = AnimationController(vsync: this, duration: const Duration(milliseconds: 2700))
    ..addListener(_onRide);
  GeoPoint? _scooter;

  /// Where the scooter is after each part of the ride. The map fills in what lies between.
  static const _stops = [null, null, null, 0.0, 0.34, 0.67, 1.0, 1.0, 1.0, null];

  @override
  void dispose() {
    _ride.dispose();
    super.dispose();
  }

  void _onRide() {
    final path = ref.read(newestWaitingProvider)?.path ?? const [];
    final stop = _stops[(_ride.value * (_stops.length - 1)).floor()];
    final at = stop == null || path.isEmpty ? null : pointAlong(path, stop).at;
    if (at != _scooter) setState(() => _scooter = at);
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(newestWaitingProvider);
    ref.listen(newestWaitingProvider, (old, now) {
      // When the newest order leaves the shop an older one takes its place. That is no news.
      final fresh = now != null && now.id != old?.id && !now.createdAt.isBefore(_after(old));
      if (fresh && !Motion.reduced(context)) {
        _ride.forward(from: 0).ignore();
      } else if (now?.id != old?.id) {
        _ride.value = 0;
      }
    });
    return SizedBox(
      height: widget.height,
      child: Stack(
        children: [
          Positioned.fill(
            child: LiveMap(
              shop: ref.watch(shopProvider.select((s) => s.at)),
              home: order?.address?.at,
              path: order?.path ?? const [],
              rider: _scooter,
              doors: [for (final o in ref.watch(waitingProvider).skip(1)) ?o.address?.at],
              follow: false,
              padding: const EdgeInsets.only(bottom: MapHero.lip),
              others: [
                for (final duty in ref.watch(ridersOnDutyProvider))
                  if (duty.at case final at?)
                    MapPerson(
                      id: duty.rider.id,
                      name: duty.rider.firstName,
                      at: at,
                      heading: duty.rider.rider?.heading,
                      busy: duty.jobs.isNotEmpty,
                      path: duty.carrying.firstOrNull?.path ?? const [],
                      onTap: () => showRiderSheet(context, duty.rider.id),
                    ),
              ],
            ),
          ),
          const Positioned.fill(child: _ScrollThrough()),
        ],
      ),
    );
  }

  static DateTime _after(Order? old) => old?.createdAt ?? DateTime(0);
}

/// A map at the top of a page, with the page's own background reaching over its lower edge.
/// That is where [child] begins.
class MapHero extends StatelessWidget {
  const MapHero({super.key, required this.map, required this.height, required this.child});

  /// How far the page reaches over the map.
  static const lip = Corner.l;

  /// Leaves room for the total, what is most pressing and the bar of this hour, so that a phone
  /// shows all of it at once.
  static double heightOn(BuildContext context) {
    final room = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).vertical;
    return (room - 470).clamp(200.0, 400.0);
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

/// Lets the page scroll when a drag up or down begins on the map, which would keep it for
/// itself. Taps, drags to the side and pinches go through to the map below.
class _ScrollThrough extends StatefulWidget {
  const _ScrollThrough();

  @override
  State<_ScrollThrough> createState() => _ScrollThroughState();
}

class _ScrollThroughState extends State<_ScrollThrough> {
  Drag? _drag;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    gestures: {
      VerticalDragGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
            VerticalDragGestureRecognizer.new,
            (drag) => drag
              ..onStart = (details) {
                _drag = Scrollable.of(context).position.drag(details, () => _drag = null);
              }
              ..onUpdate = (details) {
                _drag?.update(details);
              }
              ..onEnd = (details) {
                _drag?.end(details);
              }
              ..onCancel = () {
                _drag?.cancel();
              },
          ),
    },
  );
}
