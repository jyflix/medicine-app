import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../counter/widgets/every_minute.dart';
import '../chats.dart';
import '../tickets.dart';
import 'swipe_card.dart';

/// One request for help in a list: who asks, about what, and how long they have waited.
/// Pushed to the right it is mine, pushed to the left it is solved.
class TicketCard extends ConsumerWidget {
  const TicketCard(this.ticket, {super.key});

  final ChatThread ticket;

  static const _fresh = 'Just now';

  bool get _solved => ticket.status == TicketStatus.resolved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, me = ref.watch(sessionProvider.select((s) => s?.userId));
    final asker = ref.row(Col.users, ticket.customerId), hand = TicketHand.of(context, ref);
    final since = ticket.waitingSince, last = ticket.last;
    final said = last == null
        ? ''
        : last.text.isEmpty
        ? 'Photo'
        : last.text.replaceAll('\n', ' ');
    final line = last?.senderId == me ? 'You: $said' : said;
    final card = EveryMinute(
      since: since,
      builder: (context, now) {
        final wait = _wait(now), tags = _tags(me), roomy = context.roomy;
        return Panel(
          padding: const EdgeInsets.all(14),
          onTap: () => context.push<void>(Paths.supportTicket(ticket.id)).ignore(),
          label: [
            ticket.customerName,
            ticket.subject,
            if (since == null || _solved || wait.label == _fresh)
              wait.label
            else
              'waiting ${wait.label}',
            for (final t in tags) t.label,
            line,
          ].join(', '),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (roomy) ...[
                Avatar(name: ticket.customerName, tint: asker?.tint ?? tintOf(ticket.customerId)),
                const SizedBox(width: Gap.m),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            ticket.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall,
                          ),
                        ),
                        if (roomy) ...[const SizedBox(width: Gap.s), wait],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ticket.subject,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium!.copyWith(color: pal.muted),
                    ),
                    const SizedBox(height: 10),
                    Wrap(spacing: 6, runSpacing: 6, children: [if (!roomy) wait, ...tags]),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
    return SwipeCard(
      toRight: ticket.agentId == me || _solved
          ? null
          : SwipeAction(
              label: 'Take it',
              icon: Icons.support_agent_rounded,
              color: pal.primary,
              ink: pal.onPrimary,
              onDone: () => hand.take(ticket),
            ),
      toLeft: _solved
          ? null
          : SwipeAction(
              label: 'Solved',
              icon: Icons.check_rounded,
              color: pal.good,
              ink: pal.surface,
              leaves: true,
              onDone: () => hand.solve(ticket),
            ),
      child: card,
    );
  }

  /// How long they have waited, or when it moved last.
  Tag _wait(DateTime now) {
    final since = ticket.waitingSince, last = ticket.last?.at ?? ticket.createdAt;
    if (_solved) {
      return Tag(dayLabel(last, now), tone: Tone.good, icon: Icons.check_rounded);
    }
    if (since == null) {
      final today = dayOf(last) == dayOf(now);
      return Tag(today ? agoLabel(last, now) : dayLabel(last, now), tone: Tone.plain);
    }
    final waited = now.difference(since);
    return Tag(
      waited.inMinutes < 1 ? _fresh : spanLabel(waited),
      tone: toneOfWaiting(waited),
      icon: Icons.schedule_rounded,
    );
  }

  List<Tag> _tags(String? me) {
    return [
      if (!_solved && ticket.priority == TicketPriority.high)
        const Tag('High priority', tone: Tone.bad, icon: Icons.priority_high_rounded),
      if (ticket.topic.isNotEmpty) Tag(ticket.topic, tone: Tone.plain),
      if (!_solved && ticket.agentId != null)
        Tag(
          ticket.agentId == me ? 'Yours' : 'With ${firstNameOf(ticket.agentName ?? '')}',
          icon: Icons.support_agent_rounded,
        ),
    ];
  }
}
