import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../admin/widgets/tiles.dart';
import '../counter/widgets/moving_list.dart';
import 'tickets.dart';
import 'widgets/ticket_card.dart';

/// The desk of support: who waits for an answer, the most pressing one first.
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
    final waiting = by[TicketStatus.open]!.length;
    return AppPage(
      controller: _scroll,
      title: 'Tickets',
      subtitle: waiting == 0
          ? 'Nobody is waiting'
          : '${count(waiting, 'person', 'people')} waiting',
      actions: [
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
              hint: context.roomy ? 'Name, order number or words' : 'Search',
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
                      Choice(TicketStatus.open, 'Open', badge: waiting),
                      Choice(
                        TicketStatus.waiting,
                        'Waiting',
                        badge: by[TicketStatus.waiting]!.length,
                      ),
                      Choice(
                        TicketStatus.resolved,
                        'Resolved',
                        badge: by[TicketStatus.resolved]!.length,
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
          const PageSliver(
            top: Gap.m,
            child: SliverToBoxAdapter(child: _Today()),
          ),
        ],
      ],
    );
  }

  Widget _nothing(Map<TicketStatus, List<ChatThread>> by) => switch (_tab) {
    TicketStatus.open => const EmptyState(
      art: Spot(SpotKind.allDone),
      title: 'Everybody has an answer',
      body: 'New questions show up here by themselves.',
    ),
    TicketStatus.waiting => EmptyState(
      art: const Spot(SpotKind.waiting),
      title: 'No answers to wait for',
      body: 'After you have answered, tickets wait here for the customer.',
      action: by[TicketStatus.open]!.isEmpty ? null : 'Go to the open ones',
      onAction: () => _show(TicketStatus.open),
    ),
    TicketStatus.resolved => const EmptyState(
      art: Spot(SpotKind.messages),
      title: 'Nothing solved yet',
      body: 'Push a ticket to the left when it is solved.',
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
                title: 'No ticket matches that',
                body: 'Try a name, an order number, or a word they used.',
              )
            : Text(count(tickets.length, 'ticket'), style: context.text.titleLarge),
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

/// What I have done today. It comes after the people who wait.
class _Today extends ConsumerWidget {
  const _Today();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(supportDayProvider), first = day.firstReply;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Your day'),
        const SizedBox(height: Gap.m),
        TileGrid(
          tiles: [
            StatTile(
              label: 'Answered',
              icon: Icons.forum_rounded,
              figure: RollingNumber(value: day.answered, style: StatTile.figureStyle),
              note: day.answered == 1 ? 'ticket today' : 'tickets today',
            ),
            StatTile(
              label: 'First reply',
              icon: Icons.timer_rounded,
              value: first == null ? '-' : spanLabel(first),
              note: first == null ? 'None yet today' : 'on average',
            ),
          ],
        ),
      ],
    );
  }
}
