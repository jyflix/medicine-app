import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../core/services/alerts.dart';
import '../core/services/bell.dart';
import '../core/state/reads.dart';
import '../core/state/settings.dart';
import '../features/ride/rides.dart';
import '../features/staff/decisions.dart';
import '../features/staff/ring_row.dart';

/// Something new that waits for the person at work: an order to say yes to, a prescription to
/// check, or a job to take.
@immutable
final class WorkItem {
  const WorkItem(this.notice, {this.order, this.paper});

  /// The news that told of it.
  final Notice notice;

  /// The order, or the job that the shop gave to this rider.
  final Order? order;

  /// A prescription that came without an order.
  final Prescription? paper;
}

/// The news of new work that came in while the app was running, the oldest first, until
/// somebody puts it away.
final newWorkProvider = NotifierProvider<NewWork, List<Notice>>(NewWork.new);

/// Holds the list of [newWorkProvider]. It starts empty for everybody who signs in.
final class NewWork extends Notifier<List<Notice>> {
  @override
  List<Notice> build() {
    ref.watch(sessionProvider.select((s) => s?.userId));
    return const [];
  }

  /// Keeps what is new work of [news], and says what that was.
  List<Notice> add(List<Notice> news) {
    final work = [
      for (final n in news.reversed)
        if (ref.read(_workProvider(n.id)) != null) n,
    ];
    if (work.isNotEmpty) {
      final ids = {for (final n in work) n.id};
      state = [...state.where((n) => !ids.contains(n.id)), ...work];
    }
    return work;
  }

  /// Somebody has seen [which], so nothing has to point at it any more.
  void putAway(bool Function(Notice notice) which) {
    if (state.any(which)) state = [...state.where((n) => !which(n))];
  }
}

/// What came in and still waits for an answer.
final waitingWorkProvider = Provider<List<WorkItem>>((ref) {
  final waiting = <String, WorkItem>{};
  for (final n in ref.watch(newWorkProvider)) {
    // Two notices can be about one order. The first one has its place in the pile.
    if (ref.watch(_workProvider(n.id)) case final item?) waiting[n.route] ??= item;
  }
  return [...waiting.values];
});

/// What a notice asks for. Null when that is nothing new, or when it was read or done by now.
final _workProvider = Provider.family<WorkItem?, String>((ref, id) {
  final notice = ref.row(Col.notices, id), role = ref.watch(roleProvider);
  if (notice == null) return null;
  // Only the words of the rules engine tell a new job from other news about jobs. Where the
  // offers are listed this news counts as read at once, but the offer itself still waits.
  if (role == Role.rider && notice.title.startsWith('New delivery')) {
    return ref.watch(offersProvider).isEmpty ? null : WorkItem(notice);
  }
  if (notice.read) return null;
  final about = notice.route.split('/').last;
  switch (role) {
    case Role.shopkeeper || Role.admin when notice.route == Paths.shopOrder(about):
      final order = ref.watch(orderNowProvider(about));
      return order?.status == OrderStatus.placed ? WorkItem(notice, order: order) : null;
    case Role.shopkeeper when notice.route == Paths.shopPrescription(about):
      final paper = ref.watch(prescriptionNowProvider(about));
      return paper?.status == RxStatus.pending ? WorkItem(notice, paper: paper) : null;
    case Role.rider when notice.title.startsWith('The shop gave you'):
      final job = ref.row(Col.orders, about);
      return job == null || !job.status.isOpen || job.isCollected
          ? null
          : WorkItem(notice, order: job);
    default:
      return null;
  }
});

/// Counts how often the bell has rung, so that what it rings for can move with it.
final ringsProvider = NotifierProvider<Rings, int>(Rings.new);

/// Holds the count of [ringsProvider]. Only rings of the open app are in it: a notification that
/// rings while the app is out of sight has nothing on the screen to move.
final class Rings extends Notifier<int> {
  @override
  int build() => 0;

  void add() => state++;
}

/// Whether work can come in at any moment. For as long as the app is on screen the phone stays
/// awake then: the shop's while it is open, a rider's while they are online.
final awaitingWorkProvider = Provider<bool>((ref) {
  if (!ref.watch(settingsProvider.select((s) => s.ringForWork))) return false;
  if (!ref.watch(getsWorkProvider)) return false;
  return ref.watch(roleProvider) == Role.rider
      ? ref.watch(onlineProvider)
      : ref.row(Col.settings, 'shop')?.openOn(ref.watch(clockProvider)()) ?? false;
});

/// Rings when new work comes in, and goes on every little while until somebody touches the
/// phone. When nobody does for a few minutes it gives up, because nobody is there.
///
/// Out of sight the phone's own notification rings instead, as often.
class WorkBell extends ConsumerStatefulWidget {
  const WorkBell({super.key, required this.child});

  /// How long it waits before it rings again.
  static const pause = Duration(seconds: 20);

  /// How long it tries.
  static const patience = Duration(minutes: 5);

  final Widget child;

  @override
  ConsumerState<WorkBell> createState() => _WorkBellState();
}

class _WorkBellState extends ConsumerState<WorkBell> {
  late final AppLifecycleListener _life;
  Timer? _again, _minute;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onShow: _hush);
    ref
      ..listenManual(newWorkProvider, (before, now) => _came(before ?? const [], now))
      ..listenManual(
        awaitingWorkProvider,
        (_, awake) => ref.read(bellProvider).stayAwake(awake).ignore(),
        fireImmediately: true,
      )
      ..listenManual(roleProvider, (_, role) {
        _minute?.cancel();
        // Opening hours begin and end without anybody telling.
        if (role == Role.shopkeeper || role == Role.admin) {
          _minute = Timer.periodic(
            const Duration(minutes: 1),
            (_) => ref.invalidate(awaitingWorkProvider),
          );
        }
      }, fireImmediately: true);
  }

  @override
  void dispose() {
    _life.dispose();
    _again?.cancel();
    _minute?.cancel();
    super.dispose();
  }

  void _came(List<Notice> before, List<Notice> now) {
    if (now.every(before.contains) || !ref.read(settingsProvider).ringForWork) return;
    // The first notification rings by itself.
    if (_onScreen) _ring();
    _again?.cancel();
    // An offer to a rider is gone after a minute, so there is one last call.
    final last = ref.read(roleProvider) == Role.rider;
    var left = last ? 1 : WorkBell.patience.inSeconds ~/ WorkBell.pause.inSeconds;
    _again = Timer.periodic(last ? OfferBoard.stay - WorkBell.pause : WorkBell.pause, (_) {
      if (left-- == 0 || ref.read(waitingWorkProvider).isEmpty) return _hush();
      _onScreen ? _ring() : _notify();
    });
  }

  static bool get _onScreen => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

  void _ring() {
    ref.read(bellProvider).ring().ignore();
    ref.read(ringsProvider.notifier).add();
  }

  void _notify() {
    final private = ref.read(settingsProvider).privateAlerts;
    ref
        .read(alertsProvider)
        .show(ref.read(waitingWorkProvider).last.notice, private: private, rings: true)
        .ignore();
  }

  void _hush() {
    _again?.cancel();
    _again = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _hush(),
    child: widget.child,
  );
}
