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
    final moves = ref.watch(_movesProvider(_kind));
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
              moneyNote: money.isPositive ? 'Pay with it at checkout' : 'Refunds are added here',
              pointsNote: 'Worth ${shop.pointValue * points} at checkout',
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
                  : _MoreMoney(shop, key: const ValueKey('money')),
            ),
          ),
        ),
        const PageSliver(
          top: Gap.xl,
          child: SliverToBoxAdapter(child: SectionTitle('Transactions')),
        ),
        if (moves.isEmpty)
          PageSliver(
            top: Gap.m,
            child: SliverToBoxAdapter(
              child: Panel(
                child: Text(
                  'No transactions yet',
                  textAlign: TextAlign.center,
                  style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                ),
              ),
            ),
          )
        else
          PageSliver(
            top: Gap.m,
            child: DecoratedSliver(
              key: ValueKey(_kind),
              decoration: BoxDecoration(color: context.pal.surface, borderRadius: Corner.large),
              sliver: SliverPadding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                // Years of them are only drawn as far as somebody scrolls.
                sliver: SliverList.separated(
                  itemCount: moves.length,
                  separatorBuilder: (context, _) => const Divider(indent: 18, endIndent: 18),
                  itemBuilder: (context, i) =>
                      LedgerRow(moves[i], now: now, orderPath: Paths.customerOrder),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Everything that came in and went out, newest first.
final _movesProvider = Provider.autoDispose.family<List<LedgerEntry>, LedgerKind>((ref, kind) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  return [
    for (final e in ref.rows(Col.ledger)..sort((a, b) => b.at.compareTo(a.at)))
      if (e.userId == me && e.kind == kind) e,
  ];
});

/// Pretend money for trying out the wallet. A real shop never shows this.
class _DemoMoney extends ConsumerWidget {
  const _DemoMoney({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.m,
      children: [
        Text('Add demo money', style: context.text.titleMedium),
        ButtonRow(
          least: 200,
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
        small: true,
        celebrate: false,
        onPressed: () => ref.read(apiProvider).addTestMoney(amount),
      ),
    ),
  );
}

/// How to get more of it. Nobody can pay money into a wallet: it comes from refunds, from the
/// pharmacy and from friends who join.
class _MoreMoney extends StatelessWidget {
  const _MoreMoney(this.shop, {super.key});

  final ShopSettings shop;

  @override
  Widget build(BuildContext context) => !shop.referralReward.isPositive
      ? const SizedBox(width: double.infinity)
      : PanelGroup(
          children: [
            PanelRow(
              icon: Icons.group_add_rounded,
              title: 'Invite friends',
              value: '${shop.referralReward}',
              onTap: () => context.push<void>(Paths.invite).ignore(),
            ),
          ],
        );
}

/// What points are good for.
class _AboutPoints extends StatelessWidget {
  const _AboutPoints(this.shop, {super.key});

  final ShopSettings shop;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      PanelRow(
        icon: Icons.shopping_bag_rounded,
        title: '${count(shop.pointsPer100, 'point')} per ${Money.of(100)}',
        subtitle: 'Added after delivery',
      ),
      PanelRow(
        icon: Icons.sell_rounded,
        title: '1 point = ${shop.pointValue} off',
        subtitle: 'Up to $maxPointsPercent% of a basket',
      ),
    ],
  );
}
