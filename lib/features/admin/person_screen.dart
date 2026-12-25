import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/button_row.dart';
import '../common/ledger.dart';
import '../common/order_parts.dart';
import '../staff/credit_sheet.dart';
import '../staff/people_facts.dart';
import '../staff/pulse.dart';
import '../staff/section.dart';
import '../staff/settle_up.dart';
import '../staff/tiles.dart';
import '../staff/words.dart';
import 'widgets/activity.dart';
import 'widgets/approval.dart';
import 'widgets/new_password.dart';
import 'widgets/open_money.dart';
import 'widgets/role_words.dart';

/// One person: who they are, what they do here, and what an admin can do for or about them.
class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> with EveryMinute {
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
            action: 'See all people',
            onAction: () => context.go(Paths.adminPeople),
          ),
        ],
      );
    }
    final isMe = person.id == ref.watch(sessionProvider)?.userId;
    final facts = ref.watch(personFactsProvider((person.id, now)))!;
    return AppPage(
      title: person.name,
      actions: [
        // Below, calling makes way for what has to be decided first.
        if (!isMe && person.status != UserStatus.active)
          RoundButton(
            icon: Icons.call_outlined,
            label: 'Call ${person.firstName}',
            onTap: () => Launch.call(context, person.phone),
          ),
      ],
      bottom: isMe ? null : _next(person),
      children: [
        _Header(person, isMe: isMe),
        if (person.status != UserStatus.pending) ...[
          if (person.role == Role.customer) _Customer(person, facts: facts, now: now),
          if (person.role == Role.rider) _Rider(person, facts: facts, now: now),
        ],
        if (person.status == UserStatus.pending)
          Panel(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.m,
              children: [
                Icon(Icons.shield_outlined, color: context.pal.primaryText),
                Expanded(child: Text('${accessOf(person.role)} Approve only people you know.')),
              ],
            ),
          ),
        if (!isMe) _Access(person),
        if (ActivityPanel.isUseful(ref, person.id))
          Section('Recent activity', child: ActivityPanel(person.id, now: now)),
      ],
    );
  }

  /// What to do next, always in the same place.
  Widget _next(AppUser person) => switch (person.status) {
    // Somebody who was turned down has never been let in, so this is not "unblock".
    UserStatus.blocked when person.needsApproval => _approval(person),
    UserStatus.pending => ButtonRow(
      least: 236,
      buttons: [
        (
          1,
          CapsuleButton(
            label: 'Turn down',
            tone: ButtonTone.soft,
            // The answer to the question may be no.
            celebrate: false,
            onPressed: () => _turnDown(person),
          ),
        ),
        (1, _approval(person)),
      ],
    ),
    // The money first. Unblocking is a row further down then.
    UserStatus.blocked when !ref.watch(openMoneyProvider(person.id)).isEven => CapsuleButton(
      label: 'Settle up with ${person.firstName}',
      celebrate: false,
      onPressed: () => settleUp(context, person),
    ),
    UserStatus.blocked => CapsuleButton(
      label: 'Unblock ${person.firstName}',
      icon: Icons.lock_open_rounded,
      onPressed: () async {
        await ref.read(apiProvider).setUserStatus(person.id, UserStatus.active);
        if (!mounted) return;
        Toast.show(context, _backWords(person), tone: Tone.good);
      },
    ),
    UserStatus.active => CapsuleButton(
      label: 'Call ${person.firstName}',
      icon: Icons.call_rounded,
      onPressed: () => Launch.call(context, person.phone).ignore(),
    ),
  };

  Widget _approval(AppUser person) => CapsuleButton(
    label: 'Approve',
    onPressed: () async {
      await approve(ref, person);
      if (!mounted) return;
      Toast.show(context, '${person.firstName} can start now', tone: Tone.good);
    },
  );

  /// There is no way to delete somebody's account, so a no means that it stays blocked.
  Future<void> _turnDown(AppUser person) async {
    final sure = await askFirst(
      context,
      title: 'Turn ${person.firstName} down?',
      body:
          '${person.name} is told that the account is blocked. You can change your mind on this '
          'page at any time.',
      confirm: 'Turn down',
      cancel: 'Keep waiting',
      danger: true,
    );
    if (!sure || !mounted) return;
    await attempt(
      context,
      () => ref.read(apiProvider).setUserStatus(person.id, UserStatus.blocked),
      done: '${person.firstName} was turned down',
    );
  }
}

String _backWords(AppUser person) => '${person.firstName} can use the app again';

/// Face, role and standing. The name is the title of the page.
class _Header extends StatelessWidget {
  const _Header(this.person, {required this.isMe});

  final AppUser person;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final rider = person.rider;
    final quiet = context.text.bodyMedium!.copyWith(color: context.pal.muted);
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
        const SizedBox(height: Gap.s),
        Wrap(
          spacing: Gap.s,
          runSpacing: Gap.xs,
          children: [
            switch (person.status) {
              UserStatus.active => const Tag('Active', tone: Tone.good, icon: Icons.check_rounded),
              UserStatus.pending => const Tag(
                'Waiting for approval',
                tone: Tone.warn,
                icon: Icons.hourglass_top_rounded,
              ),
              UserStatus.blocked => const Tag('Blocked', tone: Tone.bad, icon: Icons.block_rounded),
            },
            if (isMe) const Tag('You'),
            if (rider != null && person.isActive)
              Tag(rider.online ? 'On duty' : 'Off duty', tone: Tone.plain),
          ],
        ),
        const SizedBox(height: Gap.s),
        Text(phoneLabel(person.phone), style: quiet),
        if (person.email case final email? when email.isNotEmpty)
          // Broken over two lines it could not be read out.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(email, style: quiet),
          ),
        Text(
          [
            sinceOf(person),
            if (rider != null) vehicleOf(rider),
            if (rider != null && rider.licenceNo.isNotEmpty) 'Licence ${rider.licenceNo}',
          ].join('\n'),
          style: quiet,
        ),
      ],
    );
    if (!context.roomy) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.m,
        children: [face, facts],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.l,
      children: [
        face,
        Expanded(child: facts),
      ],
    );
  }
}

