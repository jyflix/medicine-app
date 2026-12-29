import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/layout.dart';
import 'directions_sheet.dart';
import 'packing_list.dart';

/// What the customer ordered on a paper, to be looked for on it one by one. Of several medicines
/// each is found or not.
class OrderedOnIt extends StatelessWidget {
  const OrderedOnIt(
    this.order, {
    super.key,
    required this.isNew,
    required this.absent,
    required this.onMark,
    required this.howTo,
    required this.onTold,
  });

  final Order order;

  /// The products nobody has looked for on it yet, on a paper that was approved before. The
  /// others were found then.
  final Set<String> isNew;

  /// What is not on the paper.
  final Set<String> absent;

  /// Tells whether a product is there.
  final void Function(String productId, {required bool found}) onMark;

  /// How a product is taken, and what to do when that was written down.
  final Directions? Function(String productId) howTo;
  final void Function(String productId, Directions how) onTold;

  @override
  Widget build(BuildContext context) {
    final lines = [...order.lines.where((l) => l.needsRx)];
    bool isOpen(OrderLine l) => isNew.isEmpty || isNew.contains(l.productId);
    // For a single one the two buttons of the page say it all.
    final canMark = lines.where(isOpen).length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Medicines',
          action: order.number,
          onAction: () => context.push<void>(Paths.shopOrder(order.id)).ignore(),
        ),
        const SizedBox(height: Gap.s),
        PanelGroup(
          children: [
            for (final line in lines)
              _Ordered(
                line,
                isNew: isNew.contains(line.productId),
                found: !absent.contains(line.productId),
                onMark: canMark && isOpen(line)
                    ? (found) => onMark(line.productId, found: found)
                    : null,
                how: howTo(line.productId),
                onTold: (how) => onTold(line.productId, how),
              ),
          ],
        ),
      ],
    );
  }
}

class _Ordered extends StatelessWidget {
  const _Ordered(
    this.line, {
    required this.isNew,
    required this.found,
    required this.onMark,
    required this.how,
    required this.onTold,
  });

  final OrderLine line;

  /// Nobody has looked for it on this paper yet, though that was approved.
  final bool isNew;
  final bool found;

  /// Null when there is nothing to choose.
  final ValueChanged<bool>? onMark;
  final Directions? how;
  final ValueChanged<Directions> onTold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Gap.l),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MedicineFace(
          art: MedicineArt.line(line, size: 50, onWell: true),
          many: line.qty,
          name: line.name,
          pack: packOf(line),
          marks: [
            if (isNew) const Tag('New', tone: Tone.warn),
            if (line.schedule.namesDoctor) Tag(line.schedule.label),
          ],
        ),
        if (onMark case final onMark?) ...[
          const SizedBox(height: 14),
          _Found(line.name, found: found, onChanged: onMark),
        ],
        Unfold(
          child: found
              ? Padding(
                  key: const ValueKey('how'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: DirectionsLine(line.name, how, onChanged: onTold),
                )
              : null,
        ),
      ],
    ),
  );
}

/// A medicine as it stands in a row about a prescription: its picture, how many packs, its name
/// and what is in a pack.
class MedicineFace extends StatelessWidget {
  const MedicineFace({
    super.key,
    required this.art,
    required this.name,
    required this.pack,
    this.many,
    this.marks = const [],
  });

  /// About 50 wide.
  final Widget art;
  final String name;

  /// What is in a pack, or how it is taken.
  final String pack;

  /// How many packs. Null where something else on the row says it.
  final int? many;
  final List<Tag> marks;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.sunken),
              child: SizedBox.square(dimension: 60, child: Center(child: art)),
            ),
            if (many case final many?) Positioned(right: -6, bottom: -4, child: HowMany(many)),
          ],
        ),
        const SizedBox(width: Gap.l),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              WholeWords(child: Text(name, style: context.text.titleMedium)),
              LayoutBuilder(
                builder: (context, box) {
                  final small = context.text.bodySmall!;
                  return Text(tied(context, pack, small, box.maxWidth), style: small);
                },
              ),
              if (marks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(spacing: 6, runSpacing: 6, children: marks),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Whether a medicine stands on the paper. Both answers are always in sight, and the chosen one
/// has its colour.
class _Found extends StatelessWidget {
  const _Found(this.name, {required this.found, required this.onChanged});

  final String name;
  final bool found;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Row(
      spacing: 10,
      children: [
        _answer(context, 'Found', Icons.check_rounded, pal.good, isFound: true),
        _answer(context, 'Not found', Icons.close_rounded, pal.bad, isFound: false),
      ],
    );
  }

  Widget _answer(
    BuildContext context,
    String words,
    IconData icon,
    Color color, {
    required bool isFound,
  }) {
    final pal = context.pal, chosen = found == isFound;
    final ink = chosen ? pal.surface : pal.muted;
    return Expanded(
      // The longer words get a little more room.
      flex: isFound ? 5 : 6,
      child: Pressable(
        shape: const StadiumBorder(),
        depth: 0.95,
        selected: chosen,
        label: '$name, ${words.toLowerCase()}',
        onTap: () => onChanged(isFound),
        child: AnimatedContainer(
          duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(Gap.s),
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: chosen ? color : pal.sunken,
          ),
          child: Center(
            heightFactor: 1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Icon(icon, size: 20, color: ink),
                Flexible(
                  child: Text(words, style: context.text.titleSmall!.copyWith(color: ink)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
