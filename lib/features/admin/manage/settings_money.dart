import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../staff/settings_parts.dart';
import 'capsule_slider.dart';
import 'delivery_area.dart';
import 'pin_map.dart';
import 'settings_draft.dart';
import 'settings_words.dart';
import 'shop_place.dart';

/// Where the shop delivers and what that costs.
class DeliveryFields extends ConsumerWidget {
  const DeliveryFields(this.draft, this.edit, {super.key, required this.today});

  final SettingsDraft draft;
  final EditSettings edit;
  final DateTime today;

  /// The steps of the slider in kilometres. They grow with the distance.
  static const _usual = <double>[
    1, 1.5, 2, 2.5, 3, 3.5, 4, 5, 6, 7, 8, 9, 10, 12, 14, 16, 18, 20, 25, 30, 40, 50, //
  ];

  Future<void> _place(BuildContext context) async {
    final place = await pickShopPlace(context, draft.now);
    if (place != null && context.mounted) edit((s) => s.copyWith(at: place));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = draft.now, doors = ref.watch(recentDoorsProvider(today));
    final steps = {..._usual, now.radiusKm, draft.saved.radiusKm}.toList()..sort();
    final big = numberStyle(34, color: context.pal.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Swap(
          child: now.onTheMap
              ? ClipRRect(
                  key: const ValueKey('map'),
                  borderRadius: Corner.medium,
                  child: SizedBox(
                    height: 250,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: DeliveryArea(shop: now.at, radiusKm: now.radiusKm, doors: doors),
                        ),
                        Positioned(
                          top: 10,
                          right: 10,
                          child: RoundButton(
                            icon: Icons.edit_location_alt_rounded,
                            label: 'Move the shop',
                            onTap: () => _place(context).ignore(),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : NotOnMap(key: const ValueKey('nowhere'), onTap: () => _place(context).ignore()),
        ),
        const SizedBox(height: Gap.m),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: Gap.m,
          children: [
            Text(kmWords(now.radiusKm), style: big),
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Text('in a straight line', style: context.text.bodySmall),
            ),
          ],
        ),
        CapsuleSlider(
          label: 'Delivery area',
          step: steps.indexOf(now.radiusKm),
          steps: steps.length,
          wordsAt: (step) => kmWords(steps[step]),
          onChanged: (step) => edit((s) => s.copyWith(radiusKm: steps[step])),
        ),
        const SizedBox(height: Gap.xs),
        if (now.onTheMap)
          Swap(
            alignment: Alignment.centerLeft,
            child: Text(
              reachWords(now.at, now.radiusKm, doors),
              key: ValueKey(reachWords(now.at, now.radiusKm, doors)),
              style: context.text.bodySmall,
            ),
          ),
        const SizedBox(height: Gap.l),
        Pair(
          Amount(
            label: 'Delivery',
            value: now.deliveryFee,
            onChanged: (fee) => edit((s) => s.copyWith(deliveryFee: fee)),
          ),
          Amount(
            label: 'Free from',
            value: now.freeDeliveryAbove,
            onChanged: (from) => edit((s) => s.copyWith(freeDeliveryAbove: from)),
          ),
        ),
        const SizedBox(height: Gap.m),
        Pair(
          Amount(
            label: 'Express',
            value: now.expressFee,
            onChanged: (fee) => edit((s) => s.copyWith(expressFee: fee)),
          ),
          Amount(
            label: 'Packing',
            value: now.handlingFee,
            onChanged: (fee) => edit((s) => s.copyWith(handlingFee: fee)),
          ),
        ),
        const SizedBox(height: Gap.m),
        Amount(
          label: 'Smallest order',
          value: now.minOrder,
          onChanged: (least) => edit((s) => s.copyWith(minOrder: least)),
          last: true,
        ),
        const SizedBox(height: Gap.l),
        InWords(now.deliveryInWords),
      ],
    );
  }
}

/// What riders are paid, with a few trips to compare.
class RiderFields extends StatelessWidget {
  const RiderFields(this.draft, this.edit, {super.key});

  final SettingsDraft draft;
  final EditSettings edit;

  @override
  Widget build(BuildContext context) {
    final now = draft.now, far = now.radiusKm < 6 ? 6.0 : now.radiusKm.roundToDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pair(
          least: 300,
          Amount(
            label: 'For each trip',
            value: now.riderBase,
            onChanged: (pay) => edit((s) => s.copyWith(riderBase: pay)),
          ),
          Amount(
            label: 'For each km',
            value: now.riderPerKm,
            onChanged: (pay) => edit((s) => s.copyWith(riderPerKm: pay)),
            last: true,
          ),
        ),
        const SizedBox(height: Gap.l),
        for (final km in [2.0, 4.0, far]) _Trip(km: km, far: far, pay: now.tripPay(km)),
        const SizedBox(height: Gap.s),
        Text(
          'Riders also keep the tips. A change counts for orders placed after it.',
          style: context.text.bodySmall,
        ),
      ],
    );
  }
}

