import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/button_row.dart';
import '../common/every_minute.dart';
import '../common/help_sheet.dart';
import '../common/open_hours.dart';
import '../common/tickets.dart';
import 'widgets/folds.dart';
import 'widgets/questions.dart';

/// Ways to reach the pharmacy, what has been asked before, and answers to common questions.
class HelpScreen extends ConsumerWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.row(Col.settings, 'shop');
    if (shop == null) return const AppPage(title: 'Help');
    final tickets = ref.watch(ticketsProvider);
    return AppPage(
      title: 'Help',
      bottom: CapsuleButton(
        label: 'Chat with us',
        icon: Icons.chat_bubble_rounded,
        celebrate: false,
        onPressed: () => askForHelp(context).ignore(),
      ),
      children: [
        const _Emergency(),
        // Most people who come here have one, and it is what they want to ask about.
        if (ref.watch(openOrdersProvider) case final open when open.isNotEmpty) _Orders(open),
        EveryMinute(
          read: minuteOf,
          builder: (context, now) => _Pharmacy(shop: shop, now: now),
        ),
        if (tickets.isNotEmpty) _Tickets(tickets),
        const SectionTitle('FAQs'),
        Folds(commonQuestions(shop, onThisPhone: ref.watch(backendProvider).isDemo)),
      ],
    );
  }
}

/// Comes first, because someone who needs it is not going to look for it.
class _Emergency extends StatelessWidget {
  const _Emergency();

  /// Ambulance, police and fire brigade in India.
  static const _number = '112';

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      color: pal.badSoft,
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      label: 'Emergency, call $_number',
      onTap: () => Launch.call(context, _number).ignore(),
      child: Row(
        spacing: 14,
        children: [
          if (context.roomy)
            IconWell(Icons.emergency_rounded, color: pal.surface, ink: pal.bad, size: 46),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Emergency', style: context.text.titleLarge!.copyWith(color: pal.bad)),
                Text('Call $_number', style: context.text.bodyMedium),
              ],
            ),
          ),
          IconWell(Icons.call_rounded, color: pal.bad, ink: pal.badSoft, size: 48),
        ],
      ),
    );
  }
}

/// The orders that are on their way, each with its own way to ask.
class _Orders extends StatelessWidget {
  const _Orders(this.open);

  final List<Order> open;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final order in open)
        PanelRow(
          leading: order.lines.isEmpty ? null : MedicineArt.line(order.lines.first, size: 46),
          title: 'Help with ${order.number}',
          subtitle: order.status.labelFor(order),
          onTap: () => askForHelp(context, order: order).ignore(),
        ),
    ],
  );
}

class _Pharmacy extends StatelessWidget {
  const _Pharmacy({required this.shop, required this.now});

  final ShopSettings shop;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final open = shop.openOn(now);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(shop.name, style: context.text.titleLarge),
          const SizedBox(height: Gap.s),
          Tag(
            open ? openWords(shop, now) : closedWords(shop, now),
            tone: open ? Tone.good : Tone.warn,
            icon: open ? Icons.schedule_rounded : Icons.bedtime_rounded,
          ),
          if (daysOffWords(shop, now) case final words?) ...[
            const SizedBox(height: Gap.s),
            Text(words, style: context.text.bodySmall),
          ],
          const SizedBox(height: Gap.l),
          ButtonRow(
            least: 200,
            buttons: [
              if (shop.phone.isNotEmpty)
                (
                  4,
                  _way('Call', Icons.call_rounded, () => Launch.call(context, shop.phone).ignore()),
                ),
              if (shop.whatsapp.isNotEmpty)
                (
                  5,
                  _way(
                    'WhatsApp',
                    Icons.chat_rounded,
                    () => Launch.whatsapp(
                      context,
                      shop.whatsapp,
                      text: 'Hello ${shop.name}, ',
                    ).ignore(),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _way(String label, IconData icon, VoidCallback onPressed) => CapsuleButton(
    label: label,
    icon: icon,
    tone: ButtonTone.soft,
    small: true,
    onPressed: onPressed,
  );
}

/// What the customer asked before, open ones first.
class _Tickets extends ConsumerStatefulWidget {
  const _Tickets(this.all);

  final List<ChatThread> all;

  @override
  ConsumerState<_Tickets> createState() => _TicketsState();
}

class _TicketsState extends ConsumerState<_Tickets> {
  bool _everything = false;

  /// Old ones stay out of the way until somebody asks for them.
  static const _few = 3;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider)?.userId ?? '';
    final now = ref.watch(clockProvider)();
    final all = widget.all;
    final open = all.where((t) => t.status != TicketStatus.resolved || t.unreadFor(me) > 0).length;
    final first = open > _few ? open : _few;
    final shown = _everything ? all : all.take(first).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          'Your requests',
          action: all.length <= first
              ? null
              : _everything
              ? 'See less'
              : 'See all',
          onAction: () => setState(() => _everything = !_everything),
        ),
        const SizedBox(height: Gap.m),
        Stretch(
          child: PanelGroup(
            children: [
              for (final t in shown) _TicketRow(ticket: t, unread: t.unreadFor(me), now: now),
            ],
          ),
        ),
      ],
    );
  }
}

class _TicketRow extends StatelessWidget {
  const _TicketRow({required this.ticket, required this.unread, required this.now});

  final ChatThread ticket;
  final int unread;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (:label, :icon) = ticket.state;
    final solved = ticket.status == TicketStatus.resolved;
    return PanelRow(
      leading: IconWell(
        icon,
        color: solved ? pal.goodSoft : pal.soft,
        ink: solved ? pal.good : pal.onSoft,
      ),
      title: ticket.subject,
      subtitle: '$label, ${midSentence(dayLabel(ticket.updatedAt, now))}',
      trailing: unread == 0
          ? null
          : Semantics(
              label: '$unread new',
              excludeSemantics: true,
              child: Tag('$unread', color: pal.accent, ink: pal.onAccent),
            ),
      onTap: () => context.push<void>(Paths.chat(ticket.id)).ignore(),
    );
  }
}
