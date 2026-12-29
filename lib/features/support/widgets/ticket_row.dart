import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../tickets.dart';

/// Tickets as they stand on the page of a person or an order: what is not solved yet first.
List<ChatThread> unsolvedFirst(Iterable<ChatThread> tickets) => [
  ...tickets.where((t) => t.status != TicketStatus.resolved),
  ...tickets.where((t) => t.status == TicketStatus.resolved),
];

/// One ticket in a panel: what it is about, its day and how far it is.
class TicketRow extends StatelessWidget {
  const TicketRow(this.ticket, {super.key, required this.now, this.onTap});

  final ChatThread ticket;
  final DateTime now;

  /// Null opens the ticket.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = ticket, day = dayLabel(t.createdAt, now);
    final waitsForShop = t.isForPharmacist && t.status == TicketStatus.open;
    final state = waitsForShop ? 'Pharmacist' : t.status.atDesk;
    return PanelRow(
      title: t.subject,
      subtitle: context.roomy ? day : '$day, ${state.toLowerCase()}',
      trailing: !context.roomy
          ? null
          : Tag(
              state,
              tone: switch (t.status) {
                TicketStatus.open => waitsForShop ? null : Tone.warn,
                TicketStatus.waiting => null,
                TicketStatus.resolved => Tone.good,
              },
            ),
      onTap: onTap ?? () => context.push<void>(Paths.supportTicket(t.id)).ignore(),
    );
  }
}
