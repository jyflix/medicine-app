import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/refunds.dart';
import '../../staff/words.dart';
import '../chats.dart';
import '../tickets.dart';
import 'landing.dart';
import 'typing.dart';

// Everything in a conversation that is not a message.

/// A small capsule in the middle, for something that nobody wrote.
class _Note extends StatelessWidget {
  const _Note(this.words, {this.more, this.icon, this.back, this.ink});

  final String words;

  /// A second line below the words, less loud.
  final String? more;
  final IconData? icon;

  /// Its colours. Without them it is as quiet as a day.
  final Color? back, ink;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, ink = this.ink ?? pal.muted;
    final style = context.text.labelMedium!.copyWith(color: ink);
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: back ?? pal.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              if (icon != null) Icon(icon, size: 16, color: ink),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: words,
                    children: [
                      if (more != null)
                        TextSpan(
                          text: '\n$more',
                          style: const TextStyle(fontWeight: FontWeight.w400),
                        ),
                    ],
                  ),
                  textAlign: more == null ? TextAlign.center : TextAlign.start,
                  style: style,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
        child: _Note(dayLabel(day, ref.watch(clockProvider)())),
      ),
    ),
  );
}

/// Where the new messages begin.
class NewsMark extends StatelessWidget {
  const NewsMark(this.howMany, {super.key});

  final int howMany;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.l, bottom: Gap.xs),
    child: _Note(
      count(howMany, 'new message'),
      back: context.pal.primary,
      ink: context.pal.onPrimary,
    ),
  );
}

/// Money that went back. Whoever takes over the conversation does not have to look for it.
class RefundMark extends ConsumerWidget {
  const RefundMark(this.refund, {super.key});

  final Refund refund;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, why = refund.reason;
    final words = '${refund.sum} refunded ${refund.how.phrase}';
    final line = Padding(
      padding: const EdgeInsets.only(top: Gap.l, bottom: Gap.xs),
      child: Semantics(
        label: [words, if (why.isNotEmpty) why, 'Only the team sees this'].join('. '),
        excludeSemantics: true,
        child: _Note(
          words,
          more: why.isEmpty ? null : asLine(why),
          icon: refund.how.icon,
          back: pal.goodSoft,
          ink: pal.good,
        ),
      ),
    );
    // Money that has just gone back comes in. Older refunds are there from the start.
    final age = ref.read(clockProvider)().difference(refund.at);
    return age < const Duration(seconds: 2) ? Arrive(child: line) : line;
  }
}

/// What happens next with a question, for whoever is waiting for the answer.
class NextMark extends StatelessWidget {
  const NextMark(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Arrive(
    index: 2,
    child: Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: _Note(words),
    ),
  );
}

/// Stands below the last message of a ticket that is solved. For a few seconds the way back is
/// right in it: a small capsule that runs empty as the time for it goes by.
class SolvedMark extends StatefulWidget {
  const SolvedMark({super.key, required this.mine, this.left, this.onUndo});

  /// Whether whoever reads this is the one who asked.
  final bool mine;

  /// How long it can still be undone. Null when it is too late, or when somebody else did it.
  final Duration? left;
  final VoidCallback? onUndo;

  @override
  State<SolvedMark> createState() => _SolvedMarkState();
}

class _SolvedMarkState extends State<SolvedMark> with TickerProviderStateMixin {
  /// 1 is all the time there is, 0 is none.
  late final _time = AnimationController(vsync: this, duration: HeldChanges.undoFor)
    ..addStatusListener((status) {
      if (status == AnimationStatus.dismissed) _close();
    });

  /// How much of the way back shows.
  late final _open = AnimationController(vsync: this, duration: Motion.base);
  late final _fold = CurvedAnimation(parent: _open, curve: Motion.out);

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void didUpdateWidget(SolvedMark old) {
    super.didUpdateWidget(old);
    if (old.left == null && widget.left != null) _begin();
  }

  @override
  void dispose() {
    _fold.dispose();
    _open.dispose();
    _time.dispose();
    super.dispose();
  }

  void _begin() {
    final left = widget.left;
    if (left == null || left <= Duration.zero) return;
    _open.value = 1;
    _time
      ..value = (left.inMilliseconds / HeldChanges.undoFor.inMilliseconds).clamp(0, 1)
      ..reverse().ignore();
  }

  void _close() {
    if (Motion.reduced(context)) {
      _open.value = 0;
    } else {
      _open.reverse().ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final words = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: Gap.s,
      children: [
        Icon(Icons.check_circle_rounded, size: 18, color: pal.good),
        Flexible(
          child: Text(
            widget.mine ? 'Solved. Reply to reopen' : 'Marked as solved',
            style: context.text.labelMedium!.copyWith(color: pal.good),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(color: pal.goodSoft, borderRadius: BorderRadius.circular(24)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  child: words,
                ),
              ),
              AnimatedBuilder(
                animation: _fold,
                builder: (context, child) => _fold.value == 0
                    ? const SizedBox.shrink()
                    : ClipRect(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: _fold.value,
                          heightFactor: _fold.value,
                          child: Opacity(opacity: _fold.value, child: child),
                        ),
                      ),
                child: _WayBack(time: _time, onTap: widget.onUndo),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Undo", on a capsule that runs empty.
class _WayBack extends StatelessWidget {
  const _WayBack({required this.time, required this.onTap});

  final Animation<double> time;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, still = Motion.reduced(context);
    return Pressable(
      onTap: onTap,
      depth: 0.94,
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 6, 6),
        child: DecoratedBox(
          decoration: ShapeDecoration(color: pal.surface, shape: const StadiumBorder()),
          child: CustomPaint(
            painter: _Left(still ? const AlwaysStoppedAnimation(0) : time, pal.good),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Text('Undo', style: context.text.labelLarge!.copyWith(color: pal.good)),
            ),
          ),
        ),
      ),
    );
  }
}

/// What is left of the time, like what is left in a glass.
class _Left extends CustomPainter {
  _Left(this.time, this.color) : super(repaint: time);

  final Animation<double> time;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..save()
    ..clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2)))
    ..drawRect(
      Rect.fromLTWH(0, 0, size.width * time.value, size.height),
      Paint()..color = color.withValues(alpha: 0.16),
    )
    ..restore();

  @override
  bool shouldRepaint(_Left old) => old.time != time || old.color != color;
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
      padding: const EdgeInsets.all(Gap.page),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Panel(
          padding: EdgeInsets.zero,
          child: EmptyState(
            // With large letters there is only room for the words.
            art: context.roomy ? const Spot(SpotKind.messages, size: 130) : const SizedBox.shrink(),
            title: 'No messages yet',
            body: switch (me.role) {
              Role.customer => 'Your pharmacy and your rider read this chat.',
              _ => '${firstNameOf(thread.customerName)} gets a notification.',
            },
          ),
        ),
      ),
    ),
  );
}
