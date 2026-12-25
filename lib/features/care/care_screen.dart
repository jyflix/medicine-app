import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import 'doses.dart';
import 'widgets/basket_button.dart';
import 'widgets/care_sections.dart';
import 'widgets/day_list.dart';
import 'widgets/day_words.dart';
import 'widgets/grains.dart';
import 'widgets/ticking.dart';

/// Today's medicines, and everything around them: the days before, what is running low,
/// refill plans and prescriptions.
class CareScreen extends StatelessWidget {
  const CareScreen({super.key});

  // Follows the clock, so that a phone left open overnight wakes up on the new day.
  @override
  Widget build(BuildContext context) => Ticking<DateTime>(
    read: dayOf,
    builder: (_, today) => _CareView(today: today),
  );
}

class _CareView extends ConsumerStatefulWidget {
  const _CareView({required this.today});

  final DateTime today;

  @override
  ConsumerState<_CareView> createState() => _CareViewState();
}

class _CareViewState extends ConsumerState<_CareView> {
  final _scroll = ScrollController();
  final _rings = <DateTime, GlobalKey>{};

  /// Null is today, whichever day that is.
  DateTime? _picked;

  /// Which way the last change of day went.
  bool _onward = true;

  /// Doses whose grains are still on their way to the ring. It counts them as they land.
  final _airborne = <String>{};

  DateTime get _day => _picked ?? widget.today;

  @override
  void didUpdateWidget(_CareView old) {
    super.didUpdateWidget(old);
    if (_picked == null && old.today != widget.today) _onward = true;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pick(DateTime day) {
    if (day == _day) return;
    setState(() {
      _onward = day.isAfter(_day);
      _picked = day == widget.today ? null : day;
    });
  }

  /// The doses as the ring shows them.
  List<Dose> _landed(List<Dose> doses) => [
    for (final d in doses)
      d.isTaken && _airborne.contains(d.id) ? (reminder: d.reminder, dueAt: d.dueAt, log: null) : d,
  ];

  void _answer(Dose dose, DoseState? answer, Offset from) {
    final day = _day, doses = ref.read(dosesProvider(day));
    final flies = answer == DoseState.taken && !Motion.reduced(context);
    final seat = doses.where((d) => d.isTaken).length;
    if (flies) setState(() => _airborne.add(dose.id));
    attempt(context, () => ref.read(answersProvider.notifier).give(dose, answer)).ignore();
    if (!flies) return;
    // The last one closes the ring, which nobody should miss.
    if (doses.every((d) => !d.isOpen || d.id == dose.id) && _scroll.hasClients) {
      _scroll.animateTo(0, duration: Motion.slow, curve: Motion.travel).ignore();
    }
    final r = dose.reminder, pal = context.pal;
    GrainFlight.launch(
      context,
      from: from,
      to: () => _mouth(day, seat, doses.length),
      own: (Color(r.colorA), Color(r.colorB)),
      ring: (pal.primary, pal.accent),
      onLand: () {
        if (mounted) setState(() => _airborne.remove(dose.id));
      },
    );
  }

  /// Where the ring fills next. With the ring out of sight, somewhere above the page.
  Offset _mouth(DateTime day, int seat, int total) {
    final box = _rings[day]?.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(ringMouth(seat, total, box.size.shortestSide))
        : Offset(MediaQuery.sizeOf(context).width / 2, -30);
  }

  @override
  Widget build(BuildContext context) {
    final today = widget.today, day = _day;
    final reminders = ref.watch(remindersProvider);
    final nothing =
        reminders.isEmpty &&
        ref.watch(refillsProvider).isEmpty &&
        ref.watch(papersProvider).isEmpty;
    void add() => context.push<void>(Paths.newReminder).ignore();

    Widget piece(int index, Widget child, {double top = Gap.xl}) => PageSliver(
      top: top,
      child: SliverToBoxAdapter(
        child: Arrive(index: index, child: child),
      ),
    );

    return AppPage(
      title: 'Care',
      subtitle: nothing || reminders.isEmpty ? null : dayTitle(day, today),
      controller: _scroll,
      actions: [
        if (!nothing) RoundButton(icon: Icons.add_rounded, label: 'Add a reminder', onTap: add),
        const BasketButton(),
      ],
      slivers: nothing
          ? [
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  art: const Spot(SpotKind.reminders, size: 190),
                  title: 'Never miss a dose',
                  body:
                      'Add the medicines you or your family take. The phone reminds you, and '
                      'you tick each dose off here.',
                  action: 'Add a medicine',
                  onAction: add,
                ),
              ),
            ]
          : [
              if (reminders.isEmpty)
                piece(0, _Invitation(onAdd: add), top: Gap.s)
              else ...[
                piece(0, _dayCard(day), top: Gap.s),
                piece(
                  1,
                  DaySlide(
                    day: day,
                    onward: _onward,
                    child: DayList(day: day, today: today, onAnswer: _answer),
                  ),
                ),
              ],
              piece(
                2,
                Unfold(
                  child: ref.watch(runningLowProvider).isEmpty
                      ? null
                      : const Padding(
                          key: ValueKey('low'),
                          padding: EdgeInsets.only(top: Gap.xl),
                          child: RunningLow(),
                        ),
                ),
                top: 0,
              ),
              piece(3, RefillPlans(today: today)),
              piece(4, const PrescriptionSummary()),
            ],
    );
  }

  Widget _dayCard(DateTime day) {
    final today = widget.today;
    DateTime at(int days) => DateTime(today.year, today.month, today.day + days);
    // Always a few days to look back on, whatever day of the week it is.
    final days = [
      for (var i = -5; i <= 1; i++) tally(at(i), _landed(ref.watch(dosesProvider(at(i))))),
    ];
    return Panel(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 18),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, box) => WeekStrip(
              today: today,
              selected: day,
              onPick: _pick,
              // On a small phone rather fewer days than ones that take aiming at.
              days: days.sublist(days.length - (box.maxWidth ~/ 48).clamp(4, days.length)),
            ),
          ),
          const SizedBox(height: Gap.l),
          DaySlide(
            day: day,
            onward: _onward,
            child: _RingAndWords(
              ringKey: _rings[day] ??= GlobalKey(),
              doses: _landed(ref.watch(dosesProvider(day))),
              day: day,
              today: today,
              onToday: () => _pick(today),
            ),
          ),
        ],
      ),
    );
  }
}

