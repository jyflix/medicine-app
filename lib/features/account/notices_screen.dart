import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/live_notices.dart';
import '../../app/open_path.dart';
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';

/// What happened while the person was away, for every role.
class NoticesScreen extends ConsumerWidget {
  const NoticesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = ref.watch(_daysProvider);
    final unread = ref.watch(unreadNoticesProvider);
    final role = ref.watch(roleProvider) ?? Role.customer;
    final now = ref.watch(clockProvider)();
    return AppPage(
      title: 'Notifications',
      subtitle: days.isEmpty
          ? null
          : unread == 0
          ? 'All read'
          : '$unread unread',
      slivers: [
        PageSliver(top: 0, child: SliverToBoxAdapter(child: _QuietPhone(role))),
        if (days.isEmpty)
          PageSliver(child: SliverToBoxAdapter(child: _Nothing(role)))
        else ...[
          PageSliver(
            child: SliverToBoxAdapter(child: _Tidy(anyUnread: unread > 0)),
          ),
          for (final (:day, :notices) in days)
            SliverMainAxisGroup(
              slivers: [
                PageSliver(
                  top: Gap.xl,
                  bottom: Gap.s,
                  child: SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Gap.xs),
                      child: Semantics(
                        header: true,
                        child: Text(
                          dayLabel(day, now),
                          style: context.text.labelLarge!.copyWith(color: context.pal.muted),
                        ),
                      ),
                    ),
                  ),
                ),
                PageSliver(
                  top: 0,
                  child: DecoratedSliver(
                    decoration: BoxDecoration(
                      color: context.pal.surface,
                      borderRadius: Corner.large,
                    ),
                    sliver: SliverList.builder(
                      itemCount: notices.length,
                      itemBuilder: (context, i) => Column(
                        key: ValueKey(notices[i].id),
                        children: [
                          if (i > 0)
                            Divider(height: 1, indent: 18, endIndent: 18, color: context.pal.line),
                          _NoticeRow(notices[i]),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

typedef _Day = ({DateTime day, List<Notice> notices});

final _daysProvider = Provider.autoDispose<List<_Day>>((ref) {
  final days = <DateTime, List<Notice>>{};
  for (final n in ref.watch(noticesProvider)) {
    (days[dayOf(n.at)] ??= []).add(n);
  }
  return [for (final MapEntry(:key, :value) in days.entries) (day: key, notices: value)];
});

/// Says so when the phone may not show any of this, with the way to change it. Whoever said "Not
/// now" finds it again here.
class _QuietPhone extends ConsumerWidget {
  const _QuietPhone(this.role);

  final Role role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(alertAccessProvider).value ?? AlertAccess.granted;
    final topic = role == Role.customer ? AlertTopic.orders : AlertTopic.work;
    return Unfold(
      child: access == AlertAccess.granted
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.s),
              child: Panel(
                color: context.pal.warnSoft,
                child: Row(
                  spacing: Gap.m,
                  children: [
                    if (context.roomy)
                      Icon(Icons.notifications_off_rounded, size: 24, color: context.pal.warn),
                    Expanded(
                      child: Text(
                        'Notifications are off',
                        style: context.text.titleMedium!.copyWith(color: context.pal.warn),
                      ),
                    ),
                    CapsuleButton(
                      label: 'Turn on',
                      small: true,
                      expand: false,
                      celebrate: false,
                      onPressed: () => askForAlerts(context, topic).ignore(),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// The two things to do with all of them at once.
class _Tidy extends ConsumerWidget {
  const _Tidy({required this.anyUnread});

  final bool anyUnread;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    spacing: Gap.s,
    runSpacing: Gap.s,
    children: [
      if (anyUnread)
        _button('Mark all read', Icons.done_all_rounded, () => ref.read(apiProvider).readNotices()),
      _button('Clear all', Icons.delete_sweep_rounded, () => _clear(context, ref).ignore()),
    ],
  );

  Widget _button(String label, IconData icon, FutureOr<void> Function() onPressed) =>
      ConstrainedBox(
        // A small button is a little too low for a thumb.
        constraints: const BoxConstraints(minHeight: 48),
        child: CapsuleButton(
          label: label,
          icon: icon,
          tone: ButtonTone.soft,
          small: true,
          expand: false,
          celebrate: false,
          onPressed: onPressed,
        ),
      );

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final sure = await askFirst(
      context,
      title: 'Clear all notifications?',
      body: 'This cannot be undone.',
      confirm: 'Clear all',
      cancel: 'Cancel',
      danger: true,
    );
    if (sure && context.mounted) {
      await attempt(context, () => ref.read(apiProvider).clearNotices());
    }
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.role);

  final Role role;

  @override
  Widget build(BuildContext context) => EmptyState(
    art: const Spot(SpotKind.allDone),
    title: 'No notifications',
    body: switch (role) {
      Role.customer => 'Order updates and messages appear here',
      Role.shopkeeper => 'New orders and low stock appear here',
      Role.rider => 'New orders and payouts appear here',
      Role.admin => 'Approvals and order problems appear here',
      Role.support => 'New chats and replies appear here',
    },
  );
}

class _NoticeRow extends ConsumerWidget {
  const _NoticeRow(this.notice);

  final Notice notice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final fresh = !notice.read;
    final leads = _leadsSomewhere(context, ref.watch(roleProvider));
    // The heading says which day it was. Only today the time matters as well.
    final today = dayOf(notice.at) == dayOf(ref.watch(clockProvider)());
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (context.roomy) ...[
            IconWell(
              notice.kind.icon,
              color: fresh ? pal.soft : pal.sunken,
              ink: fresh ? pal.onSoft : pal.muted,
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  notice.title,
                  style: context.text.titleMedium!.copyWith(
                    fontWeight: fresh ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                if (notice.body.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    notice.body,
                    // The rest is where it leads. What leads nowhere can only be read here.
                    maxLines: leads ? 2 : null,
                    overflow: leads ? TextOverflow.ellipsis : null,
                    style: context.text.bodySmall,
                  ),
                ],
                if (today) ...[
                  const SizedBox(height: 3),
                  Text(
                    clockLabel(notice.at),
                    style: context.text.labelMedium!.copyWith(
                      color: pal.muted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: Gap.m),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _ReadCapsule(unread: fresh),
          ),
        ],
      ),
    );
    return MergeSemantics(
      child: Semantics(
        value: fresh ? 'Unread' : null,
        child: fresh || leads
            ? Pressable(
                depth: 0.985,
                hint: leads ? 'Open' : 'Mark as read',
                onTap: () => _open(context, ref, leads: leads),
                child: row,
              )
            : row,
      ),
    );
  }

  /// Notices can outlive what they were about, or have been sent to a whole team.
  bool _leadsSomewhere(BuildContext context, Role? role) =>
      notice.route.isNotEmpty &&
      role != null &&
      Paths.allowed(role, notice.route) &&
      !GoRouter.of(context).configuration.findMatch(Uri.parse(notice.route)).isError;

  void _open(BuildContext context, WidgetRef ref, {required bool leads}) {
    if (!notice.read) {
      attempt(context, () => ref.read(apiProvider).readNotices([notice.id])).ignore();
    }
    if (leads) GoRouter.of(context).openPath(notice.route).ignore();
  }
}

/// A small capsule that is full while the notice is unread. Reading it lets the contents
/// run out, and then the empty shell is gone too.
class _ReadCapsule extends StatefulWidget {
  const _ReadCapsule({required this.unread});

  final bool unread;

  @override
  State<_ReadCapsule> createState() => _ReadCapsuleState();
}

class _ReadCapsuleState extends State<_ReadCapsule> with SingleTickerProviderStateMixin {
  late final _full = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    value: widget.unread ? 1 : 0,
  );
  Timer? _turn;

  @override
  void didUpdateWidget(_ReadCapsule old) {
    super.didUpdateWidget(old);
    if (widget.unread == old.unread) return;
    _turn?.cancel();
    if (widget.unread || Motion.reduced(context)) {
      _full.value = widget.unread ? 1 : 0;
      return;
    }
    // Marking all of them runs down the screen like a finger.
    final box = context.findRenderObject();
    final y = box is RenderBox && box.attached ? box.localToGlobal(Offset.zero).dy : 0.0;
    _turn = Timer(Motion.stagger * (y / 90).clamp(0, 12), _full.reverse);
  }

  @override
  void dispose() {
    _turn?.cancel();
    _full.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: const Size(11, 24),
      painter: _ReadPainter(full: _full, a: context.pal.primary, b: context.pal.accent),
    ),
  );
}

class _ReadPainter extends CustomPainter {
  _ReadPainter({required this.full, required this.a, required this.b}) : super(repaint: full);

  final Animation<double> full;
  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final t = full.value;
    if (t == 0) return;
    // First the contents, then the shell.
    final level = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
    final shell = (t / 0.35).clamp(0.0, 1.0);
    final capsule = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.width / 2));
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(0.4 + 0.6 * shell)
      ..translate(-size.width / 2, -size.height / 2);
    if (level < 1) {
      canvas.drawRRect(
        capsule.deflate(0.8),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = a.withValues(alpha: shell),
      );
    }
    final surface = size.height * (1 - Curves.easeInOut.transform(level));
    final middle = size.height / 2;
    canvas
      ..clipRRect(capsule)
      ..drawRect(
        Rect.fromLTRB(0, math.min(surface, middle), size.width, middle),
        Paint()..color = b,
      )
      ..drawRect(
        Rect.fromLTRB(0, math.max(surface, middle), size.width, size.height),
        Paint()..color = a,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ReadPainter old) => a != old.a || b != old.b;
}
