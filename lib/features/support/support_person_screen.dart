import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/ledger.dart';
import '../staff/credit_sheet.dart';
import '../staff/people_facts.dart';
import '../staff/pulse.dart';
import '../staff/section.dart';
import '../staff/tiles.dart';
import '../staff/words.dart';
import 'orders.dart';
import 'tickets.dart';
import 'widgets/order_card.dart';
import 'widgets/ticket_row.dart';

/// One person who may need help: what they asked, what they ordered, and their money.
class SupportPersonScreen extends ConsumerStatefulWidget {
  const SupportPersonScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<SupportPersonScreen> createState() => _SupportPersonScreenState();
}

class _SupportPersonScreenState extends ConsumerState<SupportPersonScreen> with MinutePage {
  static const _few = 3, _step = 10;
  int _orders = _few;

  @override
  Widget build(BuildContext context) {
    final now = this.now, person = ref.row(Col.users, widget.id);
    if (person == null) {
      return AppPage(
        children: [
          EmptyState(
            art: const Spot(SpotKind.team),
            title: 'Account not found',
            body: 'It may have been deleted',
            action: 'All customers',
            onAction: () => context.go(Paths.supportPeople),
          ),
        ],
      );
    }
    final facts = ref.watch(personFactsProvider((person.id, now)))!;
    final tickets = [...ref.watch(deskProvider).where((t) => t.customerId == person.id)];
    final delivers = person.role == Role.rider, buys = person.role == Role.customer;
    final open = [...facts.orders.where((o) => o.status.isOpen)];
    final past = [...facts.orders.where((o) => !o.status.isOpen)];
    return AppPage(
      title: person.name,
      actions: [
        if (person.email case final email? when email.isNotEmpty)
          RoundButton(
            icon: Icons.mail_outline_rounded,
            label: 'Email ${person.firstName}',
            onTap: () => Launch.email(context, email).ignore(),
          ),
      ],
      bottom: person.phone.isEmpty
          ? null
          : CapsuleButton(
              label: 'Call ${person.firstName}',
              icon: Icons.call_rounded,
              onPressed: () => Launch.call(context, person.phone).ignore(),
            ),
      children: [
        _Header(person),
        if (open.isNotEmpty)
          Section(
            'Open orders',
            child: Column(
              spacing: Gap.m,
              children: [
                for (final o in open)
                  SupportOrderCard(
                    o,
                    key: ValueKey(o.id),
                    now: now,
                    troubles: troubleWith(o, now: now),
                    named: delivers,
                  ),
              ],
            ),
          ),
        if (buys) _Money(person),
        if (delivers) _Work(person, facts: facts),
        if (tickets.isNotEmpty) Section('Tickets', child: _Tickets(tickets, now: now)),
        // Whoever has one on its way may have none before it.
        if ((buys || delivers) && (past.isNotEmpty || open.isEmpty))
          Section(
            delivers ? 'Past trips' : 'Past orders',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.m,
              children: [
                if (past.isEmpty) _Quiet(delivers ? 'No recent trips' : 'No recent orders'),
                if (buys && facts.done > 0)
                  Text(
                    '${count(facts.done, 'order')}, ${whole(facts.spent)} '
                    'in ${Engine.daysOnPhones} days',
                    style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                  ),
                for (final o in past.take(_orders))
                  SupportOrderCard(o, key: ValueKey(o.id), now: now, named: delivers, dated: true),
                if (past.length > _orders)
                  CapsuleButton(
                    label: 'Show more',
                    tone: ButtonTone.soft,
                    onPressed: () => setState(() => _orders += _step),
                  ),
              ],
            ),
          ),
        if (buys) _Ledger(person, now: now),
      ],
    );
  }
}

/// Face, role and phone number. The name is the title of the page.
class _Header extends StatelessWidget {
  const _Header(this.person);

  final AppUser person;

  @override
  Widget build(BuildContext context) {
    final rider = person.rider;
    final face = Springy(
      from: 0.7,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, t, child) => Transform.scale(scale: t, child: child),
      child: ExcludeSemantics(
        child: Avatar(
          name: person.name,
          tint: person.tint,
          size: 76,
          online: person.isActive ? rider?.online : null,
        ),
      ),
    );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(person.role.label, style: context.text.titleLarge),
        const SizedBox(height: 2),
        Text(
          phoneLabel(person.phone),
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.s),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (person.status == UserStatus.blocked)
              const Tag('Blocked', tone: Tone.bad, icon: Icons.block_rounded)
            else if (rider != null)
              Tag(
                rider.online ? 'On duty' : 'Off duty',
                tone: rider.online ? Tone.good : Tone.plain,
              ),
            // What the customer has to look out for.
            if (rider != null)
              Tag(
                [rider.vehicle.label, if (rider.plate.isNotEmpty) rider.plate].join(' '),
                tone: Tone.plain,
              )
            else
              Tag('Joined ${monthLabel(person.createdAt)}', tone: Tone.plain),
          ],
        ),
      ],
    );
    if (!context.roomy) return facts;
    return Row(
      spacing: Gap.l,
      children: [
        face,
        Expanded(child: facts),
      ],
    );
  }
}

