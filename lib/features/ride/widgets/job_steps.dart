import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../ride_tracker.dart';
import '../rides.dart';
import 'glance.dart';
import 'offer_card.dart';

/// The steps of a delivery that are more than a code or a payment.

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
        _Map(
          order: order,
          shop: shop.at,
          pill: MapPill(
            icon: Icons.near_me_rounded,
            label: 'Directions',
            onTap: () => _directions(context, shop),
          ),
        ),
        _Inset(
          top: Gap.l,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shop.name, style: context.text.headlineMedium),
                    const SizedBox(height: 2),
                    Text(shop.addressLine, style: context.text.bodyLarge),
                    const SizedBox(height: Gap.m),
                    if (order.isScheduled)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.s),
                        child: JobFact(
                          Icons.schedule_rounded,
                          'Deliver ${_middle(slotLabel(order.slot, ref.watch(clockProvider)()))}',
                          strong: true,
                        ),
                      ),
                    _BagState(order),
                    const SizedBox(height: Gap.l),
                    ReachRow(order: order, who: shop.name, phone: shop.phone),
                  ],
                ),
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

  static String _middle(String words) => words[0].toLowerCase() + words.substring(1);
}

/// At the counter before the bag is: the shop ticks off one item after the other.
class PackingStep extends StatelessWidget {
  const PackingStep(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) => _Inset(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: Spot(SpotKind.waiting, size: 150)),
        const SizedBox(height: Gap.l),
        Text(
          'The shop is still packing',
          textAlign: TextAlign.center,
          style: context.text.headlineMedium,
        ),
        const SizedBox(height: Gap.xs),
        Text(
          'You can enter the pickup code as soon as the bag is closed.',
          textAlign: TextAlign.center,
          style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.xl),
        _Bag(order),
      ],
    ),
  );
}

/// On the road: how far, how long, and where exactly.
class RideStep extends ConsumerWidget {
  const RideStep(this.order, {super.key, required this.share, required this.arriving});

  final Order order;
  final RideShare share;

  /// The button for directions had to make room, so the map offers them.
  final bool arriving;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.row(Col.settings, 'shop'), to = order.address;
    if (shop == null || to == null) return const SizedBox();
    final now = ref.watch(clockProvider)();
    final person = to.recipient.isEmpty ? order.customer.name : to.recipient;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: Glance.height / 2),
              child: _Map(
                order: order,
                shop: shop.at,
                riding: true,
                note: share == RideShare.demo ? 'Demo ride' : null,
                pill: MapPill(
                  icon: Icons.near_me_rounded,
                  label: 'Directions',
                  shown: arriving,
                  onTap: () => directionsTo(context, order),
                ),
              ),
            ),
            _Inset(
              child: Glance(km: order.kmLeft, minutes: order.minutesLeft(now)),
            ),
          ],
        ),
        _Inset(
          top: Gap.l,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Unfold(
                child: share.needsHelp ? _ShareAsk(share, name: order.customerFirstName) : null,
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(to.line1, style: context.text.headlineLarge),
                    if (to.line2.isNotEmpty)
                      Text(to.line2, style: context.text.titleLarge!.copyWith(height: 1.35)),
                    const SizedBox(height: Gap.m),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: Gap.s,
                      children: [
                        if (to.landmark.isNotEmpty) JobFact(Icons.flag_rounded, to.landmark),
                        if (order.customerNote.isNotEmpty)
                          JobFact(Icons.format_quote_rounded, order.customerNote, strong: true),
                        JobFact(Icons.person_rounded, person),
                        JobFact(
                          order.dueAtDoor.isZero
                              ? Icons.check_circle_rounded
                              : Icons.payments_rounded,
                          order.moneyAtDoor,
                        ),
                      ],
                    ),
                    const SizedBox(height: Gap.l),
                    ReachRow(order: order, who: person, phone: order.doorPhone),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens the way to the door in the phone's own maps app.
void directionsTo(BuildContext context, Order order) {
  final to = order.address;
  if (to == null) return;
  Launch.directions(
    context,
    to.at,
    name: order.customer.name,
    address: to.oneLine,
    twoWheeler: true,
  ).ignore();
}

/// Calling and writing, wide enough for a glove.
class ReachRow extends ConsumerWidget {
  const ReachRow({super.key, required this.order, required this.who, required this.phone});

  final Order order;
  final String who, phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    final unread = me == null ? 0 : ref.watch(jobChatProvider(order.id))?.unreadFor(me) ?? 0;
    return Row(
      spacing: Gap.m,
      children: [
        if (phone.isNotEmpty)
          Expanded(
            child: CapsuleButton(
              label: 'Call',
              icon: Icons.call_rounded,
              tone: ButtonTone.soft,
              onPressed: () => Launch.call(context, phone).ignore(),
            ),
          ),
        Expanded(
          child: CapsuleButton(
            label: 'Chat',
            icon: Icons.chat_bubble_rounded,
            tone: ButtonTone.soft,
            trailing: unread > 0 ? '$unread' : null,
            onPressed: () => openOrderChat(context, ref, order.id).ignore(),
          ),
        ),
      ],
    );
  }
}

/// Why it helps when customers can see the scooter, before the phone asks its own question.
class _ShareAsk extends StatelessWidget {
  const _ShareAsk(this.share, {required this.name});

  final RideShare share;
  final String name;

  @override
  Widget build(BuildContext context) {
    final (title, why) = switch (share) {
      RideShare.noLocation => (
        'Location is turned off',
        'Turn it on and $name can watch you come closer.',
      ),
      RideShare.blocked => (
        'Pillion may not see your location',
        'Allow it in the settings of your phone, and $name can watch you come closer.',
      ),
      _ => (
        'Let $name see you coming',
        'The map shows your position only while you carry this order. It stops when you arrive.',
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.l),
      child: Panel(
        color: context.pal.soft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.share_location_rounded, size: 28, color: context.pal.onSoft),
            const SizedBox(width: Gap.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.titleLarge!.copyWith(color: context.pal.onSoft)),
                  const SizedBox(height: 2),
                  Text(why, style: context.text.bodyLarge!.copyWith(color: context.pal.onSoft)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The map of a job, edge to edge.
class _Map extends StatelessWidget {
  const _Map({
    required this.order,
    required this.shop,
    required this.pill,
    this.riding = false,
    this.note,
  });

  final Order order;
  final GeoPoint shop;
  final Widget pill;
  final bool riding;

  /// Something to know about what the map shows.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * 0.36).clamp(210.0, 420.0);
    final side = pageInset(MediaQuery.sizeOf(context).width);
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          LiveMap(
            shop: shop,
            home: order.address?.at,
            path: order.path,
            rider: riding ? order.riderAt : null,
            heading: order.riderHeading,
            follow: riding,
            padding: riding ? const EdgeInsets.only(bottom: Glance.height / 2) : EdgeInsets.zero,
          ),
          Positioned(
            top: Gap.m,
            left: side,
            right: side,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (note != null) Flexible(child: Tag(note!, icon: Icons.play_arrow_rounded)),
                const Spacer(),
                pill,
              ],
            ),
          ),
        ],
      ),
    );
  }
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
                subtitle: line.pack,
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

/// Page margins for a part of a step. The map takes the full width.
class _Inset extends StatelessWidget {
  const _Inset({required this.child, this.top = 0});

  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) {
    final side = pageInset(MediaQuery.sizeOf(context).width);
    return Padding(padding: EdgeInsets.fromLTRB(side, top, side, 0), child: child);
  }
}
