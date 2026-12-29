import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/even_lines.dart';
import '../../staff/row_face.dart';
import '../../staff/words.dart';
import 'audit_reads.dart';
import 'audit_words.dart';

/// What was done, and by whom and when. A tap shows the rest, such as the reason.
class LogRow extends ConsumerWidget {
  const LogRow(this.activity, {super.key, required this.now});

  final Activity activity;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:entry, :line, :who) = activity;
    final face = rowFace(
      context,
      name: entry.actorName,
      tint: ref.watch(tintProvider(entry.actorId)),
    );
    return Pressable(
      onTap: () => _open(context),
      depth: 0.985,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, Gap.m, Gap.m, Gap.m),
        child: Row(
          children: [
            if (face != null) ...[face, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  EvenLines(child: Text(asLine(line.did), style: context.text.titleMedium)),
                  Text('$who, ${clockLabel(entry.at)}', style: context.text.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: context.pal.muted, size: 22),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context) => showAppSheet<void>(
    context,
    builder: (sheet) => _Entry(
      activity,
      now: now,
      onOpen: (page) {
        Navigator.pop(sheet);
        context.push<void>(page).ignore();
      },
    ),
  ).ignore();
}

/// The colour of somebody's avatar, also once the account is gone.
final tintProvider = Provider.autoDispose.family<int, String>(
  (ref, id) => ref.row(Col.users, id)?.tint ?? tintOf(id),
);

/// One entry with everything that is known about it.
class _Entry extends ConsumerWidget {
  const _Entry(this.activity, {required this.now, required this.onOpen});

  final Activity activity;
  final DateTime now;

  /// Leads to the page of what it is about.
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:entry, :line, :who) = activity;
    final words = context.text, page = pageOf(ref, line.about);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (rowFace(
                  context,
                  name: entry.actorName,
                  tint: ref.watch(tintProvider(entry.actorId)),
                  size: 52,
                )
                case final face?) ...[
              face,
              const SizedBox(width: Gap.l),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(who, style: words.titleLarge),
                  Text(dayTimeLabel(entry.at, now), style: words.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.xl),
        Text(asLine(line.did), style: words.headlineSmall),
        if (line.note.isNotEmpty) ...[
          const SizedBox(height: Gap.s),
          Text(line.note, style: words.bodyLarge),
        ],
        const SizedBox(height: Gap.xl),
        if ((page, line.about) case (final page?, (final subject, _)))
          CapsuleButton(
            label: switch (subject) {
              AuditSubject.order => 'Open order',
              AuditSubject.product => 'Open product',
              AuditSubject.coupon => 'Open coupon',
              AuditSubject.person => 'Open profile',
            },
            onPressed: () => onOpen(page),
          ),
      ],
    );
  }
}

/// Whose entries the log shows, inside of the search field. It asks for a name and wears the face
/// of whoever was chosen.
class WhoButton extends ConsumerWidget {
  const WhoButton({super.key, required this.people, required this.value, required this.onChanged});

  final List<({String id, String who})> people;

  /// Null is everyone.
  final String? value;
  final ValueChanged<String?> onChanged;

  Future<void> _choose(BuildContext context) async {
    final to = await showAppSheet<({String? id})>(
      context,
      title: 'People',
      padding: EdgeInsets.zero,
      builder: (context) => Column(
        children: [
          _row(context, null, 'Everyone'),
          for (final p in people) _row(context, p.id, p.who),
        ],
      ),
    );
    if (to != null) onChanged(to.id);
  }

  Widget _row(BuildContext context, String? id, String name) => Consumer(
    builder: (context, ref, _) => PanelRow(
      icon: id == null ? Icons.group_rounded : null,
      leading: id == null
          ? null
          : rowFace(context, name: name, tint: ref.watch(tintProvider(id)), size: 42),
      title: name,
      trailing: SizedBox.square(
        dimension: 24,
        child: id == value
            ? Icon(Icons.check_rounded, color: context.pal.primaryText, semanticLabel: 'Chosen')
            : null,
      ),
      onTap: () => Navigator.pop(context, (id: id)),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, chosen = people.where((p) => p.id == value).firstOrNull;
    return Pressable(
      onTap: () => _choose(context).ignore(),
      label: 'Filter by person, ${chosen?.who ?? 'everyone'}',
      shape: const CircleBorder(),
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: Swap(
            child: chosen == null
                ? IconWell(
                    Icons.group_rounded,
                    key: const ValueKey(null),
                    size: 40,
                    ink: pal.onSoft,
                  )
                : Avatar(
                    key: ValueKey(chosen.id),
                    name: chosen.who,
                    tint: ref.watch(tintProvider(chosen.id)),
                    size: 40,
                  ),
          ),
        ),
      ),
    );
  }
}
