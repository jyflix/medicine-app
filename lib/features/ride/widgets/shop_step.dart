import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import 'figure_row.dart';
import 'job_parts.dart';
import 'offer_card.dart';

/// On the way to the pharmacy: where it is, whether the bag is ready and what belongs in it.
class ShopStep extends ConsumerWidget {
  const ShopStep(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.row(Col.settings, 'shop');
    if (shop == null) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        JobMap(
          order: order,
          shop: shop.at,
          pill: MapPill(
            icon: Icons.near_me_rounded,
            label: 'Directions',
            onTap: () => _directions(context, shop),
          ),
        ),
        JobInset(
          top: Gap.l,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PlacePanel(
                order: order,
                who: shop.name,
                phone: shop.phone,
                children: [
                  Headline(shop.name, style: context.text.headlineMedium!),
                  const SizedBox(height: 2),
                  Text(shop.addressLine, style: context.text.bodyLarge),
                  const SizedBox(height: Gap.m),
                  if (order.isScheduled)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.s),
                      child: JobFact(
                        Icons.schedule_rounded,
                        'Deliver ${midSentence(slotLabel(order.slot, ref.watch(clockProvider)()))}',
                        strong: true,
                      ),
                    ),
                  _BagState(order),
                  if (order.changeWords case final words?) ...[
                    const SizedBox(height: Gap.s),
                    JobFact(Icons.payments_rounded, words, strong: true),
                  ],
                  // It may ask for something that is easier to get here than at the door.
                  if (order.customerNote.isNotEmpty) ...[
                    const SizedBox(height: Gap.s),
                    JobFact(Icons.format_quote_rounded, order.customerNote, strong: true),
                  ],
                  if (order.isCold) ...[const SizedBox(height: Gap.s), const KeepCool()],
                ],
              ),
              const SizedBox(height: Gap.xl),
              _Bag(order),
            ],
          ),
        ),
      ],
    );
  }

  static void _directions(BuildContext context, ShopSettings shop) => Launch.directions(
    context,
    shop.at,
    name: shop.name,
    address: shop.addressLine,
    twoWheeler: true,
  ).ignore();
}

/// At the counter before the bag is: the shop ticks off one item after the other, or has to
/// take something out of the bag again.
class PackingStep extends StatelessWidget {
  const PackingStep(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => JobInset(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: Spot(SpotKind.waiting, size: 150)),
        const SizedBox(height: Gap.l),
        Text(
          order.hasRecalled ? 'One pack is being changed' : 'The shop is still packing',
          textAlign: TextAlign.center,
          style: context.text.headlineMedium,
        ),
        const SizedBox(height: Gap.xs),
        Text(
          'They know you are here. You can enter the pickup code as soon as the bag is closed.',
          textAlign: TextAlign.center,
          style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.xl),
        _Bag(order),
      ],
    ),
  );
}

/// How far the shop is with the bag, in one line that changes by itself.
class _BagState extends StatelessWidget {
  const _BagState(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) {
    final ready = order.status == OrderStatus.packed;
    return Swap(
      alignment: Alignment.centerLeft,
      child: ready
          ? JobFact(
              Icons.check_circle_rounded,
              'Ready at the counter',
              key: const ValueKey('ready'),
              ink: context.pal.good,
            )
          : JobFact(
              Icons.inventory_2_rounded,
              'Being packed, ${order.packedCount} of ${order.lines.length} done',
              key: ValueKey(order.packedCount),
            ),
    );
  }
}

/// What belongs in the bag. Each line gets its tick as the shop packs it.
class _Bag extends StatelessWidget {
  const _Bag(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, closed = order.status != OrderStatus.accepted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('${count(order.units, 'item')} in the bag'),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            for (final line in order.lines)
              PanelRow(
                leading: MedicineArt.line(line, size: 48),
                title: line.name,
                subtitle: line.cold ? '${line.pack}, from the fridge' : line.pack,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: Gap.s,
                  children: [
                    Text('x ${line.qty}', style: numberStyle(20, color: pal.ink)),
                    Swap(
                      child: closed || line.packed
                          ? Icon(
                              Icons.check_circle_rounded,
                              key: const ValueKey(true),
                              color: pal.good,
                              semanticLabel: 'packed',
                            )
                          : Icon(
                              Icons.circle_outlined,
                              key: const ValueKey(false),
                              color: pal.muted,
                              semanticLabel: 'not packed yet',
                            ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
