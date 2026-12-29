import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import 'ride_tracker.dart';
import 'rides.dart';
import 'widgets/bag_tag.dart';
import 'widgets/code_step.dart';
import 'widgets/glance.dart';
import 'widgets/job_ends.dart';
import 'widgets/job_facts.dart';
import 'widgets/job_parts.dart';
import 'widgets/job_stage.dart';
import 'widgets/job_strip.dart';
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
  /// What only the person holding the phone can know: that the customer has paid, and that they
  /// would rather not share their location.
  bool _paid = false, _skipsSharing = false;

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
    _paid = _celebrates = false;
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
          () => ref.read(apiProvider).failDelivery(order.id, 'Recalled by the pharmacy'),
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
    final shop = ref.row(Col.settings, 'shop'), step = _stepOf(order);
    final now = ref.watch(clockProvider)(), live = loadOf(ref.watch(jobsProvider), now);
    final load = _held == null ? live : _heldLoad ?? live;
    // While the shop still has something to do with it there is no code to enter.
    final packed = order.status != OrderStatus.accepted && !order.hasRecalled;
    final others = [...load.bags.where((o) => o.id != order.id)];
    final ready = load.waiting.where((o) => o.id != order.id && o.status == OrderStatus.packed);
    // At the door nobody is asked about their location any more.
    final tracker = ref.watch(rideTrackerProvider), near = order.isNearDoor;
    final share = near || (_skipsSharing && tracker.needsHelp) ? RideShare.off : tracker;
    final asks = step == JobStep.ride && share.needsHelp;
    final method = _methodFor(order, shop), due = order.dueAtDoor;
    final cash = _cash ?? (given: order.likelyGiven, toWallet: false);
    final given = method == PayMethod.cash ? cash.given ?? due : due;
    // What the rider keeps for the shop, because the rest goes into the customer's wallet.
    final kept = cash.toWallet && given > due ? given : null;
    final riding = step == JobStep.ride && !asks;
    return JobStage(
      step: (order.id, step, asks),
      onBack: () => leaveJob(context),
      strip: JourneyStrip(key: _strip, order, step: step),
      map: shop == null || (step != JobStep.shop && !riding)
          ? null
          : JobMap(order: order, shop: shop.at, riding: riding),
      edge: switch (step) {
        JobStep.shop => BagState(order),
        JobStep.ride => Glance(km: order.kmLeft, minutes: order.minutesLeft(now)),
        _ => null,
      },
      bottom: switch (step) {
        JobStep.shop => CapsuleButton(
          label: 'Reached pharmacy',
          icon: Icons.storefront_rounded,
          onPressed: () => _finish(order, ref.read(apiProvider).atCounter),
        ),
        JobStep.ride => RideDock(
          share: share,
          isNear: near,
          onSkip: () => setState(() => _skipsSharing = true),
          onArrived: () => _finish(order, () => ref.read(apiProvider).arrive(order.id)),
        ),
        JobStep.pay => CapsuleButton(
          label: switch (method) {
            PayMethod.upi => 'UPI received',
            PayMethod.card => 'Card payment received',
            _ => 'Cash collected',
          },
          icon: Icons.check_rounded,
          onPressed: given < due
              ? null
              : () => setState(() {
                  _method = method;
                  _paid = true;
                }),
        ),
        JobStep.code when !packed && ready.isNotEmpty => CapsuleButton(
          label: 'Pick up ${ready.first.number}',
          icon: Icons.shopping_bag_rounded,
          onPressed: () => _turnTo(ready.first),
        ),
        JobStep.code || JobStep.door => null,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Onward(
            child: JobInset(
              key: ValueKey((order.id, step, asks, packed || step != JobStep.code)),
              child: switch (step) {
                JobStep.shop => ShopStep(order),
                JobStep.code when !packed => PackingStep(order, place: _placeOf(order, load, step)),
                JobStep.code => _collect(order, shop, _placeOf(order, load, step)),
                JobStep.ride when asks => ShareAsk(share, name: order.customerFirstName),
                JobStep.ride => RideStep(
                  order,
                  place: _placeOf(order, load, step),
                  isDemo: share == RideShare.demo,
                ),
                JobStep.pay => _charge(order, shop, method, cash, alone: others.isEmpty),
                JobStep.door => _handOver(order, method, kept, alone: others.isEmpty),
              },
            ),
          ),
          // A question of its own comes first.
          if (!asks)
            _WaysOut([
              if (step == JobStep.code && others.isNotEmpty)
                ('Pick up later', () => _turnTo(others.first)),
              order.isCollected
                  ? ("Can't deliver", () => _giveUp(order).ignore())
                  : ('Cancel pickup', () => _handBack(order).ignore()),
            ]),
        ],
      ),
    );
  }

  /// At the counter: the number to ask for, and the code that comes with the bag.
  Widget _collect(Order order, ShopSettings? shop, String? place) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepTitle('Pick up order', place: place),
      const SizedBox(height: Gap.m),
      BagTag(order, words: 'Order'),
      const SizedBox(height: Gap.page),
      CodeStep(
        order: order,
        label: 'Pickup code',
        hint: 'Code from the pharmacist',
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
      if (order.changeToBring.isPositive) ...[
        const SizedBox(height: Gap.l),
        PanelGroup(children: [TakeChange(order)]),
      ],
    ],
  );

  /// The money, before the bag. Somebody who has more than one bag is told which.
  Widget _charge(
    Order order,
    ShopSettings? shop,
    PayMethod method,
    CashIn cash, {
    required bool alone,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepTitle('Collect ${order.dueAtDoor}'),
      const SizedBox(height: Gap.l),
      if (!alone) ...[BagTag(order, words: 'For this bag'), const SizedBox(height: Gap.l)],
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
      const SizedBox(height: Gap.l),
      // Before there is money there has to be somebody who opens the door.
      Reach(order: order, who: order.customer.name, phone: order.doorPhone),
    ],
  );

  /// The bag, for the code that only the customer has.
  Widget _handOver(Order order, PayMethod method, Money? kept, {required bool alone}) {
    final name = order.customerFirstName, due = order.dueAtDoor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StepTitle('Enter delivery code'),
        const SizedBox(height: Gap.s),
        if (!alone) ...[
          const SizedBox(height: Gap.s),
          BagTag(order, words: 'Hand over this bag'),
          const SizedBox(height: Gap.l),
        ],
        CodeStep(
          order: order,
          label: 'Delivery code',
          hint: order.hasAccount
              ? 'Ask $name for the 4 digits'
              : 'Ask $name for the 4 digits from the pharmacy',
          from: const {Role.customer},
          who: order.customer.name,
          phone: order.doorPhone,
          onCode: (code) => _finish(
            order,
            () => ref
                .read(apiProvider)
                .deliver(order.id, code, paidBy: due.isPositive ? method : null, given: kept),
            last: true,
          ),
        ),
        const SizedBox(height: Gap.l),
        _PaidRow(due: due, kept: kept, method: method, onEdit: () => setState(() => _paid = false)),
      ],
    );
  }

  /// "Bag 2 of 2" at the counter, and "Stop 1 of 2" on the road. Nothing for a single one.
  static String? _placeOf(Order order, Load load, JobStep step) {
    final Load(:bags, :waiting) = load;
    final all = bags.length + waiting.length;
    return switch (step) {
      JobStep.code when all > 1 && waiting.any((o) => o.id == order.id) =>
        'Bag ${bags.length + 1} of $all',
      JobStep.ride when bags.length > 1 =>
        'Stop ${bags.indexWhere((o) => o.id == order.id) + 1} of ${bags.length}',
      _ => null,
    };
  }

  Future<void> _giveUp(Order order) async {
    final paid = order.payStatus == PayStatus.paid || order.bill.walletUsed.isPositive;
    final reason = await askText(
      context,
      title: "Can't deliver",
      body:
          'Return the bag to the pharmacy. You still earn ${order.riderPay}.'
          '${paid ? ' The customer gets a refund.' : ''}',
      hint: 'Reason',
      confirm: 'Return to pharmacy',
      suggestions: const [
        'Nobody at home',
        'No answer on the phone',
        'Address not found',
        'Order refused',
        'Customer could not pay',
      ],
      danger: true,
    );
    if (reason == null || !mounted) return;
    await attempt(context, () => ref.read(apiProvider).failDelivery(order.id, reason));
  }

  Future<void> _handBack(Order order) async {
    final sure = await askFirst(
      context,
      title: 'Cancel pickup?',
      body: 'Another rider gets ${order.number}. It will not be offered to you again.',
      confirm: 'Cancel pickup',
      danger: true,
    );
    if (!sure || !mounted) return;
    // Kept on the screen, or the page would say that the job is gone on its way out.
    setState(() => _held = order);
    final done = await attempt(
      context,
      () => ref.read(apiProvider).passJob(order.id),
      done: 'Pickup cancelled',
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
class _WaysOut extends StatelessWidget {
  const _WaysOut(this.ways);

  /// What they are called and what they do.
  final List<(String, VoidCallback)> ways;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      for (final (label, leave) in ways)
        CapsuleButton(
          label: label,
          tone: ButtonTone.soft,
          small: true,
          expand: false,
          onPressed: leave,
        ),
    ];
    return JobInset(
      child: Padding(
        padding: const EdgeInsets.only(top: Gap.xl),
        child: context.roomy
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: Gap.m,
                children: [for (final button in buttons) Flexible(child: button)],
              )
            : Column(spacing: Gap.s, children: buttons),
      ),
    );
  }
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
              final kept? => '${kept - due} for their wallet',
              null => null,
            },
            trailing: CapsuleButton(
              label: 'Edit',
              tone: ButtonTone.soft,
              small: true,
              expand: false,
              onPressed: onEdit,
            ),
          )
        : const PanelRow(icon: Icons.check_circle_rounded, title: 'Prepaid'),
  );
}
