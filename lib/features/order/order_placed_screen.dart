import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_words.dart';
import 'widgets/checkout_parts.dart';
import 'widgets/placed_steps.dart';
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
              child: _WhereTo(order),
            ),
          ),
        ),
        body: Stack(
          children: [
            CustomScrollView(
              primary: true,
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
            const _ClockGround(),
          ],
        ),
      );
    },
  );
}

/// The two ways on from here: to the order, or back into the shop.
class _WhereTo extends StatelessWidget {
  const _WhereTo(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) {
    final Order(:id, :status) = order;
    final label = switch (status) {
      OrderStatus.arrived => 'Show your code',
      _ when status.isFailed => 'See what happened',
      _ => 'Follow your order',
    };
    final follow = CapsuleButton(
      label: label,
      step: label,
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

/// Ground for the phone's clock when very large words have scrolled up to it. This page has no bar
/// for them to go under.
class _ClockGround extends StatelessWidget {
  const _ClockGround();

  @override
  Widget build(BuildContext context) {
    final scroll = PrimaryScrollController.of(context);
    final top = MediaQuery.paddingOf(context).top, words = _Ride.heightOf(context) - top;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: scroll,
        builder: (context, child) => Opacity(
          opacity: scroll.hasClients ? ((scroll.offset - words) / Gap.xl).clamp(0, 1) : 0,
          child: child,
        ),
        child: ColoredBox(
          color: context.pal.bg,
          child: SizedBox(width: double.infinity, height: top),
        ),
      ),
    );
  }
}

/// The scooter that the order just landed on. The rider hops on and they are off.
class _Ride extends StatefulWidget {
  const _Ride({required this.moving});

  final bool moving;

  /// On a small screen and with very large words those need the room more.
  static double heightOf(BuildContext context) =>
      math.min(250, MediaQuery.sizeOf(context).height * (context.roomy ? 0.3 : 0.2)) +
      MediaQuery.paddingOf(context).top;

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
  Widget build(BuildContext context) =>
      RideScene(height: _Ride.heightOf(context), speed: _off ? 1 : 0, rider: widget.moving);
}

/// What there is to know about the order at this moment: when it comes, how far it is, and what the
/// customer can do meanwhile.
class _News extends ConsumerWidget {
  const _News(this.order);

  final Order order;

  /// Once it is at the door, or not coming at all, there is no time to name any more.
  bool get _isOver => order.status.index >= OrderStatus.arrived.index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)(), shop = ref.watch(shopProvider);
    final me = ref.watch(sessionProvider)?.userId ?? '';
    // The guard cannot take it in without the code.
    final passOn = order.status.isOpen && order.customerNote.contains(guardNote);
    return TellsNews(
      (news) => news.route == Paths.customerOrder(order.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Arrive(
            child: Semantics(
              header: true,
              child: Swap(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  key: ValueKey(order.status.isFailed),
                  fit: BoxFit.scaleDown,
                  child: Text(
                    order.status.isFailed ? 'Order ${order.number}' : 'Order placed!',
                    style: context.text.displaySmall,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.s),
          Arrive(
            index: 1,
            child: Swap(
              alignment: Alignment.topLeft,
              child: _isOver
                  ? StoryHeadline(
                      storyOf(order, now: now, me: me),
                      key: const ValueKey('story'),
                      style: context.text.headlineSmall!,
                    )
                  : _When(order, now: now, key: const ValueKey('when')),
            ),
          ),
          const SizedBox(height: Gap.xl),
          Arrive(
            index: 2,
            child: Unfold(
              child: order.status.isFailed
                  ? null
                  : Padding(
                      key: const ValueKey('steps'),
                      padding: const EdgeInsets.only(bottom: Gap.l),
                      child: Panel(
                        child: PlacedSteps(
                          order,
                          now: now,
                          rx: ref.watch(rxNeedProvider(order.id)),
                          ride: rideShare(order, shop.at),
                        ),
                      ),
                    ),
            ),
          ),
          Unfold(
            child: !passOn
                ? null
                : Padding(
                    key: const ValueKey('guard'),
                    padding: const EdgeInsets.only(bottom: Gap.l),
                    child: PanelGroup(
                      children: [
                        Builder(
                          builder: (context) => PanelRow(
                            icon: Icons.ios_share_rounded,
                            title: 'Send the guard the code',
                            subtitle: 'The rider asks for it at the door',
                            onTap: () => Share.door(context, order, shop).ignore(),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const Arrive(index: 3, child: _TellMe()),
        ],
      ),
    );
  }
}

/// When it comes.
class _When extends StatelessWidget {
  const _When(this.order, {super.key, required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final slot = order.slot;
    final (lead, time) = order.isScheduled && slot != null
        ? (
            'We bring it ${midSentence(dayLabel(slot.start, now))}',
            '${clockLabel(slot.start)} to ${clockLabel(slot.end)}',
          )
        : ('It should be with you around', clockLabel(order.eta ?? now));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(lead, style: context.text.bodyLarge),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(time, style: numberStyle(34, color: context.pal.primaryText)),
        ),
        const SizedBox(height: 6),
        Text('Order ${order.number}, ${order.bill.total}', style: context.text.bodySmall),
      ],
    );
  }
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
                subtitle: 'Works for a short while after you leave $appName',
                onTap: () async {
                  await askForAlerts(context, AlertTopic.orders);
                  await _look();
                },
              ),
            ],
          ),
  );
}
