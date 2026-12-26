import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import 'address_words.dart';

/// What the place under the pin means: how far it is, and what that costs.
class PinPlace extends StatelessWidget {
  const PinPlace({
    super.key,
    required this.at,
    required this.shop,
    required this.missing,
    this.isTheirs = false,
  });

  /// Null until somebody has put the pin down.
  final GeoPoint? at;
  final ShopSettings shop;

  /// Somebody tried to save without a place.
  final bool missing;

  /// Whether the shop puts the pin down, for somebody who is on the phone.
  final bool isTheirs;

  static const _keys = ['start', 'missing', 'inside', 'outside'];

  String get _fee => shop.deliveryFee.isPositive
      ? shop.freeDeliveryAbove.isPositive
            ? 'Delivery is ${shop.deliveryFee}, and free above ${shop.freeDeliveryAbove}.'
            : 'Delivery is ${shop.deliveryFee}.'
      : 'Delivery is free.';

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final at = this.at;
    final km = at == null ? 0.0 : shop.at.kmTo(at);
    final inside = at != null && shop.delivers(at);
    final (key, icon, well, ink, title, body) = at == null
        ? (
            missing ? 'missing' : 'start',
            Icons.pan_tool_alt_rounded,
            missing ? pal.badSoft : pal.soft,
            missing ? pal.bad : pal.onSoft,
            isTheirs ? 'Move the map to their door' : 'Move the map to your door',
            !missing
                ? 'The rider goes to where the pin stands.'
                : isTheirs
                ? 'The pin is still at the pharmacy. Ask what is close to their door.'
                : 'The pin is still at the pharmacy. Put it on your door, then save.',
          )
        : inside
        ? ('inside', Icons.two_wheeler_rounded, pal.soft, pal.onSoft, null, _fee)
        : (
            'outside',
            Icons.wrong_location_rounded,
            pal.badSoft,
            pal.bad,
            null,
            isTheirs
                ? 'We deliver up to ${shop.reach}, so a rider cannot bring it there.'
                : 'We deliver up to ${shop.reach}. You can keep this address, but we cannot bring '
                      'orders here yet.',
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Swap(
          child: IconWell(icon, key: ValueKey(key), color: well, ink: ink, size: 46),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title == null)
                _Distance(km: km)
              else
                Text(title, style: context.text.titleMedium),
              const SizedBox(height: 1),
              // Each has its own fold, so one closes while the next opens. In a shared one
              // the words would lie on top of each other for a moment.
              for (final k in _keys)
                Unfold(
                  alignment: Alignment.topLeft,
                  child: k != key
                      ? null
                      : Text(
                          body,
                          key: ValueKey(k),
                          style: context.text.bodySmall!.copyWith(color: missing ? pal.bad : null),
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "1.8 km from the pharmacy", counting its way there when the pin lands somewhere else.
class _Distance extends StatelessWidget {
  const _Distance({required this.km});

  final double km;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${distanceLabel(km)} from the pharmacy',
    excludeSemantics: true,
    child: TweenAnimationBuilder(
      tween: Tween(end: km),
      duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
      curve: Motion.out,
      builder: (context, km, _) =>
          Text('${distanceLabel(km)} from the pharmacy', style: context.text.titleMedium),
    ),
  );
}
