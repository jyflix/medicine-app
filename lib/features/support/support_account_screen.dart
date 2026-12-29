import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/role_switch.dart';
import '../staff/pulse.dart';
import '../staff/tiles.dart';
import 'tickets.dart';

/// Whoever works in support: how the day went, what the app tells them, and the way out.
class SupportAccountScreen extends ConsumerStatefulWidget {
  const SupportAccountScreen({super.key});

  @override
  ConsumerState<SupportAccountScreen> createState() => _SupportAccountScreenState();
}

class _SupportAccountScreenState extends ConsumerState<SupportAccountScreen> with MinutePage {
  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    if (me == null) return const AppPage(title: 'Account');
    final day = supportDayOf(ref.watch(deskProvider), me: me.id, now: now);
    return AppPage(
      title: 'Account',
      children: [
        Arrive(child: _Person(me)),
        Arrive(index: 1, child: _Day(day, now: now)),
        Arrive(
          index: 2,
          child: PanelGroup(
            children: [
              _News(unread: ref.watch(unreadNoticesProvider)),
              PanelRow(
                icon: Icons.tune_rounded,
                title: 'Settings',
                onTap: () => context.push<void>(Paths.settings).ignore(),
              ),
              PanelRow(
                icon: Icons.support_agent_rounded,
                title: 'Help',
                onTap: () => _help(context, ref).ignore(),
              ),
            ],
          ),
        ),
        const RoleStrip(),
        PanelGroup(
          children: [
            PanelRow(
              icon: Icons.logout_rounded,
              title: 'Sign out',
              tone: Tone.bad,
              onTap: () => leaveRole(context, ref).ignore(),
            ),
          ],
        ),
      ],
    );
  }
}

/// Whoever helps everybody else asks the pharmacy itself.
Future<void> _help(BuildContext context, WidgetRef ref) {
  final shop = ref.read(shopProvider);
  return showAppSheet<void>(
    context,
    title: 'Help',
    builder: (context) => PanelGroup(
      children: [
        if (shop.phone.isNotEmpty)
          PanelRow(
            icon: Icons.call_rounded,
            title: 'Call pharmacy',
            onTap: () => Launch.call(context, shop.phone).ignore(),
          ),
        if (shop.whatsapp.isNotEmpty)
          PanelRow(
            icon: Icons.chat_rounded,
            title: 'WhatsApp',
            onTap: () => Launch.whatsapp(context, shop.whatsapp).ignore(),
          ),
        if (shop.email.isNotEmpty)
          PanelRow(
            icon: Icons.mail_rounded,
            title: 'Email',
            onTap: () => Launch.email(context, shop.email).ignore(),
          ),
      ],
    ),
  );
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
      padding: const EdgeInsets.only(bottom: Gap.xs),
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
                  style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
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

/// How the day went: how many people have an answer, and how fast.
class _Day extends StatelessWidget {
  const _Day(this.day, {required this.now});

  final SupportDay day;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final first = day.firstReply;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(dayLabel(now, now)),
        const SizedBox(height: Gap.m),
        TileGrid(
          least: 94,
          tiles: [
            StatTile(
              label: 'Answered',
              icon: Icons.forum_rounded,
              figure: RollingNumber(value: day.answered, style: StatTile.figureStyle),
            ),
            StatTile(
              label: 'Solved',
              icon: Icons.check_circle_rounded,
              figure: RollingNumber(value: day.solved, style: StatTile.figureStyle),
            ),
            StatTile(
              // Tied together, so that it gets smaller on a narrow tile and stays on one line.
              label: 'First\u00A0reply',
              icon: Icons.timer_rounded,
              value: first == null ? '-' : spanLabel(first),
            ),
          ],
        ),
      ],
    );
  }
}

class _News extends StatelessWidget {
  const _News({required this.unread});

  final int unread;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return PanelRow(
      icon: Icons.notifications_rounded,
      title: 'Notifications',
      trailing: unread == 0
          ? null
          : Semantics(
              label: '$unread new',
              excludeSemantics: true,
              child: Tag('$unread', color: pal.accent, ink: pal.onAccent),
            ),
      onTap: () => context.push<void>(Paths.notices).ignore(),
    );
  }
}
