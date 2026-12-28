import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import 'ride_tracker.dart';
import 'rides.dart';
import 'widgets/bag_tag.dart';
import 'widgets/code_step.dart';
import 'widgets/job_ends.dart';
import 'widgets/job_parts.dart';
import 'widgets/job_strip.dart';
import 'widgets/offer_card.dart';
import 'widgets/pay_step.dart';
import 'widgets/ride_step.dart';
import 'widgets/shop_step.dart';

/// One delivery from the counter to the door, one thing to do at a time.
///
/// Whoever takes two bags along collects them on one page: it goes from the first bag to the
/// second and then on to the first door, as if they were steps of one job.
class JobScreen extends ConsumerStatefulWidget {
  const JobScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<JobScreen> createState() => _JobScreenState();
}

class _JobScreenState extends ConsumerState<JobScreen> {
  /// What only the person holding the phone can know: that they are there although the map
  /// disagrees, that the customer has paid, and that they would rather not share their position.
  bool _thereAlready = false, _paid = false, _skipsSharing = false;

  /// How the customer pays. Null for as long as it is the way they chose with the order.
  PayMethod? _method;

  /// What the customer holds out. Null until it is something else than they told the shop.
  CashIn? _cash;

  /// The job and its trip as they were when a step was finished. They stay on the screen until
  /// the capsules have clicked shut; the pharmacy is a step ahead by then.
  Order? _held;
  Load? _heldLoad;
  Timer? _onward;

  /// Handed over on this very screen, which is worth more than a summary.
  bool _celebrates = false;

  /// Another job starts from the beginning.
  @override
  void didUpdateWidget(JobScreen old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    _onward?.cancel();
    _thereAlready = _paid = _celebrates = false;
    _method = null;
    _cash = null;
    _held = null;
  }

  @override
  void dispose() {
    _onward?.cancel();
    super.dispose();
  }

  /// The strip on top, and the middle of its last stop when the last step was done.
  final _strip = GlobalKey();
  Offset _door = Offset.zero;

