import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/dose_languages.dart';
import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/dose_capsule.dart';
import '../../common/doses.dart';
import '../../common/every_minute.dart';
import '../../common/in_language.dart';
import 'letters.dart';
import 'small_button.dart';

/// One dose of the day: a capsule in its medicine's colours that is pulled apart when the dose
/// is taken. Tap the capsule, drag it open, or use the buttons under it.
class DoseRow extends StatefulWidget {
  const DoseRow({
    super.key,
    required this.dose,
    required this.person,
    required this.onAnswer,
    this.showPerson = true,
    this.asks = false,
    this.locked = false,
    this.settled = false,
  });

  final Dose dose;

  /// Who takes it, and whether to say so. With a single person there is nobody to tell apart.
  final Person? person;
  final bool showPerson;

  /// Shows its buttons without being asked, for a dose that is due or was missed.
  final bool asks;

  /// On a day that has not come yet, or long after it, nothing can be ticked off.
  final bool locked;

  /// Answered some time ago, so taking it back is not what anybody came for.
  final bool settled;

  /// The answer, or null to take it back. `from` is the middle of the capsule on the screen.
  final void Function(DoseState? answer, Offset from) onAnswer;

  @override
  State<DoseRow> createState() => DoseRowState();
}

/// Pulls the capsule of a [DoseRow] apart and puts it together again. A list reaches it through a
/// [GlobalKey], to [answer] for the dose or to [ask].
class DoseRowState extends State<DoseRow> with TickerProviderStateMixin {
  /// Pixels between the halves while a finger, or the spring after it, holds them.
  late final _gap = AnimationController.unbounded(vsync: this, value: 0);

  /// From a capsule at 0 to what is left of it at 1: a check, or a thin line when skipped.
  late final _pop = AnimationController(
    vsync: this,
    value: widget.dose.isOpen ? 0 : 1,
    duration: const Duration(milliseconds: 640),
    reverseDuration: const Duration(milliseconds: 380),
  );
  final _capsule = GlobalKey();

  /// Keeps the words as they move into and out of what makes them a button, so that they fade.
  final _words = GlobalKey();

  /// Kept while the capsule comes back, so it returns the way it went.
  late bool _skipped = widget.dose.isSkipped;

  /// How far apart the halves were when the capsule burst.
  double _burstAt = 0;
  bool _choices = false;

  /// Pulled far enough that letting go counts.
  bool _armed = false;

  /// How far the finger has pulled, in pixels. [_gap] follows it, and holds back from 90 on.
  double _pulled = 0;

  /// Pixels from which letting go counts as taken.
  static const _enough = 54.0;

  bool get _live => widget.dose.isOpen && !widget.locked;

  @override
  void didUpdateWidget(DoseRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final open = widget.dose.isOpen;
    if (!open) _skipped = widget.dose.isSkipped;
    if (oldWidget.dose.isOpen == open) return;
    _choices = _armed = false;
    _pulled = 0;
    if (Motion.reduced(context)) {
      _gap.value = 0;
      _pop.value = open ? 0 : 1;
    } else if (open) {
      _gap.value = 0;
      _pop.reverse();
    } else {
      _burstAt = _gap.value;
      _pop.forward();
      _spring(0);
    }
  }

  /// Lets go of the halves, and of the words they pushed aside.
  void _spring(double speed) =>
      _gap.animateWith(SpringSimulation(Motion.bouncy, _gap.value, 0, speed, snapToEnd: true));

  @override
  void dispose() {
    _gap.dispose();
    _pop.dispose();
    super.dispose();
  }

