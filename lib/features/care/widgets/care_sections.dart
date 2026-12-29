// The lists below the doses on the care page: what is running low, refill plans and prescriptions.

import 'dart:math' show max;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../../common/doses.dart';
import '../../common/every_minute.dart';
import '../../common/one_line.dart';
import '../new_prescription_screen.dart';
import 'basket_button.dart';
import 'care_row.dart';
import 'faced.dart';
import 'letters.dart';
import 'living_panel.dart';
import 'row_button.dart';
import 'rx_look.dart';
import 'small_button.dart';
import 'week_left.dart';

/// Says so when there are doses to come and this phone may not ring for them, because nobody has
/// allowed it yet or somebody has said no. Everything else on the page would look as if it did.
class SilentPhone extends ConsumerWidget {
  const SilentPhone({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(alertAccessProvider).value ?? AlertAccess.granted;
    final now = ref.watch(clockProvider)();
    final isSilent =
        access != AlertAccess.granted &&
        ref.watch(remindersProvider).any((r) => nextDue(r, now) != null);
    return Unfold(
      child: !isSilent
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.s),
              child: PanelGroup(
                children: [
                  PanelRow(
                    leading: IconWell(
                      Icons.notifications_off_rounded,
                      color: context.pal.warnSoft,
                      ink: context.pal.warn,
                    ),
                    title: 'Notifications are off',
                    subtitle: 'Turn on to get reminders',
                    onTap: () => askForAlerts(context, AlertTopic.reminders).ignore(),
                  ),
                ],
              ),
            ),
    );
  }
}

/// One of the lists below the doses.
class _Section extends StatelessWidget {
  const _Section(this.title, {this.action, this.icon, this.onAction, required this.children});

  final String title;

  /// See [SectionTitle].
  final String? action;
  final IconData? icon;
  final VoidCallback? onAction;

  /// Each has a key of its own.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // Very large letters leave no room for it beside the title, so it comes last.
    final action = this.action, beside = !context.largeLetters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      // An action reaches further down than the title does, and is part of the distance.
      spacing: action != null && beside ? Gap.xs : Gap.m,
      children: [
        SectionTitle(title, action: beside ? action : null, icon: icon, onAction: onAction),
        LivingPanel(
          rows: [
            ...children,
            if (action != null && !beside)
              PanelRow(key: const ValueKey('action'), title: action, onTap: onAction),
          ],
        ),
      ],
    );
  }
}

/// The medicines that are running out, each with a way into the basket.
class RunningLow extends ConsumerStatefulWidget {
  const RunningLow({super.key});

  @override
  ConsumerState<RunningLow> createState() => _RunningLowState();
}

class _RunningLowState extends ConsumerState<RunningLow> {
  static const _few = 4;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final low = ref.watch(runningLowProvider), rest = low.length - _few;
    return _Section(
      'Running low',
      children: [
        for (final r in _all || rest <= 1 ? low : low.take(_few)) _LowRow(r, key: ValueKey(r.id)),
        if (!_all && rest > 1)
          PanelRow(
            key: const ValueKey('more'),
            title: 'Show $rest more',
            trailing: Icon(Icons.expand_more_rounded, color: context.pal.muted),
            onTap: () => setState(() => _all = true),
          ),
      ],
    );
  }
}

/// A medicine that runs out: for how many days it still lasts, and a plus that puts a pack into
/// the basket. Once it is ordered, the way to the order, and after that what to add to the stock.
class _LowRow extends ConsumerWidget {
  const _LowRow(this.reminder, {super.key});

