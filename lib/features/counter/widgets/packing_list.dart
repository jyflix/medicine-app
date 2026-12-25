import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/large_text.dart';

/// The items of an order. While the bag is packed they are ticked off one by one, and the whole
/// row is the button. A ticked item leaves an empty place behind: its pack is in the bag. Before
/// and after that the same rows say what each one costs.
class PackingList extends StatelessWidget {
  const PackingList({
    super.key,
    required this.lines,
    required this.packed,
    required this.pictureOf,
    required this.shakerOf,
    required this.makerOf,
    this.batches = true,
    this.onTick,
    this.onMissing,
    this.flagged = const {},
  });

  final List<OrderLine> lines;
  final Set<String> packed;

  /// The key for an item's picture, so that the bag knows where a pack comes from.
  final GlobalKey Function(String productId) pictureOf;

  /// The key for an item's row, which shakes its head at a wrong pack.
  final Key Function(String productId) shakerOf;

  /// Several makers sell the same medicine under one name.
  final String Function(OrderLine line) makerOf;

  /// Whether to say which batch each pack is from. Nobody needs it before the first yes.
  final bool batches;

  /// Null while there is nothing to tick.
  final void Function(OrderLine line, bool packed)? onTick;

  /// Holding a row says that it is not on the shelf.
  final void Function(OrderLine line)? onMissing;

  /// Items to look at twice, because of an allergy or a double dose.
  final Set<String> flagged;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final (i, line) in lines.indexed)
        Shaker(
          key: shakerOf(line.productId),
          child: _PackingRow(
            index: i,
            line: line,
            maker: makerOf(line),
            packed: packed.contains(line.productId),
            picture: pictureOf(line.productId),
            batches: batches,
            flagged: flagged.contains(line.productId),
            onTap: switch (onTick) {
              null => null,
              final onTick => () => onTick(line, !packed.contains(line.productId)),
            },
            onLongPress: onMissing == null ? null : () => onMissing!(line),
          ),
        ),
    ],
  );
}

class _PackingRow extends StatefulWidget {
  const _PackingRow({
    required this.index,
    required this.line,
    required this.maker,
    required this.packed,
    required this.picture,
    required this.batches,
    required this.flagged,
    required this.onTap,
    required this.onLongPress,
  });

  final int index;
  final OrderLine line;
  final String maker;
  final bool packed;
  final Key picture;
  final bool batches;
  final bool flagged;

  /// Null while there is nothing to tick.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<_PackingRow> createState() => _PackingRowState();
}

class _PackingRowState extends State<_PackingRow> {
  /// What stands in the row stays the same while it turns into a button and back.
  final _inside = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, line = widget.line, maker = widget.maker;
    final ticking = widget.onTap != null, packed = widget.packed;
    final large = isLargeText(context);
    final still = Motion.reduced(context);
    // Whether they are tablets or capsules can be seen, and is on the strip.
    final pack = line.pack.replaceFirstMapped(
      RegExp(r'^(Strip of \d+) (tablets|capsules)$'),
      (found) => found[1]!,
    );
    final what = maker.isEmpty || pack.isEmpty
        ? '$maker$pack'
        : '$maker, ${pack[0].toLowerCase()}${pack.substring(1).replaceAll(' ', '\u00A0')}';

