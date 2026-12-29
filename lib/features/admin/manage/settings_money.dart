import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/section.dart';
import '../../staff/settings_parts.dart';
import 'capsule_slider.dart';
import 'coupon_examples.dart' show OrderBar;
import 'delivery_area.dart';
import 'pin_map.dart';
import 'settings_draft.dart';
import 'settings_words.dart';
import 'shop_place.dart';

/// Where the shop delivers: a map with the area on it, and a slider for how far that reaches.
class AreaFields extends ConsumerWidget {
  const AreaFields(this.draft, this.edit, {super.key, required this.today});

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
    final now = draft.now;
    if (!now.onTheMap) return NotOnMap(onTap: () => _place(context).ignore());

    final doors = ref.watch(recentDoorsProvider(today));
    final steps = {..._usual, now.radiusKm, draft.saved.radiusKm}.toList()..sort();
    final left = leftOut(now.at, now.radiusKm, doors);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: Corner.large,
          child: SizedBox(
            height: 360,
            child: Stack(
              children: [
                Positioned.fill(
                  child: DeliveryArea(shop: now.at, radiusKm: now.radiusKm, doors: doors),
                ),
                Positioned(
                  bottom: 10,
                  right: 10,
                  child: MapPill(
                    icon: Icons.edit_location_alt_rounded,
                    label: 'Move shop',
                    onTap: () => _place(context).ignore(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Gap.l),
        Panel(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                kmWords(now.radiusKm),
                textAlign: TextAlign.center,
                style: numberStyle(44, color: context.pal.ink),
              ),
              const SizedBox(height: Gap.s),
              CapsuleSlider(
                label: 'Delivery area',
                step: steps.indexOf(now.radiusKm),
                steps: steps.length,
                wordsAt: (step) => kmWords(steps[step]),
                onChanged: (step) => edit((s) => s.copyWith(radiusKm: steps[step])),
              ),
              Unfold(
                child: left == 0
                    ? null
                    : Padding(
                        key: const ValueKey('left'),
                        padding: const EdgeInsets.only(top: Gap.s),
                        child: Center(
                          child: Tag(
                            '${count(left, 'recent order')} outside',
                            tone: Tone.warn,
                            icon: Icons.location_off_rounded,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Fields that keep standing beside each other with every size of letters in the settings.
Widget _two(Widget a, Widget b) => Pair(a, b, least: 228);

/// What customers pay besides the goods, with a few orders to compare.
class FeeFields extends StatelessWidget {
  const FeeFields(this.draft, this.edit, {super.key});

  final SettingsDraft draft;
  final EditSettings edit;

  @override
  Widget build(BuildContext context) {
    final now = draft.now, examples = now.feeExamples;
    final most = examples.map((e) => e.goods + e.fees).reduce(Money.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _two(
          Amount(
            label: 'Delivery fee',
            value: now.deliveryFee,
            onChanged: (fee) => edit((s) => s.copyWith(deliveryFee: fee)),
          ),
          Amount(
            label: 'Free above',
            value: now.freeDeliveryAbove,
            onChanged: (from) => edit((s) => s.copyWith(freeDeliveryAbove: from)),
          ),
        ),
        const SizedBox(height: Gap.m),
        _two(
          Amount(
            label: 'Express fee',
            value: now.expressFee,
            onChanged: (fee) => edit((s) => s.copyWith(expressFee: fee)),
          ),
          Amount(
            label: 'Packing fee',
            value: now.handlingFee,
            onChanged: (fee) => edit((s) => s.copyWith(handlingFee: fee)),
          ),
        ),
        const SizedBox(height: Gap.m),
        Amount(
          label: 'Minimum order',
          value: now.minOrder,
          onChanged: (least) => edit((s) => s.copyWith(minOrder: least)),
          last: true,
        ),
        const SizedBox(height: Gap.xl),
        Section(
          'Examples',
          child: Panel(
            child: Column(
              spacing: 20,
              children: [
                for (final (i, e) in examples.indexed)
                  _Line(
                    key: ValueKey(i),
                    name: e.name,
                    value: e.fees.isZero ? 'No fees' : '${e.fees} fees',
                    bar: OrderBar(
                      length: (e.goods + e.fees).ratioOf(most),
                      off: e.fees.ratioOf(e.goods + e.fees),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One line of an example: what it is, and what comes of it.
class _Line extends StatelessWidget {
  const _Line({super.key, required this.name, required this.value, this.bar});

  final String name, value;
  final Widget? bar;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      spacing: 7,
      children: [
        Row(
          spacing: Gap.m,
          children: [
            Expanded(child: Text(name, style: context.text.bodyMedium)),
            Text(
              value,
              style: numberStyle(15, weight: FontWeight.w600, color: context.pal.ink),
            ),
          ],
        ),
        ?bar,
      ],
    ),
  );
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
        _two(
          Amount(
            label: 'Per trip',
            value: now.riderBase,
            onChanged: (pay) => edit((s) => s.copyWith(riderBase: pay)),
          ),
          Amount(
            label: 'Per km',
            value: now.riderPerKm,
            onChanged: (pay) => edit((s) => s.copyWith(riderPerKm: pay)),
            last: true,
          ),
        ),
        const SizedBox(height: Gap.xl),
        Section(
          'Examples',
          child: Panel(
            child: Column(
              spacing: 14,
              children: [
                for (final km in [2.0, 4.0, far]) _Trip(km: km, far: far, pay: now.tripPay(km)),
              ],
            ),
          ),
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
    );
  }
}

/// Where customers pay to by UPI, with a code to try it.
class UpiFields extends StatelessWidget {
  const UpiFields(this.draft, this.edit, {super.key});

  final SettingsDraft draft;
  final EditSettings edit;

  @override
  Widget build(BuildContext context) {
    final now = draft.now, canPay = now.upiId.isNotEmpty && isUpiId(now.upiId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Following(
          now.upiId,
          builder: (text) => AppField(
            label: 'UPI ID',
            hint: 'yourshop@bank',
            icon: Icons.qr_code_rounded,
            controller: text,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            maxLength: 100,
            validator: SettingsRules.upi,
            onChanged: (upi) => edit((s) => s.copyWith(upiId: upi.trim())),
          ),
        ),
        Unfold(
          child: !canPay
              ? null
              : Padding(
                  key: const ValueKey('test'),
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: Panel(
                    padding: const EdgeInsets.fromLTRB(18, 24, 18, 22),
                    child: Column(
                      children: [
                        UpiQr(
                          upiUri(
                            upiId: now.upiId,
                            name: now.name,
                            amount: Money.of(1),
                            note: 'Test',
                          ),
                          size: 220,
                          label: 'Test code for ${now.upiId}',
                        ),
                        const SizedBox(height: Gap.l),
                        Text('Pay ${Money.of(1)} to test', style: context.text.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          'Check that your name shows',
                          textAlign: TextAlign.center,
                          style: context.text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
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
    final now = draft.now, order = Money.of(500), points = pointsFor(order, now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          'Points',
          child: _two(
            Following(
              '${now.pointsPer100}',
              builder: (text) => AppField(
                label: 'Earn per ${Money.of(100)}',
                controller: text,
                icon: Icons.stars_rounded,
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
              label: 'Point worth',
              value: now.pointValue,
              onChanged: (worth) => edit((s) => s.copyWith(pointValue: worth)),
            ),
          ),
        ),
        const SizedBox(height: Gap.m),
        Panel(
          child: Column(
            spacing: Gap.m,
            children: [
              _Line(name: '$order order earns', value: count(points, 'point')),
              _Line(name: 'Worth', value: '${now.pointValue * points}'),
            ],
          ),
        ),
        const SizedBox(height: Gap.xl),
        Section(
          'Invites',
          child: Amount(
            label: 'Reward for each friend',
            value: now.referralReward,
            onChanged: (reward) => edit((s) => s.copyWith(referralReward: reward)),
            last: true,
          ),
        ),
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

  @override
  Widget build(BuildContext context) {
    final now = draft.now, sign = now.currency.trim(), exact = Money.of(1249.6);
    final other = sign != draft.saved.currency.trim();
    final bill = now.wholeBills ? exact.round() : exact;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A bill as customers are going to see it.
        Panel(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text('Bill total', style: context.text.bodySmall),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$bill'.replaceFirst(Money.symbol, sign),
                  style: numberStyle(40, color: context.pal.ink),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.l),
        ChoiceChips<String>(
          wraps: true,
          options: [for (final sign in _known) Choice(sign, sign)],
          value: sign,
          onChanged: (sign) => edit((s) => s.copyWith(currency: sign)),
        ),
        const SizedBox(height: Gap.m),
        Following(
          now.currency,
          builder: (text) => AppField(
            label: 'Currency sign',
            controller: text,
            style: numberStyle(17, weight: FontWeight.w600),
            inputFormatters: [LengthLimitingTextInputFormatter(5)],
            validator: SettingsRules.currency,
            onChanged: (sign) => edit((s) => s.copyWith(currency: sign)),
          ),
        ),
        Unfold(
          child: !other
              ? null
              : const Padding(
                  key: ValueKey('sign'),
                  padding: EdgeInsets.only(top: Gap.m),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Tag(
                      'Amounts are not converted',
                      tone: Tone.warn,
                      icon: Icons.info_rounded,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: Gap.l),
        PanelGroup(
          children: [
            SwitchRow(
              title: 'Round off bills',
              icon: Icons.exposure_rounded,
              value: now.wholeBills,
              onChanged: (on) => edit((s) => s.copyWith(wholeBills: on)),
            ),
          ],
        ),
      ],
    );
  }
}
