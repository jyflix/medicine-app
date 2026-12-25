import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/section.dart';

/// What [person] did, and what was done to their account, newest first.
List<AuditEntry> activityOf(AppUser person, Iterable<AuditEntry> log) =>
    _newestFirst(log.where((e) => e.actorId == person.id || e.subjectId == person.id));

/// What the log has about an order, newest first.
List<AuditEntry> activityOn(Order order, Iterable<AuditEntry> log) =>
    _newestFirst(log.where((e) => e.subjectId == order.id));

List<AuditEntry> _newestFirst(Iterable<AuditEntry> entries) =>
    [...entries]..sort((a, b) => b.at.compareTo(a.at));

/// Lines from the audit log. A long list starts with the latest ones.
class ActivityPanel extends StatefulWidget {
  const ActivityPanel({super.key, required this.entries, required this.now, this.of});

  final List<AuditEntry> entries;
  final DateTime now;

  /// Whoever the page is about. Their own lines do not repeat the name.
  final AppUser? of;

  @override
  State<ActivityPanel> createState() => _ActivityPanelState();
}

class _ActivityPanelState extends State<ActivityPanel> {
  static const _few = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final shown = _all ? entries : entries.take(_few);
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Stretch(
        child: Column(
          children: [
            for (final (i, e) in shown.indexed) ...[
              if (i > 0) const Divider(indent: 18, endIndent: 18),
              _row(e),
            ],
            if (entries.length > shown.length)
              MoreRow('Show all ${entries.length}', onTap: () => setState(() => _all = true)),
          ],
        ),
      ),
    );
  }

  Widget _row(AuditEntry e) {
    final when = agoLabel(e.at, widget.now), own = e.actorId == widget.of?.id;
    return PanelRow(
      title: e.action,
      subtitle: [
        if (e.details.isNotEmpty) e.details,
        if (own) when else '${e.actorName}, ${midSentence(when)}',
      ].join('\n'),
    );
  }
}
