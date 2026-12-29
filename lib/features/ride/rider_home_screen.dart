import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/living_list.dart';
import 'ride_tracker.dart';
import 'rides.dart';
import 'widgets/day_figures.dart';
import 'widgets/job_card.dart';
import 'widgets/offer_card.dart';
import 'widgets/rider_street.dart';
import 'widgets/work_card.dart';

/// Where a rider starts and ends their day: the switch that puts them on the road, the jobs
/// they could take and the one they are on.
class RiderHomeScreen extends ConsumerWidget {
  const RiderHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(rideTrackerProvider);
    return AppPage(
      title: 'Home',
      actions: [
        RoundButton(
          icon: Icons.notifications_none_rounded,
          label: 'Notifications',
          badge: ref.watch(unreadNoticesProvider),
          onTap: () => context.push<void>(Paths.notices).ignore(),
        ),
      ],
      hero: const _Shift(),
      slivers: const [
        PageSliver(
          top: Gap.m,
          child: SliverToBoxAdapter(child: Column(children: [_Work(), _PutAside(), _Today()])),
        ),
      ],
    );
  }
}

// ── The switch ──────────────────────────────────────────────────────────────

/// The switch that starts and ends the working day, in front of the street.
///
/// The street is tall while the day is calm, and low on a delivery. An offer brings a map of its
/// own trip, so there the street folds away.
class _Shift extends ConsumerWidget {
  const _Shift();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context), side = pageInset(size.width);
    final online = ref.watch(onlineProvider);
    final now = ref.watch(clockProvider)();
    final busy = ref.watch(jobsProvider).any((o) => !o.isForLater(now));
    final work = busy || ref.watch(bagsBackProvider).isNotEmpty;
    final tall = (size.height * 0.29).clamp(170.0, 300.0);
    final low = (size.height * 0.106).clamp(88.0, 140.0);
    return TweenAnimationBuilder(
      tween: Tween(
        end: ref.watch(shownOffersProvider).isNotEmpty
            ? 0.0
            : work
            ? low
            : tall,
      ),
      duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
      curve: Motion.travel,
      builder: (context, height, _) {
        final calm = ((height - low) / (tall - low)).clamp(0.0, 1.0);
        return Stack(
          children: [
            if (height > 0)
              ClipRect(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: math.min(1, height / low),
                  child: RiderStreet(
                    // Any lower and the scooter would be a toy, so the rest of it is cut off.
                    height: math.max(height, low),
                    online: online,
                    busy: busy,
                    label: !online
                        ? 'Your scooter is parked'
                        : busy
                        ? 'You are on a delivery'
                        : 'You are riding through town',
                  ),
                ),
              ),
            Padding(
              // On the kerb in front, never on the road.
              padding: EdgeInsets.fromLTRB(
                side,
                math.max(Gap.xs, height - 10 - 12 * calm),
                side,
                0,
              ),
              child: _Switch(online: online, busy: busy, calm: calm),
            ),
          ],
        );
      },
    );
  }
}

class _Switch extends ConsumerWidget {
  const _Switch({required this.online, required this.busy, required this.calm});

  final bool online, busy;

  /// 1 with nothing else to do, 0 when the work needs the room.
  final double calm;

  Future<void> _turn(BuildContext context, WidgetRef ref, bool on) async {
    await ref.read(apiProvider).setOnline(on);
    if (on && context.mounted) _ask(context).ignore();
  }

  /// Not before the street has come to life.
  Future<void> _ask(BuildContext context) async {
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    if (context.mounted) await askAtWork(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final offers = ref.watch(shownOffersProvider).length;
    final more = !online
        ? 'Go online to get orders'
        : offers > 0
        ? count(offers, 'new order')
        : busy
        ? 'On a delivery'
        : 'Waiting for orders';
    final words = Swap(
      alignment: Alignment.centerLeft,
      child: Column(
        key: ValueKey(online),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(online ? 'You are online' : 'You are offline', style: context.text.titleLarge),
          Text(more, style: context.text.bodyMedium!.copyWith(color: pal.muted)),
        ],
      ),
    );
    final toggle = CapsuleSwitch(
      value: online,
      height: 44 + 12 * calm,
      label: 'Online',
      onChanged: (on) => _turn(context, ref, on),
    );
    final roomy = context.roomy;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(roomy ? 44 : Corner.sheet),
        boxShadow: pal.lift,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 10 + 5 * calm, 11 + 4 * calm, 10 + 5 * calm),
        child: roomy
            ? Row(
                children: [
                  Expanded(child: words),
                  const SizedBox(width: Gap.m),
                  toggle,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  words,
                  const SizedBox(height: Gap.s),
                  toggle,
                ],
              ),
      ),
    );
  }
}

// ── Work ────────────────────────────────────────────────────────────────────

typedef _Item = ({Order order, WorkPlace place, DateTime? until});

_Item _offered(ShownOffer o) => (order: o.order, place: WorkPlace.offer, until: o.until);

/// Everything there is to do: the delivery to go on with, the bags to bring back, the jobs that
/// wait for their turn and the ones on offer.
///
/// It is all one list, so an offer that was taken stays the same card. It turns into the delivery
/// where it lies, under the rider's thumb, and then goes up to its place.
class _Work extends ConsumerStatefulWidget {
  const _Work();

