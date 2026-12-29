import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/form_parts.dart' show FaultNote;
import '../../staff/settings_parts.dart' show InWords, Pair;
import '../product_draft.dart';
import 'batch_sheets.dart';
import 'cost_field.dart';
import 'product_fields.dart';

// Four parts of the page on which a product is typed in: the price, the stock, the prescription,
// and what customers read about it.

/// The printed price, the shop's own and the tax in it.
class PriceFields extends StatelessWidget {
  const PriceFields(this.product, this.edit, {super.key});

  final Product product;
  final EditProduct edit;

  static const _below = [0, 5, 10, 15, 20, 25];
  static const _gst = [0, 5, 18, 40];

  @override
  Widget build(BuildContext context) {
    final p = product, words = priceWords(p);
    final over = p.mrp.isPositive && p.price > p.mrp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pair(
          MoneyField(
            label: 'MRP',
            value: p.mrp.isZero ? null : p.mrp,
            textInputAction: TextInputAction.next,
            validator: (mrp) => ProductChecks.mrp(mrp ?? Money.zero),
            onChanged: (mrp) => edit((p) => p.copyWith(mrp: mrp ?? Money.zero)),
          ),
          MoneyField(
            label: 'Your price',
            value: p.price.isZero ? null : p.price,
            textInputAction: TextInputAction.done,
            validator: (price) => ProductChecks.price(price ?? Money.zero, p.mrp),
            onChanged: (price) => edit((p) => p.copyWith(price: price ?? Money.zero)),
          ),
        ),
        Unfold(
          child: over
              ? FaultNote(
                  key: const ValueKey('over'),
                  'That is ${p.price - p.mrp} above the MRP. Nobody may charge more than the '
                  'printed price.',
                )
              : null,
        ),
        // While a price changes, what the last delivery cost is what somebody wants to know.
        Unfold(
          child: p.lastCost == null || p.price.isZero
              ? null
              : Padding(
                  key: const ValueKey('left'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: LeftLine(price: p.price, cost: p.lastCost!, gstPercent: p.gstPercent),
                ),
        ),
        Unfold(
          child: !p.mrp.isPositive
              ? null
              : Padding(
                  key: const ValueKey('quick'),
                  padding: const EdgeInsets.only(top: Gap.s),
                  child: ChoiceChips<int>(
                    wraps: true,
                    options: [
                      for (final percent in _below)
                        Choice(percent, percent == 0 ? 'At MRP' : '$percent% off'),
                    ],
                    value: _below.where((n) => priceBelow(p.mrp, n) == p.price).firstOrNull,
                    onChanged: (percent) =>
                        edit((p) => p.copyWith(price: priceBelow(p.mrp, percent))),
                  ),
                ),
        ),
        const SizedBox(height: Gap.l),
        Text('GST in the price', style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        ChoiceChips<int>(
          wraps: true,
          options: [
            for (final percent in {..._gst, p.gstPercent}.toList()..sort())
              Choice(percent, percent == 0 ? 'None' : '$percent%'),
          ],
          value: p.gstPercent,
          onChanged: (percent) => edit((p) => p.copyWith(gstPercent: percent)),
        ),
        Unfold(
          child: words.isEmpty
              ? null
              : Padding(
                  key: const ValueKey('words'),
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: InWords(words),
                ),
        ),
      ],
    );
  }
}

/// How many there are to start with, when it runs low, and how many one customer can take.
class LimitFields extends StatelessWidget {
  const LimitFields(
    this.draft,
    this.texts,
    this.edit, {
    super.key,
    required this.opening,
    required this.now,
    required this.onOpening,
    required this.onStockChanged,
  });

  final ProductDraft draft;
  final ProductTexts texts;
  final EditProduct edit;

  /// The first batch of a new product. Null when it comes later.
  final BatchEntry? opening;
  final DateTime now;
  final ValueChanged<bool> onOpening;
  final VoidCallback onStockChanged;

