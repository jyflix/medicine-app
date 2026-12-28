import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../common/doses.dart';
import '../common/every_minute.dart';
import '../common/on_paper.dart';
import 'widgets/basket_button.dart';
import 'widgets/care_sections.dart';
import 'widgets/day_list.dart';
import 'widgets/day_words.dart';
import 'widgets/fresh_papers.dart';
import 'widgets/grains.dart';
import 'widgets/letters.dart';

/// Today's medicines, and everything around them: the days before, what is running low,
/// refill plans and prescriptions.
class CareScreen extends StatelessWidget {
  const CareScreen({super.key});

  // Follows the clock, so that a phone left open overnight wakes up on the new day.
  @override
  Widget build(BuildContext context) => EveryMinute<DateTime>(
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
  final _lists = <DateTime, GlobalKey<DayListState>>{};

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

  /// Takes what is due, with the button beside the ring: one after another, so that the ring
  /// fills like a glass.
  Future<void> _takeDue(List<Dose> due, Offset from) async {
    Haptics.snap();
    for (final dose in due) {
      if (!mounted) return;
      _answer(dose, DoseState.taken, from);
      if (dose != due.last) await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    final list = _lists[_day]?.currentState;
    if (list != null && due.every(list.shows)) return;
    // Their own Undo is out of sight. First the ring, then the words.
    await Future<void>.delayed(Motion.scene * 0.8);
    if (!mounted) return;
    Toast.show(
      context,
      '${due.length == 1 ? due.first.reminder.medicine : count(due.length, 'medicine')} taken',
      icon: Icons.check_rounded,
      action: 'Undo',
      onAction: () {
        if (!mounted) return;
        attempt(context, () => ref.read(answersProvider.notifier).giveAll(due, null)).ignore();
      },
      stay: const Duration(seconds: 5),
    );
  }

  /// Where the ring fills next. With the ring out of sight, somewhere above the page.
  Offset _mouth(DateTime day, int seat, int total) {
    final box = _rings[day]?.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(RingShape(box.size.shortestSide, total).mouth(seat))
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
    final fresh = nothing ? const <(Prescription, int)>[] : ref.watch(freshPapersProvider(today));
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
                piece(0, _Invitation(fresh.firstOrNull, onAdd: add), top: Gap.s)
              else ...[
                piece(0, const SilentPhone(), top: 0),
                piece(0, _dayCard(day), top: Gap.s),
                piece(
                  1,
                  DaySlide(
                    day: day,
                    onward: _onward,
                    child: DayList(
                      key: _lists[day] ??= GlobalKey(),
                      day: day,
                      today: today,
                      onAnswer: _answer,
                    ),
                  ),
                ),
              ],
              piece(
                2,
                Unfold(
                  child: fresh.isEmpty || reminders.isEmpty
                      ? null
                      : Padding(
                          key: const ValueKey('fresh'),
                          padding: const EdgeInsets.only(top: Gap.m),
                          child: PanelGroup(
                            children: [
                              for (final (rx, open) in fresh)
                                StartRow(rx, open, key: ValueKey(rx.id)),
                            ],
                          ),
                        ),
                ),
                top: 0,
              ),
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
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: LayoutBuilder(
        builder: (context, box) {
          final beside = box.maxWidth >= 304 && MediaQuery.textScalerOf(context).scale(10) < 12.6;
          final week = WeekStrip(
            today: today,
            selected: day,
            onPick: _pick,
            // On a small phone rather fewer days than ones that take aiming at.
            days: days.sublist(days.length - (box.maxWidth ~/ 48).clamp(4, days.length)),
          );
          final ring = GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Screen readers come to the list by themselves.
            excludeFromSemantics: true,
            onTap: () => _lists[day]?.currentState?.reveal(),
            child: DaySlide(
              day: day,
              onward: _onward,
              child: _RingAndWords(
                ringKey: _rings[day] ??= GlobalKey(),
                beside: beside,
                doses: _landed(ref.watch(dosesProvider(day))),
                day: day,
                today: today,
                onToday: () => _pick(today),
                onTake: (due, from) => _takeDue(due, from).ignore(),
              ),
            ),
          );
          return Column(
            children: beside
                ? [
                    const SizedBox(height: 10),
                    week,
                    const SizedBox(height: Gap.l),
                    ring,
                    const SizedBox(height: 18),
                  ]
                // What is due now comes first where there is little room.
                : [
                    const SizedBox(height: 18),
                    ring,
                    const SizedBox(height: Gap.xl),
                    week,
                    const SizedBox(height: 10),
                  ],
          );
        },
      ),
    );
  }
}

/// The ring of the day beside what comes next, or above it when there is little room.
class _RingAndWords extends StatelessWidget {
  const _RingAndWords({
    required this.ringKey,
    required this.beside,
    required this.doses,
    required this.day,
    required this.today,
    required this.onToday,
    required this.onTake,
  });

  final GlobalKey ringKey;
  final bool beside;
  final List<Dose> doses;
  final DateTime day, today;
  final VoidCallback onToday;
  final void Function(List<Dose> due, Offset from) onTake;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = beside
          ? (box.maxWidth * 0.434).clamp(128.0, 184.0)
          : (MediaQuery.sizeOf(context).height * 0.2).clamp(112.0, 176.0);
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
        onTake: onTake,
      );
      // With large letters on a small phone, what to do now has to come before everything.
      final tight = !context.roomy && MediaQuery.sizeOf(context).height < 700;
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
                spacing: tight ? Gap.xl : Gap.m,
                children: tight ? [words, ring] : [ring, words],
              ),
      );
    },
  );
}

/// For somebody who has prescriptions or refill plans here, and no reminders yet.
class _Invitation extends StatelessWidget {
  const _Invitation(this.fresh, {required this.onAdd});

  /// A prescription with everything a reminder needs, and how many that makes.
  final (Prescription, int)? fresh;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.all(context.largeLetters ? Gap.l : Gap.xl),
    child: Column(
      children: [
        const Spot(SpotKind.reminders, size: 130),
        const SizedBox(height: Gap.m),
        Text('Never miss a dose', textAlign: TextAlign.center, style: context.text.headlineSmall),
        const SizedBox(height: 6),
        Text(
          switch (fresh) {
            (final rx, _) =>
              'We know the times from the prescription for ${givenNameOf(rx.patientName)}. The phone '
                  'reminds you, and you tick each dose off here.',
            null => 'Add the medicines you or your family take, and tick each dose off here.',
          },
          textAlign: TextAlign.center,
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.l),
        switch (fresh) {
          (final rx, final open) => CapsuleButton(
            label: startWords(open),
            icon: context.largeLetters ? null : Icons.alarm_add_rounded,
            onPressed: () => openStart(context, rx),
          ),
          null => CapsuleButton(label: 'Add a medicine', onPressed: onAdd),
        },
      ],
    ),
  );
}
