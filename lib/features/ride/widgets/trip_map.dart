import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// The way of a trip in small: the pharmacy, the road, and the part of town where it ends.
///
/// The door of a job that is not theirs is nothing a rider gets to know. Their phone is only told
/// roughly where it is and nothing of the way there, so the road is worked out here, and the pin
/// stands in a soft disc.
class TripMap extends ConsumerWidget {
  const TripMap(this.order, {super.key, required this.height, this.corner});

  final Order order;
  final double height;

  /// See [LiveMap.corner].
  final Widget? corner;

  /// How far off a door may be that is rounded to a five hundredth of a degree, in metres.
  static const _rough = 160.0;

  /// As much of the screen as a card can spare for it. Larger letters below need some of that.
  static double heightIn(BuildContext context) =>
      (MediaQuery.sizeOf(context).height * 0.2 - (context.letters - 1) * 90).clamp(120, 200);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider).at, home = order.address?.at;
    final known = order.path.isNotEmpty;
    return SizedBox(
      height: height,
      child: LiveMap(
        shop: shop,
        home: home,
        path: known || home == null ? order.path : streetPath(shop, home),
        homeWithin: known ? 0 : _rough,
        small: true,
        interactive: false,
        corner: corner,
      ),
    );
  }
}
