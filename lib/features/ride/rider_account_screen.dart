import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/role_switch.dart';
import '../common/tickets.dart';
import '../staff/ring_row.dart';
import 'rides.dart';
import 'widgets/rider_help.dart';
import 'widgets/vehicle_card.dart';

/// The rider: how customers rate them, what they ride, and the way out at the end of the day.
class RiderAccountScreen extends ConsumerWidget {
  const RiderAccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider), info = me?.rider;
    if (me == null || info == null) return const AppPage(title: 'Account');
    final news = ref.watch(unreadNoticesProvider), answers = ref.watch(unreadHelpProvider);
    return AppPage(
      title: 'Account',
      children: [
        Arrive(child: _Person(me)),
        Arrive(index: 1, child: _Rating(info)),
        Arrive(
          index: 2,
          child: VehicleCard(info, onTap: () => context.push<void>(Paths.profile).ignore()),
        ),
        Arrive(
          index: 3,
          child: PanelGroup(
            children: [
              if (info.vehicle != VehicleType.bicycle)
                PanelRow(
                  icon: Icons.folder_shared_rounded,
                  title: 'Papers to carry',
                  onTap: () => _papers(context, info),
                ),
              _NewsRow(
                icon: Icons.notifications_rounded,
                title: 'Notifications',
                unread: news,
                onTap: () => context.push<void>(Paths.notices).ignore(),
              ),
              // A ride can be offered while the phone lies on the counter.
              if (RingRow.isUseful(ref)) const RingRow(),
              PanelRow(
                icon: Icons.tune_rounded,
                title: 'Settings',
                onTap: () => context.push<void>(Paths.settings).ignore(),
              ),
              _NewsRow(
                icon: Icons.support_agent_rounded,
                title: 'Help',
                unread: answers,
                onTap: () => openRiderHelp(context).ignore(),
              ),
            ],
          ),
        ),
        const RoleStrip(),
        const _SignOut(),
      ],
    );
  }

  static void _papers(BuildContext context, RiderInfo info) => showAppSheet<void>(
    context,
    title: 'Papers to carry',
    padding: EdgeInsets.zero,
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.s),
          child: Text(
            'Have these with you on every ride. When one is renewed, show the new one to the '
            'pharmacy.',
            style: context.text.bodyLarge,
          ),
        ),
        PanelRow(
          icon: Icons.badge_rounded,
          title: 'Driving licence',
          subtitle: info.licenceNo.isEmpty ? null : info.licenceNo,
        ),
        PanelRow(
          icon: Icons.description_rounded,
          title: 'Registration certificate',
          subtitle: info.plate.isEmpty ? null : 'For ${info.plate}',
        ),
        const PanelRow(icon: Icons.verified_user_rounded, title: 'Insurance'),
        const PanelRow(icon: Icons.eco_rounded, title: 'Pollution certificate'),
      ],
    ),
  ).ignore();
}

class _Person extends StatelessWidget {
  const _Person(this.me);

  final AppUser me;

  @override
  Widget build(BuildContext context) {
    final face = Avatar(name: me.name, tint: me.tint, size: 68, online: me.rider?.online);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(me.name, style: context.text.headlineSmall),
        const SizedBox(height: 1),
        Text(
          phoneLabel(me.phone),
          style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
        ),
      ],
    );
    return Pressable(
      onTap: () => context.push<void>(Paths.profile).ignore(),
      label: '${me.name}, ${phoneLabel(me.phone)}, your details',
      depth: 0.98,
      child: Padding(
        padding: const EdgeInsets.only(bottom: Gap.xs),
        child: context.roomy
            ? Row(
                children: [
                  face,
                  const SizedBox(width: Gap.l),
                  Expanded(child: words),
                  Icon(Icons.chevron_right_rounded, color: context.pal.muted),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gap.s,
                children: [
                  Align(alignment: Alignment.centerLeft, child: face),
                  words,
                ],
              ),
      ),
    );
  }
}

class _Rating extends StatelessWidget {
  const _Rating(this.info);

  final RiderInfo info;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, none = info.ratingCount == 0;
    final figure = Text(
      none ? 'New' : info.rating.toStringAsFixed(1),
      style: numberStyle(48, color: pal.ink),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.xs,
      children: [
        if (!none) StarRating(value: info.rating, size: 24),
        Text(
          none
              ? 'Customers can rate you after each delivery.'
              : 'From ${count(info.ratingCount, 'customer')}',
          style: context.text.bodyLarge!.copyWith(color: pal.muted),
        ),
      ],
    );
    return Panel(
      child: context.roomy
          ? Row(
              children: [
                figure,
                const SizedBox(width: Gap.l),
                Expanded(child: words),
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [figure, words]),
    );
  }
}

/// A page that may have something new, counted in the second colour of the capsule.
class _NewsRow extends StatelessWidget {
  const _NewsRow({
    required this.icon,
    required this.title,
    required this.unread,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, none = unread == 0;
    return PanelRow(
      icon: icon,
      title: title,
      subtitle: none || context.roomy ? null : '$unread new',
      trailing: none || !context.roomy
          ? null
          : Semantics(
              label: '$unread new',
              excludeSemantics: true,
              child: Tag('$unread', color: pal.accent, ink: pal.onAccent),
            ),
      onTap: onTap,
    );
  }
}

/// The way out, closed for as long as somebody's medicines are on the scooter.
class _SignOut extends ConsumerWidget {
  const _SignOut();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(jobsProvider);
    final carried = [
      for (final o in jobs)
        if (o.isCollected) o,
    ];
    return PanelGroup(
      children: [
        if (carried.isEmpty)
          PanelRow(
            icon: Icons.logout_rounded,
            title: 'Sign out',
            tone: Tone.bad,
            onTap: () => _leave(context, ref, jobs).ignore(),
          )
        else
          PanelRow(
            icon: Icons.lock_rounded,
            title: 'You can sign out later',
            subtitle:
                'You carry ${joinWords([for (final o in carried) o.number])}. '
                'Deliver ${carried.length == 1 ? 'it' : 'them'} first.',
            onTap: () => context.push<void>(Paths.riderJob(carried.first.id)).ignore(),
          ),
      ],
    );
  }

  Future<void> _leave(BuildContext context, WidgetRef ref, List<Order> jobs) async {
    if (jobs.isNotEmpty) {
      final sure = await askFirst(
        context,
        title: 'Sign out now?',
        body:
            '${joinWords([for (final o in jobs) o.number])} '
            '${jobs.length == 1 ? 'is' : 'are'} still waiting for you at the pharmacy, and this '
            'phone will not tell you when something changes.',
        confirm: 'Sign out',
        cancel: 'Stay',
      );
      if (!sure || !context.mounted) return;
    }
    // This phone will not ring any more, so the pharmacy should not count on it. It keeps
    // riders with a job online, and without a connection there is nobody to tell.
    if (jobs.isEmpty) ref.read(apiProvider).setOnline(false).ignore();
    await leaveRole(context, ref);
  }
}
