import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/role_switch.dart';
import '../common/sign_out.dart';
import '../common/tickets.dart';
import 'wallet_screen.dart';
import 'widgets/balance_capsule.dart';

/// Everything about the customer that is not an order or a medicine. Each thing has one place in
/// the app, so what is found on another page is not repeated here.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    if (me == null) return const AppPage(title: 'Account');
    return AppPage(
      title: 'Account',
      actions: [
        RoundButton(
          icon: Icons.notifications_none_rounded,
          label: 'Notifications',
          badge: ref.watch(unreadNoticesProvider),
          onTap: () => context.push<void>(Paths.notices).ignore(),
        ),
      ],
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
        Arrive(index: 2, child: _Rows(me)),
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
    label: '${me.name}, ${phoneLabel(me.phone)}, edit profile',
    depth: 0.98,
    child: Padding(
      padding: const EdgeInsets.only(bottom: Gap.s),
      child: Row(
        children: [
          if (context.roomy) ...[
            Avatar(name: me.name, tint: me.tint, size: 68),
            const SizedBox(width: Gap.l),
          ],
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
          const SizedBox(width: Gap.m),
          IconWell(Icons.edit_rounded, color: context.pal.surface, ink: context.pal.ink, size: 40),
        ],
      ),
    ),
  );
}

class _Rows extends ConsumerWidget {
  const _Rows(this.me);

  final AppUser me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(addressesProvider.select((all) => all.length));
    final reward = ref.row(Col.settings, 'shop')?.referralReward ?? Money.zero;
    final answers = ref.watch(unreadHelpProvider);
    return PanelGroup(
      children: [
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
          icon: Icons.group_add_rounded,
          title: 'Invite friends',
          value: reward.isPositive ? '$reward' : null,
          onTap: () => context.push<void>(Paths.invite).ignore(),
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
        onTap: () => signOut(context, ref).ignore(),
      ),
    ],
  );
}
