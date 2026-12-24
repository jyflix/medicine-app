import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'widgets/layout.dart';
import 'widgets/placing.dart';

/// The moment after the swipe: it worked, this is when it comes, and this is what happens
/// next.
class OrderPlacedScreen extends ConsumerWidget {
  const OrderPlacedScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.row(Col.orders, id);
    final party = ref.watch(celebrationProvider);
    return PopScope(
      // Going back to a basket that is empty now would make no sense.
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) context.go(Paths.customerHome);
      },
      child: order == null
          ? AppPage(
              title: 'Order',
              onBack: () => context.go(Paths.customerHome),
              children: [
                EmptyState(
                  art: const Spot(SpotKind.orders),
                  title: 'This order is not here',
                  body: 'It may belong to another account.',
                  action: 'See your orders',
                  onAction: () => context.go(Paths.customerOrders),
                ),
              ],
            )
          : _Placed(order, party: party?.orderId == id ? party : null),
    );
  }
}

class _Placed extends StatelessWidget {
  const _Placed(this.order, {required this.party});

  final Order order;

  /// The celebration that is on its way here. Null for somebody who comes back later.
  final Celebration? party;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([party?.covered, party?.landed]),
    builder: (context, _) {
      // Once it has landed everything else arrives and the rider hops on.
      final landed = party?.landed.value ?? true;
      return Scaffold(
        backgroundColor: context.pal.bg,
        extendBody: true,
        bottomNavigationBar: PinnedBar(
          child: IgnorePointer(
            ignoring: !landed,
            child: AnimatedOpacity(
              opacity: landed ? 1 : 0,
              duration: Motion.base,
              child: _WhereTo(order.id),
            ),
          ),
        ),
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Opacity(
                key: party?.scene,
                opacity: party?.covered.value ?? true ? 1 : 0,
                child: _Ride(moving: landed),
              ),
            ),
            if (landed)
              PageSliver(
                top: Gap.xl,
                child: SliverToBoxAdapter(child: _News(order)),
              ),
            SliverToBoxAdapter(
              child: Builder(
                builder: (context) =>
                    SizedBox(height: MediaQuery.paddingOf(context).bottom + Gap.l),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _WhereTo extends StatelessWidget {
  const _WhereTo(this.id);

  final String id;

  @override
  Widget build(BuildContext context) {
    final follow = CapsuleButton(
      label: 'Follow your order',
      // With the list of orders behind it, so that going back leads there.
      onPressed: () => context
        ..go(Paths.customerOrders)
        ..push<void>(Paths.customerOrder(id)).ignore(),
    );
    final shop = CapsuleButton(
      label: 'Keep shopping',
      tone: ButtonTone.soft,
      onPressed: () => context.go(Paths.customerHome),
    );
    // On a phone held sideways there is no height to spare.
    return MediaQuery.sizeOf(context).height < 480
        ? Row(
            spacing: Gap.m,
            children: [
              Expanded(child: follow),
              Expanded(child: shop),
            ],
          )
        : Column(mainAxisSize: MainAxisSize.min, spacing: Gap.s, children: [follow, shop]);
  }
}

/// The scooter that the order just landed on. The rider hops on and they are off.
class _Ride extends StatefulWidget {
  const _Ride({required this.moving});

  final bool moving;

  @override
  State<_Ride> createState() => _RideState();
}

class _RideState extends State<_Ride> {
  late bool _off = widget.moving;
  Timer? _sitting;

  @override
  void didUpdateWidget(_Ride old) {
    super.didUpdateWidget(old);
    if (widget.moving && !old.moving) {
      _sitting = Timer(const Duration(milliseconds: 560), () => setState(() => _off = true));
    }
  }

  @override
  void dispose() {
    _sitting?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RideScene(
    // On a small screen and with very large words those need the room more.
    height:
        math.min(250, MediaQuery.sizeOf(context).height * (isRoomy(context) ? 0.3 : 0.2)) +
        MediaQuery.paddingOf(context).top,
    speed: _off ? 1 : 0,
    rider: widget.moving,
  );
}

class _News extends ConsumerWidget {
  const _News(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final now = ref.watch(clockProvider)();
    final rx = ref.row(Col.prescriptions, order.prescriptionId);
    final slot = order.slot;
    final waits = order.needsRx && rx?.status == RxStatus.pending;
    final (lead, time) = order.isScheduled && slot != null
        ? (
            'We bring it ${midSentence(dayLabel(slot.start, now))}',
            '${clockLabel(slot.start)} to ${clockLabel(slot.end)}',
          )
        : ('It should be with you around', clockLabel(order.eta ?? now));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Arrive(
          child: Semantics(
            header: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Order placed!', style: context.text.displaySmall),
            ),
          ),
        ),
        const SizedBox(height: Gap.s),
        Arrive(
          index: 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(lead, style: context.text.bodyLarge),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(time, style: numberStyle(34, color: pal.primaryText)),
              ),
              const SizedBox(height: 6),
              Text('Order ${order.number}, ${order.bill.total}', style: context.text.bodySmall),
            ],
          ),
        ),
        const SizedBox(height: Gap.xl),
        Arrive(
          index: 2,
          child: Panel(
            child: Column(
              children: [
                _Step(
                  icon: Icons.fact_check_outlined,
                  words: waits
                      ? 'The pharmacist checks your prescription and packs the bag'
                      : 'The pharmacist packs your bag',
                ),
                const _Step(icon: Icons.two_wheeler_rounded, words: 'A rider brings it to you'),
                const _Step(
                  icon: Icons.pin_outlined,
                  words: 'Give the rider your code at the door',
                  last: true,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Gap.l),
        const Arrive(index: 3, child: _TellMe()),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.words, this.last = false});

  final IconData icon;
  final String words;
  final bool last;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          children: [
            IconWell(icon, size: 36),
            if (!last)
              Expanded(
                child: Container(
                  width: 3,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  constraints: const BoxConstraints(minHeight: 14),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: context.pal.line,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: 7, bottom: last ? 0 : 14),
            child: Text(words, style: context.text.bodyMedium),
          ),
        ),
      ],
    ),
  );
}

/// Offers a message when the rider is near, to people whose phone would not show one.
class _TellMe extends ConsumerStatefulWidget {
  const _TellMe();

  @override
  ConsumerState<_TellMe> createState() => _TellMeState();
}

class _TellMeState extends ConsumerState<_TellMe> {
  bool _granted = true;

  @override
  void initState() {
    super.initState();
    _look().ignore();
  }

  Future<void> _look() async {
    final access = await ref.read(alertsProvider).access();
    if (mounted) setState(() => _granted = access == AlertAccess.granted);
  }

  @override
  Widget build(BuildContext context) => Unfold(
    child: _granted
        ? null
        : PanelGroup(
            children: [
              PanelRow(
                icon: Icons.notifications_active_outlined,
                title: 'Tell me when it is close',
                subtitle: 'Your phone lets you know, even with the app closed',
                onTap: () async {
                  await askForAlerts(context, AlertTopic.orders);
                  await _look();
                },
              ),
            ],
          ),
  );
}
