import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/moving_list.dart';
import 'tickets.dart';
import 'widgets/ticket_card.dart';

/// The desk: who waits for an answer, the most pressing one first. It is the home of support,
/// and a page of its own for admins.
class TicketInboxScreen extends ConsumerStatefulWidget {
  const TicketInboxScreen({super.key});

  @override
  ConsumerState<TicketInboxScreen> createState() => _TicketInboxScreenState();
}

class _TicketInboxScreenState extends ConsumerState<TicketInboxScreen> {
  final _scroll = ScrollController(), _search = TextEditingController();
  TicketStatus _tab = TicketStatus.open;

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _show(TicketStatus tab) {
    setState(() => _tab = tab);
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final by = ref.watch(ticketsByStatusProvider), words = _search.text.trim();
    final role = ref.watch(roleProvider);
    // An admin can answer them, so there they are among the others.
    final passedOn = role == Role.support
        ? ref.watch(atThePharmacistProvider)
        : const <ChatThread>[];
    return AppPage(
      controller: _scroll,
      title: 'Tickets',
      actions: [
        if (role == Role.support)
          RoundButton(
            icon: Icons.notifications_none_rounded,
            label: 'Notifications',
            badge: ref.watch(unreadNoticesProvider),
            onTap: () => context.push<void>(Paths.notices).ignore(),
          ),
      ],
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: context.roomy ? 'Search tickets' : 'Search',
              heroTag: null,
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        if (words.isNotEmpty)
          ..._found(findTickets(ref.watch(deskProvider), words))
        else ...[
          PinnedHeaderSliver(
            child: ColoredBox(
              color: context.pal.bg,
              child: LayoutBuilder(
                builder: (context, box) => Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: pageInset(box.maxWidth),
                    vertical: Gap.m,
                  ),
                  child: CapsuleTabs<TicketStatus>(
                    options: [
                      for (final status in TicketStatus.values)
                        Choice(
                          status,
                          status.atDesk,
                          // Only of these it matters how many are left.
                          badge: status == TicketStatus.open ? by[status]!.length : null,
                        ),
                    ],
                    value: _tab,
                    onChanged: _show,
                  ),
                ),
              ),
            ),
          ),
          PageSliver(
            key: ValueKey(_tab),
            top: Gap.xs,
            child: MovingList(
              items: by[_tab]!,
              idOf: (t) => t.id,
              builder: (context, t) => TicketCard(t),
            ),
          ),
          if (by[_tab]!.isEmpty) SliverToBoxAdapter(child: Arrive(child: _nothing(by))),
          if (_tab == TicketStatus.open && passedOn.isNotEmpty) ...[
            const PageSliver(
              top: Gap.xl,
              bottom: Gap.m,
              child: SliverToBoxAdapter(child: SectionTitle('With pharmacist')),
            ),
            PageSliver(
              top: 0,
              child: MovingList(
                items: passedOn,
                idOf: (t) => t.id,
                // One that was just handed over is still on its way out of the list above, and
                // a face can only fly from one place.
                builder: (context, t) => HeroMode(enabled: false, child: TicketCard(t)),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _nothing(Map<TicketStatus, List<ChatThread>> by) => switch (_tab) {
    TicketStatus.open => const EmptyState(
      art: Spot(SpotKind.allDone),
      title: 'All caught up',
      body: 'New tickets appear here',
    ),
    TicketStatus.waiting => EmptyState(
      art: const Spot(SpotKind.waiting),
      title: 'No answered tickets',
      action: by[TicketStatus.open]!.isEmpty ? null : 'Open tickets',
      onAction: () => _show(TicketStatus.open),
    ),
    TicketStatus.resolved => const EmptyState(
      art: Spot(SpotKind.messages),
      title: 'No solved tickets',
      body: 'Swipe a ticket left to solve it',
    ),
  };

  List<Widget> _found(List<ChatThread> tickets) => [
    PageSliver(
      top: Gap.l,
      bottom: Gap.m,
      child: SliverToBoxAdapter(
        child: tickets.isEmpty
            ? const EmptyState(
                art: Spot(SpotKind.search),
                title: 'No results',
                body: 'Try a name or an order number',
              )
            : SectionTitle(count(tickets.length, 'ticket')),
      ),
    ),
    PageSliver(
      top: 0,
      child: SliverList.separated(
        itemCount: tickets.length,
        separatorBuilder: (_, _) => const SizedBox(height: Gap.m),
        itemBuilder: (_, i) => TicketCard(key: ValueKey(tickets[i].id), tickets[i]),
      ),
    ),
  ];
}
