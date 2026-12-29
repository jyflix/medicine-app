import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/even_lines.dart';
import '../staff/people_facts.dart';
import '../staff/pulse.dart';
import '../staff/section.dart';
import '../staff/settle_up.dart';
import 'widgets/activity.dart';
import 'widgets/approval.dart';
import 'widgets/open_money.dart';
import 'widgets/person_access.dart';
import 'widgets/person_work.dart';
import 'widgets/role_words.dart';

/// One person: who they are, what they do here, and what an admin can do for or about them.
class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> with MinutePage {
  @override
  Widget build(BuildContext context) {
    final now = this.now, person = ref.row(Col.users, widget.id);
    if (person == null) {
      return AppPage(
        children: [
          EmptyState(
            art: const Spot(SpotKind.team),
            title: 'Account not found',
            body: 'It may have been deleted',
            action: 'All people',
            onAction: () => context.go(Paths.adminPeople),
          ),
        ],
      );
    }
    final isMe = person.id == ref.watch(sessionProvider)?.userId;
    final facts = ref.watch(personFactsProvider((person.id, now)))!;
    return AppPage(
      title: person.name,
      actions: [
        // Below, calling makes way for what has to be decided first.
        if (!isMe && person.status != UserStatus.active)
          RoundButton(
            icon: Icons.call_outlined,
            label: 'Call ${person.firstName}',
            onTap: () => Launch.call(context, person.phone),
          ),
      ],
      bottom: isMe ? null : _next(person),
      children: [
        _Header(person, isMe: isMe),
        if (person.status != UserStatus.pending) ...[
          if (person.role == Role.customer) CustomerPart(person, facts: facts, now: now),
          if (person.role == Role.rider) RiderPart(person, facts: facts, now: now),
        ],
        if (person.status == UserStatus.pending) _BeforeApproval(person),
        AccountPart(person, isMe: isMe),
        if (ActivityPanel.isUseful(ref, person.id))
          Section('Activity', child: ActivityPanel(person.id, now: now)),
      ],
    );
  }

  /// What to do next, always in the same place.
  Widget _next(AppUser person) => switch (person.status) {
    // Somebody who was rejected has never been let in, so this is not "unblock".
    UserStatus.blocked when person.needsApproval => CapsuleButton(
      label: 'Approve',
      onPressed: () => _approve(person),
    ),
    UserStatus.pending => DecisionButtons(
      onReject: () => reject(context, ref, person),
      onApprove: () => _approve(person),
    ),
    // The money first. Unblocking is a row further down then.
    UserStatus.blocked when !ref.watch(openMoneyProvider(person.id)).isEven => CapsuleButton(
      label: 'Settle up',
      icon: Icons.swap_horiz_rounded,
      celebrate: false,
      onPressed: () => settleUp(context, person),
    ),
    UserStatus.blocked => CapsuleButton(
      label: 'Unblock ${person.firstName}',
      icon: Icons.lock_open_rounded,
      onPressed: () async {
        await ref.read(apiProvider).setUserStatus(person.id, UserStatus.active);
        if (!mounted) return;
        Toast.show(context, unblockedWords(person), tone: Tone.good);
      },
    ),
    UserStatus.active => CapsuleButton(
      label: 'Call ${person.firstName}',
      icon: Icons.call_rounded,
      onPressed: () => Launch.call(context, person.phone).ignore(),
    ),
  };

  Future<void> _approve(AppUser person) async {
    await approve(ref, person);
    if (!mounted) return;
    Toast.show(context, approvedWords(person), tone: Tone.good);
  }
}

/// Face, role and phone number. The name is the title of the page.
class _Header extends StatelessWidget {
  const _Header(this.person, {required this.isMe});

  final AppUser person;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final online = person.isActive ? person.rider?.online : null;
    final tags = [
      ?standingOf(person),
      if (online != null)
        Tag(online ? 'On duty' : 'Off duty', tone: online ? Tone.good : Tone.plain),
      if (isMe) const Tag('You'),
    ];
    final face = Springy(
      from: 0.7,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, t, child) => Transform.scale(scale: t, child: child),
      child: ExcludeSemantics(
        child: Avatar(name: person.name, tint: person.tint, size: 76, online: online),
      ),
    );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(person.role.label, style: context.text.titleLarge),
        const SizedBox(height: 2),
        Text(
          phoneLabel(person.phone),
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: Gap.s),
          Wrap(spacing: Gap.s, runSpacing: Gap.xs, children: tags),
        ],
      ],
    );
    return context.roomy
        ? Row(
            spacing: Gap.l,
            children: [
              face,
              Expanded(child: facts),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.m,
            children: [face, facts],
          );
  }
}

/// What somebody will be able to see and do, for the one who decides.
class _BeforeApproval extends StatelessWidget {
  const _BeforeApproval(this.person);

  final AppUser person;

  @override
  Widget build(BuildContext context) => Panel(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 14,
      children: [
        if (context.roomy) const IconWell(Icons.shield_outlined),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.xs,
            children: [
              Text('Approve only people you know', style: context.text.titleMedium),
              EvenLines(child: Text(accessOf(person.role), style: context.text.bodySmall)),
            ],
          ),
        ),
      ],
    ),
  );
}
