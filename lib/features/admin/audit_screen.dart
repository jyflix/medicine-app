import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/pulse.dart';
import 'manage/audit_reads.dart';
import 'manage/audit_words.dart';

/// Who did what and when, in plain sentences, day by day. New entries come in at the top
/// while somebody reads.
class AuditScreen extends ConsumerStatefulWidget {
  const AuditScreen({super.key});

  @override
  ConsumerState<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends ConsumerState<AuditScreen> with EveryMinute {
  final _search = TextEditingController();
  ActivityFilter _filter = wholeLog;

  /// Entries that need no introduction: all that were there when the page opened, and later
  /// ones once they have unfolded.
  late final Set<String> _seen = {for (final a in ref.read(activityProvider)) a.entry.id};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _show({String? by, AuditKind? kind, String? typed}) =>
      setState(() => _filter = (by: by, kind: kind, typed: typed ?? _filter.typed));

  void _reset() {
    _search.clear();
    setState(() => _filter = wholeLog);
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(activeOnesProvider);
    final days = ref.watch(activityDaysProvider(_filter));
    return AppPage(
      title: 'Activity log',
      slivers: [
        if (people.isEmpty)
          const PageSliver(
            child: SliverToBoxAdapter(
              child: EmptyState(
                art: Spot(SpotKind.team),
                title: 'Nothing has happened yet',
                body: 'Changes to prices, stock, money and accounts are written down here.',
              ),
            ),
          )
        else
          PageSliver(
            child: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Gap.m,
                children: [
                  SearchPill(
                    controller: _search,
                    hint: 'A product, an order, a name',
                    heroTag: null,
                    onChanged: (typed) =>
                        _show(by: _filter.by, kind: _filter.kind, typed: typed.trim()),
                  ),
                  ChoiceChips<String?>(
                    options: [
                      const Choice(null, 'Everybody'),
                      for (final p in people) Choice(p.id, p.who),
                    ],
                    value: _filter.by,
                    onChanged: (by) => _show(by: by, kind: _filter.kind),
                  ),
                  ChoiceChips<AuditKind?>(
                    options: [
                      const Choice(null, 'Everything'),
                      for (final kind in AuditKind.values)
                        Choice(kind, kind.label, icon: kind.icon),
                    ],
                    value: _filter.kind,
                    onChanged: (kind) => _show(by: _filter.by, kind: kind),
                  ),
                ],
              ),
            ),
          ),
        if (people.isNotEmpty && days.isEmpty)
          PageSliver(
            top: Gap.l,
            child: SliverToBoxAdapter(
              child: EmptyState(
                art: const Spot(SpotKind.search),
                title: 'Nothing in the log fits',
                action: 'Show everything',
                onAction: _reset,
              ),
            ),
          ),
        for (final (:day, :entries) in days)
          SliverMainAxisGroup(
            key: ValueKey(day),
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
                  decoration: BoxDecoration(color: context.pal.surface, borderRadius: Corner.large),
                  sliver: SliverList.builder(
                    itemCount: entries.length,
                    findChildIndexCallback: (key) {
                      final at = entries.indexWhere((a) => ValueKey(a.entry.id) == key);
                      return at < 0 ? null : at;
                    },
                    itemBuilder: (context, i) {
                      final activity = entries[i], id = activity.entry.id;
                      return _Fresh(
                        key: ValueKey(id),
                        isNew: !_seen.contains(id),
                        onSeen: () => _seen.add(id),
                        child: Column(
                          children: [
                            if (i > 0) const Divider(height: 1, indent: 18, endIndent: 18),
                            _Entry(activity),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// An entry that comes in while somebody is reading makes its own room.
class _Fresh extends StatefulWidget {
  const _Fresh({super.key, required this.isNew, required this.onSeen, required this.child});

  final bool isNew;
  final VoidCallback onSeen;
  final Widget child;

  @override
  State<_Fresh> createState() => _FreshState();
}

class _FreshState extends State<_Fresh> {
  /// Decided once, so that nothing jumps when it has been seen halfway through.
  late final bool _new = widget.isNew;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    if (!_new) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _open = true);
      widget.onSeen();
    });
  }

  @override
  Widget build(BuildContext context) => _new
      ? Unfold(
          child: _open ? KeyedSubtree(key: const ValueKey('open'), child: widget.child) : null,
        )
      : widget.child;
}

class _Entry extends ConsumerWidget {
  const _Entry(this.activity);

  final Activity activity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:entry, :line, :who) = activity;
    final pal = context.pal, page = pageOf(ref, line.about);
    final person = ref.row(Col.users, entry.actorId);
    final roomy = MediaQuery.textScalerOf(context).scale(16) < 25;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
        child: Row(
          children: [
            if (roomy) ...[
              Avatar(name: entry.actorName, tint: person?.tint ?? tintOf(entry.actorId), size: 38),
              const SizedBox(width: 13),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: who,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontFamily: context.text.titleSmall!.fontFamily,
                          ),
                        ),
                        TextSpan(text: ' ${line.did}'),
                      ],
                    ),
                    style: context.text.bodyMedium!.copyWith(color: pal.ink),
                  ),
                  Text(
                    [if (line.note.isNotEmpty) line.note, clockLabel(entry.at)].join('\n'),
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
            if (page == null)
              const SizedBox(width: 6)
            else ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: pal.muted, size: 22),
            ],
          ],
        ),
      ),
    );
    return page == null
        ? MergeSemantics(child: row)
        : Pressable(onTap: () => context.push<void>(page).ignore(), depth: 0.985, child: row);
  }
}
