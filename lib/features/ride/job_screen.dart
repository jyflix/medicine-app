import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import 'ride_tracker.dart';
import 'rides.dart';
import 'widgets/code_step.dart';
import 'widgets/job_ends.dart';
import 'widgets/job_steps.dart';
import 'widgets/job_strip.dart';
import 'widgets/offer_card.dart';
import 'widgets/pay_step.dart';

/// One delivery from the counter to the door, one thing to do at a time.
class JobScreen extends StatelessWidget {
  const JobScreen({super.key, required this.id});

  final String id;

  /// Another job starts from the beginning.
  @override
  Widget build(BuildContext context) => _Job(id, key: ValueKey(id));
}

class _Job extends ConsumerStatefulWidget {
  const _Job(this.id, {super.key});

  final String id;

  @override
  ConsumerState<_Job> createState() => _JobState();
}

class _JobState extends ConsumerState<_Job> {
  /// What only the person holding the phone can know: that they stand at the counter, that
  /// they are there although the map disagrees, how the customer pays, and that they paid.
  bool _atCounter = false, _thereAlready = false, _paid = false, _skipsSharing = false;
  PayMethod? _method;

  /// The job as it was when a step was finished. It stays on the screen until the capsules
  /// have clicked shut; the pharmacy is a step ahead by then.
  Order? _held;
  Timer? _onward;

  /// Handed over on this very screen, which is worth more than a summary.
  bool _celebrates = false;

  @override
  void dispose() {
    _onward?.cancel();
    super.dispose();
  }

  /// Does the [work] of a step and then rides on to the next one, after [rest].
  Future<void> _finish(
    Order order,
    Future<void> Function() work,
    Duration rest, {
    bool last = false,
  }) async {
    setState(() => _held = order);
    try {
      await work();
    } on Object {
      if (mounted) setState(() => _held = null);
      rethrow;
    }
    _onward = Timer(rest, () {
      setState(() {
        _held = null;
        _celebrates = last;
      });
    });
  }

  static const _afterCode = Duration(milliseconds: 750);
  static const _afterSwipe = Duration(milliseconds: 1400);

  JobStep _stepOf(Order order) => switch (JobStep.at(order)) {
    JobStep.shop when _atCounter => JobStep.code,
    JobStep.pay when _paid => JobStep.door,
    final step => step,
  };

