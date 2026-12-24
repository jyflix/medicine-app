import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// What can be wrong, in the customer's words, with the topic the support team sorts it by
/// and a question that gets them what they need to know.
typedef _Problem = ({IconData icon, String title, String topic, String ask});

const _late = (
  icon: Icons.schedule_rounded,
  title: 'It is taking too long',
  topic: 'Delivery',
  ask: 'Is there anything we should know?',
);
const _change = (
  icon: Icons.edit_outlined,
  title: 'I need to change something',
  topic: 'Order',
  ask: 'What should be different?',
);
const _missing = (
  icon: Icons.inventory_2_outlined,
  title: 'Something is missing',
  topic: 'Order',
  ask: 'What was not in the bag?',
);
const _wrong = (
  icon: Icons.broken_image_outlined,
  title: 'Something is wrong or damaged',
  topic: 'Order',
  ask: 'What is wrong with it?',
);
const _never = (
  icon: Icons.location_off_outlined,
  title: 'It never came',
  topic: 'Delivery',
  ask: 'Where should it have gone?',
);
const _money = (
  icon: Icons.receipt_long_outlined,
  title: 'A question about the money',
  topic: 'Payment',
  ask: 'What does not add up?',
);
const _other = (
  icon: Icons.chat_bubble_outline_rounded,
  title: 'Something else',
  topic: 'Order',
  ask: 'What happened?',
);

List<_Problem> _problemsOf(Order order) => switch (order.status) {
  OrderStatus.delivered => const [_missing, _wrong, _never, _money, _other],
  OrderStatus.cancelled || OrderStatus.returned => const [_money, _other],
  _ => const [_late, _change, _money, _other],
};

/// Finds out what is wrong with [order] and starts a conversation about it. Goes back to the
/// one that is still open, if there is one.
Future<void> askForHelp(BuildContext context, Order order) async {
  final thread = await showAppSheet<String>(
    context,
    title: 'Help with ${order.number}',
    padding: EdgeInsets.zero,
    builder: (_) => _Help(order),
  );
  if (thread != null && context.mounted) await context.push<void>(Paths.chat(thread));
}

class _Help extends ConsumerStatefulWidget {
  const _Help(this.order);

  final Order order;

  @override
  ConsumerState<_Help> createState() => _HelpState();
}

class _HelpState extends ConsumerState<_Help> {
  final _form = GlobalKey<FormState>();
  final _words = TextEditingController();
  _Problem? _problem;
  String? _photo;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void>? _send() => checkForm(_form) ? _open(_problem!) : null;

  Future<void> _open(_Problem problem) async {
    final thread = await ref
        .read(apiProvider)
        .openTicket(
          subject: problem.title,
          text: _words.text.trim(),
          topic: problem.topic,
          orderId: widget.order.id,
          photo: _photo,
        );
    if (mounted) Navigator.pop(context, thread.id);
  }

  Future<void> _addPhoto() async {
    final id = await Photos.pick(context, samples: false);
    if (id != null && mounted) setState(() => _photo = id);
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Unfold(
      child: problem == null
          ? _Problems(
              key: const ValueKey('problems'),
              order: widget.order,
              onChosen: (p) => setState(() => _problem = p),
            )
          : Padding(
              key: const ValueKey('form'),
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(problem.title, style: context.text.titleLarge),
                    const SizedBox(height: Gap.m),
                    AppField(
                      label: problem.ask,
                      controller: _words,
                      maxLines: 6,
                      maxLength: 1000,
                      capitalization: TextCapitalization.sentences,
                      validator: (words) => words!.trim().isEmpty && _photo == null
                          ? 'Write a few words, or add a photo.'
                          : null,
                    ),
                    const SizedBox(height: Gap.m),
                    Unfold(
                      child: _photo == null
                          ? null
                          : Padding(
                              padding: const EdgeInsets.only(bottom: Gap.m),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: StoredPhoto(
                                  _photo!,
                                  width: 96,
                                  height: 124,
                                  label: 'Your photo',
                                ),
                              ),
                            ),
                    ),
                    CapsuleButton(
                      label: _photo == null ? 'Add a photo' : 'Take another photo',
                      icon: Icons.add_a_photo_outlined,
                      tone: ButtonTone.soft,
                      onPressed: () {
                        _addPhoto().ignore();
                      },
                    ),
                    const SizedBox(height: 10),
                    CapsuleButton(label: 'Send', celebrate: false, onPressed: _send),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Problems extends ConsumerWidget {
  const _Problems({super.key, required this.order, required this.onChosen});

  final Order order;
  final ValueChanged<_Problem> onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    final open = ref
        .watch(threadsProvider)
        .where(
          (t) =>
              t.kind == ThreadKind.support &&
              t.orderId == order.id &&
              t.status != TicketStatus.resolved,
        )
        .firstOrNull;
    return Column(
      children: [
        if (open != null)
          PanelRow(
            icon: Icons.forum_outlined,
            title: 'Go on with your question',
            subtitle: open.subject,
            onTap: () => Navigator.pop(context, open.id),
          ),
        for (final p in _problemsOf(order))
          PanelRow(icon: p.icon, title: p.title, onTap: () => onChosen(p)),
        if (shop.phone.isNotEmpty)
          PanelRow(
            icon: Icons.call_outlined,
            title: 'Call the pharmacy',
            onTap: () => Launch.call(context, shop.phone).ignore(),
          ),
      ],
    );
  }
}
