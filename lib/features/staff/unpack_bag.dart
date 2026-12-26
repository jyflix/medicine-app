import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'large_text.dart';
import 'order_steps.dart';
import 'quiet.dart';
import 'unpack_scene.dart';

/// The bags that were not delivered and are not unpacked yet, the oldest first.
final comingBackProvider = Provider<List<Order>>(
  (ref) => [
    for (final o in ref.watch(quietOrdersProvider))
      if (o.comingBack) o,
  ]..sort((a, b) => a.updatedAt.compareTo(b.updatedAt)),
);

/// Who has the bag of [order], such as "Kiran is bringing it back".
String bringsBackWords(Order order) =>
    '${firstNameOf(order.rider?.name ?? '', unknown: 'The rider')} is bringing it back';

/// A delivery that failed: who brings the bag back and why, and the way to unpack it. It stands
/// there for as long as [Order.comingBack].
class BagComesBack extends ConsumerWidget {
  const BagComesBack(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rider = order.rider, now = ref.watch(clockProvider)();
    final since = dayTimeLabel(order.timeOf(order.status) ?? order.updatedAt, now);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                if (rider != null)
                  Avatar(name: rider.name, tint: tintOf(rider.id), size: 52)
                else
                  const IconWell(Icons.keyboard_return_rounded, size: 52),
                const SizedBox(width: Gap.l),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeWords(
                        child: Text(bringsBackWords(order), style: context.text.titleLarge),
                      ),
                      Text('Since ${midSentence(since)}', style: context.text.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (order.cancelReason.isNotEmpty) ...[
            const SizedBox(height: Gap.m),
            Text(order.cancelReason),
          ],
          const SizedBox(height: Gap.l),
          CapsuleButton(
            label: 'Unpack the bag',
            icon: Icons.shopping_bag_outlined,
            celebrate: false,
            onPressed: () => unpackBag(context, order).ignore(),
          ),
        ],
      ),
    );
  }
}

/// Goes through the bag of [order], pack by pack: what is still good goes back on the shelf, the
/// rest is thrown away.
Future<void> unpackBag(BuildContext context, Order order) =>
    showAppSheet<void>(context, title: 'Unpack the bag', builder: (_) => _Unpack(order));

class _Unpack extends ConsumerStatefulWidget {
  const _Unpack(this.order);

  final Order order;

  @override
  ConsumerState<_Unpack> createState() => _UnpackState();
}

class _UnpackState extends ConsumerState<_Unpack> {
  /// What cannot be sold again, unless somebody knows better.
  late final _spoilt = notForShelf(widget.order, ref.read(clockProvider)()).toSet();
  late final _waste = {..._spoilt};

  /// The shop knows, and everything goes to its place.
  bool _isAway = false;

  void _move(OrderLine line) {
    Haptics.snap();
    setState(() => _waste.remove(line.productId) || _waste.add(line.productId));
  }

  Future<void> _putAway() async {
    await ref.read(apiProvider).bagIsBack(widget.order.id, waste: [..._waste]);
    if (mounted) setState(() => _isAway = true);
  }

  void _close() {
    if (!mounted) return;
    Haptics.success();
    popIfOnTop(context);
    final gone = _waste.length, back = widget.order.lines.length - gone;
    Toast.show(
      context,
      gone == 0
          ? '${widget.order.number} is back on the shelf'
          : back == 0
          ? '${widget.order.number} is thrown away'
          : '${count(back, 'item')} back on the shelf, $gone thrown away',
      tone: Tone.good,
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${order.number} for ${customerOf(order)}. Look at every pack before it is sold again.',
        ),
        const SizedBox(height: Gap.m),
        UnpackScene(lines: order.lines, waste: {..._waste}, isAway: _isAway, onAway: _close),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            for (final line in order.lines)
              _Item(
                line: line,
                spoilt: _spoilt.contains(line.productId),
                waste: _waste.contains(line.productId),
                onTap: _isAway ? null : () => _move(line),
              ),
          ],
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(label: 'Put it away', onPressed: _isAway ? null : _putAway),
      ],
    );
  }
}

/// One item from the bag. A tap anywhere sends it to the other place.
class _Item extends StatelessWidget {
  const _Item({required this.line, required this.spoilt, required this.waste, required this.onTap});

  final OrderLine line;

  /// It should not be sold again.
  final bool spoilt;
  final bool waste;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, large = isLargeText(context);
    // Long names need the whole width in large letters and on a small phone.
    final below = large || MediaQuery.sizeOf(context).width < 360;
    final name = line.qty == 1 ? line.name : '${line.qty} x ${line.name}';
    final why = line.cold ? 'it was out of the fridge' : 'it is out of date';
    final where = [
      waste ? 'Throw away' : 'Back on the shelf',
      if (spoilt) waste ? why : 'although $why',
    ].join(', ');
    return Pressable(
      onTap: onTap,
      depth: 0.985,
      haptic: false,
      label: '$name, $where',
      hint: waste ? 'Puts it back on the shelf instead' : 'Throws it away instead',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
        child: Row(
          children: [
            if (!large) ...[MedicineArt.line(line, size: 46), const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: context.text.titleMedium),
                  Swap(
                    alignment: Alignment.centerLeft,
                    waits: true,
                    child: Text(
                      where,
                      key: ValueKey(waste),
                      style: context.text.bodySmall!.copyWith(
                        color: waste ? pal.bad : pal.primaryText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (below) ...[const SizedBox(height: Gap.s), _Way(waste: waste)],
                ],
              ),
            ),
            if (!below) ...[const SizedBox(width: Gap.m), _Way(waste: waste)],
          ],
        ),
      ),
    );
  }
}

/// Shelf or bin, with the thumb on the one that was chosen.
class _Way extends StatelessWidget {
  const _Way({required this.waste});

  final bool waste;

  static const _side = 44.0, _inset = 4.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      target: waste ? 1 : 0,
      builder: (context, at, _) {
        final t = at.clamp(0.0, 1.0);
        Widget icon(IconData icon, double on, Color ink) => SizedBox.square(
          dimension: _side,
          child: Icon(icon, size: 21, color: Color.lerp(pal.muted, ink, on)),
        );
        return DecoratedBox(
          decoration: ShapeDecoration(color: pal.sunken, shape: const StadiumBorder()),
          child: SizedBox(
            width: _side * 2,
            height: _side,
            child: Stack(
              children: [
                Positioned(
                  left: _inset + _side * at,
                  top: _inset,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: Color.lerp(pal.primary, pal.badSoft, t),
                      shape: const CircleBorder(),
                    ),
                    child: const SizedBox.square(dimension: _side - _inset * 2),
                  ),
                ),
                Row(
                  children: [
                    icon(Icons.shelves, 1 - t, pal.onPrimary),
                    icon(Icons.delete_outline_rounded, t, pal.bad),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