  PayMethod _methodFor(Order order, ShopSettings? shop) {
    final ways = waysToPay(shop), usual = _method ?? order.payMethod;
    return ways.contains(usual) ? usual : ways.first;
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider), order = _held ?? ref.row(Col.orders, widget.id);
    if (me == null) return const AppPage(title: 'Delivery');
    if (order == null) return const JobGone();
    if (order.rider?.id != me.id) {
      return order.isOpenJob ? JobOffer(order) : const JobGone();
    }
    return switch (order.status) {
      OrderStatus.delivered when _celebrates => JobFinished(order),
      OrderStatus.returned => JobReturned(order),
      OrderStatus.delivered || OrderStatus.cancelled => JobPast(order),
      _ => _guide(order),
    };
  }

  Widget _guide(Order order) {
    final shop = ref.row(Col.settings, 'shop');
    final step = _stepOf(order), share = ref.watch(rideTrackerProvider);
    final name = order.customerFirstName, packed = order.status != OrderStatus.accepted;
    final arriving = _thereAlready || order.isNearDoor;
    final method = _methodFor(order, shop);
    return AppPage(
      title: switch (step) {
        JobStep.shop => 'Go to the pharmacy',
        JobStep.code => packed ? 'Enter the pickup code' : 'Nearly ready',
        JobStep.ride => 'Ride to $name',
        JobStep.pay => 'Collect ${order.dueAtDoor}',
        JobStep.door => 'Enter the door code',
      },
      subtitle: '${order.number}, ${count(order.units, 'item')}',
      hero: Padding(
        padding: EdgeInsets.fromLTRB(
          pageInset(MediaQuery.sizeOf(context).width),
          Gap.xs,
          pageInset(MediaQuery.sizeOf(context).width),
          Gap.l,
        ),
        child: JobStrip(steps: JobStep.of(order), step: step),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: _Onward(
            child: KeyedSubtree(
              key: ValueKey((step, packed || step != JobStep.code)),
              child: switch (step) {
                JobStep.shop => ShopStep(order),
                JobStep.code when !packed => PackingStep(order),
                JobStep.code => _Coded(
                  order: order,
                  label: 'Pickup code',
                  hint: 'Say ${order.number} at the counter. They read you four digits.',
                  from: const {Role.shopkeeper, Role.admin},
                  who: shop?.name ?? 'the pharmacy',
                  phone: shop?.phone ?? '',
                  onCode: (code) => _finish(
                    order,
                    () => ref.read(apiProvider).pickUp(order.id, code),
                    _afterCode,
                  ),
                ),
                JobStep.ride => RideStep(
                  order,
                  share: _skipsSharing && share.needsHelp ? RideShare.off : share,
                  arriving: arriving,
                ),
                JobStep.pay => _Page(
                  child: PayStep(
                    order: order,
                    shop: shop,
                    method: method,
                    onMethod: (m) => setState(() => _method = m),
                  ),
                ),
                JobStep.door => _Coded(
                  order: order,
                  label: 'Door code',
                  hint: 'Ask $name for the four digits and hand over the bag.',
                  from: const {Role.customer},
                  who: order.customer.name,
                  phone: order.doorPhone,
                  footer: _PaidRow(
                    order: order,
                    method: method,
                    onChange: () => setState(() => _paid = false),
                  ),
                  onCode: (code) => _finish(
                    order,
                    () => ref
                        .read(apiProvider)
                        .deliver(
                          order.id,
                          code,
                          paidBy: order.dueAtDoor.isPositive ? method : null,
                        ),
                    _afterCode,
                    last: true,
                  ),
                ),
              },
            ),
          ),
        ),
        PageSliver(
          top: Gap.xl,
          child: SliverToBoxAdapter(
            child: Center(
              child: order.isCollected
                  ? CapsuleButton(
                      label: 'Cannot deliver',
                      icon: Icons.undo_rounded,
                      tone: ButtonTone.soft,
                      small: true,
                      expand: false,
                      onPressed: () => _giveUp(order).ignore(),
                    )
                  : CapsuleButton(
                      label: 'Give this job back',
                      icon: Icons.undo_rounded,
                      tone: ButtonTone.soft,
                      small: true,
                      expand: false,
                      onPressed: () => _handBack(order).ignore(),
                    ),
            ),
          ),
        ),
      ],
      bottom: switch (step) {
        JobStep.shop => CapsuleButton(
          label: 'I am at the counter',
          icon: Icons.storefront_rounded,
          onPressed: () => setState(() => _atCounter = true),
        ),
        JobStep.ride => _RideDock(
          order: order,
          share: _skipsSharing ? RideShare.on : share,
          arriving: arriving,
          onSkip: () => setState(() => _skipsSharing = true),
          onThere: () => setState(() => _thereAlready = true),
          onArrived: () =>
              _finish(order, () => ref.read(apiProvider).arrive(order.id), _afterSwipe),
        ),
        JobStep.pay => CapsuleButton(
          label: switch (method) {
            PayMethod.upi => 'They paid by UPI',
            PayMethod.card => 'They paid by card',
            _ => 'I have the cash',
          },
          icon: Icons.check_rounded,
          onPressed: () => setState(() {
            _method = method;
            _paid = true;
          }),
        ),
        JobStep.code || JobStep.door => null,
      },
    );
  }

  Future<void> _giveUp(Order order) async {
    final paid = order.payStatus == PayStatus.paid || order.bill.walletUsed.isPositive;
    final reason = await askText(
      context,
      title: 'Cannot deliver ${order.number}',
      body:
          'You bring the bag back to the pharmacy and are still paid ${order.riderPay} for the '
          'trip.${paid ? ' The customer gets their money back.' : ''}',
      hint: 'What happened?',
      confirm: 'Bring it back',
      suggestions: const [
        'Nobody opens the door',
        'Nobody answers the phone',
        'I cannot find the address',
        'They do not want it any more',
        'They cannot pay',
      ],
      danger: true,
    );
    if (reason == null || !mounted) return;
    await attempt(context, () => ref.read(apiProvider).failDelivery(order.id, reason));
  }

  Future<void> _handBack(Order order) async {
    final sure = await askFirst(
      context,
      title: 'Give ${order.number} back?',
      body: 'The pharmacy offers it to the other riders. It will not come back to you.',
      confirm: 'Give it back',
      danger: true,
    );
    if (!sure || !mounted) return;
    // Kept on the screen, or the page would say that the job is gone on its way out.
    setState(() => _held = order);
    final done = await attempt(
      context,
      () => ref.read(apiProvider).passJob(order.id),
      done: '${order.number} goes to another rider.',
    );
    if (!mounted) return;
    done ? leaveJob(context) : setState(() => _held = null);
  }
}

