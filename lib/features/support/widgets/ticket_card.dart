import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/desk_views.dart';
import '../../staff/minute_builder.dart';
import '../chats.dart';
import '../tickets.dart';
import 'swipe_card.dart';

/// One request for help in a list: who asks, about what, what was said last, and how long they
/// have waited. Pushed to the right it is mine, pushed to the left it is solved.
class TicketCard extends ConsumerWidget {
  const TicketCard(this.ticket, {super.key});

  final ChatThread ticket;

  bool get _solved => ticket.status == TicketStatus.resolved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, person = ref.watch(meProvider), me = person?.id;
    final hand = TicketHand.of(context, ref), role = ref.watch(roleProvider) ?? Role.support;
    final since = ticket.waitingSince, said = _said(me);
    final urgent = !_solved && ticket.priority == TicketPriority.high;
    final whose = _solved || ticket.agentId == null
        ? null
        : ticket.agentId == me
        ? 'Yours'
        : 'With ${firstNameOf(ticket.agentName ?? '')}';
    return SwipeCard(
      toRight: ticket.agentId == me || _solved || person == null || !ticket.isFor(person)
          ? null
          : SwipeAction(
              label: 'Assign to me',
              icon: Icons.support_agent_rounded,
              color: pal.primary,
              ink: pal.onPrimary,
              onDone: () => hand.take(ticket),
            ),
      toLeft: _solved
          ? null
          : SwipeAction(
              label: 'Solve',
              icon: Icons.check_rounded,
              color: pal.good,
              ink: pal.surface,
              leaves: true,
              onDone: () => hand.solve(ticket),
            ),
      child: MinuteBuilder(
        since: since,
        builder: (context, now) => Panel(
          padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
          onTap: () => context.push<void>(ticketPath(role, ticket.id)).ignore(),
          label: [
            ticket.customerName,
            ticket.subject,
            _spoken(now),
            if (urgent) 'Urgent',
            ?whose,
            said,
          ].join(', '),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (context.roomy) ...[TicketFace(ticket, size: 48), const SizedBox(width: 14)],
              Expanded(
                child: _Words(
                  name: ticket.customerName,
                  subject: ticket.subject,
                  said: said,
                  time: _time(context, now),
                  tags: [
                    if (urgent)
                      const Tag('Urgent', tone: Tone.bad, icon: Icons.priority_high_rounded),
                    if (whose != null) Tag(whose, icon: Icons.support_agent_rounded),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The last message in one line, and whose it was if it was one of ours.
  String _said(String? me) {
    final last = ticket.last;
    if (last == null) return '';
    final words = last.text.isEmpty ? 'Photo' : last.text.replaceAll('\n', ' ');
    if (last.senderId == ticket.customerId) return words;
    return '${last.senderId == me ? 'You' : firstNameOf(last.senderName)}: $words';
  }

  /// How long they have waited. Somebody who does not wait has no clock running: there it is when
  /// the last message came.
  Widget _time(BuildContext context, DateTime now) {
    final since = ticket.waitingSince;
    if (_solved || since == null) {
      return Text(_moved(now), style: context.text.labelMedium!.copyWith(color: context.pal.muted));
    }
    final waited = now.difference(since);
    return Tag(
      waited.inMinutes < 1 ? 'Now' : spanLabel(waited),
      tone: toneOfWaiting(waited),
      icon: Icons.schedule_rounded,
    );
  }

  String _spoken(DateTime now) {
    final since = ticket.waitingSince;
    return _solved || since == null
        ? _moved(now)
        : 'waiting for ${spanLabel(now.difference(since))}';
  }

  String _moved(DateTime now) {
    final last = ticket.last?.at ?? ticket.createdAt;
    return dayOf(last) == dayOf(now) ? agoLabel(last, now) : dayLabel(last, now);
  }
}

/// The lines of a card, the name on top.
class _Words extends StatelessWidget {
  const _Words({
    required this.name,
    required this.subject,
    required this.said,
    required this.time,
    required this.tags,
  });

  final String name, subject, said;
  final Widget time;
  final List<Widget> tags;

  @override
  Widget build(BuildContext context) {
    final roomy = context.roomy, below = [if (!roomy) time, ...tags];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          // As high as a tag, so that every name stands at the same height.
          constraints: const BoxConstraints(minHeight: 26),
          child: Row(
            spacing: Gap.s,
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleMedium,
                ),
              ),
              if (roomy) time,
            ],
          ),
        ),
        const SizedBox(height: 1),
        Text(subject, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
        const SizedBox(height: 1),
        Text(said, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
        if (below.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 6, runSpacing: 6, children: below),
          ),
      ],
    );
  }
}
