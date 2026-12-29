import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import 'glance.dart';
import 'job_facts.dart';
import 'job_parts.dart';

/// On the way to the pharmacy: where it is, what to take along and what belongs in the bag.
class ShopStep extends ConsumerWidget {
  const ShopStep(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.row(Col.settings, 'shop');
    if (shop == null) return const SizedBox();
    final now = ref.watch(clockProvider)();
    final toKnow = [
      if (order.isScheduled)
        PanelRow(icon: Icons.schedule_rounded, title: slotLabel(order.slot, now)),
      if (order.changeToBring.isPositive) TakeChange(order),
      if (order.isCold) const KeepCool(),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StepTitle('Go to pharmacy'),
        const SizedBox(height: Gap.s),
        Place(name: shop.name, lines: shop.addressLines),
        const SizedBox(height: Gap.page),
        JobActions(
          order: order,
          who: shop.name,
          phone: shop.phone,
          onNavigate: () => directionsToShop(context, shop),
        ),
        const SizedBox(height: Gap.xl),
        // It may ask for something that is easier to get here than at the door.
        if (order.customerNote.isNotEmpty) ...[
          NoteCard(order.customerNote),
          const SizedBox(height: Gap.m),
        ],
        if (toKnow.isNotEmpty) ...[PanelGroup(children: toKnow), const SizedBox(height: Gap.l)],
        _Bag(order),
      ],
    );
  }
}

/// At the counter before the bag is: the shop ticks off one item after the other, or has to
/// take something out of the bag again.
class PackingStep extends StatelessWidget {
  const PackingStep(this.order, {super.key, this.place});

  final Order order;

  /// See [StepTitle.place].
  final String? place;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: Gap.m),
      const Center(child: Spot(SpotKind.waiting, size: 150)),
      const SizedBox(height: Gap.xl),
      StepTitle(order.hasRecalled ? 'Being changed' : 'Being packed', place: place),
      const SizedBox(height: Gap.xs),
      Text(
        order.hasRecalled
            ? 'The pharmacy replaces a recalled medicine'
            : '${order.packedCount} of ${count(order.lines.length, 'medicine')} ready',
        style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
      ),
      const SizedBox(height: Gap.l),
      _Bag(order),
    ],
  );
}

/// Whether the bag can be picked up, on the edge of the sheet.
class BagState extends StatelessWidget {
  const BagState(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => order.status == OrderStatus.packed
      ? const GlanceWords('Ready for pickup', icon: Icons.check_circle_rounded, good: true)
      : const GlanceWords('Being packed', icon: Icons.inventory_2_rounded);
}

/// What belongs in the bag.
class _Bag extends StatelessWidget {
  const _Bag(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) {
    final closed = order.status != OrderStatus.accepted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(order.load),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            for (final line in order.lines)
              PanelRow(
                leading: _Pack(line, inBag: closed || line.packed),
                title: line.name,
                subtitle: line.cold ? 'From the fridge' : null,
                trailing: Text('x ${line.qty}', style: numberStyle(18, color: context.pal.ink)),
              ),
          ],
        ),
      ],
    );
  }
}

/// The picture of a medicine. It is pale until the shop has put it into the bag, and gets a tick.
class _Pack extends StatelessWidget {
  const _Pack(this.line, {required this.inBag});

  final OrderLine line;
  final bool inBag;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Semantics(
      label: inBag ? 'Packed' : 'Not packed yet',
      child: Springy(
        target: inBag ? 1 : 0,
        spring: Motion.bouncy,
        builder: (context, t, art) => Stack(
          clipBehavior: Clip.none,
          children: [
            Opacity(opacity: (0.4 + 0.6 * t).clamp(0, 1), child: art),
            Positioned(
              right: -4,
              bottom: -4,
              child: Transform.scale(
                scale: math.max(0, t),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: pal.surface, shape: BoxShape.circle),
                  child: Icon(Icons.check_circle_rounded, size: 22, color: pal.good),
                ),
              ),
            ),
          ],
        ),
        child: MedicineArt.line(line, size: 48),
      ),
    );
  }
}
