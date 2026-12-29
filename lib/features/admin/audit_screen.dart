import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../staff/pulse.dart';
import 'manage/audit_reads.dart';
import 'manage/audit_words.dart';
import 'manage/log_rows.dart';
import 'manage/tool_art.dart';

/// Who did what and when, day by day. New entries come in at the top while somebody reads.
class AuditScreen extends ConsumerStatefulWidget {
  const AuditScreen({super.key});

  @override
  ConsumerState<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends ConsumerState<AuditScreen> with MinutePage {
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
                art: ToolPicture(ToolArt.log, size: 132),
                title: 'No activity yet',
                body: 'Changes by your team show up here.',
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
                    heroTag: null,
                    onChanged: (typed) =>
                        _show(by: _filter.by, kind: _filter.kind, typed: typed.trim()),
                    trailing: people.length < 2
                        ? null
                        : WhoButton(
                            people: people,
                            value: _filter.by,
                            onChanged: (by) => _show(by: by, kind: _filter.kind),
                          ),
                  ),
                  ChoiceChips<AuditKind?>(
                    options: [
                      const Choice(null, 'All'),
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
                title: 'No activity found',
                action: 'Show all',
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
                            LogRow(activity, now: now),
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
