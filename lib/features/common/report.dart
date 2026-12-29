import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'leave_guard.dart';

/// Whether [me] is offered to report something that the person with the id [writer] wrote. Reports
/// go to the admins, who have no use for telling themselves.
bool mayReport(AppUser? me, String writer) =>
    me != null && me.role != Role.admin && me.id != writer;

/// Asks what is wrong with a review, or with a message in the conversation [threadId], and tells
/// the owner of the pharmacy.
Future<void> showReport(BuildContext context, String id, {String? threadId}) => showAppSheet<void>(
  context,
  title: threadId == null ? 'Report this review' : 'Report this message',
  builder: (_) => _Report(id, threadId: threadId),
);

class _Report extends ConsumerStatefulWidget {
  const _Report(this.id, {required this.threadId});

  final String id;
  final String? threadId;

  @override
  ConsumerState<_Report> createState() => _ReportState();
}

class _ReportState extends ConsumerState<_Report> {
  final _form = GlobalKey<FormState>();
  final _words = TextEditingController();
  ReportReason? _reason;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _send(ReportReason reason) async {
    await ref
        .read(apiProvider)
        .report(
          widget.id,
          threadId: widget.threadId,
          reason: reason,
          text: reason == ReportReason.other ? _words.text.trim() : '',
        );
    if (!mounted) return;
    popIfOnTop(context);
    Toast.show(context, 'Thank you. The pharmacy looks at it.');
  }

  @override
  Widget build(BuildContext context) {
    final reason = _reason;
    return LeaveGuard(
      fields: [_words],
      dirty: () => _words.text.trim().isNotEmpty,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'What is wrong with it? Only the owner of the pharmacy sees your report.',
              style: context.text.bodyMedium,
            ),
            const SizedBox(height: Gap.l),
            ChoiceChips(
              value: reason,
              wraps: true,
              options: [for (final r in ReportReason.values) Choice(r, r.label)],
              onChanged: (reason) => setState(() => _reason = reason),
            ),
            Unfold(
              child: reason != ReportReason.other
                  ? null
                  : Padding(
                      key: const ValueKey('words'),
                      padding: const EdgeInsets.only(top: Gap.l),
                      child: AppField(
                        label: 'In a few words',
                        controller: _words,
                        autofocus: true,
                        maxLines: 4,
                        maxLength: 500,
                        capitalization: TextCapitalization.sentences,
                        validator: (words) =>
                            words!.trim().isEmpty ? 'Say in a few words what is wrong.' : null,
                      ),
                    ),
            ),
            const SizedBox(height: Gap.xl),
            CapsuleButton(
              label: 'Send report',
              icon: Icons.send_rounded,
              celebrate: false,
              onPressed: reason == null ? null : () => checkForm(_form) ? _send(reason) : null,
            ),
          ],
        ),
      ),
    );
  }
}
