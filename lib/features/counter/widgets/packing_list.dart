import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/layout.dart';
import '../../staff/large_text.dart';
import 'tick_ring.dart';

/// The items of an order. While the bag is packed they are ticked off one by one, and the whole
/// row is the button. A ticked item leaves an empty place behind: its pack is in the bag. Before
/// and after that the same rows say what each one costs.
class PackingList extends StatefulWidget {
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
    this.stays = const {},
    this.onTakeOff,
    this.asked,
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

  /// Items that only go over the counter, so no rider may take them along. They cannot be ticked,
  /// only taken off with [onTakeOff].
  final Set<String> stays;
  final void Function(OrderLine line)? onTakeOff;

  /// The item that is missing, and what the customer was asked to take for it.
  final ({String productId, String words})? asked;

  @override
  State<PackingList> createState() => _PackingListState();
}

class _PackingListState extends State<PackingList> {
  /// The place of each item. What the customer takes instead of another one gets its place, and
  /// comes in where that one was.
  late List<int> _places = [for (final (i, _) in widget.lines.indexed) i];
  late int _free = widget.lines.length;

  @override
  void didUpdateWidget(PackingList old) {
    super.didUpdateWidget(old);
    final was = {for (final (i, l) in old.lines.indexed) l.productId: _places[i]};
    final now = {for (final l in widget.lines) l.productId};
    final swaps = old.lines.length == widget.lines.length;
    _places = [
      for (final (i, l) in widget.lines.indexed)
        was[l.productId] ?? (swaps && !now.contains(old.lines[i].productId) ? _places[i] : _free++),
    ];
  }

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final (i, line) in widget.lines.indexed)
        Stretch(
          key: ValueKey(_places[i]),
          // What leaves goes under the edge of its row, and not over what stands above the card.
          child: ClipRect(
            child: Swap(duration: Motion.slow, waits: true, child: _row(i, line)),
          ),
        ),
    ],
  );

  Widget _row(int i, OrderLine line) {
    final id = line.productId, packed = widget.packed.contains(id);
    final onTick = widget.onTick, onMissing = widget.onMissing, onTakeOff = widget.onTakeOff;
    return Shaker(
      key: widget.shakerOf(id),
      child: _PackingRow(
        index: i,
        line: line,
        maker: widget.makerOf(line),
        packed: packed,
        picture: widget.pictureOf(id),
        batches: widget.batches,
        flagged: widget.flagged.contains(id),
        stays: widget.stays.contains(id),
        asked: widget.asked?.productId == id && !packed ? widget.asked!.words : null,
        onTap: onTick == null ? null : () => onTick(line, !packed),
        onLongPress: onMissing == null ? null : () => onMissing(line),
        onTakeOff: onTakeOff == null ? null : () => onTakeOff(line),
      ),
    );
  }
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
    required this.stays,
    required this.asked,
    required this.onTap,
    required this.onLongPress,
    required this.onTakeOff,
  });

  final int index;
  final OrderLine line;
  final String maker;
  final bool packed;
  final Key picture;
  final bool batches;
  final bool flagged;

  /// It may not leave the shop with a rider.
  final bool stays;

  /// What the customer was asked to take instead. Null while there is no question.
  final String? asked;

  /// Null while there is nothing to tick.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onTakeOff;

  @override
  State<_PackingRow> createState() => _PackingRowState();
}

class _PackingRowState extends State<_PackingRow> {
  /// What stands in the row stays the same while it turns into a button and back.
  final _inside = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, line = widget.line, maker = widget.maker;
    final stays = widget.stays, packed = widget.packed, asked = widget.asked;
    final ticking = widget.onTap != null;
    final large = isLargeText(context);
    final still = Motion.reduced(context);
    // Whether they are tablets or capsules can be seen, and is on the strip.
    final pack = line.pack.replaceFirstMapped(
      RegExp(r'^(Strip of \d+) (tablets|capsules)$'),
      (found) => found[1]!,
    );
    final what = maker.isEmpty || pack.isEmpty
        ? '$maker$pack'
        : '$maker, ${pack[0].toLowerCase()}${pack.substring(1)}';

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
    final name = WholeWords(
      child: Text.rich(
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
      ),
    );
    final small = context.text.bodySmall!;
    final whatItIs = LayoutBuilder(
      builder: (context, box) =>
          WholeWords(child: Text(tied(context, what, small, box.maxWidth), style: small)),
    );
    final facts = [
      Unfold(
        alignment: Alignment.topLeft,
        // There is no pack to compare it with.
        child: !widget.batches || asked != null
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
      Unfold(
        alignment: Alignment.topLeft,
        child: asked == null
            ? null
            : Padding(
                key: ValueKey(asked),
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  asked,
                  style: context.text.bodySmall!.copyWith(
                    color: pal.primaryText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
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
                      child: line.hasRecalled || stays
                          ? const _Stop(key: ValueKey('stop'))
                          : asked != null
                          ? const _Asked(key: ValueKey('asked'))
                          : TickRing(packed),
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
                    whatItIs,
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
                              Expanded(child: whatItIs),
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
      ?asked,
      if (widget.batches && asked == null)
        for (final b in line.batches)
          b.recalled ? 'Batch ${b.batchNo} is recalled' : 'Batch ${_Batches.words(b, line)}',
      if (line.cold) 'From the fridge',
      if (widget.flagged) 'See the warning above',
      if (stays)
        _counterOnly
      else if (ticking)
        packed ? 'In the bag' : 'Not in the bag yet'
      else
        '${line.total}',
    ].join(', ');
    if (stays) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(container: true, label: words, excludeSemantics: true, child: inside),
          Padding(
            // Below the words, not below the picture.
            padding: EdgeInsets.fromLTRB(large ? 12 : 84, 0, 14, 10),
            child: _StaysHere(onTakeOff: widget.onTakeOff),
          ),
        ],
      );
    }
    return ticking
        ? MergeSemantics(
            child: Semantics(
              onLongPress: widget.onLongPress,
              child: Pressable(
                onTap: widget.onTap,
                onLongPress: widget.onLongPress,
                depth: 0.985,
                haptic: false,
                selected: packed,
                label: words,
                hint: widget.onLongPress == null ? null : 'Hold if it is not available',
                child: inside,
              ),
            ),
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
            child: Text(
              b.recalled
                  ? '${b.batchNo} is recalled'
                  // The month stays with its year.
                  : words(b, line).replaceFirst(RegExp(r' (?=\d{4}$)'), '\u00A0'),
            ),
          ),
      ],
    );
  }
}

const _counterOnly = 'Only handed over in the shop';

/// Why an item cannot go with a rider, and the way out.
class _StaysHere extends StatelessWidget {
  const _StaysHere({required this.onTakeOff});

  final VoidCallback? onTakeOff;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: Gap.m,
    runSpacing: Gap.xs,
    children: [
      ExcludeSemantics(
        child: Text(
          _counterOnly,
          style: context.text.bodySmall!.copyWith(
            color: context.pal.bad,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      if (onTakeOff != null)
        CapsuleButton(
          label: 'Take off',
          small: true,
          expand: false,
          tone: ButtonTone.danger,
          onPressed: onTakeOff,
        ),
    ],
  );
}

/// Stands where the tick would be while the customer thinks about something else for an item.
class _Asked extends StatelessWidget {
  const _Asked({super.key});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 36,
    child: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.soft),
      child: Icon(Icons.more_horiz_rounded, size: 24, color: context.pal.onSoft),
    ),
  );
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
