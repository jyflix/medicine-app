import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/role_switch.dart';
import '../common/sign_out.dart';
import '../staff/order_steps.dart' show RiderBookReads, riderBooksProvider;
import '../staff/pulse.dart';
import '../staff/rx_register.dart' show RegisterRow;
import '../staff/section.dart';
import 'manage/tool_tiles.dart';

/// The admin's tools, each with what is going on in it, then the screens of the shop itself
/// and the way out.
class AdminMoreScreen extends ConsumerStatefulWidget {
  const AdminMoreScreen({super.key});

  @override
  ConsumerState<AdminMoreScreen> createState() => _AdminMoreScreenState();
}

class _AdminMoreScreenState extends ConsumerState<AdminMoreScreen> with EveryMinute {
  void _open(String path) => context.push<void>(path).ignore();

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    // Signing out empties everything before the page is gone.
    if (me == null) return const AppPage(title: 'Manage');
    final stock = ref.watch(productsProvider), low = stock.where((p) => p.isLow).length;
    final books = ref.watch(riderBooksProvider);
    final onDuty = books.where((b) => b.onDuty).length;
    final cash = Money.sum(books.map((b) => b.cash).where((c) => c.isPositive));
    final shelves = ref.watch(categoriesProvider).length;
    final unread = ref.watch(unreadNoticesProvider);
    return AppPage(
      title: 'Manage',
      children: [
        ToolGrid(now: now),
        Arrive(
          index: 3,
          child: Section(
            'At the counter',
            child: PanelGroup(
              children: [
                PanelRow(
                  icon: Icons.inventory_2_outlined,
                  title: 'Stock',
                  subtitle: stock.isEmpty
                      ? 'No products yet'
                      : low == 0
                      ? 'Enough of everything'
                      : '${count(low, 'product')} running low',
                  onTap: () => _open(Paths.shopStock),
                ),
                const RegisterRow(),
                PanelRow(
                  icon: Icons.two_wheeler_rounded,
                  title: 'Riders and cash',
                  subtitle: books.isEmpty
                      ? 'No riders yet'
                      : onDuty == 0
                      ? 'Nobody is on duty'
                      : '${count(onDuty, 'rider')} on duty',
                  value: cash.isZero ? null : '$cash',
                  onTap: () => _open(Paths.shopRiders),
                ),
                PanelRow(
                  icon: Icons.insights_rounded,
                  title: 'Reports',
                  subtitle: 'Sales, best sellers and GST',
                  onTap: () => _open(Paths.shopReports),
                ),
                PanelRow(
                  icon: Icons.category_outlined,
                  title: 'Categories',
                  subtitle: count(shelves, 'shelf', 'shelves'),
                  onTap: () => _open(Paths.shopCategories),
                ),
              ],
            ),
          ),
        ),
        PanelGroup(
          children: [
            PanelRow(
              leading: Avatar(name: me.name, tint: me.tint, size: 42),
              title: me.name,
              subtitle: 'Your profile',
              onTap: () => _open(Paths.profile),
            ),
            PanelRow(
              icon: Icons.notifications_none_rounded,
              title: 'Notifications',
              value: unread == 0 ? null : '$unread',
              onTap: () => _open(Paths.notices),
            ),
            PanelRow(
              icon: Icons.settings_outlined,
              title: 'Settings',
              onTap: () => _open(Paths.settings),
            ),
          ],
        ),
        if (ref.watch(backendProvider).isDemo) const RoleStrip(),
        PanelGroup(
          children: [
            PanelRow(
              icon: Icons.logout_rounded,
              title: 'Sign out',
              tone: Tone.bad,
              onTap: () => signOut(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}
