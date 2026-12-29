import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/month_bar.dart';
import '../staff/row_face.dart';
import '../staff/staircase.dart';
import 'manage/tool_art.dart';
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
      title: 'Wallets',
      actions: [
        if (first != null)
          RoundButton(
            icon: Icons.ios_share_rounded,
            label: 'Share',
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
                art: ToolPicture(ToolArt.wallets, size: 168),
                title: 'Wallets are empty',
                body: 'Refunds and rewards appear here',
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
                      note: runs ? 'Today' : 'On ${dateLabel(last, now)}',
                      onChanged: (to) => setState(() => _month = to),
                    ),
                  Arrive(child: _Total(book)),
                  Arrive(
                    index: 1,
                    child: _Changes(book, month: month, last: last, now: now),
                  ),
                ],
              ),
            ),
          ),
          if (book.filled.isNotEmpty) ...[
            const PageSliver(
              top: Gap.xl,
              bottom: Gap.s,
              child: SliverToBoxAdapter(child: SectionTitle('Customers')),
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

/// All the money that customers have, and their points, beside a wallet that fills when the page
/// opens.
class _Total extends StatelessWidget {
  const _Total(this.book);

  final WalletBook book;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total balance', style: context.text.bodySmall),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: RollingMoney(
                      value: book.total,
                      style: numberStyle(40, color: pal.ink),
                    ),
                  ),
                  const SizedBox(height: Gap.s),
                  Tag(count(book.points, 'point'), icon: Icons.stars_rounded),
                ],
              ),
            ),
          ),
          if (context.roomy) ...[
            const SizedBox(width: Gap.m),
            const ToolPicture(ToolArt.wallets, size: 104),
          ],
        ],
      ),
    );
  }
}

/// How the wallets came from the first day of the month to the last, or to today.
class _Changes extends StatelessWidget {
  const _Changes(this.book, {required this.month, required this.last, required this.now});

  final WalletBook book;
  final DateTime month, last, now;

  @override
  Widget build(BuildContext context) {
    final WalletBook(:before, :back, :credits, :spent, :closed) = book;
    final steps = <Stair>[
      (label: dateLabel(month, now), amount: before, sum: true),
      if (!back.isZero) (label: 'Refunds', amount: back, sum: false),
      if (!credits.isZero) (label: 'Credits', amount: credits, sum: false),
      if (!spent.isZero) (label: 'Spent', amount: -spent, sum: false),
      if (!closed.isZero) (label: 'Closed accounts', amount: -closed, sum: false),
      (label: last == dayOf(now) ? 'Today' : dateLabel(last, now), amount: book.total, sum: true),
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text('Changes', style: context.text.titleMedium)),
          const SizedBox(height: Gap.s),
          Unfold(
            child: KeyedSubtree(
              key: ValueKey((month, steps.length)),
              child: steps.length == 2 ? const Text('No changes') : Staircase(steps),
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
          final (:userId, :money, points: _) = wallets[i];
          final who = ref.row(Col.users, userId), name = who?.name ?? formerCustomer;
          return PanelRow(
            key: ValueKey(userId),
            leading: rowFace(context, name: name, tint: who?.tint ?? tintOf(userId)),
            title: name,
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
