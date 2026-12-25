import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../admin/widgets/credit_sheet.dart';
import '../admin/widgets/people_facts.dart';
import '../admin/widgets/pulse.dart';
import '../admin/widgets/section.dart';
import '../admin/widgets/tiles.dart';
import '../admin/widgets/words.dart';
import '../common/ledger.dart';
import '../common/order_parts.dart';
import 'tickets.dart';

/// One person who may need help: what they asked, what they ordered, and their money.
class SupportPersonScreen extends ConsumerStatefulWidget {
  const SupportPersonScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<SupportPersonScreen> createState() => _SupportPersonScreenState();
}

class _SupportPersonScreenState extends ConsumerState<SupportPersonScreen> with EveryMinute {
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
            title: 'This account is gone',
            body: 'It was deleted, or it never existed.',
            action: 'See all customers',
            onAction: () => context.go(Paths.supportPeople),
          ),
        ],
      );
    }
    final facts = ref.watch(personFactsProvider((person.id, now)))!;
    final tickets = [...ref.watch(deskProvider).where((t) => t.customerId == person.id)];
    final delivers = person.role == Role.rider, buys = person.role == Role.customer;
    return AppPage(
      title: person.name,
      bottom: person.phone.isEmpty
          ? null
          : CapsuleButton(
              label: 'Call ${person.firstName}',
              icon: Icons.call_rounded,
              onPressed: () => Launch.call(context, person.phone).ignore(),
            ),
      children: [
        _Header(person),
        if (tickets.isNotEmpty) Section('Tickets', child: _Tickets(tickets, now: now)),
        if (buys) _Money(person, facts: facts, now: now),
        if (buys || delivers)
          Section(
            delivers ? 'Deliveries' : 'Orders',
            child: facts.orders.isEmpty
                ? _Quiet(
                    delivers
                        ? 'Nothing delivered in the last ${Engine.daysOnPhones} days.'
                        : '${person.firstName} has not ordered in the last '
                              '${Engine.daysOnPhones} days.',
                  )
                : Column(
                    spacing: Gap.m,
                    children: [
                      for (final o in facts.orders.take(_orders))
                        OrderTile(
                          key: ValueKey(o.id),
                          order: o,
                          now: now,
                          showCustomer: delivers,
                          onTap: () => context.push<void>(Paths.supportOrder(o.id)).ignore(),
                        ),
                      if (facts.orders.length > _orders)
                        CapsuleButton(
                          label: delivers ? 'Show more deliveries' : 'Show more orders',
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

/// Face, role and how to reach them. The name is the title of the page.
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
          size: 84,
          online: person.isActive ? rider?.online : null,
        ),
      ),
    );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(person.role.label, style: context.text.titleLarge),
        if (person.status == UserStatus.blocked) ...[
          const SizedBox(height: Gap.s),
          const Tag('Blocked', tone: Tone.bad, icon: Icons.block_rounded),
          const SizedBox(height: Gap.xs),
        ] else if (rider != null) ...[
          const SizedBox(height: Gap.s),
          Tag(rider.online ? 'On duty' : 'Off duty', tone: Tone.plain),
          const SizedBox(height: Gap.xs),
        ],
        const SizedBox(height: 2),
        Text(
          [
            phoneLabel(person.phone),
            if (person.email case final email? when email.isNotEmpty) email,
            sinceOf(person),
          ].join('\n'),
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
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
    bool solved(ChatThread t) => t.status == TicketStatus.resolved;
    final tickets = [...widget.tickets.where((t) => !solved(t)), ...widget.tickets.where(solved)];
    return PanelGroup(
      children: [
        for (final t in _all ? tickets : tickets.take(_few))
          PanelRow(
            key: ValueKey(t.id),
            title: t.subject,
            subtitle: [
              if (t.topic.isNotEmpty) t.topic,
              midSentence(dayLabel(t.createdAt, widget.now)),
              if (!context.roomy) _standing(t).label.toLowerCase(),
            ].join(', '),
            trailing: context.roomy ? _standing(t) : null,
            onTap: () => context.push<void>(Paths.supportTicket(t.id)).ignore(),
          ),
        if (tickets.length > _few)
          PanelRow(
            title: _all ? 'Show less' : 'Show all ${tickets.length}',
            trailing: AnimatedRotation(
              turns: _all ? 0.5 : 0,
              duration: Motion.reduced(context) ? Duration.zero : Motion.base,
              curve: Motion.out,
              child: const Icon(Icons.expand_more_rounded),
            ),
            onTap: () => setState(() => _all = !_all),
          ),
      ],
    );
  }

  Tag _standing(ChatThread t) => switch (t.status) {
    TicketStatus.open => const Tag('Open', tone: Tone.warn),
    TicketStatus.waiting => const Tag('Answered'),
    TicketStatus.resolved => const Tag('Solved', tone: Tone.good),
  };
}

/// What they buy, what is in the wallet, and the way to put something in.
class _Money extends ConsumerWidget {
  const _Money(this.person, {required this.facts, required this.now});

  final AppUser person;
  final PersonFacts facts;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = Money(ref.watch(balanceOfProvider((person.id, LedgerKind.wallet))));
    final points = ref.watch(balanceOfProvider((person.id, LedgerKind.points)));
    // Orders are only counted as far back as this phone has them.
    final reach =
        person.createdAt.isBefore(DateTime(now.year, now.month, now.day - Engine.daysOnPhones))
        ? 'Last ${Engine.daysOnPhones} days'
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        // In pairs, or one of the four would stand alone on a wide screen.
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
          ],
        ),
        TileGrid(
          tiles: [
            StatTile(
              label: 'Wallet',
              icon: Icons.account_balance_wallet_rounded,
              figure: RollingMoney(value: wallet, style: StatTile.figureStyle),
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
      'Wallet and points',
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
            _Quiet(
              _kind == LedgerKind.wallet
                  ? 'Nothing has gone in or out of the wallet.'
                  : 'No points earned or used.',
            )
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