/// One trip: a road as long as the way, and what the rider gets at the end of it.
class _Trip extends StatelessWidget {
  const _Trip({required this.km, required this.far, required this.pay});

  final double km, far;
  final Money pay;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  const least = 62.0;
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(color: pal.soft, shape: const StadiumBorder()),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: least + (box.maxWidth - least).clamp(0, 900) * km / far,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  kmWords(km),
                                  style: context.text.labelMedium!.copyWith(color: pal.onSoft),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconWell(
                                Icons.two_wheeler_rounded,
                                size: 28,
                                color: pal.primary,
                                ink: pal.onPrimary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 14),
            RollingMoney(
              value: pay,
              style: numberStyle(19, color: pal.ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// What customers collect, and what they get for bringing somebody.
class PointsFields extends StatelessWidget {
  const PointsFields(this.draft, this.edit, {super.key});

  final SettingsDraft draft;
  final EditSettings edit;

  @override
  Widget build(BuildContext context) {
    final now = draft.now;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pair(
          least: 300,
          Following(
            '${now.pointsPer100}',
            builder: (text) => AppField(
              label: 'Points per ${Money.of(100)}',
              controller: text,
              style: numberStyle(17, weight: FontWeight.w600),
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ],
              validator: (_) => SettingsRules.points(now),
              onChanged: (points) =>
                  edit((s) => s.copyWith(pointsPer100: int.tryParse(points) ?? 0)),
            ),
          ),
          Amount(
            label: 'Each worth',
            value: now.pointValue,
            onChanged: (worth) => edit((s) => s.copyWith(pointValue: worth)),
          ),
        ),
        const SizedBox(height: Gap.m),
        Amount(
          label: 'For an invite, each',
          value: now.referralReward,
          onChanged: (reward) => edit((s) => s.copyWith(referralReward: reward)),
          last: true,
        ),
        const SizedBox(height: Gap.l),
        InWords(now.pointsInWords),
      ],
    );
  }
}

/// The sign in front of every price, and whether a bill is a round sum.
class CurrencyFields extends StatelessWidget {
  const CurrencyFields(this.draft, this.edit, {super.key});

  final SettingsDraft draft;
  final EditSettings edit;

  /// All of them are in the fonts of the app, so they look right on invoices as well.
  static const _known = ['₹', r'$', '€', '£', '¥', 'Rs', 'RM', 'AED'];

  /// The switch reaches from edge to edge, so the rest keeps its own distance.
  static const _side = EdgeInsets.symmetric(horizontal: 18);

  @override
  Widget build(BuildContext context) {
    final now = draft.now, sign = now.currency.trim(), example = Money.of(1249.6);
    String price(Money amount) => '$amount'.replaceFirst(Money.symbol, sign);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _side,
          child: ChoiceChips<String>(
            wraps: true,
            options: [for (final sign in _known) Choice(sign, sign)],
            value: sign,
            onChanged: (sign) => edit((s) => s.copyWith(currency: sign)),
          ),
        ),
        const SizedBox(height: Gap.m),
        Padding(
          padding: _side,
          child: Following(
            now.currency,
            builder: (text) => AppField(
              label: 'Or type your own',
              controller: text,
              style: numberStyle(17, weight: FontWeight.w600),
              inputFormatters: [LengthLimitingTextInputFormatter(5)],
              validator: SettingsRules.currency,
              onChanged: (sign) => edit((s) => s.copyWith(currency: sign)),
            ),
          ),
        ),
        const SizedBox(height: Gap.s),
        SwitchRow(
          title: 'Whole bills',
          subtitle: sign == '₹'
              ? 'Round every bill to the nearest rupee'
              : 'Round every bill to a whole amount',
          value: now.wholeBills,
          onChanged: (on) => edit((s) => s.copyWith(wholeBills: on)),
        ),
        Padding(
          padding: _side + const EdgeInsets.only(top: Gap.s),
          child: InWords(
            [
              now.wholeBills
                  ? 'Goods for ${price(example)} make a bill of ${price(example.round())}.'
                  : 'Prices look like ${price(example)}.',
              if (sign != draft.saved.currency.trim())
                'Only the sign changes, not the amounts: ${Money.of(100)} becomes '
                    '${price(Money.of(100))}.',
            ].join(' '),
          ),
        ),
      ],
    );
  }
}
