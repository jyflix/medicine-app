import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../core/services/haptics.dart';
import '../core/state/reads.dart';
import '../core/widgets/toast.dart';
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

/// Drops a toast when something happens while the app is open: a new order, a rider at
/// the door, a reply. Tapping "View" goes there.
class LiveNotices extends ConsumerStatefulWidget {
  const LiveNotices({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LiveNotices> createState() => _LiveNoticesState();
}

class _LiveNoticesState extends ConsumerState<LiveNotices> {
  String? _userId;
  Set<String> _known = {};

  void _look(List<Notice> all) {
    final me = ref.read(sessionProvider)?.userId;
    final fresh = me == _userId
        ? all.where((n) => !n.read && !_known.contains(n.id)).toList()
        : const <Notice>[];
    _userId = me;
    _known = {for (final n in all) n.id};
    if (fresh.isEmpty) return;
    final notice = fresh.first;
    final here = ref.read(routerProvider).routerDelegate.currentConfiguration.uri.path;
    if (here == notice.route) return;
    final navigator = rootKey.currentState;
    if (navigator?.overlay == null) return;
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
      onAction: () {
        ref.read(apiProvider).readNotices([notice.id]).ignore();
        ref.read(routerProvider).push<void>(notice.route).ignore();
      },
      stay: const Duration(milliseconds: 4200),
    );
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(noticesProvider, (_, now) => _look(now), fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
