import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/role_switch.dart';
import '../common/sign_out.dart';
import '../staff/desk.dart';
import '../staff/pulse.dart';
import '../staff/ring_row.dart';
import '../staff/row_face.dart';
import '../staff/section.dart';
import 'admin_paths.dart';
import 'manage/money_card.dart';
import 'manage/shop_card.dart';
import 'manage/tool_art.dart';
import 'manage/tool_tiles.dart';

/// Everything an admin looks after, as pictures: the shop, the money, the customers and what is
/// on the shelves. Then the admin's own things and the way out.
class AdminMoreScreen extends ConsumerStatefulWidget {
  const AdminMoreScreen({super.key});

  @override
  ConsumerState<AdminMoreScreen> createState() => _AdminMoreScreenState();
}

class _AdminMoreScreenState extends ConsumerState<AdminMoreScreen> with MinutePage {
  void _open(String path) => context.push<void>(path).ignore();

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    // Signing out empties everything before the page is gone.
    if (me == null) return const AppPage(title: 'Manage');
    final sums = ref.watch(openSumsProvider);
    final asked = ref.watch(ticketsByStatusProvider)[TicketStatus.open]!.length;
    final low = ref.watch(productsProvider).where((p) => p.isLow).length;
    final unread = ref.watch(unreadNoticesProvider);
    return AppPage(
      title: 'Manage',
      children: [
        Arrive(child: ShopCard(now: now)),
        Section(
          'Money',
          child: Column(
            spacing: Gap.m,
            children: [
              if (sums != null) Arrive(index: 1, child: MoneyCard(sums)),
              const ToolGrid(place: 1, [
                [
                  Tool(ToolArt.reports, 'Reports', Paths.shopReports),
                  Tool(ToolArt.riders, 'Riders', Paths.shopRiders),
                  Tool(ToolArt.wallets, 'Wallets', AdminPaths.wallets),
                ],
              ]),
            ],
          ),
        ),
        Section(
          'Customers',
          child: ToolGrid(place: 2, [
            [
              Tool(
                ToolArt.tickets,
                'Tickets',
                AdminPaths.tickets,
                waiting: asked,
                waits: 'to answer',
              ),
              const Tool(ToolArt.reviews, 'Reviews', Paths.adminReviews),
              const Tool(ToolArt.coupons, 'Coupons', Paths.adminCoupons),
            ],
            const [
              Tool(ToolArt.banners, 'Banners', Paths.adminPromos),
              Tool(ToolArt.notification, 'Send notification', Paths.adminBroadcast),
            ],
          ]),
        ),
        Section(
          'Shop',
          child: ToolGrid(place: 4, [
            [
              const Tool(ToolArt.counter, 'Counter', Paths.shopCounter),
              Tool(ToolArt.stock, 'Stock', Paths.shopStock, waiting: low, waits: 'running low'),
              const Tool(ToolArt.categories, 'Categories', Paths.shopCategories),
            ],
            const [
              Tool(ToolArt.register, 'Rx register', Paths.rxRegister),
              Tool(ToolArt.log, 'Activity log', Paths.adminAudit),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(top: Gap.s),
          child: PanelGroup(
            children: [
              PanelRow(
                leading: rowFace(context, name: me.name, tint: me.tint, size: 42),
                title: me.name,
                onTap: () => _open(Paths.profile),
              ),
              PanelRow(
                icon: Icons.notifications_none_rounded,
                title: 'Notifications',
                value: unread == 0 ? null : '$unread',
                onTap: () => _open(Paths.notices),
              ),
              if (RingRow.isUseful(ref)) const RingRow(),
              PanelRow(
                icon: Icons.settings_outlined,
                title: 'Settings',
                onTap: () => _open(Paths.settings),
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
              onTap: () => signOut(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}
