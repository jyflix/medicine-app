import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/section.dart';
import '../manage/audit_reads.dart';
import 'log_entry.dart';

/// What the log has about a person or an order, latest first: what was done to them, and what
/// they did themselves. A long list starts with a few.
class ActivityPanel extends ConsumerStatefulWidget {
  const ActivityPanel(this.about, {super.key, required this.now});

  /// The id of the person or the order whose page this is.
  final String about;
  final DateTime now;

  /// Whether there is anything to show.
  static bool isUseful(WidgetRef ref, String about) =>
      ref.watch(activityAboutProvider(about).select((log) => log.isNotEmpty));

  @override
  ConsumerState<ActivityPanel> createState() => _ActivityPanelState();
}

class _ActivityPanelState extends ConsumerState<ActivityPanel> {
  static const _few = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(activityAboutProvider(widget.about));
    final shown = _all ? log : log.take(_few);
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Stretch(
        child: Column(
          children: [
            for (final (i, a) in shown.indexed) ...[
              if (i > 0) const Divider(indent: 18, endIndent: 18),
              LogEntry(
                a,
                key: ValueKey(a.entry.id),
                about: widget.about,
                when: agoLabel(a.entry.at, widget.now),
              ),
            ],
            if (log.length > shown.length)
              MoreRow('Show all ${log.length}', onTap: () => setState(() => _all = true)),
          ],
        ),
      ),
    );
  }
}
