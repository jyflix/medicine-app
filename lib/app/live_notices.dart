import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../core/services/alerts.dart';
import '../core/services/haptics.dart';
import '../core/state/reads.dart';
import '../core/state/settings.dart';
import '../core/widgets/toast.dart';
import 'new_work.dart';
import 'open_path.dart';
import 'router.dart';

/// How each kind of notice looks, here and in the notifications list.
extension NoticeLook on NoticeKind {
  IconData get icon => switch (this) {
    NoticeKind.order => Icons.shopping_bag_rounded,
    NoticeKind.prescription => Icons.description_rounded,
    NoticeKind.offer => Icons.local_offer_rounded,
    NoticeKind.reminder => Icons.alarm_rounded,
    NoticeKind.wallet => Icons.account_balance_wallet_rounded,
    NoticeKind.chat => Icons.chat_bubble_rounded,
    NoticeKind.stock => Icons.inventory_2_rounded,
    NoticeKind.account => Icons.person_rounded,
    NoticeKind.system => Icons.campaign_rounded,
  };
}

/// Brings news to the person: a toast while they are looking at the app, a notification
/// from the phone while they are not. Tapping either goes there. New work also rings, see
/// [WorkBell]. Also keeps the medicine reminders on the phone in step with the account that is
/// signed in.
class LiveNotices extends ConsumerStatefulWidget {
  const LiveNotices({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LiveNotices> createState() => _LiveNoticesState();
}

class _LiveNoticesState extends ConsumerState<LiveNotices> {
  late final AppLifecycleListener _life;
  bool _onScreen = true;

  /// Whose notices [_look] saw last. What is there when somebody signs in is not news to them.
  String? _userId;

  /// The notices that [_look] has seen, by id and time: news can take the place of older news about
  /// the same thing.
  Set<(String, DateTime)> _known = {};

  /// Those that were unread at the last look, to notice when they have been read elsewhere.
  Set<String> _unread = {};

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onShow: () {
        _onScreen = true;
        ref
          ..invalidate(alertAccessProvider)
          // Moves the week of reminders the phone holds along with the date.
          ..invalidate(reminderAlertsProvider);
      },
      onHide: () => _onScreen = false,
    );
    ref.read(alertsProvider).init(onOpen: _open).ignore();
    _routes.addListener(_moved);
    ref
      // News for one person that came while they were leaving is nobody else's business.
      ..listenManual(sessionProvider.select((s) => s?.userId), (_, _) => Toast.clear())
      ..listenManual(noticesProvider, (_, now) => _look(now), fireImmediately: true)
      ..listenManual(ringsProvider, (_, _) => _rang())
      ..listenManual(reminderAlertsProvider, (_, _) {}, fireImmediately: true);
  }

  @override
  void dispose() {
    _routes.removeListener(_moved);
    _life.dispose();
    super.dispose();
  }

  late final Listenable _routes = ref.read(routerProvider).routerDelegate;

  /// The page on show, also when it was pushed on top of a tab.
  String get _here => ref.read(routerProvider).state.uri.path;

  /// Whoever opens the page that the news is about has no more need of the news.
  void _moved() {
    if (!mounted) return;
    Toast.settled(_here);
    // Pages come and go in the middle of a frame, when nothing else may change.
    Future.microtask(() {
      if (mounted) _seen(_here, only: _shownThere);
    }).ignore();
  }

  /// News that its page tells in full. An offer or a message to everybody is only told in the
  /// notifications.
  static const _shownThere = {
    NoticeKind.order,
    NoticeKind.prescription,
    NoticeKind.wallet,
    NoticeKind.chat,
  };

  /// Marks what was about [route] as read.
  void _seen(String route, {Set<NoticeKind>? only}) {
    final about = [
      for (final n in ref.read(noticesProvider))
        if (!n.read && n.route == route && (only == null || only.contains(n.kind))) n.id,
    ];
    if (about.isNotEmpty) ref.read(apiProvider).readNotices(about).ignore();
  }

