import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import '../common/sales.dart';
import 'figures.dart';
import 'past_orders.dart';
import 'quiet.dart';

// What the pages of the admin and of support follow live: the time, sales as they come in, and the
// riders on duty.

/// For pages whose words and figures depend on the time. Builds again at the start of every
/// minute, and when the phone wakes up.
mixin MinutePage<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final AppLifecycleListener _life;
  Timer? _next;

  /// The time, to the minute.
  DateTime get now {
    final t = ref.read(clockProvider)();
    return DateTime(t.year, t.month, t.day, t.hour, t.minute);
  }

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onShow: _look);
    _wait();
  }

  @override
  void dispose() {
    _next?.cancel();
    _life.dispose();
    super.dispose();
  }

  void _wait() {
    final t = ref.read(clockProvider)();
    _next?.cancel();
    _next = Timer(
      const Duration(minutes: 1) - Duration(seconds: t.second, milliseconds: t.millisecond),
      _look,
    );
  }

  void _look() {
    if (!mounted) return;
    setState(() {});
    _wait();
  }
}

/// Orders that are part of the figures. One that comes in while the overview is open joins
/// them when its amount has dropped into the total.
final landedProvider = NotifierProvider.autoDispose<Landed, Set<String>>(Landed.new);

/// Begins with every order there is, so that only those that come in later make an entrance.
final class Landed extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(backendProvider);
    return {for (final o in ref.read(ordersProvider)) o.id};
  }

  void add(Iterable<String> ids) => state = {...state, ...ids};
}

/// Sales that are on their way into the figures, oldest first. What came in a while ago is
/// no news, so that is counted without any fuss.
final arrivingProvider = Provider.autoDispose<List<Order>>((ref) {
  final landed = ref.watch(landedProvider);
  final news = ref.watch(clockProvider)().subtract(const Duration(minutes: 10));
  return [
    for (final o in ref.watch(quietOrdersProvider).reversed)
      if (!landed.contains(o.id) && o.isSale && o.createdAt.isAfter(news)) o,
  ];
});

/// What the overview shows for a period at a time, given to the minute.
final figuresProvider = Provider.autoDispose.family<Figures, (Period, DateTime)>((ref, key) {
  final (period, now) = key;
  final arriving = {for (final o in ref.watch(arrivingProvider)) o.id};
  return Figures.of(
    period: period,
    now: now,
    orders: [
      for (final o in ref.watch(quietOrdersProvider))
        if (!arriving.contains(o.id)) o,
    ],
    people: ref.watch(quietPeopleProvider),
  );
});

/// What the overview shows for a day that is over, given by its first moment. When that is too long
/// ago for this phone the orders come from the pharmacy's records.
final dayFiguresProvider = Provider.autoDispose.family<AsyncValue<Figures>, DateTime>((ref, day) {
  final now = ref.watch(clockProvider)(), live = ref.watch(quietOrdersProvider);
  final people = ref.watch(quietPeopleProvider);
  return ref
      .watch(pastOrdersProvider(daysAround(day)))
      .whenData(
        (past) => Figures.of(
          period: Period.today,
          now: now,
          day: day,
          orders: withPast(live, past),
          people: people,
        ),
      );
});

/// A rider and what they have to deliver, soonest promise first.
typedef RiderOnDuty = ({AppUser rider, List<Order> jobs});

/// Where a rider is, and what they have with them.
extension RiderOnDutyFacts on RiderOnDuty {
  /// Orders that have left the shop with them.
  List<Order> get carrying => [
    ...jobs.where((o) => o.status == OrderStatus.pickedUp || o.status == OrderStatus.arrived),
  ];

  /// Null until their phone has told where they are.
  GeoPoint? get at => carrying.firstOrNull?.riderAt ?? rider.rider?.at;
}

/// Riders who are on duty or still have something to deliver, by name.
final ridersOnDutyProvider = Provider<List<RiderOnDuty>>((ref) {
  final jobs = <String, List<Order>>{};
  for (final o in ref.watch(openOrdersProvider)) {
    if (o.rider case final rider?) (jobs[rider.id] ??= []).add(o);
  }
  return [
    for (final u in ref.rows(Col.users))
      if (u.role == Role.rider && u.isActive)
        if ((u.rider?.online ?? false) || jobs.containsKey(u.id))
          (
            rider: u,
            jobs: [...?jobs[u.id]]
              ..sort((a, b) => (a.slot?.end ?? a.createdAt).compareTo(b.slot?.end ?? b.createdAt)),
          ),
  ]..sort((a, b) => a.rider.name.compareTo(b.rider.name));
});

/// Orders from the app that have not left the shop, newest first.
final waitingProvider = Provider<List<Order>>(
  (ref) => [
    ...ref
        .watch(openOrdersProvider)
        .where((o) => o.address != null && o.status.index < OrderStatus.pickedUp.index),
  ],
);

/// The newest order that has not left the shop. The map draws the road to it.
final newestWaitingProvider = Provider<Order?>((ref) => ref.watch(waitingProvider).firstOrNull);