  @override
  ConsumerState<_Work> createState() => _WorkState();
}

class _WorkState extends ConsumerState<_Work> {
  /// The offer that is being taken. It is the rider's as soon as the pharmacy says yes, but
  /// nothing may move under their thumb before they have seen that it worked.
  ShownOffer? _taking;

  /// How long the swipe takes to click shut, and then to show its tick.
  static const _shut = Duration(milliseconds: 350), _tick = Duration(milliseconds: 220);

  Future<void> _take(Order order, DateTime until) async {
    setState(() => _taking = (order: order, until: until));
    final shut = Future<void>.delayed(_shut);
    try {
      await ref.read(apiProvider).takeJob(order.id);
    } on Object {
      if (mounted) setState(() => _taking = null);
      rethrow;
    }
    _goOn(order.id, shut).ignore();
  }

  /// Opens the job that was just taken, unless there is another one to finish first.
  Future<void> _goOn(String id, Future<void> shut) async {
    await shut;
    await Future<void>.delayed(_tick);
    if (!mounted) return;
    setState(() => _taking = null);
    if (_current?.id != id) return;
    await Future<void>.delayed(WorkCard.turn);
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    await context.push<void>(Paths.riderJob(id));
  }

  Order? get _current {
    final now = ref.read(clockProvider)();
    return ref.read(jobsProvider).where((o) => !o.isForLater(now)).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(shownOffersProvider, (before, now) {
      final known = {for (final o in before ?? const []) o.order.id};
      if (now.any((o) => !known.contains(o.order.id))) Haptics.snap();
    });
    final clock = ref.watch(clockProvider), now = clock(), taking = _taking;
    final jobs = [...ref.watch(jobsProvider).where((o) => o.id != taking?.order.id)];
    final current = jobs.where((o) => !o.isForLater(now)).firstOrNull;
    final back = ref.watch(bagsBackProvider);
    // Whatever else is on the page, the first offer can be taken without scrolling.
    final brief = jobs.isNotEmpty || back.isNotEmpty;
    final withMap = MediaQuery.sizeOf(context).height >= 700;
    final offers = [
      ...ref.watch(shownOffersProvider).where((o) => o.order.id != taking?.order.id),
      ?taking,
    ]..sort(byArrival);
    return LivingList<_Item>(
      items: [
        if (current != null) (order: current, place: WorkPlace.now, until: null),
        for (final o in back) (order: o, place: WorkPlace.back, until: null),
        for (final o in jobs)
          if (o != current) (order: o, place: WorkPlace.next, until: null),
        ...offers.map(_offered),
      ],
      idOf: (item) => item.order.id,
      corner: Corner.large,
      firstOnTop: true,
      builder: (context, item) => WorkCard(
        place: item.place,
        card: ({required bare}) => switch (item) {
          (:final order, place: WorkPlace.now, until: _) => JobCard(
            order,
            withSteps: offers.isEmpty,
            bare: bare,
          ),
          (:final order, place: WorkPlace.next, until: _) => JobRow(order, now: now, bare: bare),
          (:final order, place: WorkPlace.back, until: _) => BackRow(order, bare: bare),
          (:final order, place: WorkPlace.offer, :final until) => OfferCard(
            order: order,
            until: until!,
            now: now,
            clock: clock,
            withMap: withMap,
            brief: brief,
            bare: bare,
            onTake: () => _take(order, until),
            onPass: () => declineOffer(context, ref, order.id),
            onRanOut: () => ref.read(offerBoardProvider.notifier).ranOut(order.id),
          ),
        },
      ),
    );
  }
}

/// The way back to offers that ran out while the rider was busy.
class _PutAside extends ConsumerWidget {
  const _PutAside();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(asideOffersProvider);
    return Unfold(
      child: waiting == 0
          ? null
          : Padding(
              key: const ValueKey('aside'),
              padding: const EdgeInsets.only(bottom: Gap.m),
              child: Panel(
                padding: EdgeInsets.zero,
                child: PanelRow(
                  icon: Icons.history_rounded,
                  title: count(waiting, 'missed order'),
                  trailing: CapsuleButton(
                    label: 'Show',
                    tone: ButtonTone.soft,
                    small: true,
                    expand: false,
                    onPressed: () => ref.read(offerBoardProvider.notifier).bringBack(),
                  ),
                ),
              ),
            ),
    );
  }
}

// ── The day so far ──────────────────────────────────────────────────────────

class _Today extends ConsumerWidget {
  const _Today();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(dayProvider(dayOf(ref.watch(clockProvider)())));
    final cash = Money(ref.watch(balanceProvider(LedgerKind.cash)));
    final trips = today.trips.length;
    return Panel(
      onTap: () => context.go(Paths.riderEarnings),
      label:
          "Today's earnings ${today.earned}, ${count(trips, 'trip')}, $cash to deposit. "
          'Open earnings.',
      child: DayFigures(
        opens: true,
        total: RollingMoney(
          value: today.earned,
          style: numberStyle(40, color: context.pal.ink),
        ),
        figures: [
          (value: '$trips', name: trips == 1 ? 'Trip' : 'Trips'),
          (value: '$cash', name: 'Cash to deposit'),
        ],
      ),
    );
  }
}
