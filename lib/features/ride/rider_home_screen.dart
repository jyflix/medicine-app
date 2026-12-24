import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/store.dart';
import '../account/widgets/living_list.dart';
import 'ride_tracker.dart';
import 'rides.dart';
import 'widgets/figure_row.dart';
import 'widgets/job_card.dart';
import 'widgets/offer_card.dart';
import 'widgets/rider_street.dart';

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
          top: Gap.l,
          child: SliverToBoxAdapter(
            child: Column(children: [_Jobs(), _Offers(), _PutAside(), _Today()]),
          ),
        ),
      ],
    );
  }
}

// ── The switch ──────────────────────────────────────────────────────────────

/// The street, and in front of it the switch that starts and ends the working day.
class _Shift extends ConsumerWidget {
  const _Shift();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final height = (size.height * 0.29).clamp(170.0, 300.0);
    final online = ref.watch(onlineProvider);
    final now = ref.watch(clockProvider)();
    final busy = ref.watch(jobsProvider).any((o) => !o.isForLater(now));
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
            height - 22,
            pageInset(size.width),
            0,
          ),
          child: _Switch(online: online, busy: busy),
        ),
      ],
    );
  }
}

class _Switch extends ConsumerWidget {
  const _Switch({required this.online, required this.busy});

  final bool online, busy;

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
      height: 58,
      label: 'Online',
      onChanged: (on) => _turn(context, ref, on),
    );
    final roomy = context.hasRoom;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(roomy ? 44 : Corner.sheet),
        boxShadow: pal.lift,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 15, 14),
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

// ── Jobs ────────────────────────────────────────────────────────────────────

/// The delivery to go on with, and below it the ones that wait for their turn.
class _Jobs extends ConsumerWidget {
  const _Jobs();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final jobs = ref.watch(jobsProvider);
    final current = jobs.where((o) => !o.isForLater(now)).firstOrNull;
    final others = jobs.where((o) => o != current).toList();
    return Column(
      children: [
        LivingList(
          items: [?current],
          idOf: (o) => o.id,
          builder: (context, order) => JobCard(order),
        ),
        Unfold(
          child: others.isEmpty
              ? null
              : Padding(
                  key: const ValueKey('others'),
                  padding: const EdgeInsets.only(bottom: Gap.m),
                  child: PanelGroup(children: [for (final o in others) JobRow(o, now: now)]),
                ),
        ),
      ],
    );
  }
}

class _Offers extends ConsumerStatefulWidget {
  const _Offers();

  @override
  ConsumerState<_Offers> createState() => _OffersState();
}

typedef _Offer = ({Order order, DateTime until});

class _OffersState extends ConsumerState<_Offers> {
  /// The job whose swipe is still clicking shut. It is the rider's by then, and no offer any
  /// more, but it must not vanish from under their thumb.
  ({String id, DateTime until})? _taking;

  Future<void> _take(_Offer offer) async {
    final id = offer.order.id;
    setState(() => _taking = (id: id, until: offer.until));
    try {
      await ref.read(apiProvider).takeJob(id);
    } on Object {
      if (mounted) setState(() => _taking = null);
      rethrow;
    }
    _open(id).ignore();
  }

  Future<void> _open(String id) async {
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!mounted) return;
    setState(() => _taking = null);
    if (TickerMode.valuesOf(context).enabled) await context.push<void>(Paths.riderJob(id));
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
      final known = {for (final o in before ?? const <_Offer>[]) o.order.id};
      if (now.any((o) => !known.contains(o.order.id))) Haptics.snap();
    });
    final clock = ref.watch(clockProvider);
    final shown = ref.watch(shownOffersProvider);
    final taking = _taking, taken = ref.row(Col.orders, taking?.id);
    final offers = [
      ...shown,
      if (taking != null && taken != null && shown.every((o) => o.order.id != taking.id))
        (order: taken, until: taking.until),
    ]..sort((a, b) => a.until.compareTo(b.until));
    return LivingList(
      items: offers,
      idOf: (o) => o.order.id,
      builder: (context, offer) => OfferCard(
        order: offer.order,
        until: offer.until,
        now: clock(),
        clock: clock,
        onTake: () => _take(offer),
        onPass: () => _pass(offer.order),
        onRanOut: () => ref.read(offerBoardProvider.notifier).ranOut(offer.order.id),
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