  void _look(List<Notice> all) {
    final me = ref.read(sessionProvider)?.userId;
    final fresh = me == _userId
        ? all.where((n) => !n.read && !_known.contains((n.id, n.at))).toList()
        : const <Notice>[];
    final unread = {
      for (final n in all)
        if (!n.read) n.id,
    };
    // The phone may still show what was read here, or on another phone while this one slept.
    final settled = me == _userId
        ? _unread.difference(unread)
        : {
            for (final n in all)
              if (n.read) n.id,
          };
    if (settled.isNotEmpty) ref.read(alertsProvider).settle(settled).ignore();
    _userId = me;
    _known = {for (final n in all) (n.id, n.at)};
    _unread = unread;
    if (fresh.isEmpty) return;
    _isNew = true;
    final work = ref.read(newWorkProvider.notifier).add(fresh);
    _isNew = false;
    if (_onScreen && fresh.any((n) => n.route == _here)) _moved();
    if (_onScreen) {
      _toast(work.lastOrNull ?? fresh.first, isWork: work.isNotEmpty);
    } else {
      final settings = ref.read(settingsProvider);
      for (final n in fresh) {
        ref
            .read(alertsProvider)
            .show(
              n,
              private: settings.privateAlerts,
              rings: settings.ringForWork && work.contains(n),
            )
            .ignore();
      }
    }
  }

  /// True while [_look] hands in what came. The bell rings in the middle of that, and [_look] finds
  /// the words for it itself.
  bool _isNew = false;

  /// The bell rings again for work that still waits. Whoever comes to look now has missed the
  /// words of the first time.
  void _rang() {
    final work = ref.read(waitingWorkProvider).lastOrNull;
    if (!_isNew && work != null) _toast(work.notice, isWork: true);
  }

  /// Pages that list what this news is about, by the start of its route. The card that comes in
  /// there says it all, and a toast would only cover the title.
  static const _lists = {
    '/s/order/': {Paths.shopOrders, Paths.adminOrders},
    '/c/order/': {Paths.customerOrders},
  };

  /// Whether the page on show tells it by itself, and nothing lies over it.
  bool _isToldHere(Notice notice, {required bool isWork}) {
    if (TellsNews.of(notice)) return true;
    if (ref.read(routerProvider).cover != null) return false;
    if (_lists.entries.any((l) => notice.route.startsWith(l.key) && l.value.contains(_here))) {
      return true;
    }
    // On a tab it comes as a card, unless somebody is typing: see [WorkTray]. A job that the
    // shop gave to a rider is only in their list.
    return isWork &&
        !notice.route.startsWith(Paths.riderJob('')) &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        ref.read(routerProvider).routerDelegate.currentConfiguration.matches.lastOrNull
            is ShellRouteMatch;
  }

  /// What it is about decides how it feels in the hand.
  void _feel(Notice notice, {required bool isWork}) {
    final id = notice.route.split('/').last;
    switch (notice.kind) {
      case _ when isWork:
        Haptics.snap();
      case NoticeKind.order:
        final order = ref.read(rowProvider((Col.orders, id))) as Order?;
        order == null ? Haptics.tap() : Haptics.order(order.status);
      case NoticeKind.prescription:
        final paper = ref.read(rowProvider((Col.prescriptions, id))) as Prescription?;
        switch (paper?.status) {
          case RxStatus.approved:
            Haptics.success();
          case RxStatus.rejected:
            Haptics.error();
          case _:
            Haptics.tap();
        }
      default:
        Haptics.tap();
    }
  }

  void _toast(Notice notice, {required bool isWork}) {
    final navigator = rootKey.currentState;
    final isHere = _here == notice.route && !(isWork && ref.read(routerProvider).cover != null);
    if (isHere || navigator?.overlay == null) return;
    _feel(notice, isWork: isWork);
    if (_isToldHere(notice, isWork: isWork)) return;
    final words = notice.kind == NoticeKind.chat && notice.body.isNotEmpty
        ? '${notice.title}: ${notice.body}'
        : notice.title;
    Toast.show(
      navigator!.context,
      words,
      on: navigator.overlay,
      icon: notice.kind.icon,
      action: notice.route.isEmpty ? null : 'View',
      onAction: () => _open(notice.route),
      stay: const Duration(milliseconds: 4200),
      about: notice.route,
      waits: true,
    );
  }

  /// Goes where a toast or a notification points, and marks what it was about as read.
  void _open(String route) {
    if (!mounted || route.isEmpty || ref.read(sessionProvider) == null) return;
    _seen(route);
    ref.read(routerProvider).openPath(route).ignore();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
