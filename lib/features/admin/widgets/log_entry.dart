import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/words.dart';
import '../manage/audit_reads.dart';

/// One line of the log as a sentence: who did what, why and when. It leads to whatever it is
/// about.
class LogEntry extends ConsumerWidget {
  const LogEntry(this.activity, {super.key, required this.when, this.face = false, this.about});

  final Activity activity;

  /// "10:42 am", or "3 min ago".
  final String when;

  /// Whether to show who did it, where the lines come from many people.
  final bool face;

  /// The person or the order whose page this is. Their own lines do without the name, and no
  /// line leads to where one is already.
  final String? about;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:entry, :line, :who) = activity;
    final pal = context.pal, own = entry.actorId == about;
    final page = entry.subjectId == about && about != null ? null : pageOf(ref, line.about);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
        child: Row(
          children: [
            if (face && context.roomy) ...[
              ExcludeSemantics(
                child: Avatar(
                  name: entry.actorName,
                  tint: ref.row(Col.users, entry.actorId)?.tint ?? tintOf(entry.actorId),
                  size: 38,
                ),
              ),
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
                        if (!own)
                          TextSpan(
                            text: '$who ',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontFamily: context.text.titleSmall!.fontFamily,
                            ),
                          ),
                        TextSpan(text: own && line.did.isNotEmpty ? asLine(line.did) : line.did),
                      ],
                    ),
                    style: context.text.bodyMedium!.copyWith(color: pal.ink),
                  ),
                  Text(
                    [if (line.note.isNotEmpty) line.note, when].join('\n'),
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (page != null) Icon(Icons.chevron_right_rounded, color: pal.muted, size: 22),
          ],
        ),
      ),
    );
    return page == null
        ? MergeSemantics(child: row)
        : Pressable(onTap: () => context.push<void>(page).ignore(), depth: 0.985, child: row);
  }
}
