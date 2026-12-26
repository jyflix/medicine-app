import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'rides.dart';
import 'widgets/trip_row.dart';

/// Every finished trip, day by day.
class TripsScreen extends ConsumerWidget {
  const TripsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(meProvider) == null) return const AppPage(title: 'Trips');
    final days = ref.watch(daysProvider).values.toList();
    final now = ref.watch(clockProvider)();
    if (days.isEmpty) return const _NoTrips();
    return AppPage(
      title: 'Trips',
      subtitle: workLabel(ref.watch(tripsProvider), tips: false),
      slivers: [
        PageSliver(
          child: SliverList.builder(
            itemCount: days.length + 1,
            itemBuilder: (context, i) => i == days.length
                ? const _Older()
                : _Day(days[i], key: ValueKey(days[i].day), now: now),
          ),
        ),
      ],
    );
  }
}

class _Day extends StatelessWidget {
  const _Day(this.work, {super.key, required this.now});

  final RiderDay work;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.l),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 18, Gap.s),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: Gap.m,
              children: [
                Semantics(
                  header: true,
                  child: Text(workdayLabel(work.day, now), style: context.text.titleLarge),
                ),
                RollingMoney(
                  value: work.earned,
                  style: numberStyle(18, color: context.pal.ink),
                ),
              ],
            ),
          ),
        ),
        PanelGroup(
          children: [
            for (final trip in work.trips)
              TripRow(trip, onTap: () => showTrip(context, trip).ignore()),
          ],
        ),
      ],
    ),
  );
}

/// Phones carry a hundred days of finished work.
class _Older extends StatelessWidget {
  const _Older();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Gap.m),
    child: Text(
      'These are your trips of the last ${Engine.daysOnPhones} days.',
      textAlign: TextAlign.center,
      style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
    ),
  );
}

class _NoTrips extends ConsumerWidget {
  const _NoTrips();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppPage(
    title: 'Trips',
    children: [
      EmptyState(
        art: const Spot(SpotKind.map),
        title: 'No trips yet',
        body: 'Every order you deliver is kept here, with what it paid and how it was rated.',
        action: ref.watch(onlineProvider) ? 'See the offers' : 'Go online',
        onAction: () => context.go(Paths.riderHome),
      ),
    ],
  );
}
