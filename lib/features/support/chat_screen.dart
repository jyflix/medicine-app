import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'chat_view.dart';
import 'chats.dart';
import 'ticket_screen.dart';
import 'widgets/chat_bar.dart';
import 'widgets/order_strip.dart';

/// A conversation for every role: with the pharmacy and the rider about an order, or with
/// support about a request.
class ChatScreen extends ConsumerWidget {
  const ChatScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thread = ref.row(Col.threads, id), me = ref.watch(meProvider);
    if (me == null) return Scaffold(backgroundColor: context.pal.bg);
    if (thread == null) return _Closed(me.role);
    // Whoever helps with it has more to do there than to write.
    final helps = me.role == Role.support || me.role == Role.admin;
    if (helps && thread.kind == ThreadKind.support) return TicketScreen(id: id);
    final order = ref.row(Col.orders, thread.orderId);
    final customer = ref.row(Col.users, thread.customerId);
    final face = faceOf(
      thread,
      me: me,
      shop: ref.watch(shopProvider),
      order: order,
      customer: customer,
    );
    final person = switch (me.role) {
      _ when thread.customerId == me.id => null,
      Role.support => Paths.supportPerson(thread.customerId),
      Role.admin => Paths.adminPerson(thread.customerId),
      _ => null,
    };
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
              threadId: id,
              header: order == null
                  ? null
                  : (_) => LayoutBuilder(
                      builder: (context, box) {
                        final side = pageInset(box.maxWidth);
                        return Padding(
                          padding: EdgeInsets.fromLTRB(side, Gap.xs, side, Gap.m),
                          child: OrderStrip(
                            order,
                            role: me.role,
                            numbered:
                                thread.kind == ThreadKind.support || thread.customerId != me.id,
                          ),
                        );
                      },
                    ),
            ),
          ),
          ChatBar(
            title: face.title,
            short: face.short,
            subtitle: face.subtitle,
            face: _Face(thread, order: order, me: me, customer: customer),
            onTitle: person == null || customer == null
                ? null
                : () => context.push<void>(person).ignore(),
            titleHint: 'Opens the account',
            actions: [
              if (face.call case final who?)
                RoundButton(
                  icon: Icons.call_outlined,
                  label: 'Call ${who.id.isEmpty ? 'the pharmacy' : firstNameOf(who.name)}',
                  onTap: () => Launch.call(context, who.phone),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Whoever is on the other side: a person, or the pharmacy.
class _Face extends StatelessWidget {
  const _Face(this.thread, {required this.order, required this.me, required this.customer});

  final ChatThread thread;
  final Order? order;
  final AppUser me;
  final AppUser? customer;

  static const _size = 42.0;

  @override
  Widget build(BuildContext context) {
    final rider = order?.rider;
    final riding = order?.status == OrderStatus.pickedUp || order?.status == OrderStatus.arrived;
    if (thread.customerId != me.id) {
      return Avatar(
        name: thread.customerName,
        tint: customer?.tint ?? tintOf(thread.customerId),
        size: _size,
      );
    }
    if (thread.kind == ThreadKind.order) {
      return riding && rider != null
          ? Avatar(name: rider.name, tint: tintOf(rider.id), size: _size)
          : const RoleIcon(Role.shopkeeper, size: _size);
    }
    return thread.agentName == null
        ? const RoleIcon(Role.support, size: _size)
        : Avatar(name: thread.agentName!, tint: tintOf(thread.agentId!), size: _size);
  }
}

/// A conversation that is over, or that belongs to somebody else.
class _Closed extends StatelessWidget {
  const _Closed(this.role);

  final Role role;

  @override
  Widget build(BuildContext context) => AppPage(
    children: [
      EmptyState(
        art: const Spot(SpotKind.messages),
        title: 'This conversation is closed',
        body: role == Role.rider
            ? 'You can write to a customer while you have their order.'
            : 'It is no longer on this phone.',
        action: 'Go back',
        onAction: () => context.canPop() ? context.pop() : context.go(Paths.homeOf(role)),
      ),
    ],
  );
}
