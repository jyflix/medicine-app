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
import '../new_prescription_screen.dart';
import 'basket_button.dart';
import 'care_row.dart';
import 'letters.dart';
import 'living_panel.dart';
import 'rx_look.dart';
import 'small_button.dart';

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
                    icon: Icons.notifications_off_outlined,
                    title: 'Reminders are silent',
                    subtitle: 'Allow notifications to hear when a medicine is due',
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
  const _Section(this.title, {this.action, this.onAction, required this.children});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  /// Each has a key of its own.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // Large letters leave no room for it beside the title, so it comes last.
    final beside = !context.largeLetters, link = action;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      // An action reaches further down than the title does, and is part of the distance.
      spacing: link != null && beside ? Gap.m - 10 : Gap.m,
      children: [
        SectionTitle(title, action: beside ? link : null, onAction: onAction),
        LivingPanel(
          rows: [
            ...children,
            if (link != null && !beside)
              PanelRow(key: const ValueKey('action'), title: link, onTap: onAction),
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
    final low = ref.watch(runningLowProvider);
    final rest = low.length - _few, longest = CareRow.longestWord(low.map((r) => r.medicine));
    return _Section(
      'Running low',
      children: [
        for (final r in _all || rest <= 1 ? low : low.take(_few))
          _LowRow(r, alike: longest, key: ValueKey(r.id)),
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

class _LowRow extends ConsumerWidget {
  const _LowRow(this.reminder, {super.key, required this.alike});

  final Reminder reminder;
  final String alike;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = reminder, now = ref.watch(clockProvider)();
    final product = ref.row(Col.products, r.productId);
    final whom = forWhom(ref.watch(meProvider), r);
    final supply = supplyOf(r, product: product, orders: ref.watch(ordersProvider), now: now);
    final qty = ref.watch(cartProvider.select((c) => c.items[r.productId] ?? 0));
    final news = switch (supply) {
      null => qty > 0 && product != null ? product.pack : '',
      (:final order, units: 0) => 'More is coming with ${order.number}',
      (:final order, :final units) =>
        '${count(units, unitOf(r.form))} came '
            '${_past(order.timeOf(OrderStatus.delivered)!, now)}',
    };
    return CareRow(
      picture: MedicineArt.reminder(r, size: 44),
      alike: alike,
      title: r.medicine,
      subtitle: [stockWords(r), whom, news].where((words) => words.isNotEmpty).join('\n'),
      onTap: () => context.push<void>(Paths.reminder(r.id)).ignore(),
      room: supply == null ? 104 : MediaQuery.textScalerOf(context).scale(116),
      control: switch (supply) {
        (:final order, units: 0) => SmallButton(
          'Track',
          onPressed: () => context.push<void>(Paths.customerOrder(order.id)).ignore(),
        ),
        (order: _, :final units) => SmallButton(
          'Count them',
          onPressed: () => _countIn(context, ref, units),
        ),
        null when product == null || !product.active => SmallButton(
          'Find it',
          onPressed: () => context.push<void>(Paths.searchFor(r.medicine)).ignore(),
        ),
        null => _Adding(product),
      },
    );
  }

  static String _past(DateTime at, DateTime now) => switch (dayLabel(at, now)) {
    final day && ('Today' || 'Yesterday') => day.toLowerCase(),
    final day => 'on $day',
  };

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
        '${saved.medicine}: ${stockWords(saved)}',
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
    final longest = CareRow.longestWord(plans.map((p) => p.title));
    void add() => context.push<void>(Paths.newRefill).ignore();
    return _Section(
      'Refill plans',
      action: plans.isEmpty ? null : 'New plan',
      onAction: add,
      children: [
        if (plans.isEmpty)
          PanelRow(
            key: const ValueKey('first'),
            icon: Icons.event_repeat_rounded,
            title: 'Plan a refill',
            subtitle: 'For what you buy every month. We remind you, and one tap fills the basket.',
            onTap: add,
          ),
        for (final plan in plans)
          _PlanRow(plan, today: today, alike: longest, key: ValueKey(plan.id)),
      ],
    );
  }
}

class _PlanRow extends ConsumerWidget {
  const _PlanRow(this.plan, {super.key, required this.today, required this.alike});

  final RefillPlan plan;
  final DateTime today;
  final String alike;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = plan.isDue(today);
    final items = count(plan.items.length, 'medicine');
    return CareRow(
      picture: PackStack(plan.items),
      alike: alike,
      title: plan.title,
      subtitle: plan.active ? '$items, ${plan.nextWords(today)}' : '$items, paused',
      onTap: () => context.push<void>(Paths.refill(plan.id)).ignore(),
      room: MediaQuery.textScalerOf(context).scale(84),
      control: due
          ? Builder(
              builder: (context) => SmallButton(
                'Add all',
                onPressed: () => fillBasket(context, ref, plan.items).ignore(),
              ),
            )
          : null,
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

  /// "due today", "next on Sunday", "next on 11 Jul".
  String nextWords(DateTime today) {
    final days = _daysTo(today);
    if (days >= everyDays - RefillPlans._close && days < everyDays) return 'was due just now';
    if (days == everyDays) return 'due today';
    final day = dayLabel(nextOn, today);
    return days <= 0
        ? 'due today'
        : days == 1
        ? 'due tomorrow'
        : 'next on $day';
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
              picture: RxThumb(rx),
              title: rx.patientName,
              subtitle: rx.about(now),
              control: RxTag(rx, now),
              room: MediaQuery.textScalerOf(context).scale(120),
              onTap: () => context.push<void>(Paths.customerPrescription(rx.id)).ignore(),
            ),
          ),
        PanelRow(
          key: const ValueKey('add'),
          icon: Icons.add_a_photo_outlined,
          title: 'Add a prescription',
          subtitle: all.isEmpty ? 'Send a photo, and the pharmacist fills your basket.' : null,
          onTap: () => addPrescription(context),
        ),
      ],
    );
  }
}