  /// Does the [work] of a step and then rides on to the next one, which is on the page of
  /// another job if [then] says so. The [last] step of a delivery ends with a celebration.
  Future<void> _finish(
    Order order,
    Future<void> Function() work, {
    bool last = false,
    Order? Function()? then,
  }) async {
    setState(() {
      _held = order;
      _heldLoad = _load;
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
    if (mounted) _onward = Timer(_rest, () => _goOn(then?.call()));
  }

  void _goOn(Order? to) {
    // Unless they are reading the chat, which is another page on top of this one.
    if (to != null && to.id != widget.id && (ModalRoute.isCurrentOf(context) ?? false)) {
      return _turnTo(to);
    }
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

  /// Goes on with another job on this very page.
  void _turnTo(Order job) => context.replace(Paths.riderJob(job.id));

  Load get _load => loadOf(ref.read(jobsProvider), ref.read(clockProvider)());

  /// With a bag in hand: the next one at the counter, or else the first door.
  Order? _afterCollecting() => _load.waiting.firstOrNull ?? _load.bags.firstOrNull;

  JobStep _stepOf(Order order) => switch (JobStep.at(order)) {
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
      _ when order.isCollected && order.hasRecalled => JobCalledBack(
        order,
        onBringBack: () => _finish(
          order,
          // The customer reads it too.
          () => ref.read(apiProvider).failDelivery(order.id, 'The shop called it back'),
        ),
      ),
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
    final name = order.customerFirstName;
    final live = loadOf(ref.watch(jobsProvider), ref.watch(clockProvider)());
    final load = _held == null ? live : _heldLoad ?? live;
    // While the shop still has something to do with it there is no code to enter.
    final packed = order.status != OrderStatus.accepted && !order.hasRecalled;
    final others = [...load.bags.where((o) => o.id != order.id)];
    final more = step == JobStep.code && others.isNotEmpty;
    final ready = load.waiting.where((o) => o.id != order.id && o.status == OrderStatus.packed);
    final arriving = _thereAlready || order.isNearDoor;
    final method = _methodFor(order, shop);
    final due = order.dueAtDoor, cash = _cash ?? (given: order.likelyGiven, toWallet: false);
    final given = method == PayMethod.cash ? cash.given ?? due : due;
    final short = given < due;
    // What the rider keeps for the shop, because the rest goes into the customer's wallet.
    final kept = cash.toWallet && given > due ? given : null;
    return AppPage(
      title: switch (step) {
        JobStep.shop => 'Go to the pharmacy',
        JobStep.code when !packed => 'Nearly ready',
        JobStep.code => more ? 'One more bag' : 'Enter the pickup code',
        JobStep.ride => 'Ride to $name',
        JobStep.pay => 'Collect $due',
        JobStep.door => 'Enter the door code',
      },
      subtitle: [order.number, packs(order.units), ?_placeOf(order, load, step)].join(', '),
      hero: JobInset(
        top: Gap.xs,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            JourneyStrip(key: _strip, order, step: step),
            Unfold(
              child: others.isEmpty || (step != JobStep.pay && step != JobStep.door)
                  ? null
                  : Padding(
                      key: const ValueKey('tag'),
                      padding: const EdgeInsets.only(top: Gap.l),
                      child: BagTag(order),
                    ),
            ),
            const SizedBox(height: Gap.l),
          ],
        ),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: _Onward(
            child: KeyedSubtree(
              key: ValueKey((order.id, step, packed || step != JobStep.code)),
              child: switch (step) {
                JobStep.shop => ShopStep(order),
                JobStep.code when !packed => PackingStep(order),
                JobStep.code => JobInset(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CodeStep(
                        order: order,
                        label: 'Pickup code',
                        hint:
                            '${more ? '' : 'They know you are here. '}Say ${order.number}, and '
                            'they read you four digits.',
                        from: const {Role.shopkeeper, Role.admin},
                        who: shop?.name ?? 'the pharmacy',
                        phone: shop?.phone ?? '',
                        onCode: (code) => _finish(
                          order,
                          () => ref.read(apiProvider).pickUp(order.id, code),
                          then: _afterCollecting,
                        ),
                      ),
                      // The counter is the last place where there is change to be had.
                      if (order.changeWords case final words?)
                        Padding(
                          padding: const EdgeInsets.only(top: Gap.l),
                          child: Panel(child: JobFact(Icons.payments_rounded, words, strong: true)),
                        ),
                    ],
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
                        onMethod: (m) => setState(() {
                          _method = m;
                          _cash = null;
                        }),
                        cash: cash,
                        onCash: (cash) => setState(() => _cash = cash),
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
                        hint: order.hasAccount
                            ? 'Ask $name for the four digits and hand over the bag.'
                            : 'Ask $name for the four digits they got on the phone, and hand '
                                  'over the bag.',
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
                                paidBy: due.isPositive ? method : null,
                                given: kept,
                              ),
                          last: true,
                        ),
                      ),
                      const SizedBox(height: Gap.l),
                      _PaidRow(
                        due: due,
                        kept: kept,
                        method: method,
                        onEdit: () => setState(() => _paid = false),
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
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: Gap.s,
              children: [
                if (more)
                  _WayOut(
                    'Ride without it',
                    icon: Icons.two_wheeler_rounded,
                    () => _turnTo(others.first),
                  ),
                order.isCollected
                    ? _WayOut('Cannot deliver', () => _giveUp(order).ignore())
                    : _WayOut('Give this job back', () => _handBack(order).ignore()),
              ],
            ),
          ),
        ),
      ],
      bottom: switch (step) {
        JobStep.shop => CapsuleButton(
          label: 'I am at the counter',
          icon: Icons.storefront_rounded,
          onPressed: () => _finish(order, ref.read(apiProvider).atCounter),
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
          onPressed: short
              ? null
              : () => setState(() {
                  _method = method;
                  _paid = true;
                }),
        ),
        JobStep.code when !packed && ready.isNotEmpty => CapsuleButton(
          label: 'Take ${ready.first.number} first',
          icon: Icons.shopping_bag_rounded,
          onPressed: () => _turnTo(ready.first),
        ),
        JobStep.code || JobStep.door => null,
      },
    );
  }

  /// "Bag 2 of 2" at the counter, and "stop 1 of 2" on the road. Nothing for a single one.
  static String? _placeOf(Order order, Load load, JobStep step) {
    final Load(:bags, :waiting) = load;
    final all = bags.length + waiting.length;
    return switch (step) {
      JobStep.code when all > 1 && waiting.any((o) => o.id == order.id) =>
        'bag ${bags.length + 1} of $all',
      JobStep.ride when bags.length > 1 =>
        'stop ${bags.indexWhere((o) => o.id == order.id) + 1} of ${bags.length}',
      _ => null,
    };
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
        switchInCurve: const Interval(0.24, 1, curve: Motion.out),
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
  const _WayOut(this.label, this.onTap, {this.icon = Icons.undo_rounded});

  final String label;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: CapsuleButton(
      label: label,
      icon: icon,
      tone: ButtonTone.soft,
      small: true,
      expand: false,
      onPressed: onTap,
    ),
  );
}

/// What happened about the money, and the way back when it was something else.
class _PaidRow extends StatelessWidget {
  const _PaidRow({
    required this.due,
    required this.kept,
    required this.method,
    required this.onEdit,
  });

  final Money due;

  /// More than was due, because the rest goes into their wallet. Null otherwise.
  final Money? kept;
  final PayMethod method;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: due.isPositive
        ? PanelRow(
            icon: method.icon,
            title: '${kept ?? due} ${method == PayMethod.cash ? 'in cash' : 'by ${method.phrase}'}',
            subtitle: switch (kept) {
              final kept? => '${kept - due} of it goes into their wallet',
              null => 'You collected it',
            },
            value: 'Edit',
            onTap: onEdit,
          )
        : const PanelRow(
            icon: Icons.check_circle_rounded,
            title: 'Paid already',
            subtitle: 'There is nothing to collect',
          ),
  );
}
