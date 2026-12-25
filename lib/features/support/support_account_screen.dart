import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../admin/widgets/pulse.dart';
import '../admin/widgets/tiles.dart';
import '../common/role_switch.dart';
import 'tickets.dart';

/// Whoever works in support: how the day went, what the app tells them, and the way out.
class SupportAccountScreen extends ConsumerStatefulWidget {
  const SupportAccountScreen({super.key});

  @override
  ConsumerState<SupportAccountScreen> createState() => _SupportAccountScreenState();
}

class _SupportAccountScreenState extends ConsumerState<SupportAccountScreen> with EveryMinute {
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
              onTap: () => _leave().ignore(),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _leave() async {
    // What was solved a moment ago still counts.
    await ref.read(heldChangesProvider.notifier).finish();
    if (mounted) await leaveRole(context, ref);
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

/// How the day went: how many people have an answer, how fast, and when it was busy.
class _Day extends StatelessWidget {
  const _Day(this.day, {required this.now});

  final SupportDay day;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final first = day.firstReply;
    // From when people start to work, or earlier when somebody did.
    final from = day.byHour.indexWhere((n) => n > 0).clamp(0, 8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(dayLabel(now, now)),
        const SizedBox(height: Gap.m),
        TileGrid(
          least: 100,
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
              label: 'First reply',
              icon: Icons.timer_rounded,
              value: first == null ? '-' : spanLabel(first),
            ),
          ],
        ),
        const SizedBox(height: Gap.m),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Gap.m,
            children: [
              Text('Messages you sent', style: context.text.titleMedium),
              BarChart(
                label: 'Messages you sent, by the hour',
                points: [
                  for (var h = from < 0 ? 8 : from; h <= now.hour; h++)
                    ChartPoint(minuteLabel(h * 60), day.byHour[h]),
                ],
                format: (n) => count(n.round(), 'message'),
                axisFormat: (n) => '${n.round()}',
                height: 130,
                empty: 'Your answers of today show here.',
              ),
            ],
          ),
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
