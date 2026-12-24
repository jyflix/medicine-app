import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import '../common/role_switch.dart';
import 'wallet_screen.dart';
import 'widgets/balance_capsule.dart';
import 'widgets/order_sheet.dart';
import 'widgets/tickets.dart';

/// Everything about the customer that is not an order or a medicine.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    if (me == null) return const AppPage(title: 'Account');
    return AppPage(
      title: 'Account',
      children: [
        Arrive(child: _Person(me)),
        Arrive(
          index: 1,
          child: BalanceCapsule(
            money: Money(ref.watch(balanceProvider(LedgerKind.wallet))),
            points: ref.watch(balanceProvider(LedgerKind.points)),
            onMoney: () => context.push<void>(Paths.customerWallet).ignore(),
            onPoints: () => context.push<void>(WalletScreen.pointsPath).ignore(),
          ),
        ),
        Arrive(index: 2, child: _Mine(me)),
        const Arrive(index: 3, child: _Extras()),
        const Arrive(index: 4, child: _App()),
        const RoleStrip(),
        const _SignOut(),
      ],
    );
  }
}

class _Person extends StatelessWidget {
  const _Person(this.me);

  final AppUser me;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => context.push<void>(Paths.profile).ignore(),
    label: '${me.name}, ${phoneLabel(me.phone)}, your details',
    depth: 0.98,
    child: Padding(
      padding: const EdgeInsets.only(bottom: Gap.s),
      child: Row(
        children: [
          Avatar(name: me.name, tint: me.tint, size: 68),
          const SizedBox(width: Gap.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(me.name, style: context.text.headlineSmall),
                const SizedBox(height: 1),
                Text(
                  phoneLabel(me.phone),
                  style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.pal.muted),
        ],
      ),
    ),
  );
}

/// The customer's own things.
class _Mine extends ConsumerWidget {
  const _Mine(this.me);

  final AppUser me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasOrders = ref.watch(ordersProvider.select((all) => all.isNotEmpty));
    final open = ref.watch(openOrdersProvider);
    final places = ref.watch(addressesProvider.select((all) => all.length));
    return PanelGroup(
      children: [
        if (hasOrders)
          PanelRow(
            icon: Icons.contact_support_rounded,
            title: open.length == 1 ? 'Help with ${open.single.number}' : 'Help with an order',
            onTap: () => _help(context, ref, open).ignore(),
          ),
        PanelRow(
          icon: Icons.place_rounded,
          title: 'Addresses',
          value: places == 0 ? null : '$places',
          onTap: () => context.push<void>(Paths.addresses).ignore(),
        ),
        PanelRow(
          icon: Icons.family_restroom_rounded,
          title: 'Family',
          trailing: me.patients.isEmpty
              ? null
              : AvatarStack(
                  people: [for (final p in me.patients) (name: p.name, tint: tintOf(p.id))],
                ),
          onTap: () => context.push<void>(Paths.family).ignore(),
        ),
        PanelRow(
          icon: Icons.favorite_rounded,
          title: 'Saved items',
          value: me.favourites.isEmpty ? null : '${me.favourites.length}',
          onTap: () => context.push<void>(Paths.favourites).ignore(),
        ),
      ],
    );
  }

  /// With one order on its way there is nothing to ask.
  Future<void> _help(BuildContext context, WidgetRef ref, List<Order> open) async {
    final order = open.length == 1
        ? open.single
        : await pickOrder(context, title: 'Help with which order?');
    if (order != null && context.mounted) await openOrderChat(context, ref, order.id);
  }
}

class _Extras extends ConsumerWidget {
  const _Extras();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reward = ref.row(Col.settings, 'shop')?.referralReward ?? Money.zero;
    return PanelGroup(
      children: [
        PanelRow(
          icon: Icons.local_offer_rounded,
          title: 'Offers',
          onTap: () => context.push<void>(Paths.offers).ignore(),
        ),
        PanelRow(
          icon: Icons.group_add_rounded,
          title: 'Invite friends',
          value: reward.isPositive ? '$reward each' : null,
          onTap: () => context.push<void>(Paths.invite).ignore(),
        ),
      ],
    );
  }
}

class _App extends ConsumerWidget {
  const _App();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final news = ref.watch(unreadNoticesProvider);
    final answers = ref.watch(unreadHelpProvider);
    return PanelGroup(
      children: [
        PanelRow(
          icon: Icons.notifications_rounded,
          title: 'Notifications',
          trailing: news == 0 ? null : _Unread(news),
          onTap: () => context.push<void>(Paths.notices).ignore(),
        ),
        PanelRow(
          icon: Icons.tune_rounded,
          title: 'Settings',
          onTap: () => context.push<void>(Paths.settings).ignore(),
        ),
        PanelRow(
          icon: Icons.support_agent_rounded,
          title: 'Help',
          trailing: answers == 0 ? null : _Unread(answers),
          onTap: () => context.push<void>(Paths.help).ignore(),
        ),
      ],
    );
  }
}

/// How many are waiting, in the second colour of the capsule.
class _Unread extends StatelessWidget {
  const _Unread(this.howMany);

  final int howMany;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$howMany new',
    excludeSemantics: true,
    child: Tag('$howMany', color: context.pal.accent, ink: context.pal.onAccent),
  );
}

class _SignOut extends ConsumerWidget {
  const _SignOut();

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelGroup(
    children: [
      PanelRow(
        icon: Icons.logout_rounded,
        title: 'Sign out',
        tone: Tone.bad,
        onTap: () => _leave(context, ref).ignore(),
      ),
    ],
  );

  /// Only worth a question when somebody relies on this phone to ring.
  Future<void> _leave(BuildContext context, WidgetRef ref) async {
    final backend = ref.read(backendProvider);
    final rings = !backend.isDemo && backend.db.all(Col.reminders).any((r) => r.active);
    if (rings) {
      final sure = await askFirst(
        context,
        title: 'Sign out?',
        body: 'Your medicine reminders will not ring on this phone until you sign in again.',
        confirm: 'Sign out',
        cancel: 'Stay',
      );
      if (!sure || !context.mounted) return;
    }
    await leaveRole(context, ref);
  }
}
