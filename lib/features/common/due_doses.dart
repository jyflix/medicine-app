import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'doses.dart';
import 'every_minute.dart';
import 'layout.dart' show lineWidth, unbroken;
import 'one_line.dart';

/// What has to be taken now, as one slim capsule: the medicine in one half, with the face of
/// whoever it is for, and "Take" in the other. The first half leads to Care. The second one pulls
/// the capsule apart, and once it is gone there is an Undo.
///
/// Takes no room while nothing is due, and brings the margins of the page with it.
class DueDoses extends ConsumerStatefulWidget {
  const DueDoses({super.key});

  @override
  ConsumerState<DueDoses> createState() => _DueDosesState();
}

class _DueDosesState extends ConsumerState<DueDoses> {
  /// What is being taken right now. It stays in sight until its capsule has come apart.
  List<Dose>? _going;

  /// Each capsule is a new one, so what comes next does not start out in pieces.
  int _round = 0;

  Future<void> _take(List<Dose> doses) async {
    Haptics.snap();
    setState(() => _going = doses);
    final answers = ref.read(answersProvider.notifier);
    if (await attempt(context, () => answers.giveAll(doses, DoseState.taken)) || !mounted) return;
    // Refused, so they are still due.
    setState(() {
      _going = null;
      _round++;
    });
  }

  void _gone() {
    final doses = _going;
    if (doses == null) return;
    setState(() {
      _going = null;
      _round++;
    });
    // The capsule is gone by the time somebody wants it back.
    final anywhere = Overlay.of(context, rootOverlay: true).context;
    final answers = ref.read(answersProvider.notifier);
    Toast.show(
      anywhere,
      '${_named(doses)} taken',
      icon: Icons.check_rounded,
      action: 'Undo',
      onAction: () => attempt(anywhere, () => answers.giveAll(doses, null)).ignore(),
      stay: const Duration(seconds: 5),
    );
  }

  /// "Metformin 500", "4 medicines".
  static String _named(List<Dose> doses) =>
      doses.length == 1 ? doses.first.reminder.medicine : count(doses.length, 'medicine');

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(minuteProvider), me = ref.watch(meProvider);
    final doses = _going ?? [...ref.watch(waitingDosesProvider).where((d) => d.isNow(now))];
    final side = pageInset(MediaQuery.sizeOf(context).width);
    final people = me == null
        ? const <Person>{}
        : {for (final d in doses) personOf(me, d.reminder.patientId)};
    return Unfold(
      child: doses.isEmpty
          ? null
          : Padding(
              key: ValueKey(_round),
              padding: EdgeInsets.fromLTRB(side, Gap.l, side, 0),
              child: _DueCapsule(
                title: _named(doses),
                details: doses.length == 1
                    ? doseWords(doses.first.reminder)
                    : joinWords([for (final d in doses) d.reminder.medicine]),
                // Nobody has to be told apart while all of it is for whoever holds the phone.
                people: people.any((p) => !p.isMe) ? [...people] : const [],
                take: doses.length == 1 ? 'Take' : 'Take all',
                spoken: 'Take ${doses.length == 1 ? '' : 'all '}${_named(doses)}',
                grains: [
                  for (final d in doses) ...[Color(d.reminder.colorA), Color(d.reminder.colorB)],
                ],
                opens: _going != null,
                onTake: () => unawaited(_take(doses)),
                onGone: _gone,
              ),
            ),
    );
  }
}

class _DueCapsule extends StatefulWidget {
  const _DueCapsule({
    required this.title,
    required this.details,
    required this.people,
    required this.take,
    required this.spoken,
    required this.grains,
    required this.opens,
    required this.onTake,
    required this.onGone,
  });

  final String title, details, take, spoken;

  /// Who takes it. Empty when that needs no word.
  final List<Person> people;

  /// The colours of what is inside.
  final List<Color> grains;

  /// Whether it is coming apart, or has.
  final bool opens;
  final VoidCallback onTake, onGone;

  @override
  State<_DueCapsule> createState() => _DueCapsuleState();
}

