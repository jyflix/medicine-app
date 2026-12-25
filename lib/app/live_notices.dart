import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../core/services/alerts.dart';
import '../core/services/haptics.dart';
import '../core/state/reads.dart';
import '../core/state/settings.dart';
import '../core/widgets/toast.dart';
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
/// from the phone while they are not. Tapping either goes there. Also keeps the medicine
/// reminders on the phone in step with the account that is signed in.
class LiveNotices extends ConsumerStatefulWidget {
  const LiveNotices({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LiveNotices> createState() => _LiveNoticesState();
}

class _LiveNoticesState extends ConsumerState<LiveNotices> {
  late final AppLifecycleListener _life;
  bool _onScreen = true;
  String? _userId;

  /// With the time, because news can take the place of older news about the same thing.
  Set<(String, DateTime)> _known = {};

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onShow: () {
        _onScreen = true;
        // Moves the week of reminders the phone holds along with the date.
        ref.invalidate(reminderAlertsProvider);
      },
      onHide: () => _onScreen = false,
    );
    ref.read(alertsProvider).init(onOpen: _open).ignore();
    _routes.addListener(_moved);
    ref
      ..listenManual(noticesProvider, (_, now) => _look(now), fireImmediately: true)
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
    _userId = me;
    _known = {for (final n in all) (n.id, n.at)};
    if (fresh.isEmpty) return;
    if (_onScreen && fresh.any((n) => n.route == _here)) _moved();
    if (_onScreen) {
      _toast(fresh.first);
    } else {
      final private = ref.read(settingsProvider).privateAlerts;
      for (final n in fresh) {
        ref.read(alertsProvider).show(n, private: private).ignore();
      }
    }
  }

  void _toast(Notice notice) {
    final navigator = rootKey.currentState;
    if (_here == notice.route || navigator?.overlay == null) return;
    Haptics.tap();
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
    );
  }

  /// Goes where a toast or a notification points, and marks what it was about as read.
  void _open(String route) {
    if (!mounted || route.isEmpty || ref.read(sessionProvider) == null) return;
    _seen(route);
    if (_here != route) ref.read(routerProvider).openPath(route);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
