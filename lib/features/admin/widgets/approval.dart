import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/button_row.dart';
import '../../common/living_list.dart';
import '../../staff/people_views.dart';
import '../../staff/row_face.dart';
import '../../staff/section.dart';

/// Lets somebody in who asked to join.
Future<void> approve(WidgetRef ref, AppUser person) =>
    ref.read(apiProvider).setUserStatus(person.id, UserStatus.active);

/// What to say once [person] is in.
String approvedWords(AppUser person) => '${person.firstName} approved';

/// Asks first, then says no to somebody who asked to join. There is no way to delete the account of
/// somebody else, so it stays, and nobody can use it.
Future<void> reject(BuildContext context, WidgetRef ref, AppUser person) async {
  final sure = await askFirst(
    context,
    title: 'Reject ${person.firstName}?',
    body: 'Their account will be blocked. You can still approve it later.',
    confirm: 'Reject',
    cancel: 'Cancel',
    danger: true,
  );
  if (!sure || !context.mounted) return;
  await attempt(
    context,
    () => ref.read(apiProvider).setUserStatus(person.id, UserStatus.blocked),
    done: '${person.firstName} rejected',
  );
}

/// Why somebody cannot use the app right now. Null when they can.
Tag? standingOf(AppUser person) => switch (person.status) {
  UserStatus.active => null,
  UserStatus.pending => const Tag('Pending', tone: Tone.warn),
  UserStatus.blocked => Tag(person.needsApproval ? 'Rejected' : 'Blocked', tone: Tone.bad),
};

/// People who asked to join, each with the decision right there.
class ApprovalsPanel extends ConsumerWidget {
  const ApprovalsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asking = ref.watch(askingProvider);
    return Unfold(
      child: asking.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: Gap.m),
              child: Section(
                'Approvals',
                child: LivingList(
                  items: asking,
                  idOf: (u) => u.id,
                  builder: (context, u) => _Ask(u),
                ),
              ),
            ),
    );
  }
}

class _Ask extends ConsumerWidget {
  const _Ask(this.person);

  final AppUser person;

  Future<void> _approve(BuildContext context, WidgetRef ref) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    await approve(ref, person);
    // The card is on its way out by now.
    if (!overlay.mounted) return;
    Toast.show(overlay.context, approvedWords(person), tone: Tone.good, on: overlay);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
    padding: const EdgeInsets.fromLTRB(0, 6, 0, 16),
    child: Column(
      children: [
        PanelRow(
          leading: rowFace(context, name: person.name, tint: person.tint),
          title: person.name,
          subtitle: person.role.label,
          onTap: () => context.push<void>(Paths.adminPerson(person.id)).ignore(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: DecisionButtons(
            small: true,
            onReject: () => reject(context, ref, person),
            onApprove: () => _approve(context, ref),
          ),
        ),
      ],
    ),
  );
}

/// The two answers to somebody who asked to join.
class DecisionButtons extends StatelessWidget {
  const DecisionButtons({
    super.key,
    this.small = false,
    required this.onReject,
    required this.onApprove,
  });

  final bool small;
  final Future<void> Function() onReject, onApprove;

  @override
  Widget build(BuildContext context) => ButtonRow(
    least: 200,
    buttons: [
      (
        1,
        CapsuleButton(
          label: 'Reject',
          tone: ButtonTone.soft,
          small: small,
          // The answer to the question may be no.
          celebrate: false,
          onPressed: onReject,
        ),
      ),
      (1, CapsuleButton(label: 'Approve', small: small, onPressed: onApprove)),
    ],
  );
}