class _DueCapsuleState extends State<_DueCapsule> with SingleTickerProviderStateMixin {
  /// From the capsule at 0 to the check it leaves at 1, with a moment to see that.
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 1080));

  @override
  void initState() {
    super.initState();
    _run.addStatusListener((status) {
      if (status.isCompleted) widget.onGone();
    });
  }

  @override
  void didUpdateWidget(_DueCapsule old) {
    super.didUpdateWidget(old);
    if (widget.opens && !old.opens) _run.forward().ignore();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  static double _part(double t, double from, double to) => ((t - from) / (to - from)).clamp(0, 1);

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // Large words still stand beside each other, as they do on the basket.
    maxScaleFactor: 1.5,
    child: LayoutBuilder(
      builder: (context, box) {
        final last = lineWidth(widget.take, _takeStyle(context), MediaQuery.textScalerOf(context));
        final wide = math.max(92.0, last + _ends);
        return IgnorePointer(
          ignoring: widget.opens,
          child: AnimatedBuilder(
            animation: _run,
            builder: (context, _) => _capsule(context, box.maxWidth - wide, wide),
          ),
        );
      },
    ),
  );

  /// The two halves meet at [seam], and the last one is [wide].
  Widget _capsule(BuildContext context, double seam, double wide) {
    final pal = context.pal, still = Motion.reduced(context);
    final t = still ? _run.value.ceilToDouble() : _run.value;
    final fall = _part(t, 0.09, 0.5);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (t > 0)
          Positioned.fill(
            child: CustomPaint(
              painter: _PocketPainter(
                still ? 1 : _part(t, 0.16, 0.6),
                pocket: pal.soft,
                check: pal.onSoft,
              ),
            ),
          ),
        ExcludeSemantics(excluding: widget.opens, child: _halves(context, seam, wide, t, fall)),
        if (t > 0 && t < 0.72 && !still)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _SpillPainter(_part(t, 0.02, 0.72), seam: seam, colours: widget.grains),
              ),
            ),
          ),
      ],
    );
  }

  /// Flung a little apart first, then each falls to its own side.
  Widget _halves(BuildContext context, double seam, double wide, double t, double fall) {
    final pal = context.pal;
    final apart = 13 * Motion.out.transform(_part(t, 0, 0.16));
    final hop = math.sin(fall * math.pi) * 7, drop = fall * fall * 34;
    final fade = 1 - Curves.easeIn.transform(_part(fall, 0.1, 1));
    Widget half(Widget child, {required int side, required double turn}) => Opacity(
      opacity: fade,
      child: Transform.translate(
        offset: Offset(side * (apart + 20 * fall), drop - hop),
        child: Transform.rotate(angle: side * turn * fall, child: child),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: EdgeInsets.only(right: wide),
          child: half(_first(context, pal, seam), side: -1, turn: 0.05),
        ),
        // As high as the first one.
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: wide,
          child: half(_last(context, pal), side: 1, turn: 0.2),
        ),
      ],
    );
  }

  /// The space beside "Take".
  static const _ends = 44.0;

  static TextStyle _takeStyle(BuildContext context) => context.text.labelLarge!;

  static const _round = Radius.circular(30);

  /// Straight where the halves meet, until they part.
  Radius get _lip => widget.opens ? const Radius.circular(4) : Radius.zero;
  BorderRadius get _leftEnd => BorderRadius.horizontal(left: _round, right: _lip);
  BorderRadius get _rightEnd => BorderRadius.horizontal(left: _lip, right: _round);

  Widget _first(BuildContext context, Pal pal, double width) {
    final people = widget.people, face = context.roomy && people.isNotEmpty;
    final whom = joinWords([for (final p in people) p.isMe ? 'you' : givenNameOf(p.name)]);
    return Pressable(
      onTap: () => context.go(Paths.customerCare),
      label: '${widget.title}, now. ${whom.isEmpty ? '' : 'For $whom, '}${widget.details}',
      hint: 'Opens Care',
      depth: 0.985,
      shape: RoundedRectangleBorder(borderRadius: _leftEnd),
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        alignment: Alignment.centerLeft,
        padding: EdgeInsets.fromLTRB(face ? 12 : 24, 9, 12, 9),
        decoration: BoxDecoration(color: pal.primary, borderRadius: _leftEnd),
        child: Swap(
          alignment: Alignment.centerLeft,
          child: KeyedSubtree(
            key: ValueKey(widget.title),
            child: context.roomy ? _facts(context, pal) : _large(context, pal, whom, width - 36),
          ),
        ),
      ),
    );
  }

  /// The face, the medicine and how much of it.
  Widget _facts(BuildContext context, Pal pal) {
    final small = context.text.bodySmall!.copyWith(color: pal.onPrimary, height: 1.3);
    return Row(
      spacing: Gap.m,
      children: [
        if (widget.people case [final person])
          Avatar(name: person.name, tint: person.tint, size: 36)
        else if (widget.people.isNotEmpty)
          AvatarStack(people: [for (final p in widget.people) (name: p.name, tint: p.tint)]),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OneLine(
                widget.title,
                style: context.text.titleMedium!.copyWith(color: pal.onPrimary),
              ),
              OneLine(widget.details, style: small, least: 1),
            ],
          ),
        ),
      ],
    );
  }

  /// Very large letters leave no room for all of that, but whose medicine it is has to be there.
  Widget _large(BuildContext context, Pal pal, String whom, double width) {
    final words = widget.people.length == 1 ? '$whom: ${widget.title}' : widget.title;
    final style = context.text.titleMedium!.copyWith(color: pal.onPrimary);
    return Text(
      words,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: unbroken(context, words, style, width),
    );
  }

  Widget _last(BuildContext context, Pal pal) => Pressable(
    onTap: widget.onTake,
    label: widget.spoken,
    depth: 0.95,
    shape: RoundedRectangleBorder(borderRadius: _rightEnd),
    child: Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.fromLTRB(20, 9, _ends - 20, 9),
      decoration: BoxDecoration(color: pal.accent, borderRadius: _rightEnd),
      child: Text(widget.take, style: _takeStyle(context).copyWith(color: pal.onAccent)),
    ),
  );
}

