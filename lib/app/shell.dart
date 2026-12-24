import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../core/state/reads.dart';
import '../core/widgets/nav_bar.dart';

/// One tab of a role's home.
typedef ShellTab = ({
  String path,
  Widget screen,
  IconData icon,
  IconData active,
  String label,

  /// How many things are waiting there.
  Provider<int>? badge,
});

/// The tabs of one role: each keeps its own place while you visit another.
StatefulShellRoute roleShell(List<ShellTab> tabs) => StatefulShellRoute.indexedStack(
  branches: [
    for (final tab in tabs)
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: tab.path,
            pageBuilder: (context, state) =>
                NoTransitionPage(key: state.pageKey, child: tab.screen),
          ),
        ],
      ),
  ],
  pageBuilder: (context, state, shell) => NoTransitionPage(
    key: state.pageKey,
    child: _RoleShell(tabs: tabs, shell: shell),
  ),
);

class _RoleShell extends ConsumerWidget {
  const _RoleShell({required this.tabs, required this.shell});

  final List<ShellTab> tabs;
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    extendBody: true,
    resizeToAvoidBottomInset: false,
    body: shell,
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

/// Orders waiting for the shop to act.
final shopQueueBadge = Provider<int>(
  (ref) => ref
      .watch(openOrdersProvider)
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
  (ref) => ref
      .watch(threadsProvider)
      .where((t) => t.kind == ThreadKind.support && t.status == TicketStatus.open)
      .length,
);
