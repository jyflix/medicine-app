import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/large_text.dart';
import '../staff/month_bar.dart';
import '../staff/row_face.dart';
import '../staff/staircase.dart';
import 'manage/wallet_book.dart';

/// What lies in the wallets of the customers. It is money that the shop owes them until they
/// spend it, so the books need the sum on the last day of every month.
class WalletsScreen extends ConsumerStatefulWidget {
  const WalletsScreen({super.key});

  @override
  ConsumerState<WalletsScreen> createState() => _WalletsScreenState();
}

class _WalletsScreenState extends ConsumerState<WalletsScreen> {
  /// Null is the one that runs.
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)(), latest = DateTime(now.year, now.month);
    final month = _month ?? latest, runs = month == latest;
    final book = ref.watch(walletBookProvider(month));
    final first = ref.watch(firstWalletMonthProvider);
    final last = runs ? dayOf(now) : DateTime(month.year, month.month + 1, 0);
    return AppPage(
      title: 'Customer wallets',
      actions: [
        if (first != null)
          RoundButton(
            icon: Icons.ios_share_rounded,
            label: 'Share as a table',
            onTap: () => Share.csv(
              context,
              name: 'Customer wallets ${last.toIso8601String().substring(0, 10)}',
              rows: _table(book),
            ).ignore(),
          ),
      ],
      slivers: [
        if (first == null)
          const PageSliver(
            child: SliverToBoxAdapter(
              child: EmptyState(
                art: Spot(SpotKind.wallet),
                title: 'Nothing in the wallets yet',
                body: 'Refunds, credits and rewards end up here until customers spend them.',
              ),
            ),
          )
        else ...[
          PageSliver(
            child: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gap.m,
                children: [
                  if (first.isBefore(latest))
                    MonthBar(
                      month: month,
                      latest: latest,
                      earliest: first,
                      note: runs ? 'As it is now' : 'As it was on ${dateLabel(last, now)}',
                      onChanged: (to) => setState(() => _month = to),
                    ),
                  Arrive(child: _Totals(book)),
                  Arrive(
                    index: 1,
                    child: _Moves(book, month: month, last: last, now: now),
                  ),
                ],
              ),
            ),
          ),
          if (book.filled.isNotEmpty) ...[
            const PageSliver(
              top: Gap.xl,
              bottom: Gap.s,
              child: SliverToBoxAdapter(child: SectionTitle('Whose it is')),
            ),
            PageSliver(child: _Owners(book.filled)),
          ],
        ],
      ],
    );
  }

  /// A row for everybody who has something, the most first.
  List<List<Object?>> _table(WalletBook book) => [
    const ['Name', 'Phone', 'Wallet', 'Points'],
    for (final (:userId, :money, :points) in book.wallets)
      if (ref.read(backendProvider).db.find(Col.users, userId) case final who)
        [who?.name ?? formerCustomer, who?.phone ?? '', money, points],
  ];
}

class _Totals extends ConsumerWidget {
  const _Totals(this.book);

  final WalletBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = StatTile.figureStyle.copyWith(color: context.pal.ink);
    final worth = ref.watch(shopProvider.select((s) => s.pointValue)) * book.points;
    final savers = book.wallets.where((w) => w.points > 0).length;
    return TileRow(
      tiles: [
        StatTile(
          label: 'You owe',
          figure: RollingMoney(value: book.total, style: style),
          note: book.filled.isEmpty
              ? 'Every wallet is empty'
              : 'In ${count(book.filled.length, 'wallet')}',
        ),
        StatTile(
          label: 'Points',
          figure: RollingNumber(value: book.points, style: style),
          note: savers == 0
              ? 'Nobody has any'
              : 'With ${count(savers, 'person', 'people')}, worth $worth',
        ),
      ],
    );
  }
}

/// From the first day of the month to the last, or to now.
class _Moves extends StatelessWidget {
  const _Moves(this.book, {required this.month, required this.last, required this.now});

  final WalletBook book;
  final DateTime month, last, now;

  @override
  Widget build(BuildContext context) {
    final WalletBook(:before, :back, :credits, :spent, :closed) = book;
    final steps = <Stair>[
      (label: 'On ${dateLabel(month, now)}', amount: before, sum: true),
      if (!back.isZero) (label: 'Back from orders', amount: back, sum: false),
      if (!credits.isZero) (label: 'Credits and rewards', amount: credits, sum: false),
      if (!spent.isZero) (label: 'Spent on orders', amount: -spent, sum: false),
      if (!closed.isZero) (label: 'Closed accounts', amount: -closed, sum: false),
      (
        label: last == dayOf(now) ? 'Now' : 'On ${dateLabel(last, now)}',
        amount: book.total,
        sum: true,
      ),
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('What happened in them', style: context.text.titleMedium),
          ),
          const SizedBox(height: Gap.s),
          Unfold(
            child: KeyedSubtree(
              key: ValueKey((month, steps.length)),
              child: steps.length == 2
                  ? Text('Nothing went in or out in ${monthLabel(month)}.')
                  : Staircase(steps),
            ),
          ),
        ],
      ),
    );
  }
}

/// The people whose money it is. There may be hundreds, so they are built as they scroll by.
class _Owners extends ConsumerWidget {
  const _Owners(this.wallets);

  final List<Wallet> wallets;

  @override
  Widget build(BuildContext context, WidgetRef ref) => DecoratedSliver(
    decoration: BoxDecoration(color: context.pal.surface, borderRadius: Corner.large),
    sliver: SliverPadding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      sliver: SliverList.separated(
        itemCount: wallets.length,
        separatorBuilder: (_, _) => const Divider(indent: 18, endIndent: 18),
        itemBuilder: (context, i) {
          final (:userId, :money, :points) = wallets[i];
          final who = ref.row(Col.users, userId), name = who?.name ?? formerCustomer;
          return PanelRow(
            key: ValueKey(userId),
            leading: rowFace(context, name: name, tint: who?.tint ?? tintOf(userId)),
            title: name,
            subtitle: points > 0 ? 'And ${count(points, 'point')}' : null,
            value: '$money',
            onTap: who == null
                ? null
                : () => context.push<void>(Paths.adminPerson(userId)).ignore(),
          );
        },
      ),
    ),
  );
}
