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
  static const _few = 3, _step = 10;
  int _orders = _few, _entries = _step;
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
          label: 'Credit the wallet',
          icon: Icons.add_rounded,
          tone: ButtonTone.soft,
          onPressed: () => showCredit(context, person).ignore(),
        ),
        Section(
          'Orders',
          child: facts.orders.isEmpty
              ? _Quiet(
                  reach == null
                      ? '${person.firstName} has not ordered yet.'
                      : 'No orders in the last ${Engine.daysOnPhones} days.',
                )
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
                        label: _orders == _few ? 'Show more orders' : 'Show even more',
                        tone: ButtonTone.soft,
                        onPressed: () => setState(() => _orders += _step),
                      ),
                  ],
                ),
        ),
        Section(
          'Wallet and points',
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
                  _entries = _step;
                }),
              ),
              const SizedBox(height: Gap.s),
              if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Gap.s),
                  child: _Quiet(
                    _kind == LedgerKind.wallet
                        ? 'Nothing has gone in or out of the wallet.'
                        : 'No points earned or used.',
                  ),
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
    final reach = _reach(person, now), onTime = facts.onTime;
    final info = person.rider, ratings = info?.ratingCount ?? 0;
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
            'With ${person.firstName} now',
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
          least: 100,
          tiles: [
            StatTile(
              label: 'Trips',
              icon: Icons.two_wheeler_rounded,
              figure: RollingNumber(value: facts.done, style: StatTile.figureStyle),
              note: reach,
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
              note: onTime == null ? 'No trips yet' : '${facts.kept} of ${facts.promises}',
            ),
            StatTile(
              label: 'Rating',
              icon: Icons.star_rounded,
              value: ratings == 0 ? '-' : info!.rating.toStringAsFixed(1),
              note: ratings == 0 ? 'None yet' : count(ratings, 'rating'),
            ),
          ],
        ),
        PanelGroup(
          children: [
            _sum(context, Icons.payments_outlined, 'Cash to hand in', money.cash),
            _sum(
              context,
              Icons.savings_outlined,
              'Earned, not paid out',
              money.pay,
              paid == null
                  ? null
                  : [
                      'Last paid ${midSentence(dayLabel(paid.at, now))}',
                      if (paid.paidBy case final by?) by == PayMethod.upi ? 'by UPI' : 'in cash',
                    ].join(', '),
            ),
            PanelRow(
              icon: money.isEven ? Icons.check_rounded : Icons.swap_horiz_rounded,
              title: money.isEven ? 'Nothing to settle' : 'Settle up with ${person.firstName}',
              subtitle: settleWords(person.firstName, cash: money.cash, pay: money.pay),
              onTap: money.isEven ? null : () => settleUp(context, person).ignore(),
            ),
          ],
        ),
      ],
    );
  }

  /// An amount that rolls when it changes, and gets smaller before it pushes the words beside
  /// it off the screen. With very large letters it stands below them.
  static Widget _sum(
    BuildContext context,
    IconData icon,
    String title,
    Money amount, [
    String? note,
  ]) => PanelRow(
    icon: icon,
    title: title,
    subtitle: note,
    value: context.roomy ? null : '$amount',
    trailing: !context.roomy
        ? null
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.36),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: RollingMoney(
                value: amount,
                style: numberStyle(18, weight: FontWeight.w700, color: context.pal.ink),
              ),
            ),
          ),
  );
}
