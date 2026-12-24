import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/leave_guard.dart';
import 'order_sheet.dart';

/// Lets the customer write to the pharmacy, then opens the conversation that starts.
Future<void> writeToUs(BuildContext context) async {
  final thread = await showAppSheet<ChatThread>(
    context,
    title: 'Write to us',
    tall: true,
    padding: EdgeInsets.zero,
    builder: (_) => const _TicketForm(),
  );
  if (thread != null && context.mounted) await context.push<void>(Paths.chat(thread.id));
}

class _TicketForm extends ConsumerStatefulWidget {
  const _TicketForm();

  @override
  ConsumerState<_TicketForm> createState() => _TicketFormState();
}

class _TicketFormState extends ConsumerState<_TicketForm> {
  final _form = GlobalKey<FormState>();
  final _words = TextEditingController();
  late String _topic = _orderId == null ? _topics[1] : _topics.first;

  /// Most questions are about the order that is on its way.
  late String? _orderId = ref.read(openOrdersProvider).firstOrNull?.id;
  String? _photo;

  /// The same four words the support team sorts by.
  static const _topics = ['Order', 'Payment', 'Delivery', 'Account'];

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void>? _send() => checkForm(_form) ? _open() : null;

  Future<void> _open() async {
    final words = _words.text.trim();
    final order = _topic == 'Account'
        ? null
        : ref.read(ordersProvider).where((o) => o.id == _orderId).firstOrNull;
    final thread = await ref
        .read(apiProvider)
        .openTicket(
          subject: _subject(words, order),
          text: words,
          topic: _topic,
          orderId: order?.id,
          photo: _photo,
        );
    if (mounted) Navigator.pop(context, thread);
  }

  /// The first sentence says what it is about, so nobody has to type a heading as well.
  String _subject(String words, Order? order) {
    final first = words.split(RegExp(r'[.!?\n]')).first.trim();
    if (first.isEmpty) return order == null ? _topic : '$_topic, ${order.number}';
    if (first.length <= 60) return first;
    final cut = first.substring(0, 60);
    final space = cut.lastIndexOf(' ');
    return '${space > 30 ? cut.substring(0, space) : cut}…';
  }

  Future<void> _addPhoto() async {
    final id = await Photos.pick(context, samples: false);
    if (id != null && mounted) setState(() => _photo = id);
  }

  Future<void> _chooseOrder() async {
    final order = await pickOrder(context);
    if (order != null && mounted) setState(() => _orderId = order.id);
  }

  @override
  Widget build(BuildContext context) {
    final hasOrders = ref.watch(ordersProvider.select((all) => all.isNotEmpty));
    final order = ref.row(Col.orders, _orderId);
    final now = ref.watch(clockProvider)();
    return LeaveGuard(
      fields: [_words],
      dirty: () => _words.text.trim().isNotEmpty || _photo != null,
      child: Form(
        key: _form,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                primary: true,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(Gap.page, Gap.xs, Gap.page, Gap.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ChoiceChips(
                      value: _topic,
                      wraps: true,
                      onChanged: (topic) => setState(() => _topic = topic),
                      options: [for (final t in _topics) Choice(t, t)],
                    ),
                    Unfold(
                      child: !hasOrders || _topic == 'Account'
                          ? null
                          : Padding(
                              key: const ValueKey('order'),
                              padding: const EdgeInsets.only(top: Gap.m),
                              child: Panel(
                                color: context.pal.sunken,
                                padding: EdgeInsets.zero,
                                child: Swap(
                                  child: order == null
                                      ? PanelRow(
                                          key: const ValueKey('none'),
                                          icon: Icons.shopping_bag_rounded,
                                          title: 'Which order?',
                                          subtitle: 'Leave it out if it is about none.',
                                          onTap: _chooseOrder,
                                        )
                                      : OrderRow(
                                          key: ValueKey(order.id),
                                          order: order,
                                          now: now,
                                          onTap: _chooseOrder,
                                          trailing: RoundButton(
                                            icon: Icons.close_rounded,
                                            label: 'Not about this order',
                                            color: Colors.transparent,
                                            onTap: () => setState(() => _orderId = null),
                                          ),
                                        ),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(height: Gap.m),
                    AppField(
                      label: 'What happened?',
                      controller: _words,
                      maxLines: 8,
                      maxLength: 1000,
                      capitalization: TextCapitalization.sentences,
                      validator: (words) => words!.trim().isEmpty && _photo == null
                          ? 'Write a few words, or add a photo.'
                          : null,
                    ),
                    const SizedBox(height: Gap.m),
                    Swap(
                      alignment: Alignment.centerLeft,
                      child: _photo == null
                          ? CapsuleButton(
                              key: const ValueKey('add'),
                              label: 'Add a photo',
                              icon: Icons.add_a_photo_rounded,
                              tone: ButtonTone.soft,
                              expand: false,
                              celebrate: false,
                              onPressed: _addPhoto,
                            )
                          : _Photo(
                              key: ValueKey(_photo),
                              id: _photo!,
                              onRemove: () => setState(() => _photo = null),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, 0),
              child: CapsuleButton(
                label: 'Send',
                icon: Icons.send_rounded,
                celebrate: false,
                onPressed: _send,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The photo that goes along, with a way to take it off again.
class _Photo extends StatelessWidget {
  const _Photo({super.key, required this.id, required this.onRemove});

  final String id;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 116,
    height: 140,
    child: Stack(
      children: [
        Positioned(
          left: 0,
          bottom: 0,
          child: Pressable(
            onTap: () => PhotoViewer.open(context, [id], 0),
            child: StoredPhoto(id, width: 96, height: 124, label: 'Your photo'),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          child: RoundButton(icon: Icons.close_rounded, label: 'Remove photo', onTap: onRemove),
        ),
      ],
    ),
  );
}