/// Everything they have asked, what is not solved yet first.
class _Tickets extends StatefulWidget {
  const _Tickets(this.tickets, {required this.now});

  final List<ChatThread> tickets;
  final DateTime now;

  @override
  State<_Tickets> createState() => _TicketsState();
}

class _TicketsState extends State<_Tickets> {
  static const _few = 3;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final tickets = unsolvedFirst(widget.tickets);
    return PanelGroup(
      children: [
        for (final t in _all ? tickets : tickets.take(_few))
          TicketRow(t, key: ValueKey(t.id), now: widget.now),
        if (tickets.length > _few)
          PanelRow(
            title: _all ? 'Show less' : 'Show all ${tickets.length}',
            open: _all,
            onTap: () => setState(() => _all = !_all),
          ),
      ],
    );
  }
}

/// What is in the wallet and how many points there are, with the way to put something in.
class _Money extends ConsumerWidget {
  const _Money(this.person);

  final AppUser person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = Money(ref.watch(balanceOfProvider((person.id, LedgerKind.wallet))));
    final points = ref.watch(balanceOfProvider((person.id, LedgerKind.points)));
    final style = numberStyle(32, color: context.pal.ink);
    final sums = [
      _Sum(
        'Wallet',
        icon: Icons.account_balance_wallet_rounded,
        figure: RollingMoney(value: wallet, style: style),
      ),
      _Sum(
        'Points',
        icon: Icons.stars_rounded,
        figure: RollingNumber(value: points, style: style),
      ),
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 18,
        children: [
          if (context.roomy)
            Row(
              spacing: Gap.l,
              children: [for (final sum in sums) Expanded(child: sum)],
            )
          else
            ...sums,
          CapsuleButton(
            label: 'Add credit',
            icon: Icons.add_rounded,
            tone: ButtonTone.soft,
            onPressed: () => showCredit(context, person).ignore(),
          ),
        ],
      ),
    );
  }
}

/// A large figure below its name. A long one gets smaller and is never cut.
class _Sum extends StatelessWidget {
  const _Sum(this.label, {required this.icon, required this.figure});

  final String label;
  final IconData icon;
  final Widget figure;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.xs,
        children: [
          Row(
            spacing: 6,
            children: [
              Icon(icon, size: 18, color: pal.primaryText),
              Flexible(
                child: Text(label, style: context.text.bodyMedium!.copyWith(color: pal.muted)),
              ),
            ],
          ),
          FittedBox(fit: BoxFit.scaleDown, child: figure),
        ],
      ),
    );
  }
}

/// How a rider does, for whoever is asked about them.
class _Work extends StatelessWidget {
  const _Work(this.person, {required this.facts});

  final AppUser person;
  final PersonFacts facts;

  @override
  Widget build(BuildContext context) {
    final onTime = facts.onTime, info = person.rider;
    return TileGrid(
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
          value: onTime == null ? '-' : '${(onTime * 100).round()}%',
        ),
        StatTile(
          label: 'Rating',
          icon: Icons.star_rounded,
          value: (info?.ratingCount ?? 0) == 0 ? '-' : info!.rating.toStringAsFixed(1),
        ),
      ],
    );
  }
}

/// What went in and out of the wallet, and the points.
class _Ledger extends ConsumerStatefulWidget {
  const _Ledger(this.person, {required this.now});

  final AppUser person;
  final DateTime now;

  @override
  ConsumerState<_Ledger> createState() => _LedgerState();
}

class _LedgerState extends ConsumerState<_Ledger> {
  static const _step = 8;
  LedgerKind _kind = LedgerKind.wallet;
  int _shown = _step;

  @override
  Widget build(BuildContext context) {
    final entries = [
      for (final e in ref.rows(Col.ledger))
        if (e.userId == widget.person.id && e.kind == _kind) e,
    ]..sort((a, b) => b.at.compareTo(a.at));
    return Section(
      'Transactions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gap.m,
        children: [
          CapsuleTabs<LedgerKind>(
            options: const [
              Choice(LedgerKind.wallet, 'Wallet'),
              Choice(LedgerKind.points, 'Points'),
            ],
            value: _kind,
            onChanged: (kind) => setState(() {
              _kind = kind;
              _shown = _step;
            }),
          ),
          if (entries.isEmpty)
            const _Quiet('No transactions yet')
          else
            LedgerPanel(
              entries: entries.take(_shown).toList(),
              now: widget.now,
              orderPath: Paths.supportOrder,
            ),
          if (entries.length > _shown)
            CapsuleButton(
              label: 'Show more',
              tone: ButtonTone.soft,
              onPressed: () => setState(() => _shown += _step),
            ),
        ],
      ),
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
