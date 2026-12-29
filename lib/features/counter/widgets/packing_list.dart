import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/layout.dart';
import '../../staff/large_text.dart';
import 'tick_ring.dart';

/// How much is in one pack of [line]: "Strip of 15". Whether they are tablets or capsules can be
/// seen in the picture, and is printed on the strip. A number stays with what it counts.
String packOf(OrderLine line) => line.pack
    .replaceFirstMapped(RegExp(r'^(Strip of \d+) (tablets|capsules)$'), (found) => found[1]!)
    .replaceAll(RegExp(r'(?<=\d) '), '\u00a0');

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
    required this.kindOf,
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

  /// What tells an item from others of its name on the shelf. Stands in its row while it is
  /// packed.
  final String Function(OrderLine line) kindOf;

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
        kind: widget.kindOf(line),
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
    required this.kind,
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
  final String kind;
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

  /// How large the place for the tick is.
  static const ringSize = 40.0;

  @override
  State<_PackingRow> createState() => _PackingRowState();
}

class _PackingRowState extends State<_PackingRow> {
  /// What stands in the row stays the same while it turns into a button and back.
  final _inside = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, line = widget.line;
    final stays = widget.stays, packed = widget.packed, asked = widget.asked;
    final ticking = widget.onTap != null;
    final large = isLargeText(context);
    final still = Motion.reduced(context);
    final what = ticking ? widget.kind : packOf(line);

    final art = SizedBox(
      width: 68,
      height: 68,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: pal.sunken),
            child: SizedBox.square(
              dimension: 64,
              child: Center(
                child: SizedBox.square(
                  key: widget.picture,
                  dimension: 54,
                  child: AnimatedOpacity(
                    // The pack that flies takes over at once, and hands back as it lands.
                    opacity: ticking && packed ? 0.16 : 1,
                    duration: ticking && packed || still
                        ? Duration.zero
                        : const Duration(milliseconds: 600),
                    curve: const Interval(0.86, 1),
                    child: MedicineArt.line(line, size: 54, onWell: true),
                  ),
                ),
              ),
            ),
          ),
          Positioned(right: -4, bottom: -2, child: _HowMany(line.qty)),
        ],
      ),
    );
    final small = context.text.bodySmall!;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WholeWords(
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
        ),
        const SizedBox(height: 2),
        LayoutBuilder(
          builder: (context, box) => Text(tied(context, what, small, box.maxWidth), style: small),
        ),
        Unfold(alignment: Alignment.topLeft, child: _marks()),
        Unfold(
          alignment: Alignment.topLeft,
          child: asked == null
              ? null
              : Padding(
                  key: ValueKey(asked),
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    asked,
                    style: small.copyWith(color: pal.primaryText, fontWeight: FontWeight.w600),
                  ),
                ),
        ),
      ],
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
                    padding: const EdgeInsets.only(left: Gap.m),
                    child: Text('${line.total}', style: numberStyle(16, color: pal.ink)),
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
                    padding: const EdgeInsets.only(left: Gap.m),
                    child: Swap(
                      child: line.hasRecalled || stays
                          ? const _Stop(key: ValueKey('stop'))
                          : asked != null
                          ? const _Asked(key: ValueKey('asked'))
                          : TickRing(packed, size: _PackingRow.ringSize),
                    ),
                  ),
                ),
              );
        return Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: large
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: Gap.m,
                  children: [
                    Row(children: [art, const Spacer(), price, ring]),
                    words,
                  ],
                )
              : Row(
                  children: [
                    art,
                    const SizedBox(width: Gap.l),
                    Expanded(child: words),
                    price,
                    ring,
                  ],
                ),
        );
      },
    );
    final spoken = [
      '${line.qty} x ${line.name}',
      if (what.isNotEmpty) what,
      ?asked,
      if (widget.batches && asked == null)
        for (final b in line.batches) _BatchMark.wordsOf(b, line),
      if (line.cold) _cold,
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
          Semantics(container: true, label: spoken, excludeSemantics: true, child: inside),
          Padding(
            // Below the words, not below the picture.
            padding: EdgeInsets.fromLTRB(large ? Gap.l : 100, 0, Gap.l, Gap.l),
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
                label: spoken,
                hint: widget.onLongPress == null ? null : 'Hold if it is not available',
                child: inside,
              ),
            ),
          )
        : Semantics(container: true, label: spoken, excludeSemantics: true, child: inside);
  }

  /// Which batch it is from, and whether it is kept in the fridge.
  Widget? _marks() {
    final line = widget.line;
    // There is no pack to compare it with while the customer thinks about another one.
    final batches = widget.batches && widget.asked == null ? line.batches : const <BatchUse>[];
    if (batches.isEmpty && !line.cold) return null;
    return Padding(
      key: ValueKey([for (final b in batches) (b.batchNo, b.recalled)].join()),
      padding: const EdgeInsets.only(top: Gap.s),
      child: Wrap(
        spacing: Gap.s,
        runSpacing: 6,
        children: [
          for (final b in batches) _BatchMark(b, line),
          if (line.cold) const Tag(_cold, icon: Icons.ac_unit_rounded),
        ],
      ),
    );
  }
}

const _cold = 'Keep cold', _counterOnly = 'Counter sale only';

/// How many packs of an item, on the corner of its picture. More than one stands out, because
/// that is what is easily overlooked.
class _HowMany extends StatelessWidget {
  const _HowMany(this.many);

  final int many;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, isMore = many > 1;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: isMore ? pal.primary : pal.surface,
          shape: StadiumBorder(
            side: BorderSide(color: isMore ? pal.surface : pal.line, width: 2),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 4, 9, 4),
          child: Text(
            '${many}x',
            style: numberStyle(14, color: isMore ? pal.onPrimary : pal.ink).copyWith(height: 1.1),
          ),
        ),
      ),
    );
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

/// Which batch to take, to compare it with the pack in one's hand.
class _BatchMark extends StatelessWidget {
  const _BatchMark(this.batch, this.line);

  final BatchUse batch;
  final OrderLine line;

  /// "Batch KVP8399", and how many to take of it when there are several.
  static String wordsOf(BatchUse b, OrderLine line) => b.recalled
      ? 'Batch ${b.batchNo} is recalled'
      : '${line.batches.length == 1 ? 'Batch' : '${b.qty} from batch'} ${b.batchNo}';

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, isOut = batch.recalled;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: isOut ? pal.badSoft : pal.sunken,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        // A number that is broken in two cannot be compared.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (isOut) Icon(Icons.front_hand_rounded, size: 14, color: pal.bad),
              Text(
                '${line.batches.length == 1 ? '' : '${batch.qty}x '}${batch.batchNo}',
                style: context.text.titleSmall!.copyWith(
                  color: isOut ? pal.bad : pal.ink,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why an item cannot go with a rider, and the way out.
class _StaysHere extends StatelessWidget {
  const _StaysHere({required this.onTakeOff});

  final VoidCallback? onTakeOff;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: Gap.m,
    runSpacing: Gap.s,
    children: [
      const ExcludeSemantics(
        child: Tag(_counterOnly, icon: Icons.storefront_rounded, tone: Tone.bad),
      ),
      if (onTakeOff != null)
        CapsuleButton(
          label: 'Remove',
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
    dimension: _PackingRow.ringSize,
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
    dimension: _PackingRow.ringSize,
    child: Icon(Icons.front_hand_rounded, size: 26, color: context.pal.bad),
  );
}