/// The ring of the day beside what comes next, or above it when there is little room.
class _RingAndWords extends StatelessWidget {
  const _RingAndWords({
    required this.ringKey,
    required this.doses,
    required this.day,
    required this.today,
    required this.onToday,
  });

  final GlobalKey ringKey;
  final List<Dose> doses;
  final DateTime day, today;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final beside = box.maxWidth >= 304 && MediaQuery.textScalerOf(context).scale(10) < 12.6;
      final size = beside ? (box.maxWidth * 0.434).clamp(128.0, 184.0) : 176.0;
      final day = tally(this.day, doses);
      final ring = DoseRing(
        key: ringKey,
        taken: day.taken,
        skipped: day.skipped,
        total: day.total,
        size: size,
      );
      final words = DayWords(
        doses: doses,
        day: this.day,
        today: today,
        centred: !beside,
        onToday: onToday,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: beside
            ? Row(
                children: [
                  ring,
                  const SizedBox(width: 16),
                  Expanded(child: words),
                ],
              )
            : Column(
                children: [
                  ring,
                  const SizedBox(height: Gap.m),
                  words,
                ],
              ),
      );
    },
  );
}

/// For somebody who has prescriptions or refill plans here, and no reminders yet.
class _Invitation extends StatelessWidget {
  const _Invitation({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(Gap.xl),
    child: Column(
      children: [
        const Spot(SpotKind.reminders, size: 130),
        const SizedBox(height: Gap.m),
        Text('Never miss a dose', textAlign: TextAlign.center, style: context.text.headlineSmall),
        const SizedBox(height: 6),
        Text(
          'Add the medicines you or your family take, and tick each dose off here.',
          textAlign: TextAlign.center,
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.l),
        CapsuleButton(label: 'Add a medicine', onPressed: onAdd),
      ],
    ),
  );
}
