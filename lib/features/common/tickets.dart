import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';

/// The customer's requests to the pharmacy: those still open first, then the latest.
final ticketsProvider = Provider<List<ChatThread>>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  final mine = ref
      .watch(threadsProvider)
      .where((t) => t.kind == ThreadKind.support && t.customerId == me)
      .toList();
  return [
    ...mine.where((t) => t.status != TicketStatus.resolved),
    ...mine.where((t) => t.status == TicketStatus.resolved),
  ];
});

/// Answers in those requests that nobody has read yet.
final unreadHelpProvider = Provider<int>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  if (me == null) return 0;
  return ref.watch(ticketsProvider).fold(0, (sum, t) => sum + t.unreadFor(me));
});

/// A ticket's state in the customer's words. Staff see the other side of it.
extension TicketWords on ChatThread {
  ({String label, IconData icon}) get state {
    final agent = agentName?.split(' ').first;
    return switch (status) {
      TicketStatus.resolved => (label: 'Solved', icon: Icons.check_rounded),
      TicketStatus.waiting => (
        label: agent == null ? 'Replied' : '$agent replied',
        icon: Icons.reply_rounded,
      ),
      TicketStatus.open => (
        label: agent == null ? 'Received' : 'With $agent',
        icon: agent == null ? Icons.schedule_rounded : Icons.support_agent_rounded,
      ),
    };
  }
}