  final Reminder reminder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = reminder, me = ref.watch(meProvider);
    final product = ref.row(Col.products, r.productId);
    final supply = supplyOf(
      r,
      product: product,
      orders: ref.watch(ordersProvider),
      now: ref.watch(clockProvider)(),
    );
    Widget news(String words) =>
        Text(words, style: context.text.titleSmall!.copyWith(color: context.pal.primaryText));
    return CareRow(
      picture: Faced(
        person: me != null && ref.watch(isSharedProvider) ? personOf(me, r.patientId) : null,
        child: MedicineArt.reminder(r, size: 52),
      ),
      title: r.medicine,
      under: [
        const SizedBox(height: 2),
        switch (supply) {
          null => WeekLeft(r),
          (order: _, units: 0) => news('On the way'),
          (order: _, :final units) => news('${count(units, unitOf(r.form))} delivered'),
        },
        if (supply case (order: _, :final units) when units > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: Gap.s),
              child: SmallButton(
                'Add to stock',
                icon: Icons.add_rounded,
                onPressed: () => _countIn(context, ref, units),
              ),
            ),
          ),
      ],
      onTap: () => context.push<void>(Paths.reminder(r.id)).ignore(),
      control: switch (supply) {
        (:final order, units: 0) => _atTheEnd(
          RowButton(
            icon: Icons.two_wheeler_rounded,
            label: 'Track order',
            onTap: () => context.push<void>(Paths.customerOrder(order.id)).ignore(),
          ),
        ),
        (order: _, units: _) => null,
        null when product == null || !product.active => _atTheEnd(
          RowButton(
            icon: Icons.search_rounded,
            label: 'Find ${r.medicine}',
            onTap: () => context.push<void>(Paths.searchFor(r.medicine)).ignore(),
          ),
        ),
        null => _atTheEnd(_Adding(product)),
      },
    );
  }

  /// Puts the circle of a round button where the arrow of a row ends.
  static Widget _atTheEnd(Widget button) => Padding(
    padding: const EdgeInsets.only(right: CareRow.side - RowButton.rim),
    child: button,
  );

  /// What was delivered joins what is left at home.
  void _countIn(BuildContext context, WidgetRef ref, int units) {
    final backend = ref.read(backendProvider), api = ref.read(apiProvider);
    Future<Reminder?> add(int units) async {
      final r = backend.db.find(Col.reminders, reminder.id);
      return r == null
          ? null
          : api.saveReminder(r.copyWith(stockLeft: () => max(0, (r.stockLeft ?? 0) + units)));
    }

    // Counted in, the medicine is no longer low and this row is gone.
    final anywhere = Overlay.of(context, rootOverlay: true).context;
    attempt(anywhere, () async {
      final saved = await add(units);
      if (saved == null || !anywhere.mounted) return;
      Toast.show(
        anywhere,
        '${count(units, unitOf(saved.form))} added',
        tone: Tone.good,
        action: 'Undo',
        onAction: () => attempt(anywhere, () => add(-units)).ignore(),
      );
    }).ignore();
  }
}

/// Puts packs of [product] into the basket. The first one flies there.
class _Adding extends ConsumerWidget {
  const _Adding(this.product);

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.read(cartProvider.notifier);
    final qty = ref.watch(cartProvider.select((c) => c.items[product.id] ?? 0));
    return QuantityStepper(
      small: true,
      round: true,
      name: product.name,
      value: qty,
      max: cart.mostOf(product),
      onChanged: (next) {
        if (cart.setQty(product, next) <= qty) return;
        FlyToCart.send(context, a: Color(product.colorA), b: Color(product.colorB)).ignore();
      },
      onFull: () => Toast.show(context, cart.whyNoMore(product), tone: Tone.warn),
    );
  }
}

/// Baskets that come back every few weeks, the next one first.
class RefillPlans extends ConsumerWidget {
  const RefillPlans({super.key, required this.today});

  final DateTime today;

  /// Days around its date in which a plan offers to fill the basket straight away.
  static const _close = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(refillsProvider);
    void add() => context.push<void>(Paths.newRefill).ignore();
    return _Section(
      'Refill plans',
      action: plans.isEmpty ? null : 'New plan',
      icon: Icons.add_rounded,
      onAction: add,
      children: [
        if (plans.isEmpty)
          PanelRow(
            key: const ValueKey('first'),
            icon: Icons.event_repeat_rounded,
            title: 'New refill plan',
            subtitle: 'For regular medicines',
            onTap: add,
          ),
        for (final plan in plans) _PlanRow(plan, today: today, key: ValueKey(plan.id)),
      ],
    );
  }
}