/// Counts reach back as far as the phone does.
String? _reach(AppUser person, DateTime now) =>
    person.createdAt.isBefore(DateTime(now.year, now.month, now.day - Engine.daysOnPhones))
    ? 'Last ${Engine.daysOnPhones} days'
    : null;

/// What a customer buys and what is in their wallet.
class _Customer extends ConsumerStatefulWidget {
  const _Customer(this.person, {required this.facts, required this.now});

  final AppUser person;
  final PersonFacts facts;
  final DateTime now;

  @override
  ConsumerState<_Customer> createState() => _CustomerState();
}

class _CustomerState extends ConsumerState<_Customer> {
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
class _Rider extends ConsumerWidget {
  const _Rider(this.person, {required this.facts, required this.now});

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

/// Password and access.
class _Access extends ConsumerWidget {
  const _Access(this.person);

  final AppUser person;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelGroup(
    children: [
      PanelRow(
        icon: Icons.key_rounded,
        title: 'Reset password',
        subtitle: 'For when ${person.firstName} cannot sign in',
        onTap: () => showPasswordReset(context, person),
      ),
      if (person.isActive)
        PanelRow(
          icon: Icons.block_rounded,
          tone: Tone.bad,
          title: 'Block ${person.firstName}',
          onTap: () => _block(context, ref).ignore(),
        )
      else if (!person.needsApproval &&
          person.status == UserStatus.blocked &&
          !ref.watch(openMoneyProvider(person.id)).isEven)
        PanelRow(
          icon: Icons.lock_open_rounded,
          title: 'Unblock ${person.firstName}',
          onTap: () => attempt(
            context,
            () => ref.read(apiProvider).setUserStatus(person.id, UserStatus.active),
            done: _backWords(person),
          ),
        ),
    ],
  );

  Future<void> _block(BuildContext context, WidgetRef ref) async {
    final orders = ref
        .read(openOrdersProvider)
        .where((o) => o.rider?.id == person.id || o.customer.id == person.id);
    final money = ref.read(openMoneyProvider(person.id));
    if (!money.isEven) {
      final first = await askAboutMoney(
        context,
        person,
        money: money,
        consequences: consequencesOfBlocking(person, orders),
      );
      if (first == null || !context.mounted) return;
      if (first == BeforeBlocking.settle) {
        await settleUp(context, person);
        // Once they are even, it goes on with what somebody came for.
        if (!context.mounted || !ref.read(openMoneyProvider(person.id)).isEven) return;
        return _block(context, ref);
      }
    } else {
      final sure = await askFirst(
        context,
        title: 'Block ${person.name}?',
        body: consequencesOfBlocking(person, orders),
        confirm: 'Block ${person.firstName}',
        cancel: 'Keep access',
        danger: true,
      );
      if (!sure || !context.mounted) return;
    }
    await attempt(
      context,
      () => ref.read(apiProvider).setUserStatus(person.id, UserStatus.blocked),
      done: '${person.firstName} is blocked',
    );
  }
}

/// What happens when [person] is blocked right now. [orders] are the open ones of a customer, or
/// the jobs a rider has.
String consequencesOfBlocking(AppUser person, Iterable<Order> orders) {
  final who = person.firstName;
  final onTheWay = [...orders.where((o) => o.status.index >= OrderStatus.pickedUp.index)];
  final waiting = orders.length - onTheWay.length, riding = onTheWay.length;
  bool hasPaid(Order o) => o.payStatus == PayStatus.paid || o.bill.walletUsed.isPositive;
  String are(int n) => n == 1 ? 'is' : 'are';
  final closed = '${count(riding, 'delivery', 'deliveries')} on the way ${are(riding)} closed.';
  if (person.role == Role.customer) {
    return [
      '$who can no longer use the app until you unblock them.',
      if (waiting > 0) '${count(waiting, 'order')} in the shop ${are(waiting)} cancelled.',
      if (riding > 0) '$closed The rider brings the bag back and is still paid for the trip.',
      if (orders.any(hasPaid))
        'What was paid goes back into the wallet, which keeps its money.'
      else
        '${orders.isEmpty ? '' : 'Nothing was paid yet. '}The wallet keeps its money.',
    ].join('\n\n');
  }
  final paid = onTheWay.where(hasPaid).length;
  final money = paid == 0
      ? 'Nothing was paid yet'
      : paid < riding
      ? 'Whoever has paid gets the money back'
      : riding == 1
      ? 'The customer gets the money back'
      : 'The customers get the money back';
  final (bags, trips) = riding == 1 ? ('bag', 'trip') : ('bags', 'trips');
  return [
    '$who can no longer use the app until you unblock them.',
    if (waiting > 0)
      '${count(waiting, 'order')} not collected yet ${are(waiting)} offered to the other riders.',
    if (riding > 0)
      '$closed $money, and $who brings the $bags to the shop and is still paid for the $trips.',
  ].join('\n\n');
}
