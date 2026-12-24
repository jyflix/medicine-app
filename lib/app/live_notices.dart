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
  Set<String> _known = {};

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
    ref
      ..listenManual(noticesProvider, (_, now) => _look(now), fireImmediately: true)
      ..listenManual(reminderAlertsProvider, (_, _) {}, fireImmediately: true);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  /// The page on show, also when it was pushed on top of a tab.
  String get _here => ref.read(routerProvider).state.uri.path;

  void _look(List<Notice> all) {
    final me = ref.read(sessionProvider)?.userId;
    final fresh = me == _userId
        ? all.where((n) => !n.read && !_known.contains(n.id)).toList()
        : const <Notice>[];
    _userId = me;
    _known = {for (final n in all) n.id};
    if (fresh.isEmpty) return;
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
    );
  }

  /// Goes where a toast or a notification points, and marks what it was about as read.
  void _open(String route) {
    if (!mounted || route.isEmpty || ref.read(sessionProvider) == null) return;
    final about = [
      for (final n in ref.read(noticesProvider))
        if (!n.read && n.route == route) n.id,
    ];
    if (about.isNotEmpty) ref.read(apiProvider).readNotices(about).ignore();
    if (_here != route) ref.read(routerProvider).openPath(route);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