/// A plan with its packs, its name and its next date. Close to that date also a button that puts
/// all of it into the basket.
class _PlanRow extends ConsumerWidget {
  const _PlanRow(this.plan, {super.key, required this.today});

  final RefillPlan plan;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = plan.isDue(today), next = plan.nextWords(today);
    return CareRow(
      picture: PackStack(plan.items, size: 52),
      title: plan.title,
      quiet: !plan.active,
      under: [
        if (due)
          Padding(
            padding: const EdgeInsets.only(top: Gap.s),
            child: Row(
              spacing: Gap.m,
              children: [
                Expanded(
                  child: OneLine(
                    next,
                    style: context.text.titleSmall!.copyWith(color: context.pal.warn),
                  ),
                ),
                Builder(
                  builder: (context) => SmallButton(
                    'Add all',
                    icon: Icons.add_shopping_cart_rounded,
                    onPressed: () => fillBasket(context, ref, plan.items).ignore(),
                  ),
                ),
              ],
            ),
          )
        else
          Text(next, style: context.text.bodySmall),
      ],
      onTap: () => context.push<void>(Paths.refill(plan.id)).ignore(),
      control: due ? const SizedBox(width: CareRow.side - CareRow.apart) : null,
    );
  }
}

/// When a refill plan comes round.
extension PlanDates on RefillPlan {
  int _daysTo(DateTime today) => daysBetween(today, nextOn);

  /// Close to its date, or just past it: the date moves on by itself on the day, and nobody
  /// opens the app exactly then.
  bool isDue(DateTime today) =>
      active &&
      (_daysTo(today) <= RefillPlans._close || _daysTo(today) >= everyDays - RefillPlans._close);

  /// "Due today", "Due Sunday", "Due 11 Jul".
  String nextWords(DateTime today) {
    if (!active) return 'Paused';
    final days = _daysTo(today);
    if (days >= everyDays - RefillPlans._close && days < everyDays) return 'Due now';
    return days <= 0 || days == everyDays
        ? 'Due today'
        : 'Due ${midSentence(dayLabel(nextOn, today))}';
  }
}

/// The first packs of a list, one behind the other.
class PackStack extends ConsumerWidget {
  const PackStack(this.items, {super.key, this.size = 44});

  final List<CartItem> items;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final packs = [for (final i in items) ?ref.row(Col.products, i.productId)].take(2).toList();
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: packs.isEmpty
            ? const IconWell(Icons.event_repeat_rounded)
            : Stack(
                clipBehavior: Clip.none,
                children: [
                  if (packs.length > 1)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: MedicineArt.product(packs[1], size: size * 0.72),
                    ),
                  Positioned(
                    left: -1,
                    bottom: -2,
                    child: MedicineArt.product(
                      packs[0],
                      size: size * (packs.length > 1 ? 0.82 : 1),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// The latest prescriptions and the way to the rest of them.
class PrescriptionSummary extends ConsumerWidget {
  const PrescriptionSummary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(papersProvider);
    return _Section(
      'Prescriptions',
      action: all.isEmpty ? null : 'See all',
      onAction: () => context.push<void>(Paths.customerPrescriptions).ignore(),
      children: [
        for (final rx in all.take(2))
          EveryMinute<DateTime>(
            key: ValueKey(rx.id),
            read: minuteOf,
            builder: (context, now) => CareRow(
              // As wide as the icon of the row below.
              picture: RxThumb(rx, width: 38),
              title: rx.patientName,
              under: [
                const SizedBox(height: 5),
                Align(alignment: Alignment.centerLeft, child: RxTag(rx, now)),
              ],
              onTap: () => context.push<void>(Paths.customerPrescription(rx.id)).ignore(),
            ),
          ),
        CareRow(
          key: const ValueKey('add'),
          picture: const IconWell(Icons.add_a_photo_outlined),
          title: 'Upload prescription',
          onTap: () => addPrescription(context),
        ),
      ],
    );
  }
}
