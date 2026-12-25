import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../chats.dart';
import 'landing.dart';
import 'typing.dart';

/// Everything in a conversation that is not a message.

/// The day from here on.
class DayMark extends ConsumerWidget {
  const DayMark(this.day, {super.key, this.arrival});

  final DateTime day;

  /// Set when the first message of the day has just come in.
  final Arrival? arrival;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Landing(
    arrival: arrival,
    builder: (context, _, after) => FadeTransition(
      opacity: after,
      child: Padding(
        padding: const EdgeInsets.only(top: Gap.xl, bottom: Gap.xs),
        child: Text(
          dayLabel(day, ref.watch(clockProvider)()),
          textAlign: TextAlign.center,
          style: context.text.labelMedium!.copyWith(color: context.pal.muted),
        ),
      ),
    ),
  );
}

/// Where the new messages begin.
class NewsMark extends StatelessWidget {
  const NewsMark(this.howMany, {super.key});

  final int howMany;

  @override
  Widget build(BuildContext context) {
    final line = Expanded(child: Divider(color: context.pal.primaryText.withValues(alpha: 0.35)));
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l, bottom: Gap.xs),
      child: Row(
        spacing: Gap.m,
        children: [
          line,
          Flexible(
            flex: 0,
            child: Text(
              count(howMany, 'new message'),
              style: context.text.labelMedium!.copyWith(color: context.pal.primaryText),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

/// Stands below the last message of a ticket that is solved.
class SolvedMark extends StatelessWidget {
  const SolvedMark({super.key, required this.mine});

  /// Whether whoever reads this is the one who asked.
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(color: pal.goodSoft, borderRadius: Corner.medium),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: Gap.s,
              children: [
                Icon(Icons.check_circle_rounded, size: 18, color: pal.good),
                Flexible(
                  child: Text(
                    mine ? 'Solved. Write again if you still need help.' : 'Marked as solved',
                    style: context.text.labelMedium!.copyWith(color: pal.good),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The grains of whoever is writing. They roll in on the left.
class WritingMark extends StatefulWidget {
  const WritingMark({super.key, required this.boxKey, required this.pal});

  final GlobalKey boxKey;
  final Pal pal;

  @override
  State<WritingMark> createState() => _WritingMarkState();
}

class _WritingMarkState extends State<WritingMark> {
  final _arrival = Arrival();

  @override
  Widget build(BuildContext context) => Landing(
    arrival: _arrival,
    builder: (context, way, _) => Padding(
      padding: const EdgeInsets.only(top: TypingCapsule.above),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ScaleTransition(
          scale: way,
          alignment: Alignment.bottomLeft,
          child: SizedBox.fromSize(
            key: widget.boxKey,
            size: TypingCapsule.size,
            child: TypingCapsule(pal: widget.pal),
          ),
        ),
      ),
    ),
  );
}

/// The way back down, with the number of messages that wait there.
class ToLatest extends StatelessWidget {
  const ToLatest({super.key, required this.shown, required this.howMany, required this.onTap});

  final bool shown;
  final int howMany;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, news = howMany > 0;
    return IgnorePointer(
      ignoring: !shown,
      child: ExcludeSemantics(
        excluding: !shown,
        child: Springy(
          target: shown ? 1 : 0,
          spring: Motion.bouncy,
          builder: (context, t, child) => Transform.scale(
            scale: t.clamp(0, 1.2),
            alignment: Alignment.bottomRight,
            child: Opacity(opacity: t.clamp(0, 1), child: child),
          ),
          child: Pressable(
            onTap: onTap,
            depth: 0.9,
            shape: const StadiumBorder(),
            label: news
                ? 'Go to the latest, ${count(howMany, 'new message')}'
                : 'Go to the latest message',
            child: Container(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: EdgeInsets.symmetric(horizontal: news ? Gap.l : 0),
              decoration: ShapeDecoration(
                color: news ? pal.primary : pal.surface,
                shape: StadiumBorder(side: BorderSide(color: news ? pal.primary : pal.line)),
                shadows: pal.lift,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: Gap.s,
                children: [
                  if (news)
                    Text(
                      '$howMany new',
                      style: context.text.labelLarge!.copyWith(color: pal.onPrimary),
                    ),
                  Icon(
                    Icons.arrow_downward_rounded,
                    size: 22,
                    color: news ? pal.onPrimary : pal.ink,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Before the first message: who reads what is written here.
class NothingYet extends StatelessWidget {
  const NothingYet(this.thread, {super.key, required this.me});

  final ChatThread thread;
  final AppUser me;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: EmptyState(
        // With large letters there is only room for the words.
        art: context.roomy ? const Spot(SpotKind.messages, size: 140) : const SizedBox.shrink(),
        title: 'No messages yet',
        body: switch (me.role) {
          Role.customer => 'The pharmacy reads what you write here, and so does your rider.',
          _ => '${firstNameOf(thread.customerName)} gets a notification when you write.',
        },
      ),
    ),
  );
}