  /// Answers for this dose, as its own buttons would.
  void answer(DoseState? answer) {
    final box = _capsule.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || widget.locked) return;
    answer == null ? Haptics.tick() : Haptics.snap();
    final middle = Offset((CapsuleSize.long + math.max(0, _gap.value)) / 2, box.size.height / 2);
    widget.onAnswer(answer, box.localToGlobal(middle));
  }

  void _take() => answer(DoseState.taken);

  /// Shows its choices, as a tap on it does.
  void ask() {
    if (_live && !_choices) setState(() => _choices = true);
  }

  void _pull(DragUpdateDetails drag) {
    _pulled += drag.delta.dx;
    // Gives way easily until it counts, and then holds back.
    _gap.value = _pulled < 90 ? math.max(0, _pulled) : 90 + (_pulled - 90) * 0.25;
    final armed = _pulled >= _enough;
    if (armed == _armed) return;
    Haptics.tick();
    setState(() => _armed = armed);
  }

  void _letGo(double speed) {
    final takes = _armed || (speed > 700 && _pulled > 18);
    _pulled = 0;
    setState(() => _armed = false);
    if (takes) return _take();
    Motion.reduced(context) ? _gap.value = 0 : _spring(speed / 6);
  }

  @override
  Widget build(BuildContext context) {
    final live = _live;
    // The same widgets before and after the answer, so that the buttons fold away.
    return GestureDetector(
      excludeFromSemantics: true,
      onHorizontalDragStart: live ? (_) => _gap.stop() : null,
      onHorizontalDragUpdate: live ? _pull : null,
      onHorizontalDragEnd: live ? (d) => _letGo(d.primaryVelocity ?? 0) : null,
      onHorizontalDragCancel: live ? () => _letGo(0) : null,
      child: EveryMinute<Timing?>(
        read: (now) => live ? widget.dose.timing(now) : null,
        builder: _row,
      ),
    );
  }

  /// [timing] is null when there is nothing to answer.
  Widget _row(BuildContext context, Timing? timing) {
    final dose = widget.dose, opens = timing != null && !widget.asks;
    void toggle() => setState(() => _choices = !_choices);
    final facts = ClipRect(
      key: _words,
      child: Padding(padding: const EdgeInsets.fromLTRB(18, 12, 12, 12), child: _facts(context)),
    );
    final spoken = [
      dose.reminder.medicine,
      if (widget.person case final p? when widget.showPerson) p.isMe ? 'for you' : 'for ${p.name}',
      if (dose.isOpen) ...[
        doseWords(dose.reminder),
        'due at ${clockLabel(dose.dueAt)}',
      ] else
        dose.outcome,
    ].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            if (opens)
              Pressable(
                onTap: toggle,
                depth: 0.985,
                label: spoken,
                hint: _choices ? 'Hides the choices' : 'Shows what you can do',
                child: facts,
              )
            else if (dose.isOpen)
              Semantics(container: true, label: spoken, excludeSemantics: true, child: facts)
            else
              facts,
            Positioned(
              left: 18,
              top: 12,
              // Screen readers have the buttons for this.
              child: ExcludeSemantics(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // Long before its time a stray tap should not count as taken.
                  onTap: timing == null ? null : (timing == Timing.early ? toggle : _take),
                  child: _picture(context),
                ),
              ),
            ),
          ],
        ),
        Unfold(child: timing != null && (widget.asks || _choices) ? _buttons(timing) : null),
      ],
    );
  }

  /// The words beside the capsule, where the half that is being pulled pushes them along. Large
  /// ones go under it.
  Widget _facts(BuildContext context) {
    final pal = context.pal, dose = widget.dose, r = dose.reminder;
    final undo = Pressable(
      onTap: () => answer(null),
      label: 'Undo, ${r.medicine}',
      shape: const StadiumBorder(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          'Undo',
          style: context.text.labelMedium!.copyWith(
            color: widget.settled ? pal.muted : pal.primaryText,
          ),
        ),
      ),
    );
    final reads = dose.isOpen ? widget.person?.reads : null;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          r.medicine,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: context.text.titleMedium!.copyWith(color: dose.isOpen ? pal.ink : pal.muted),
        ),
        const SizedBox(height: 1),
        Swap(
          alignment: Alignment.topLeft,
          child: Text(
            _armed
                ? 'Let go to mark it taken'
                : dose.isOpen
                ? doseWords(r)
                : wholeTimes(dose.outcome),
            key: ValueKey((_armed, dose.isOpen, dose.outcome)),
            style: context.text.bodySmall,
          ),
        ),
        Unfold(
          alignment: Alignment.topLeft,
          child: switch (reads == null ? null : doseIn(reads, r)) {
            null => null,
            final words => InLanguage(reads!, words, key: ValueKey(words)),
          },
        ),
        if (widget.person case final p? when widget.showPerson)
          Padding(padding: const EdgeInsets.only(top: 5), child: PersonLine(p)),
      ],
    );
    final end = Swap(
      alignment: Alignment.centerRight,
      child: dose.isOpen
          ? Padding(
              key: const ValueKey('time'),
              padding: const EdgeInsets.only(right: 6),
              child: AnimatedBuilder(
                animation: _gap,
                builder: (_, child) =>
                    Opacity(opacity: (1 - _gap.value / 36).clamp(0, 1), child: child),
                child: Text(
                  clockLabel(dose.dueAt),
                  style: numberStyle(15, weight: FontWeight.w600, color: pal.ink),
                ),
              ),
            )
          : KeyedSubtree(key: const ValueKey('undo'), child: undo),
    );
    if (context.largeLetters) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(alignment: Alignment.centerRight, heightFactor: 1, child: end),
          ),
          const SizedBox(height: 2),
          words,
        ],
      );
    }
    return Row(
      children: [
        const SizedBox(width: CapsuleSize.long + 14),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: AnimatedBuilder(
                animation: _gap,
                builder: (_, child) =>
                    Transform.translate(offset: Offset(_gap.value, 0), child: child),
                child: words,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        end,
      ],
    );
  }

  Widget _picture(BuildContext context) {
    final r = widget.dose.reminder, pal = context.pal;
    return AnimatedBuilder(
      key: _capsule,
      animation: Listenable.merge([_gap, _pop]),
      builder: (context, _) => CustomPaint(
        size: const Size(CapsuleSize.long, 48),
        painter: DoseCapsulePainter(
          a: Color(r.colorA),
          b: Color(r.colorB),
          gap: _pop.isDismissed ? _gap.value : _burstAt,
          pop: _pop.value,
          skipped: _skipped,
          pocket: pal.soft,
          check: pal.primaryText,
          line: pal.past,
          faint: widget.locked,
        ),
      ),
    );
  }

  Widget _buttons(Timing timing) {
    final late = timing == Timing.late, person = widget.person;
    final who = person == null || person.isMe ? 'you' : givenNameOf(person.name);
    return Padding(
      key: const ValueKey('buttons'),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (timing != Timing.due)
            Text(
              late
                  ? 'Did $who take it?'
                  : wholeTimes('This one is due at ${clockLabel(widget.dose.dueAt)}.'),
              style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
            ),
          AnswerButtons(
            take: switch (timing) {
              Timing.early => 'Took it early',
              Timing.due => 'Take now',
              Timing.late => 'Took it',
            },
            skip: late ? 'Skipped' : 'Skip',
            onAnswer: answer,
          ),
        ],
      ),
    );
  }
}

/// Taken or skipped, side by side, or one above the other when the words are large.
class AnswerButtons extends StatelessWidget {
  const AnswerButtons({super.key, required this.take, required this.skip, required this.onAnswer});

  final String take, skip;
  final ValueChanged<DoseState> onAnswer;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      SmallButton(take, expand: true, onPressed: () => onAnswer(DoseState.taken)),
      SmallButton(skip, expand: true, onPressed: () => onAnswer(DoseState.skipped)),
    ];
    return context.largeLetters
        ? Column(spacing: 10, children: buttons)
        : Row(spacing: 10, children: [for (final b in buttons) Expanded(child: b)]);
  }
}

/// Who something is for: a small face and the first name.
class PersonLine extends StatelessWidget {
  const PersonLine(this.person, {super.key});

  final Person person;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      ExcludeSemantics(
        child: Avatar(name: person.name, tint: person.tint, size: 20),
      ),
      Flexible(
        child: Text(
          person.isMe ? 'You' : givenNameOf(person.name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelMedium!.copyWith(color: context.pal.muted),
        ),
      ),
    ],
  );
}
