import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/form_parts.dart' show FaultNote;
import '../../staff/settings_parts.dart' show Pair;
import '../product_draft.dart';
import 'batch_sheets.dart';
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
    final p = product, parts = priceParts(p);
    final over = p.mrp.isPositive && p.price > p.mrp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pair(
          least: _pairLeast,
          MoneyField(
            label: 'MRP',
            large: true,
            value: p.mrp.isZero ? null : p.mrp,
            textInputAction: TextInputAction.next,
            validator: (mrp) => ProductChecks.mrp(mrp ?? Money.zero),
            onChanged: (mrp) => edit((p) => p.copyWith(mrp: mrp ?? Money.zero)),
          ),
          MoneyField(
            label: 'Your price',
            large: true,
            value: p.price.isZero ? null : p.price,
            textInputAction: TextInputAction.done,
            validator: (price) => ProductChecks.price(price ?? Money.zero, p.mrp),
            onChanged: (price) => edit((p) => p.copyWith(price: price ?? Money.zero)),
          ),
        ),
        Unfold(
          child: over
              ? FaultNote(key: const ValueKey('over'), '${p.price - p.mrp} above the MRP')
              : null,
        ),
        Unfold(
          child: !p.mrp.isPositive
              ? null
              : Padding(
                  key: const ValueKey('quick'),
                  padding: const EdgeInsets.only(top: Gap.s),
                  child: ChoiceChips<int>(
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
        Text('GST', style: context.text.titleMedium),
        const SizedBox(height: Gap.s),
        CapsuleTabs<int>(
          options: [
            for (final percent in {..._gst, p.gstPercent}.toList()..sort())
              Choice(percent, percent == 0 ? 'None' : '$percent%'),
          ],
          value: p.gstPercent,
          onChanged: (percent) => edit((p) => p.copyWith(gstPercent: percent)),
        ),
        Unfold(
          child: parts == null
              ? null
              : Padding(
                  key: const ValueKey('parts'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: _Parts(parts),
                ),
        ),
      ],
    );
  }
}

/// The width that two fields for a number need beside each other. Little enough for every text size
/// in the settings.
const double _pairLeast = 200;

/// What becomes of the MRP: the figures large, their names small below them.
class _Parts extends StatelessWidget {
  const _Parts(this.parts);

  final PriceParts parts;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, profit = parts.profit;
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: Gap.s),
      child: IntrinsicHeight(
        child: Row(
          children: [
            _part(context, 'Discount', parts.discount),
            const VerticalDivider(width: 1),
            _part(context, 'GST', parts.gst),
            if (profit != null) ...[
              const VerticalDivider(width: 1),
              profit.isNegative
                  ? _part(context, 'Loss', Money.zero - profit, ink: pal.warn)
                  : _part(context, 'Profit', profit, ink: pal.good),
            ],
          ],
        ),
      ),
    );
  }

  Widget _part(BuildContext context, String name, Money amount, {Color? ink}) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.s),
      child: MergeSemantics(
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: RollingMoney(
                value: amount,
                style: numberStyle(20, color: ink ?? context.pal.ink),
              ),
            ),
            const SizedBox(height: 2),
            Text(name, style: context.text.bodySmall),
          ],
        ),
      ),
    ),
  );
}

