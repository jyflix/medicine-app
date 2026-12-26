import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/button_row.dart';
import '../common/ledger.dart';
import 'widgets/purse.dart';

/// Money and points: how much there is, where it comes from and where it went.
class WalletScreen extends ConsumerStatefulWidget {
  const WalletScreen({super.key});

  /// Opens the page on the points instead of the money.
  static final String pointsPath = Uri(
    path: Paths.customerWallet,
    queryParameters: const {'show': 'points'},
  ).toString();

  @override
  ConsumerState<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends ConsumerState<WalletScreen> {
  late LedgerKind _kind =
      GoRouterState.of(context).uri.queryParameters['show'] == LedgerKind.points.name
      ? LedgerKind.points
      : LedgerKind.wallet;

  @override
  Widget build(BuildContext context) {
    final shop = ref.row(Col.settings, 'shop');
    if (shop == null) return const AppPage(title: 'Wallet');
    final money = Money(ref.watch(balanceProvider(LedgerKind.wallet)));
    final points = ref.watch(balanceProvider(LedgerKind.points));
    final showPoints = _kind == LedgerKind.points;
    final days = ref.watch(_daysProvider(_kind));
    final now = ref.watch(clockProvider)();
    return AppPage(
      title: 'Wallet',
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: CapsuleTabs(
              value: _kind,
              onChanged: (kind) => setState(() => _kind = kind),
              options: const [
                Choice(LedgerKind.wallet, 'Money', icon: Icons.account_balance_wallet_rounded),
                Choice(LedgerKind.points, 'Points', icon: Icons.stars_rounded),
              ],
            ),
          ),
        ),
        PageSliver(
          top: Gap.xl,
          child: SliverToBoxAdapter(
            child: Purse(
              money: money,
              points: points,
              showPoints: showPoints,
              moneyNote: money.isPositive
                  ? 'Ready to pay for your next order'
                  : 'Refunds and rewards land here',
              pointsNote: 'Worth ${shop.pointValue * points} when you pay',
            ),
          ),
        ),
        PageSliver(
          top: Gap.xl,
          child: SliverToBoxAdapter(
            child: Swap(
              child: showPoints
                  ? _AboutPoints(shop, key: const ValueKey('points'))
                  : ref.watch(backendProvider).isDemo
                  ? const _DemoMoney(key: ValueKey('demo'))
                  : _AboutMoney(shop, key: const ValueKey('money')),
            ),
          ),
        ),
        if (days.isEmpty)
          PageSliver(
            top: Gap.xl,
            child: SliverToBoxAdapter(
              child: showPoints
                  ? const _NothingYet(
                      title: 'No points yet',
                      body: 'They arrive with your first delivered order.',
                    )
                  : const _NothingYet(
                      title: 'Nothing has moved yet',
                      body: 'Refunds and rewards will be listed here, and what you paid with them.',
                    ),
            ),
          )
        else ...[
          const PageSliver(
            top: Gap.xl,
            child: SliverToBoxAdapter(child: SectionTitle('In and out')),
          ),
          PageSliver(
            top: 0,
            child: SliverList.builder(
              key: ValueKey(_kind),
              itemCount: days.length,
              itemBuilder: (context, i) =>
                  LedgerPanel(entries: days[i], now: now, orderPath: Paths.customerOrder),
            ),
          ),
        ],
      ],
    );
  }
}

/// Stands where the history will be. The empty purse above it is picture enough.
class _NothingYet extends StatelessWidget {
  const _NothingYet({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
    child: Column(
      children: [
        Text(title, textAlign: TextAlign.center, style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        Text(
          body,
          textAlign: TextAlign.center,
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
      ],
    ),
  );
}

/// Everything that moved, newest first, one list for each day.
final _daysProvider = Provider.autoDispose.family<List<List<LedgerEntry>>, LedgerKind>((ref, kind) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  final days = <DateTime, List<LedgerEntry>>{};
  for (final e in ref.rows(Col.ledger)..sort((a, b) => b.at.compareTo(a.at))) {
    if (e.userId == me && e.kind == kind) (days[dayOf(e.at)] ??= []).add(e);
  }
  return [...days.values];
});

/// Pretend money for trying out the wallet. A real shop never shows this.
class _DemoMoney extends ConsumerWidget {
  const _DemoMoney({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Add demo money', style: context.text.titleLarge),
        const SizedBox(height: 2),
        Text(
          'It is not real. Use it to try paying from the wallet.',
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.l),
        ButtonRow(
          buttons: [
            for (final (rupees, share) in const [(100, 3), (500, 3), (1000, 4)])
              (share, _button(ref, Money.of(rupees))),
          ],
        ),
      ],
    ),
  );

  Widget _button(WidgetRef ref, Money amount) => MergeSemantics(
    child: Semantics(
      hint: 'Add demo money',
      child: CapsuleButton(
        label: '$amount',
        tone: ButtonTone.soft,
        celebrate: false,
        onPressed: () => ref.read(apiProvider).addTestMoney(amount),
      ),
    ),
  );
}

class _AboutMoney extends StatelessWidget {
  const _AboutMoney(this.shop, {super.key});

  final ShopSettings shop;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      const PanelRow(
        icon: Icons.undo_rounded,
        title: 'Refunds',
        subtitle: 'A cancelled order or a missing item is paid back here at once.',
      ),
      if (shop.referralReward.isPositive)
        PanelRow(
          icon: Icons.group_add_rounded,
          title: 'Friends you invite',
          subtitle: '${shop.referralReward} for each one, with their first order.',
          onTap: () => context.push<void>(Paths.invite).ignore(),
        ),
      const PanelRow(
        icon: Icons.volunteer_activism_rounded,
        title: 'Thank-yous from the pharmacy',
        subtitle: 'When something went wrong, or just because.',
      ),
    ],
  );
}

class _AboutPoints extends StatelessWidget {
  const _AboutPoints(this.shop, {super.key});

  final ShopSettings shop;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      PanelRow(
        icon: Icons.add_rounded,
        title: '${count(shop.pointsPer100, 'point')} for every ${Money.of(100)}',
        subtitle: 'They arrive when your order is delivered.',
      ),
      PanelRow(
        icon: Icons.sell_rounded,
        title: '1 point takes ${shop.pointValue} off',
        subtitle: 'Points can pay up to $maxPointsPercent% of a basket.',
      ),
    ],
  );
}