    final art = DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: pal.sunken),
      child: SizedBox.square(
        dimension: 60,
        child: Center(
          child: SizedBox.square(
            key: widget.picture,
            dimension: 52,
            child: AnimatedOpacity(
              // The pack that flies takes over at once, and hands back as it lands.
              opacity: ticking && packed ? 0.16 : 1,
              duration: ticking && packed || still
                  ? Duration.zero
                  : const Duration(milliseconds: 600),
              curve: const Interval(0.86, 1),
              child: MedicineArt.line(line, size: 52, onWell: true),
            ),
          ),
        ),
      ),
    );
    final name = Text.rich(
      TextSpan(
        text: line.name,
        children: [
          if (widget.flagged)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(Icons.warning_amber_rounded, size: 18, color: pal.warn),
              ),
            ),
        ],
      ),
      style: context.text.titleMedium,
    );
    final facts = [
      Unfold(
        alignment: Alignment.topLeft,
        child: !widget.batches
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Swap(
                  alignment: Alignment.centerLeft,
                  child: _Batches(line, compare: ticking),
                ),
              ),
      ),
      if (line.cold)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(
            spacing: 5,
            children: [
              Icon(Icons.ac_unit_rounded, size: 15, color: pal.primaryText),
              Expanded(
                child: Text(
                  'From the fridge',
                  style: context.text.bodySmall!.copyWith(
                    color: pal.primaryText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
    final amount = Text.rich(
      TextSpan(
        text: '${line.qty}',
        children: [
          TextSpan(
            text: ' x',
            style: numberStyle(15, weight: FontWeight.w600, color: pal.muted),
          ),
        ],
      ),
      style: numberStyle(24, color: line.qty > 1 ? pal.primaryText : pal.ink),
    );
    // The price gives its room to the ring, so that no line between them breaks anew.
    final inside = _Turn(
      key: _inside,
      on: ticking,
      after: widget.index,
      builder: (context, t) {
        final price = t == 1
            ? const SizedBox.shrink()
            : Align(
                alignment: Alignment.centerRight,
                widthFactor: 1 - t,
                heightFactor: 1,
                child: Opacity(
                  opacity: (1 - 2 * t).clamp(0, 1),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text('${line.total}', style: context.text.titleSmall),
                  ),
                ),
              );
        final ring = t == 0
            ? const SizedBox.shrink()
            : Align(
                alignment: Alignment.centerRight,
                widthFactor: t,
                heightFactor: 1,
                child: Transform.scale(
                  scale: t,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Swap(
                      child: line.hasRecalled ? const _Stop(key: ValueKey('stop')) : _Tick(packed),
                    ),
                  ),
                ),
              );
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
          child: large
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        art,
                        const SizedBox(width: 14),
                        amount,
                        const Spacer(),
                        price,
                        ring,
                      ],
                    ),
                    const SizedBox(height: 10),
                    name,
                    Text(what, style: context.text.bodySmall),
                    ...facts,
                  ],
                )
              : Row(
                  children: [
                    art,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: name),
                              const SizedBox(width: 10),
                              amount,
                            ],
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: Text(what, style: context.text.bodySmall)),
                              price,
                            ],
                          ),
                          ...facts,
                        ],
                      ),
                    ),
                    ring,
                  ],
                ),
        );
      },
    );
    final words = [
      '${line.qty} x ${line.name}',
      what,
      if (widget.batches)
        for (final b in line.batches)
          b.recalled ? 'Batch ${b.batchNo} is recalled' : 'Batch ${_Batches.words(b, line)}',
      if (line.cold) 'From the fridge',
      if (widget.flagged) 'See the warning above',
      if (ticking) packed ? 'In the bag' : 'Not in the bag yet' else '${line.total}',
    ].join(', ');
    return ticking
        ? Pressable(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            depth: 0.985,
            haptic: false,
            selected: packed,
            label: words,
            hint: widget.onLongPress == null ? null : 'Hold if it is not available',
            child: inside,
          )
        : Semantics(container: true, label: words, excludeSemantics: true, child: inside);
  }
}

/// Takes a row from saying what it costs (0) to being ticked off (1), one row after the other.
class _Turn extends StatelessWidget {
  const _Turn({super.key, required this.on, required this.after, required this.builder});

  final bool on;
  final int after;
  final Widget Function(BuildContext context, double t) builder;

  @override
  Widget build(BuildContext context) {
    final late = Motion.stagger * (on ? math.min(after, 8) : 0), whole = late + Motion.base;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: on ? 1 : 0),
      duration: Motion.reduced(context) ? Duration.zero : whole,
      curve: Interval(late.inMilliseconds / whole.inMilliseconds, 1, curve: Motion.out),
      builder: (context, t, _) => builder(context, t),
    );
  }
}

/// Which batch to take and until when it is good: the two things to compare with the pack in
/// one's hand.
class _Batches extends StatelessWidget {
  _Batches(this.line, {required this.compare})
    : super(key: ValueKey([for (final b in line.batches) (b.batchNo, b.recalled)].join()));

  final OrderLine line;

  /// Whether a pack is being compared right now. Before and after, the line stays quiet.
  final bool compare;

  /// "KVP8399, Mar 2027", and how many to take of it when there are several.
  static String words(BatchUse b, OrderLine line) =>
      '${line.batches.length == 1 ? '' : '${b.qty} from '}${b.batchNo}, ${monthLabel(b.expiry)}';

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final b in line.batches)
          AnimatedDefaultTextStyle(
            duration: Motion.quick,
            style: compare || b.recalled
                ? context.text.bodySmall!.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: b.recalled ? pal.bad : pal.ink,
                  )
                : context.text.bodySmall!,
            child: Text(b.recalled ? '${b.batchNo} is recalled' : words(b, line)),
          ),
      ],
    );
  }
}

/// Stands where the tick would be while an item must not go into the bag.
class _Stop extends StatelessWidget {
  const _Stop({super.key});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 36,
    child: Icon(Icons.front_hand_rounded, size: 24, color: context.pal.bad),
  );
}

/// A round box that fills up when it is ticked, and the check draws itself.
class _Tick extends StatelessWidget {
  const _Tick(this.on);

  final bool on;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      target: on ? 1 : 0,
      spring: Motion.bouncy,
      builder: (context, t, _) => CustomPaint(
        size: const Size.square(36),
        painter: _TickPainter(t: t, ring: pal.muted, fill: pal.primary, ink: pal.onPrimary),
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  const _TickPainter({required this.t, required this.ring, required this.fill, required this.ink});

  final double t;
  final Color ring, fill, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas.drawCircle(
      middle,
      r - 1.25,
      Paint()
        ..color = Color.lerp(ring.withValues(alpha: 0.7), fill, t.clamp(0, 1))!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    if (t <= 0) return;
    canvas
      ..drawCircle(middle, r * t, Paint()..color = fill)
      ..save()
      ..translate(size.width * 0.21, size.height * 0.21);
    CheckPainter(t: part(t, 0.35, 1), color: ink).paint(canvas, size * 0.58);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TickPainter old) => t != old.t || ring != old.ring || fill != old.fill;
}
