import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/store.dart';
import '../common/living_list.dart';
import 'ride_tracker.dart';
import 'rides.dart';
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
      title: 'Drive',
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

/// The street, and in front of it the switch that starts and ends the working day.
///
/// It is tall while the day is calm. With something to do it makes room for the work.
class _Shift extends ConsumerWidget {
  const _Shift();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final online = ref.watch(onlineProvider);
    final now = ref.watch(clockProvider)();
    final busy = ref.watch(jobsProvider).any((o) => !o.isForLater(now));
    final work =
        busy || ref.watch(shownOffersProvider).isNotEmpty || ref.watch(bagsBackProvider).isNotEmpty;
    final tall = (size.height * 0.29).clamp(170.0, 300.0);
    final low = (size.height * 0.106).clamp(88.0, 140.0);
    return TweenAnimationBuilder(
      tween: Tween(end: work ? 0.0 : 1.0),
      duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
      curve: Motion.travel,
      builder: (context, calm, _) {
        final height = low + (tall - low) * calm;
        return Stack(
          children: [
            RiderStreet(
              height: height,
              online: online,
              busy: busy,
              label: !online
                  ? 'Your scooter is parked'
                  : busy
                  ? 'You are on a delivery'
                  : 'You are riding through town',
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                pageInset(size.width),
                // On the kerb in front, never on the road.
                height - 10 - 12 * calm,
                pageInset(size.width),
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

  static const _asked = 'ride.asked_alerts';

  Future<void> _turn(BuildContext context, WidgetRef ref, bool on) async {
    await ref.read(apiProvider).setOnline(on);
    if (!on || !context.mounted) return;
    // Once is enough, and not before the street has come to life.
    final store = ref.read(storeProvider);
    if (store.read(_asked) != null) return;
    store.write(_asked, 'yes');
    _ask(context).ignore();
  }

  Future<void> _ask(BuildContext context) async {
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    if (context.mounted) await askForAlerts(context, AlertTopic.work);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final offers = ref.watch(shownOffersProvider).length;
    final more = !online
        ? 'Go online to get jobs.'
        : offers > 0
        ? '${count(offers, 'offer')} for you'
        : busy
        ? 'On a delivery'
        : 'Offers appear here.';
    final words = Swap(
      alignment: Alignment.centerLeft,
      child: Column(
        key: ValueKey(online),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(online ? 'You are online' : 'You are offline', style: context.text.headlineSmall),
          const SizedBox(height: 1),
          Text(more, style: context.text.bodyLarge!.copyWith(color: pal.muted)),
        ],
      ),
    );
    final toggle = CapsuleSwitch(
      value: online,
      height: 46 + 12 * calm,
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
        padding: EdgeInsets.fromLTRB(24, 11 + 3 * calm, 12 + 3 * calm, 11 + 3 * calm),
        child: roomy
            ? Row(
                children: [
                  Expanded(child: words),
                  const SizedBox(width: Gap.s),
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

  void _pass(Order order) {
    final board = ref.read(offerBoardProvider.notifier)..pass(order.id);
    Toast.show(
      context,
      'You passed on this job.',
      icon: Icons.waving_hand_rounded,
      action: 'Undo',
      onAction: () => board.keep(order.id),
      stay: OfferBoard.regret,
    );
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
    // Whatever else is on the page, the first offer can be taken without scrolling.
    final compact = current != null || MediaQuery.sizeOf(context).height < 700;
    final offers = [
      ...ref.watch(shownOffersProvider).where((o) => o.order.id != taking?.order.id),
      ?taking,
    ]..sort(byArrival);
    return LivingList<_Item>(
      items: [
        if (current != null) (order: current, place: WorkPlace.now, until: null),
        for (final o in ref.watch(bagsBackProvider)) (order: o, place: WorkPlace.back, until: null),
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
          (:final order, place: WorkPlace.now, until: _) => JobCard(order, bare: bare),
          (:final order, place: WorkPlace.next, until: _) => JobRow(order, now: now, bare: bare),
          (:final order, place: WorkPlace.back, until: _) => BackRow(order, bare: bare),
          (:final order, place: WorkPlace.offer, :final until) => OfferCard(
            order: order,
            until: until!,
            now: now,
            clock: clock,
            compact: compact,
            bare: bare,
            onTake: () => _take(order, until),
            onPass: () => _pass(order),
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
                  title: waiting == 1 ? '1 offer ran out' : '$waiting offers ran out',
                  subtitle: 'Nobody has taken ${waiting == 1 ? 'it' : 'them'} yet. Look again',
                  onTap: () => ref.read(offerBoardProvider.notifier).bringBack(),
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
    final pal = context.pal;
    final today = ref.watch(dayProvider(dayOf(ref.watch(clockProvider)())));
    final cash = Money(ref.watch(balanceProvider(LedgerKind.cash)));
    return Panel(
      onTap: () => context.go(Paths.riderEarnings),
      label:
          'Earned today ${today.earned}, ${count(today.trips.length, 'trip')}, '
          '$cash cash in hand. Open earnings.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Earned today', style: context.text.titleMedium!.copyWith(color: pal.muted)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: RollingMoney(
              value: today.earned,
              style: numberStyle(44, color: pal.ink),
            ),
          ),
          const SizedBox(height: Gap.m),
          Wrap(
            spacing: Gap.xl,
            runSpacing: Gap.xs,
            children: [
              JobFact(Icons.two_wheeler_rounded, count(today.trips.length, 'trip')),
              JobFact(Icons.payments_rounded, '$cash cash in hand'),
            ],
          ),
        ],
      ),
    );
  }
}