/// The empty place a taken capsule leaves, and the check that is drawn in it.
class _PocketPainter extends CustomPainter {
  const _PocketPainter(this.t, {required this.pocket, required this.check});

  final double t;
  final Color pocket, check;

  @override
  void paint(Canvas canvas, Size size) {
    final grow = Motion.out.transform((t / 0.5).clamp(0, 1));
    final box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width * (0.9 + 0.1 * grow),
      height: size.height * (0.72 + 0.28 * grow),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(30)),
      Paint()..color = pocket.withValues(alpha: pocket.a * grow),
    );
    const mark = Size.square(32);
    canvas.translate((size.width - mark.width) / 2, (size.height - mark.height) / 2);
    CheckPainter(t: ((t - 0.3) / 0.7).clamp(0, 1), color: check).paint(canvas, mark);
  }

  @override
  bool shouldRepaint(_PocketPainter old) =>
      t != old.t || pocket != old.pocket || check != old.check;
}

/// What was inside runs out where the halves met.
class _SpillPainter extends CustomPainter {
  const _SpillPainter(this.t, {required this.seam, required this.colours});

  final double t;

  final double seam;
  final List<Color> colours;

  /// Where in the seam each grain starts, how far it flies to the side and up, its radius, and how
  /// long it waits.
  static final _grains = [
    for (var i = 0, r = math.Random(7); i < 16; i++)
      (
        at: (r.nextDouble() * 2 - 1) * 0.34,
        side: (r.nextDouble() * 2 - 1) * 46,
        up: 20 + r.nextDouble() * 46,
        size: 2.2 + r.nextDouble() * 2.2,
        wait: r.nextDouble() * 0.16,
      ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, g) in _grains.indexed) {
      final p = ((t - g.wait) / (1 - g.wait)).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final fade = 1 - Curves.easeIn.transform(((p - 0.5) / 0.5).clamp(0, 1));
      canvas.drawCircle(
        Offset(seam + g.side * p, size.height * (0.5 + g.at) - g.up * p + 118 * p * p),
        g.size * (p / 0.12).clamp(0, 1),
        Paint()..color = colours[i % colours.length].withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_SpillPainter old) => t != old.t || colours != old.colours;
}
