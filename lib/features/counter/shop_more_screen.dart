import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/role_switch.dart';
import '../staff/order_steps.dart';
import '../staff/prescriptions.dart';
import '../staff/ring_row.dart';
import '../staff/rx_register.dart';
import 'drawer_screen.dart';

/// Everything at the counter that is not needed every minute, with what waits in it.
class ShopMoreScreen extends ConsumerWidget {
  const ShopMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(String path) => context.push<void>(path).ignore();
    final me = ref.watch(meProvider);
    final waiting = ref.watch(rxWaitingProvider).length;
    final cash = Money.sum(
      ref.watch(riderBooksProvider).map((b) => b.cash).where((c) => c.isPositive),
    );
    final unread = ref.watch(unreadNoticesProvider);
    return AppPage(
      title: 'More',
      children: [
        if (me != null)
          Arrive(
            child: Panel(
              onTap: () => open(Paths.profile),
              label: '${me.name}, your profile',
              child: Row(
                children: [
                  Avatar(name: me.name, tint: me.tint, size: 56),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(me.name, style: context.text.titleLarge),
                        Text(ref.watch(shopProvider).name, style: context.text.bodySmall),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: context.pal.muted),
                ],
              ),
            ),
          ),
        Arrive(
          index: 1,
          child: PanelGroup(
            children: [
              PanelRow(
                icon: Icons.description_outlined,
                title: 'Prescriptions',
                value: waiting == 0 ? null : '$waiting',
                onTap: () => open(Paths.shopPrescriptions),
              ),
              const RegisterRow(),
              PanelRow(
                icon: Icons.two_wheeler_rounded,
                title: 'Riders',
                value: cash.isZero ? null : '$cash',
                onTap: () => open(Paths.shopRiders),
              ),
              const DrawerRow(),
              PanelRow(
                icon: Icons.insights_rounded,
                title: 'Reports',
                onTap: () => open(Paths.shopReports),
              ),
              PanelRow(
                icon: Icons.category_outlined,
                title: 'Categories',
                onTap: () => open(Paths.shopCategories),
              ),
            ],
          ),
        ),
        Arrive(
          index: 2,
          child: PanelGroup(
            children: [
              PanelRow(
                icon: Icons.notifications_none_rounded,
                title: 'Notifications',
                value: unread == 0 ? null : '$unread',
                onTap: () => open(Paths.notices),
              ),
              if (RingRow.isUseful(ref)) const RingRow(),
              PanelRow(
                icon: Icons.settings_outlined,
                title: 'Settings',
                onTap: () => open(Paths.settings),
              ),
            ],
          ),
        ),
        if (ref.watch(backendProvider).isDemo) const RoleStrip(),
        PanelGroup(
          children: [
            PanelRow(
              icon: Icons.logout_rounded,
              title: 'Sign out',
              tone: Tone.bad,
              onTap: () => leaveRole(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}
