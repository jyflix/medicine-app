import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/role_switch.dart';
import '../common/sign_out.dart';
import '../staff/large_text.dart';
import '../staff/order_steps.dart' show RiderBookReads, riderBooksProvider;
import '../staff/pulse.dart';
import '../staff/ring_row.dart';
import '../staff/row_face.dart';
import '../staff/rx_register.dart' show RegisterRow;
import '../staff/section.dart';
import 'admin_paths.dart';
import 'manage/tool_tiles.dart';
import 'manage/wallet_book.dart';

/// Everything an admin looks after: the money, the customers and the shop itself, each with
/// what is going on in it. Then the way out.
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
    final shelves = ref.watch(categoriesProvider).length;
    final unread = ref.watch(unreadNoticesProvider);
    return AppPage(
      title: 'Manage',
      children: [
        const Arrive(child: Section('Money', child: _Money())),
        Arrive(
          index: 1,
          child: Section('Customers', child: ToolGrid(Tools.customers, now: now)),
        ),
        Section(
          'The shop',
          child: Column(
            spacing: Gap.m,
            children: [
              ToolGrid(Tools.shop, now: now),
              PanelGroup(
                children: [
                  PanelRow(
                    icon: Icons.point_of_sale_outlined,
                    title: 'Counter',
                    subtitle: 'Ring up a sale',
                    onTap: () => _open(Paths.shopCounter),
                  ),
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
                  PanelRow(
                    icon: Icons.category_outlined,
                    title: 'Categories',
                    subtitle: count(shelves, 'shelf', 'shelves'),
                    onTap: () => _open(Paths.shopCategories),
                  ),
                  const RegisterRow(),
                ],
              ),
            ],
          ),
        ),
        PanelGroup(
          children: [
            PanelRow(
              leading: rowFace(context, name: me.name, tint: me.tint, size: 42),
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
            if (RingRow.isUseful(ref)) const RingRow(),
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

/// What the riders have to hand in, and what the shop owes to them and to its customers.
class _Money extends ConsumerWidget {
  const _Money();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(riderBooksProvider), onDuty = books.where((b) => b.onDuty).length;
    final cash = [...books.map((b) => b.cash).where((c) => c.isPositive)];
    final pay = Money.sum(books.map((b) => b.owed).where((o) => o.isPositive));
    final today = ref.watch(clockProvider)();
    final wallets = ref.watch(walletBookProvider(DateTime(today.year, today.month)));
    final style = StatTile.figureStyle.copyWith(color: context.pal.ink);
    void open(String path) => context.push<void>(path).ignore();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        // Nobody can owe anything before there are riders and customers.
        if (books.isNotEmpty || wallets.wallets.isNotEmpty)
          TileRow(
            tiles: [
              StatTile(
                label: 'Owed to you',
                figure: RollingMoney(value: Money.sum(cash), style: style),
                note: cash.isEmpty
                    ? 'No rider has cash of yours'
                    : 'Cash with ${count(cash.length, 'rider')}',
              ),
              StatTile(
                label: 'You owe',
                figure: RollingMoney(value: pay + wallets.total, style: style),
                note: pay.isPositive
                    ? 'To riders $pay, in wallets ${wallets.total}'
                    : 'In the wallets of customers',
              ),
            ],
          ),
        PanelGroup(
          children: [
            PanelRow(
              icon: Icons.insights_rounded,
              title: 'Reports',
              subtitle: 'Sales, best sellers and GST',
              onTap: () => open(Paths.shopReports),
            ),
            PanelRow(
              icon: Icons.two_wheeler_rounded,
              title: 'Riders and cash',
              subtitle: books.isEmpty
                  ? 'No riders yet'
                  : onDuty == 0
                  ? 'Nobody is on duty'
                  : '${count(onDuty, 'rider')} on duty',
              onTap: () => open(Paths.shopRiders),
            ),
            PanelRow(
              icon: Icons.account_balance_wallet_rounded,
              title: 'Customer wallets',
              subtitle: wallets.filled.isEmpty
                  ? 'Nothing in them'
                  : '${wallets.total} in ${count(wallets.filled.length, 'wallet')}',
              onTap: () => open(AdminPaths.wallets),
            ),
          ],
        ),
      ],
    );
  }
}