  static final _digits = [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(5),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (draft.isNew) ...[
        // The row brings its own margins.
        SwitchRow(
          title: 'It is on the shelf already',
          subtitle: 'Add the first batch now, or do it later',
          value: opening != null,
          onChanged: onOpening,
        ),
        Unfold(
          child: opening == null
              ? null
              // The years scroll sideways. Here they end at the edge of the card.
              : ClipRect(
                  key: const ValueKey('opening'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, Gap.s, 18, Gap.xl),
                    child: BatchForm(
                      entry: opening!,
                      shelf: const [],
                      price: draft.now.price,
                      gstPercent: draft.now.gstPercent,
                      now: now,
                      onChanged: onStockChanged,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: Gap.s),
      ],
      SwitchRow(
        title: 'Belongs in the fridge',
        subtitle: 'Whoever packs it and whoever rides with it reads that',
        value: draft.now.cold,
        onChanged: (cold) => edit((p) => p.copyWith(cold: cold)),
      ),
      const SizedBox(height: Gap.s),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Pair(
          AppField(
            label: 'Low at',
            helper: 'Then you hear about it, and it goes on the order list',
            controller: texts.lowAt,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: _digits,
            style: numberStyle(17, weight: FontWeight.w600),
            validator: (packs) => ProductChecks.lowAt(int.tryParse(packs!)),
            onChanged: (packs) =>
                edit((p) => p.copyWith(lowAt: int.tryParse(packs) ?? draft.before.lowAt)),
          ),
          AppField(
            label: 'Most per order',
            helper: 'Customers cannot put more in one basket',
            controller: texts.maxPerOrder,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: _digits,
            style: numberStyle(17, weight: FontWeight.w600),
            validator: (packs) => ProductChecks.maxPerOrder(int.tryParse(packs!)),
            onChanged: (packs) => edit(
              (p) => p.copyWith(
                maxPerOrder: math.max(1, int.tryParse(packs) ?? draft.before.maxPerOrder),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// Who can have it: anybody, anybody of an age, or only somebody with a prescription.
class RxFields extends StatelessWidget {
  const RxFields(this.draft, this.texts, this.edit, {super.key});

  final ProductDraft draft;
  final ProductTexts texts;
  final EditProduct edit;

  /// What the list means for the people in the shop.
  static String _meaning(Schedule schedule) => switch (schedule) {
    _ when !schedule.needsRx => 'Anybody can order it.',
    _ when schedule.counterOnly =>
      'Only handed over in the shop, against the paper prescription. The register needs the '
          'patient, the doctor and where the doctor is.',
    _ when schedule.namesDoctor =>
      'Customers send a photo of the prescription. The register needs the patient, the doctor '
          'and where the doctor is.',
    _ => 'Customers send a photo of the prescription, and you check it before you pack.',
  };

  @override
  Widget build(BuildContext context) {
    final p = draft.now;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceChips<Schedule>(
          wraps: true,
          options: [for (final s in Schedule.values) Choice(s, s.label)],
          value: p.schedule,
          onChanged: (schedule) => edit((p) => p.copyWith(schedule: schedule)),
        ),
        const SizedBox(height: Gap.s),
        Unfold(
          child: Text(
            [
              _meaning(p.schedule),
              if (p.needsRx && draft.before.featured)
                'It is no longer put forward on the home page, because prescription medicines may '
                    'not be advertised.',
              if (draft.isNew) 'The pack says which list it is on, in the box with the warning.',
            ].join(' '),
            key: ValueKey(p.schedule),
            style: context.text.bodyMedium,
          ),
        ),
        Unfold(
          child: p.needsRx
              ? null
              : Padding(
                  key: const ValueKey('age'),
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: AppField(
                    label: 'From which age, in years',
                    helper:
                        'Only when the pack says so. Whoever is younger is told to ask you '
                        'first.',
                    controller: texts.fromYears,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    style: numberStyle(17, weight: FontWeight.w600),
                    validator: (years) => ProductChecks.fromYears(years!),
                    onChanged: (years) =>
                        edit((p) => p.copyWith(fromYears: () => int.tryParse(years))),
                  ),
                ),
        ),
      ],
    );
  }
}

/// What customers read about it. All of it may stay empty.
class CustomerFields extends StatelessWidget {
  const CustomerFields(this.product, this.texts, this.edit, {super.key});

  final Product product;
  final ProductTexts texts;
  final EditProduct edit;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Gap.m,
    children: [
      AppField(
        label: 'People also ask for it as',
        helper: 'Other names, with a comma between them. The search finds it by them.',
        controller: texts.alsoKnownAs,
        capitalization: TextCapitalization.words,
        maxLines: 3,
        validator: (text) => ProductChecks.names(namesOf(text!)),
        onChanged: (text) => edit((p) => p.copyWith(alsoKnownAs: namesOf(text))),
      ),
      Text('Only write what is on the label or in the leaflet.', style: context.text.bodySmall),
      AppField(
        label: 'What it is',
        controller: texts.about,
        capitalization: TextCapitalization.sentences,
        maxLines: 6,
        maxLength: 2000,
        onChanged: (about) => edit((p) => p.copyWith(about: about)),
      ),
      AppField(
        label: 'What it is for',
        helper: 'One on each line',
        controller: texts.uses,
        capitalization: TextCapitalization.sentences,
        maxLines: 6,
        validator: (text) => ProductChecks.lines(linesOf(text!), 200),
        onChanged: (text) => edit((p) => p.copyWith(uses: linesOf(text))),
      ),
      AppField(
        label: 'How to use',
        controller: texts.howToUse,
        capitalization: TextCapitalization.sentences,
        maxLines: 6,
        maxLength: 1000,
        onChanged: (how) => edit((p) => p.copyWith(howToUse: how)),
      ),
      AppField(
        label: 'Side effects',
        helper: 'One on each line',
        controller: texts.sideEffects,
        capitalization: TextCapitalization.sentences,
        maxLines: 6,
        validator: (text) => ProductChecks.lines(linesOf(text!), 200),
        onChanged: (text) => edit((p) => p.copyWith(sideEffects: linesOf(text))),
      ),
      AppField(
        label: 'Warnings',
        helper: 'One on each line',
        controller: texts.warnings,
        capitalization: TextCapitalization.sentences,
        maxLines: 6,
        validator: (text) => ProductChecks.lines(linesOf(text!), 300),
        onChanged: (text) => edit((p) => p.copyWith(warnings: linesOf(text))),
      ),
      AppField(
        label: 'Storage',
        controller: texts.storage,
        capitalization: TextCapitalization.sentences,
        maxLines: 3,
        maxLength: 300,
        onChanged: (storage) => edit((p) => p.copyWith(storage: storage)),
      ),
    ],
  );
}
