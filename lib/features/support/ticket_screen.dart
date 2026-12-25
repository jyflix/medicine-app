import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/desk_views.dart';
import 'chat_view.dart';
import 'chats.dart';
import 'tickets.dart';
import 'widgets/chat_bar.dart';
import 'widgets/help_panel.dart';

/// One request for help: the conversation, and everything needed to help without leaving it.
/// Support works here, and so do the admins of a pharmacy that has nobody for support.
class TicketScreen extends ConsumerWidget {
  const TicketScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticket = ref.watch(threadProvider(id)), me = ref.watch(meProvider);
    if (me == null) return Scaffold(backgroundColor: context.pal.bg);
    if (ticket == null) {
      return AppPage(
        children: [
          EmptyState(
            art: const Spot(SpotKind.messages),
            title: 'This ticket is gone',
            body: 'The customer may have closed the account.',
            action: me.role == Role.support ? 'See all tickets' : 'Go to the overview',
            onAction: () => context.go(Paths.homeOf(me.role)),
          ),
        ],
      );
    }
    final asker = ref.row(Col.users, ticket.customerId);
    final solved = ticket.status == TicketStatus.resolved;
    final name = firstNameOf(ticket.customerName), phone = asker?.phone ?? '';
    final next = nextTicket(
      ref.watch(ticketsByStatusProvider)[TicketStatus.open]!,
      after: id,
      me: me.id,
    );
    // Once they have an answer, somebody else waits longer.
    final done = solved || ticket.last?.senderId != ticket.customerId;
    return Scaffold(
      backgroundColor: context.pal.bg,
      // The conversation makes room for the keyboard.
      resizeToAvoidBottomInset: false,
      // From the bottom up, so that the bar covers whatever passes below it.
      body: Column(
        verticalDirection: VerticalDirection.up,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ChatView(
              key: ValueKey(id),
              threadId: id,
              header: (suggest) => HelpPanel(ticket, suggest: suggest),
              next: !done || next == null
                  ? null
                  : (
                      label: 'Next: ${firstNameOf(next.customerName)}',
                      onTap: () => context.pushReplacement(ticketPath(me.role, next.id)),
                    ),
            ),
          ),
          ChatBar(
            title: ticket.customerName,
            short: name,
            subtitle: ticket.subject,
            face: TicketFace(ticket, size: 42),
            onTitle: asker == null
                ? null
                : () => context.push<void>(personPath(me.role, asker.id)).ignore(),
            titleHint: 'Opens the account',
            actions: [
              if (phone.isNotEmpty)
                RoundButton(
                  icon: Icons.call_outlined,
                  label: 'Call $name',
                  onTap: () => Launch.call(context, phone),
                ),
              RoundButton(
                icon: solved ? Icons.replay_rounded : Icons.check_rounded,
                label: solved ? 'Open it again' : 'Mark as solved',
                color: solved ? null : context.pal.good,
                ink: solved ? null : context.pal.surface,
                onTap: () {
                  final hand = TicketHand.of(context, ref);
                  // The conversation shows it, with the way back.
                  solved ? hand.reopen(ticket, quiet: true) : hand.solve(ticket, quiet: true);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
