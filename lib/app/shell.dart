import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../core/state/reads.dart';
import '../core/theme/tokens.dart';
import '../core/widgets/nav_bar.dart';
import '../features/common/doses.dart';
import '../features/staff/decisions.dart' show openOrdersNowProvider;
import '../features/support/tickets.dart';
import 'work_tray.dart';

/// One tab of a role's home.
typedef ShellTab = ({
  String path,
  Widget screen,

  /// The icon while another tab is on show, and while this one is.
  IconData icon,
  IconData active,
  String label,

  /// How many things are waiting there.
  Provider<int>? badge,
});

/// The tabs of one role: each keeps its own place while you visit another.
///
/// Pages in [over] belong to the tab with that path. However somebody gets to one of them, its
/// tab is below it, so that there is a way back.
StatefulShellRoute roleShell(List<ShellTab> tabs, {Map<String, List<RouteBase>> over = const {}}) =>
    StatefulShellRoute(
      branches: [
        for (final tab in tabs)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: tab.path,
                pageBuilder: (context, state) =>
                    NoTransitionPage(key: state.pageKey, child: tab.screen),
                routes: over[tab.path] ?? const [],
              ),
            ],
          ),
      ],
      pageBuilder: (context, state, shell) => NoTransitionPage(
        key: state.pageKey,
        child: _RoleShell(tabs: tabs, shell: shell),
      ),
      navigatorContainerBuilder: (context, shell, pages) =>
          _Tabs(index: shell.currentIndex, pages: pages),
    );

/// The pages of the tabs. The one before is gone at once, and the new one comes in from the side
/// that the marker in the bar went to.
class _Tabs extends StatefulWidget {
  const _Tabs({required this.index, required this.pages});

  final int index;
  final List<Widget> pages;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> with SingleTickerProviderStateMixin {
  /// How far away a page starts, in logical pixels.
  static const _far = 28.0;

  late final _way = AnimationController(vsync: this, duration: Motion.base, value: 1);
  int _side = 1;

  @override
  void didUpdateWidget(_Tabs old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index || Motion.reduced(context)) return;
    _side = widget.index > old.index ? 1 : -1;
    _way.forward(from: 0).ignore();
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _way,
    child: IndexedStack(
      index: widget.index,
      children: [
        for (final (i, page) in widget.pages.indexed)
          // Nothing moves on a page that nobody sees, and nothing flies out of it. The stack
          // alone hides it: with an Offstage as well, the words for screen readers break on
          // narrow phones.
          TickerMode(
            enabled: i == widget.index,
            child: HeroMode(enabled: i == widget.index, child: page),
          ),
      ],
    ),
    builder: (context, child) {
      final t = Motion.out.transform(_way.value);
      return Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(_side * _far * (1 - t), 0), child: child),
      );
    },
  );
}

/// What stays while the tabs of a role change: the bar below them, and the tray for incoming work
/// above.
class _RoleShell extends ConsumerWidget {
  const _RoleShell({required this.tabs, required this.shell});

  final List<ShellTab> tabs;
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    extendBody: true,
    resizeToAvoidBottomInset: false,
    body: WorkTray(tab: tabs[shell.currentIndex].path, child: shell),
    bottomNavigationBar: CapsuleNavBar(
      index: shell.currentIndex,
      onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
      items: [
        for (final t in tabs)
          NavItem(t.icon, t.active, t.label, badge: t.badge == null ? 0 : ref.watch(t.badge!)),
      ],
    ),
  );
}

// ── What the badges count ───────────────────────────────────────────────────

/// The customer's orders that are on their way.
final activeOrdersBadge = Provider<int>((ref) => ref.watch(openOrdersProvider).length);

/// Doses whose time has come today and that nobody has answered.
final dosesBadge = Provider.autoDispose<int>((ref) => ref.watch(waitingDosesProvider).length);

/// Orders waiting for the shop to act. One that was packed a moment ago does not count any more.
final shopQueueBadge = Provider<int>(
  (ref) => ref
      .watch(openOrdersNowProvider)
      .where((o) => o.status == OrderStatus.placed || o.status == OrderStatus.accepted)
      .length,
);

/// Products the shop should reorder.
final lowStockBadge = Provider<int>(
  (ref) => ref.watch(productsProvider).where((p) => p.isLow).length,
);

/// People waiting for an admin's approval.
final approvalsBadge = Provider<int>(
  (ref) => ref.rows(Col.users).where((u) => u.status == UserStatus.pending).length,
);

/// Tickets nobody has answered yet.
final ticketsBadge = Provider<int>(
  (ref) => ref.watch(ticketsByStatusProvider)[TicketStatus.open]!.length,
);
