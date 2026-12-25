import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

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
import 'widgets/job_parts.dart';
import 'widgets/job_strip.dart';
import 'widgets/offer_card.dart';
import 'widgets/pay_step.dart';
import 'widgets/ride_step.dart';
import 'widgets/shop_step.dart';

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

  /// The strip on top, and the middle of its last stop when the last step was done.
  final _strip = GlobalKey();
  Offset _door = Offset.zero;

  /// Does the [work] of a step and then rides on to the next one.
  Future<void> _finish(Order order, Future<void> Function() work, {bool last = false}) async {
    setState(() {
      _held = order;
      // Even without an answer it may have worked, which the page finds out a moment later.
      _celebrates = last;
    });
    try {
      await work();
    } on Object {
      if (mounted) setState(() => _held = null);
      rethrow;
    }
    // Whoever went back in the meantime does not need the next step.
    if (mounted) _onward = Timer(_rest, _goOn);
  }

  void _goOn() {
    if (_strip.currentContext?.findRenderObject() case final RenderBox strip when strip.hasSize) {
      final all = context.findRenderObject();
      _door = strip.localToGlobal(
        strip.size.centerRight(const Offset(-JobStrip.stop / 2, 0)),
        ancestor: all,
      );
    }
    setState(() => _held = null);
  }

  /// Long enough to see it click shut, and not a moment longer.
  static const _rest = Duration(milliseconds: 750);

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
    final page = switch (order) {
      null => const JobGone(),
      _ when order.rider?.id != me.id => order.isOpenJob ? _offer(order) : const JobGone(),
      Order(status: OrderStatus.delivered) when _celebrates => JobFinished(order),
      Order(status: OrderStatus.returned) => JobReturned(order),
      Order(status: OrderStatus.delivered || OrderStatus.cancelled) => JobPast(order),
      _ => _guide(order),
    };
    // Whatever happens to the job, the page turns softly. The old one stays solid below, or the
    // screen would turn grey halfway.
    return ColoredBox(
      color: context.pal.bg,
      child: AnimatedSwitcher(
        duration: page is JobFinished ? Motion.slow : Motion.base,
        switchOutCurve: const Interval(0, 0.01),
        transitionBuilder: (child, way) => child.key == const ValueKey(JobFinished)
            ? _DoorOpens(way: way, at: _door, child: child)
            : FadeTransition(opacity: way, child: child),
        child: KeyedSubtree(key: ValueKey(page.runtimeType), child: page),
      ),
    );
  }

  Widget _offer(Order order) =>
      JobOffer(order, onTake: () => _finish(order, () => ref.read(apiProvider).takeJob(order.id)));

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
        child: JourneyStrip(key: _strip, order, step: step),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: _Onward(
            child: KeyedSubtree(
              key: ValueKey((step, packed || step != JobStep.code)),
              child: switch (step) {
                JobStep.shop => ShopStep(order),
                JobStep.code when !packed => PackingStep(order),
                JobStep.code => JobInset(
                  child: CodeStep(
                    order: order,
                    label: 'Pickup code',
                    hint: 'Say ${order.number} at the counter. They read you four digits.',
                    from: const {Role.shopkeeper, Role.admin},
                    who: shop?.name ?? 'the pharmacy',
                    phone: shop?.phone ?? '',
                    onCode: (code) =>
                        _finish(order, () => ref.read(apiProvider).pickUp(order.id, code)),
                  ),
                ),
                JobStep.ride => RideStep(
                  order,
                  share: _skipsSharing && share.needsHelp ? RideShare.off : share,
                  arriving: arriving,
                ),
                JobStep.pay => JobInset(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Gap.l,
                    children: [
                      PayStep(
                        order: order,
                        shop: shop,
                        method: method,
                        onMethod: (m) => setState(() => _method = m),
                      ),
                      // Before there is money there has to be somebody who opens the door.
                      Reach(order: order, who: order.customer.name, phone: order.doorPhone),
                    ],
                  ),
                ),
                JobStep.door => JobInset(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CodeStep(
                        order: order,
                        label: 'Door code',
                        hint: 'Ask $name for the four digits and hand over the bag.',
                        from: const {Role.customer},
                        who: order.customer.name,
                        phone: order.doorPhone,
                        onCode: (code) => _finish(
                          order,
                          () => ref
                              .read(apiProvider)
                              .deliver(
                                order.id,
                                code,
                                paidBy: order.dueAtDoor.isPositive ? method : null,
                              ),
                          last: true,
                        ),
                      ),
                      const SizedBox(height: Gap.l),
                      _PaidRow(
                        order: order,
                        method: method,
                        onChange: () => setState(() => _paid = false),
                      ),
                    ],
                  ),
                ),
              },
            ),
          ),
        ),
        PageSliver(
          top: Gap.xl,
          child: SliverToBoxAdapter(
            child: order.isCollected
                ? _WayOut('Cannot deliver', () => _giveUp(order).ignore())
                : _WayOut('Give this job back', () => _handBack(order).ignore()),
          ),
        ),
      ],
      bottom: switch (step) {
        JobStep.shop => CapsuleButton(
          label: 'I am at the counter',
          icon: Icons.storefront_rounded,
          onPressed: () => setState(() => _atCounter = true),
        ),
        JobStep.ride => RideDock(
          order: order,
          share: _skipsSharing ? RideShare.on : share,
          arriving: arriving,
          onSkip: () => setState(() => _skipsSharing = true),
          onThere: () => setState(() => _thereAlready = true),
          onArrived: () => _finish(order, () => ref.read(apiProvider).arrive(order.id)),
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
        switchInCurve: const Interval(0.1, 1, curve: Motion.out),
        // Gone before the next one is there, or nobody could read either of them.
        switchOutCurve: const Interval(0.7, 1),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [
            for (final p in previous) _part(p, leaving: true),
            if (current != null) _part(current),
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
                          (animation.status == AnimationStatus.reverse ? -0.3 : 0.6),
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

  /// Whatever leaves no longer counts for the height of the page. It has the same widgets around
  /// it as before, or it would start again from the beginning: a code that was right would be
  /// empty once more.
  static Widget _part(Widget child, {bool leaving = false}) => Positioned(
    key: child.key,
    top: leaving ? 0 : null,
    left: leaving ? 0 : null,
    right: leaving ? 0 : null,
    child: IgnorePointer(
      ignoring: leaving,
      child: ExcludeSemantics(excluding: leaving, child: child),
    ),
  );
}

/// The last stop of the strip is a door, and what lies behind it opens out of there.
class _DoorOpens extends StatelessWidget {
  const _DoorOpens({required this.way, required this.at, required this.child});

  final Animation<double> way;
  final Offset at;
  final Widget child;

  @override
  Widget build(BuildContext context) => Motion.reduced(context)
      ? FadeTransition(opacity: way, child: child)
      : AnimatedBuilder(
          animation: way,
          builder: (context, child) => ClipOval(
            clipper: _Circle(at, Motion.travel.transform(way.value)),
            // At the end there is nothing left to cut off.
            clipBehavior: way.isCompleted ? Clip.none : Clip.antiAlias,
            child: child,
          ),
          child: child,
        );
}

class _Circle extends CustomClipper<Rect> {
  const _Circle(this.at, this.t);

  final Offset at;
  final double t;

  @override
  Rect getClip(Size size) {
    final far = Offset(math.max(at.dx, size.width - at.dx), math.max(at.dy, size.height - at.dy));
    return Rect.fromCircle(center: at, radius: lerpDouble(JobStrip.stop / 2, far.distance, t)!);
  }

  @override
  bool shouldReclip(_Circle old) => t != old.t || at != old.at;
}

/// How to get rid of a job. Quiet, but no smaller than a glove can hit.
class _WayOut extends StatelessWidget {
  const _WayOut(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: CapsuleButton(
        label: label,
        icon: Icons.undo_rounded,
        tone: ButtonTone.soft,
        small: true,
        expand: false,
        onPressed: onTap,
      ),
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
            title:
                '${order.dueAtDoor} ${method == PayMethod.cash ? 'in cash' : 'by ${method.phrase}'}',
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
