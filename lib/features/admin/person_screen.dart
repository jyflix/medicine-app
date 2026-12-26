import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/button_row.dart';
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

class _PersonScreenState extends ConsumerState<PersonScreen> with EveryMinute {
  @override
  Widget build(BuildContext context) {
    final now = this.now, person = ref.row(Col.users, widget.id);
    if (person == null) {
      return AppPage(
        children: [
          EmptyState(
            art: const Spot(SpotKind.team),
            title: 'This account is gone',
            body: 'It was deleted, or it never existed.',
            action: 'See all people',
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
        if (person.status == UserStatus.pending)
          Panel(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.m,
              children: [
                Icon(Icons.shield_outlined, color: context.pal.primaryText),
                Expanded(child: Text('${accessOf(person.role)} Approve only people you know.')),
              ],
            ),
          ),
        if (!isMe) AccessPart(person),
        if (ActivityPanel.isUseful(ref, person.id))
          Section('Recent activity', child: ActivityPanel(person.id, now: now)),
      ],
    );
  }

  /// What to do next, always in the same place.
  Widget _next(AppUser person) => switch (person.status) {
    // Somebody who was turned down has never been let in, so this is not "unblock".
    UserStatus.blocked when person.needsApproval => _approval(person),
    UserStatus.pending => ButtonRow(
      least: 236,
      buttons: [
        (
          1,
          CapsuleButton(
            label: 'Turn down',
            tone: ButtonTone.soft,
            // The answer to the question may be no.
            celebrate: false,
            onPressed: () => _turnDown(person),
          ),
        ),
        (1, _approval(person)),
      ],
    ),
    // The money first. Unblocking is a row further down then.
    UserStatus.blocked when !ref.watch(openMoneyProvider(person.id)).isEven => CapsuleButton(
      label: 'Settle up with ${person.firstName}',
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

  Widget _approval(AppUser person) => CapsuleButton(
    label: 'Approve',
    onPressed: () async {
      await approve(ref, person);
      if (!mounted) return;
      Toast.show(context, '${person.firstName} can start now', tone: Tone.good);
    },
  );

  /// There is no way to delete somebody's account, so a no means that it stays blocked.
  Future<void> _turnDown(AppUser person) async {
    final sure = await askFirst(
      context,
      title: 'Turn ${person.firstName} down?',
      body:
          '${person.name} is told that the account is blocked. You can change your mind on this '
          'page at any time.',
      confirm: 'Turn down',
      cancel: 'Keep waiting',
      danger: true,
    );
    if (!sure || !mounted) return;
    await attempt(
      context,
      () => ref.read(apiProvider).setUserStatus(person.id, UserStatus.blocked),
      done: '${person.firstName} was turned down',
    );
  }
}

/// Face, role and standing. The name is the title of the page.
class _Header extends StatelessWidget {
  const _Header(this.person, {required this.isMe});

  final AppUser person;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final rider = person.rider;
    final quiet = context.text.bodyMedium!.copyWith(color: context.pal.muted);
    final face = Springy(
      from: 0.7,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, t, child) => Transform.scale(scale: t, child: child),
      child: ExcludeSemantics(
        child: Avatar(
          name: person.name,
          tint: person.tint,
          size: 84,
          online: person.isActive ? rider?.online : null,
        ),
      ),
    );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(person.role.label, style: context.text.titleLarge),
        const SizedBox(height: Gap.s),
        Wrap(
          spacing: Gap.s,
          runSpacing: Gap.xs,
          children: [
            switch (person.status) {
              UserStatus.active => const Tag('Active', tone: Tone.good, icon: Icons.check_rounded),
              UserStatus.pending => const Tag(
                'Waiting for approval',
                tone: Tone.warn,
                icon: Icons.hourglass_top_rounded,
              ),
              UserStatus.blocked => const Tag('Blocked', tone: Tone.bad, icon: Icons.block_rounded),
            },
            if (isMe) const Tag('You'),
            if (rider != null && person.isActive)
              Tag(rider.online ? 'On duty' : 'Off duty', tone: Tone.plain),
          ],
        ),
        const SizedBox(height: Gap.s),
        Text(phoneLabel(person.phone), style: quiet),
        if (person.email case final email? when email.isNotEmpty)
          // Broken over two lines it could not be read out.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(email, style: quiet),
          ),
        Text(
          [
            sinceOf(person),
            if (rider != null) vehicleOf(rider),
            if (rider != null && rider.licenceNo.isNotEmpty) 'Licence ${rider.licenceNo}',
          ].join('\n'),
          style: quiet,
        ),
      ],
    );
    if (!context.roomy) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.m,
        children: [face, facts],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.l,
      children: [
        face,
        Expanded(child: facts),
      ],
    );
  }
}