/// When it runs low, how many one customer can take, and how many there are to start with.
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
    spacing: Gap.m,
    children: [
      Pair(
        least: _pairLeast,
        AppField(
          label: 'Low stock at',
          controller: texts.lowAt,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          inputFormatters: _digits,
          style: numberStyle(22, weight: FontWeight.w600),
          validator: (packs) => ProductChecks.lowAt(int.tryParse(packs!)),
          onChanged: (packs) =>
              edit((p) => p.copyWith(lowAt: int.tryParse(packs) ?? draft.before.lowAt)),
        ),
        AppField(
          label: 'Max per order',
          controller: texts.maxPerOrder,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: _digits,
          style: numberStyle(22, weight: FontWeight.w600),
          validator: (packs) => ProductChecks.maxPerOrder(int.tryParse(packs!)),
          onChanged: (packs) => edit(
            (p) => p.copyWith(
              maxPerOrder: math.max(1, int.tryParse(packs) ?? draft.before.maxPerOrder),
            ),
          ),
        ),
      ),
      PanelGroup(
        children: [
          SwitchRow(
            icon: Icons.ac_unit_rounded,
            title: 'Keep in fridge',
            value: draft.now.cold,
            onChanged: (cold) => edit((p) => p.copyWith(cold: cold)),
          ),
          if (draft.isNew)
            Column(
              children: [
                SwitchRow(
                  icon: Icons.inventory_2_rounded,
                  title: 'Opening stock',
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
                            padding: const EdgeInsets.fromLTRB(18, Gap.s, 18, 14),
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
              ],
            ),
        ],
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

  /// What the choice brings with it, apart from the prescription.
  List<String> get _notes => [
    if (draft.now.schedule.namesDoctor) 'Doctor and address go in the register',
    // Prescription medicines may not be advertised.
    if (draft.now.needsRx && draft.before.featured) 'Not allowed on the home page',
  ];

  @override
  Widget build(BuildContext context) {
    final p = draft.now, notes = _notes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final schedule in Schedule.values)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.s),
            child: _RxChoice(
              schedule,
              chosen: schedule == p.schedule,
              onTap: () => edit((p) => p.copyWith(schedule: schedule)),
            ),
          ),
        Unfold(
          child: notes.isEmpty
              ? null
              : Padding(
                  key: ValueKey(notes.join()),
                  padding: const EdgeInsets.only(top: Gap.xs),
                  child: Column(
                    spacing: Gap.xs,
                    children: [
                      for (final note in notes)
                        Row(
                          spacing: Gap.s,
                          children: [
                            Icon(Icons.info_rounded, size: 20, color: context.pal.primaryText),
                            Expanded(child: Text(note, style: context.text.bodySmall)),
                          ],
                        ),
                    ],
                  ),
                ),
        ),
        Unfold(
          child: p.needsRx
              ? null
              : Padding(
                  key: const ValueKey('age'),
                  padding: const EdgeInsets.only(top: Gap.xs),
                  child: AppField(
                    label: 'Minimum age',
                    hint: 'All ages',
                    controller: texts.fromYears,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    style: numberStyle(22, weight: FontWeight.w600),
                    suffix: Padding(
                      padding: const EdgeInsets.only(right: Gap.s),
                      child: Center(
                        widthFactor: 1,
                        child: Text(
                          'years',
                          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                        ),
                      ),
                    ),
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

/// One of the lists a medicine can be on. The chosen one is tinted and gets a tick.
class _RxChoice extends StatelessWidget {
  const _RxChoice(this.schedule, {required this.chosen, required this.onTap});

  final Schedule schedule;
  final bool chosen;
  final VoidCallback onTap;

  static (IconData, String, String?) _look(Schedule schedule) => switch (schedule) {
    Schedule.none => (Icons.shopping_bag_rounded, 'No prescription', null),
    Schedule.h => (Icons.description_rounded, 'Prescription (Rx)', 'Schedule H'),
    Schedule.h1 => (Icons.history_edu_rounded, 'Schedule H1', 'In store only'),
    Schedule.x => (Icons.lock_rounded, 'Schedule X', 'In store only'),
  };

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (icon, name, line) = _look(schedule);
    return Pressable(
      onTap: onTap,
      depth: 0.98,
      selected: chosen,
      label: line == null ? name : '$name\n$line',
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: AnimatedContainer(
        duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: chosen ? pal.soft : pal.surface,
          borderRadius: Corner.medium,
          border: Border.all(color: chosen ? pal.primary : pal.surface, width: 2),
        ),
        child: Row(
          children: [
            IconWell(icon, color: chosen ? pal.primary : null, ink: chosen ? pal.onPrimary : null),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: context.text.titleMedium),
                  if (line != null) Text(line, style: context.text.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: Gap.m),
            Springy(
              target: chosen ? 1 : 0,
              spring: Motion.bouncy,
              builder: (context, t, child) => Transform.scale(scale: math.max(0, t), child: child),
              child: Icon(Icons.check_circle_rounded, color: pal.primaryText, size: 26),
            ),
          ],
        ),
      ),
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
        label: 'Other names',
        helper: 'Separate with commas',
        controller: texts.alsoKnownAs,
        capitalization: TextCapitalization.words,
        maxLines: 3,
        validator: (text) => ProductChecks.names(namesOf(text!)),
        onChanged: (text) => edit((p) => p.copyWith(alsoKnownAs: namesOf(text))),
      ),
      Text('Copy from the label or leaflet', style: context.text.bodySmall),
      AppField(
        label: 'About',
        controller: texts.about,
        capitalization: TextCapitalization.sentences,
        maxLines: 6,
        maxLength: 2000,
        onChanged: (about) => edit((p) => p.copyWith(about: about)),
      ),
      AppField(
        label: 'Uses',
        helper: 'One per line',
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
        helper: 'One per line',
        controller: texts.sideEffects,
        capitalization: TextCapitalization.sentences,
        maxLines: 6,
        validator: (text) => ProductChecks.lines(linesOf(text!), 200),
        onChanged: (text) => edit((p) => p.copyWith(sideEffects: linesOf(text))),
      ),
      AppField(
        label: 'Warnings',
        helper: 'One per line',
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
