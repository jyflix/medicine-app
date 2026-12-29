import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/ledger.dart';
import '../../common/order_parts.dart';
import '../../staff/credit_sheet.dart';
import '../../staff/people_facts.dart';
import '../../staff/section.dart';
import '../../staff/settle_up.dart';
import '../../staff/tiles.dart';
import '../../staff/words.dart';
import 'open_money.dart';

// What a person does here, in figures and lists: the orders and the wallet of a customer, the
// trips and the money of a rider.

/// Counts reach back as far as the phone does.
String? _reach(AppUser person, DateTime now) =>
    person.createdAt.isBefore(DateTime(now.year, now.month, now.day - Engine.daysOnPhones))
    ? 'Last ${Engine.daysOnPhones} days'
    : null;

/// What a customer buys and what is in their wallet.
class CustomerPart extends ConsumerStatefulWidget {
  const CustomerPart(this.person, {super.key, required this.facts, required this.now});

  final AppUser person;
  final PersonFacts facts;
  final DateTime now;

  @override
  ConsumerState<CustomerPart> createState() => _CustomerPartState();
}

class _CustomerPartState extends ConsumerState<CustomerPart> {
  static const _fewOrders = 3, _fewEntries = 5, _step = 10;
  int _orders = _fewOrders, _entries = _fewEntries;
  LedgerKind _kind = LedgerKind.wallet;

  @override
  Widget build(BuildContext context) {
    final person = widget.person, facts = widget.facts, now = widget.now;
    final wallet = ref.watch(balanceOfProvider((person.id, LedgerKind.wallet)));
    final points = ref.watch(balanceOfProvider((person.id, LedgerKind.points)));
    final entries =
        ref.rows(Col.ledger).where((e) => e.userId == person.id && e.kind == _kind).toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    final reach = _reach(person, now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.l,
      children: [
        TileGrid(
          tiles: [
            StatTile(
              label: 'Orders',
              icon: Icons.receipt_long_rounded,
              figure: RollingNumber(value: facts.done, style: StatTile.figureStyle),
              note: reach,
            ),
            StatTile(
              label: 'Spent',
              icon: Icons.payments_rounded,
              figure: RollingMoney(value: whole(facts.spent), style: StatTile.figureStyle),
              note: reach,
            ),
            StatTile(
              label: 'Wallet',
              icon: Icons.account_balance_wallet_rounded,
              figure: RollingMoney(value: Money(wallet), style: StatTile.figureStyle),
            ),
            StatTile(
              label: 'Points',
              icon: Icons.stars_rounded,
              figure: RollingNumber(value: points, style: StatTile.figureStyle),
            ),
          ],
        ),
        CapsuleButton(
          label: 'Add credit',
          icon: Icons.add_rounded,
          tone: ButtonTone.soft,
          onPressed: () => showCredit(context, person).ignore(),
        ),
        Section(
          'Orders',
          child: facts.orders.isEmpty
              ? _Quiet(reach == null ? 'No orders yet' : 'No recent orders')
              : Column(
                  children: [
                    for (final o in facts.orders.take(_orders))
                      Padding(
                        key: ValueKey(o.id),
                        padding: const EdgeInsets.only(bottom: Gap.m),
                        child: OrderTile(
                          order: o,
                          now: now,
                          onTap: () => context.push<void>(Paths.adminOrder(o.id)).ignore(),
                        ),
                      ),
                    if (facts.orders.length > _orders)
                      CapsuleButton(
                        label: 'Show more',
                        tone: ButtonTone.soft,
                        onPressed: () => setState(() => _orders += _step),
                      ),
                  ],
                ),
        ),
        Section(
          'Transactions',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CapsuleTabs<LedgerKind>(
                options: const [
                  Choice(LedgerKind.wallet, 'Wallet'),
                  Choice(LedgerKind.points, 'Points'),
                ],
                value: _kind,
                onChanged: (kind) => setState(() {
                  _kind = kind;
                  _entries = _fewEntries;
                }),
              ),
              const SizedBox(height: Gap.xs),
              if (entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: Gap.m),
                  child: _Quiet('No transactions yet'),
                )
              else
                LedgerPanel(
                  entries: entries.take(_entries).toList(),
                  now: now,
                  orderPath: Paths.adminOrder,
                ),
              if (entries.length > _entries) ...[
                const SizedBox(height: Gap.m),
                CapsuleButton(
                  label: 'Show more',
                  tone: ButtonTone.soft,
                  onPressed: () => setState(() => _entries += _step),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One calm line where a list would be.
class _Quiet extends StatelessWidget {
  const _Quiet(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Panel(
    child: Text(words, style: context.text.bodyMedium!.copyWith(color: context.pal.muted)),
  );
}

/// How a rider does, what they hold for the pharmacy and what they carry now.
class RiderPart extends ConsumerWidget {
  const RiderPart(this.person, {super.key, required this.facts, required this.now});

  final AppUser person;
  final PersonFacts facts;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(openMoneyProvider(person.id));
    final reach = _reach(person, now), onTime = facts.onTime, info = person.rider;
    final jobs = [...facts.orders.where((o) => o.status.isOpen)];
    LedgerEntry? paid;
    for (final e in ref.rows(Col.ledger)) {
      if (e.userId != person.id || e.kind != LedgerKind.earning || e.amount >= 0) continue;
      if (paid == null || e.at.isAfter(paid.at)) paid = e;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.l,
      children: [
        if (jobs.isNotEmpty)
          Section(
            'Current orders',
            child: Column(
              spacing: Gap.m,
              children: [
                for (final o in jobs)
                  OrderTile(
                    key: ValueKey(o.id),
                    order: o,
                    now: now,
                    showCustomer: true,
                    onTap: () => context.push<void>(Paths.adminOrder(o.id)).ignore(),
                  ),
              ],
            ),
          ),
        TileGrid(
          least: 94,
          tiles: [
            StatTile(
              label: 'Trips',
              icon: Icons.two_wheeler_rounded,
              figure: RollingNumber(value: facts.done, style: StatTile.figureStyle),
            ),
            StatTile(
              label: 'On time',
              icon: Icons.timer_rounded,
              value: onTime == null ? '-' : null,
              figure: onTime == null
                  ? null
                  : RollingNumber(
                      value: (onTime * 100).round(),
                      suffix: '%',
                      style: StatTile.figureStyle,
                    ),
            ),
            StatTile(
              label: 'Rating',
              icon: Icons.star_rounded,
              value: (info?.ratingCount ?? 0) == 0 ? '-' : info!.rating.toStringAsFixed(1),
            ),
          ],
        ),
        if (reach != null) Text('Trips: ${midSentence(reach)}', style: context.text.bodySmall),
        TileGrid(
          tiles: [
            StatTile(
              label: 'To collect',
              icon: Icons.payments_rounded,
              figure: RollingMoney(value: money.cash, style: StatTile.figureStyle),
              note: 'Cash',
            ),
            StatTile(
              label: 'To pay',
              icon: Icons.savings_rounded,
              figure: RollingMoney(value: money.pay, style: StatTile.figureStyle),
              note: paid == null ? 'Earnings' : 'Paid ${midSentence(dayLabel(paid.at, now))}',
            ),
          ],
        ),
        Unfold(
          child: money.isEven
              ? null
              : CapsuleButton(
                  key: const ValueKey('settle'),
                  label: 'Settle up',
                  icon: Icons.swap_horiz_rounded,
                  tone: ButtonTone.soft,
                  celebrate: false,
                  onPressed: () => settleUp(context, person).ignore(),
                ),
        ),
      ],
    );
  }
}