/// Steps ride in from the right and out to the left, the way the capsule in the strip goes.
class _Onward extends StatelessWidget {
  const _Onward({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = Motion.reduced(context);
    return ClipRect(
      child: AnimatedSwitcher(
        duration: Motion.slow,
        switchInCurve: Motion.out,
        switchOutCurve: Motion.out.flipped,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [
            // Whatever leaves no longer counts for the height of the page.
            for (final p in previous) Positioned(left: 0, right: 0, top: 0, child: p),
            ?current,
          ],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: still
              ? child
              : AnimatedBuilder(
                  animation: animation,
                  builder: (context, child) => FractionalTranslation(
                    translation: Offset(
                      (1 - animation.value) *
                          (animation.status == AnimationStatus.reverse ? -0.6 : 0.6),
                      0,
                    ),
                    child: child,
                  ),
                  child: child,
                ),
        ),
        child: child,
      ),
    );
  }
}

/// Page margins around a step.
class _Page extends StatelessWidget {
  const _Page({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: pageInset(MediaQuery.sizeOf(context).width)),
    child: child,
  );
}

/// A step that ends with a code, and how to reach whoever has it.
class _Coded extends ConsumerWidget {
  const _Coded({
    required this.order,
    required this.label,
    required this.hint,
    required this.from,
    required this.who,
    required this.phone,
    required this.onCode,
    this.footer,
  });

  final Order order;
  final String label, hint, who, phone;

  /// Whose messages count.
  final Set<Role> from;
  final Future<void> Function(String code) onCode;
  final Widget? footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CodeStep(
          label: label,
          hint: hint,
          sent: sentCode(ref.watch(jobChatProvider(order.id)), from),
          onCode: onCode,
        ),
        const SizedBox(height: Gap.xl),
        ReachRow(order: order, who: who, phone: phone),
        if (footer != null) ...[const SizedBox(height: Gap.l), footer!],
      ],
    ),
  );
}

/// What happened about the money, and the way back when it was something else.
class _PaidRow extends StatelessWidget {
  const _PaidRow({required this.order, required this.method, required this.onChange});

  final Order order;
  final PayMethod method;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: order.dueAtDoor.isPositive
        ? PanelRow(
            icon: method.icon,
            title: '${order.dueAtDoor} by ${method.phrase}',
            subtitle: 'You collected it',
            value: 'Change',
            onTap: onChange,
          )
        : const PanelRow(
            icon: Icons.check_circle_rounded,
            title: 'Paid already',
            subtitle: 'There is nothing to collect',
          ),
  );
}

/// The one thing to press on the road. It is always in the same place: first a way for the
/// customer to follow, then directions, and at the door the swipe.
class _RideDock extends ConsumerWidget {
  const _RideDock({
    required this.order,
    required this.share,
    required this.arriving,
    required this.onSkip,
    required this.onThere,
    required this.onArrived,
  });

  final Order order;
  final RideShare share;
  final bool arriving;
  final VoidCallback onSkip, onThere;
  final Future<void> Function() onArrived;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Swap(
    alignment: Alignment.bottomCenter,
    child: arriving
        ? _Arrived(onArrived)
        : share.needsHelp
        ? _Pair(
            key: ValueKey(share),
            main: CapsuleButton(
              label: switch (share) {
                RideShare.noLocation => 'Turn on location',
                RideShare.blocked => 'Open settings',
                _ => 'Share my position',
              },
              icon: Icons.share_location_rounded,
              onPressed: () => share == RideShare.blocked
                  ? Launch.settings(context)
                  : ref.read(rideTrackerProvider.notifier).allow(),
              celebrate: false,
            ),
            other: 'Not now',
            onOther: onSkip,
          )
        : _Pair(
            key: const ValueKey('directions'),
            main: CapsuleButton(
              label: 'Directions',
              icon: Icons.near_me_rounded,
              onPressed: () => directionsTo(context, order),
            ),
            other: 'I am already there',
            onOther: onThere,
          ),
  );
}

/// The swipe comes with a nudge, as nobody looks at the phone while parking.
class _Arrived extends StatefulWidget {
  const _Arrived(this.onArrived);

  final Future<void> Function() onArrived;

  @override
  State<_Arrived> createState() => _ArrivedState();
}

class _ArrivedState extends State<_Arrived> {
  @override
  void initState() {
    super.initState();
    Haptics.snap();
  }

  @override
  Widget build(BuildContext context) => SwipeToConfirm(
    label: 'I have arrived',
    done: 'You are there',
    icon: Icons.door_front_door_rounded,
    onConfirmed: widget.onArrived,
  );
}

/// The main button and a quiet way around it.
class _Pair extends StatelessWidget {
  const _Pair({super.key, required this.main, required this.other, required this.onOther});

  final Widget main;
  final String other;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      main,
      TextButton(onPressed: onOther, child: Text(other)),
    ],
  );
}
