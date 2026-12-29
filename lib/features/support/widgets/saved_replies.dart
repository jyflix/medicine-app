import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/refund_sheet.dart' show GivenBack;
import '../chats.dart';

/// Answers that support gives again and again.
typedef SavedReply = ({String topic, String title, String text});

/// What to write once something has gone back.
String sorryFor(GivenBack back, {required String name}) {
  final sum = back.what.isEmpty ? '${back.amount}' : '${back.amount} for ${back.what}';
  final done = back.points > 0
      ? 'Your ${count(back.points, 'point')} ${back.points == 1 ? 'is' : 'are'} back in your wallet.'
      : back.how == RefundWay.wallet
      ? '$sum is back in your wallet.'
      : 'You get $sum back ${back.how.phrase}.';
  return 'I am sorry, $name. $done';
}

/// The saved replies with the name and the order filled in.
List<SavedReply> savedReplies(ChatThread thread, {Order? order}) {
  final name = firstNameOf(thread.customerName);
  final number = order?.number ?? thread.orderNumber;
  final bag = number == null ? 'your order' : 'order $number';
  final refund = order != null && order.refunded.isPositive
      ? 'refund of ${order.refunded}'
      : 'refund';
  return [
    (
      topic: 'Hello',
      title: 'Greeting',
      text: 'Hello $name, thank you for writing. Let me check that for you.',
    ),
    (
      topic: 'Hello',
      title: 'More details',
      text: 'Hello $name, could you tell me a little more, so that I can help?',
    ),
    (
      topic: 'Order',
      title: 'Missing item',
      text:
          'I am sorry about that. Which item is missing from $bag? I will check with the pharmacy.',
    ),
    (
      topic: 'Order',
      title: 'Wrong item',
      text:
          'I am sorry about the wrong item in $bag. Please do not open or use it. Could you send a '
          'photo of the pack?',
    ),
    (
      topic: 'Order',
      title: 'Track order',
      text: 'You can track $bag live on its order page, with the rider on the map.',
    ),
    (
      topic: 'Order',
      title: 'Refund offer',
      text: 'Would a refund be fine? It goes to your wallet straight away.',
    ),
    (
      topic: 'Payment',
      title: 'Refund sent',
      text: switch (order?.wentBackBy) {
        // In more than one way, which the order page spells out.
        null when order?.refunded.isPositive ?? false => 'The $refund for $bag went back to you.',
        null || RefundWay.wallet =>
          'The $refund for $bag is in your wallet now. You can use it for your next order.',
        final how => 'The $refund for $bag went back ${how.phrase}.',
      },
    ),
    (
      topic: 'Payment',
      title: 'Invoice',
      text: 'Once it is delivered, you find the invoice at the bottom of the order page.',
    ),
    (
      topic: 'Payment',
      title: 'Payment methods',
      text: 'You can pay at the door in cash, by UPI or by card, or from your wallet.',
    ),
    (
      topic: 'Delivery',
      title: 'Late delivery',
      text: 'I am sorry that $bag is late. I am asking the rider now and will write to you here.',
    ),
    (
      topic: 'Delivery',
      title: 'Landmark',
      text: 'You can add a landmark to your address in your account. The rider sees it.',
    ),
    (
      topic: 'Account',
      title: 'Edit profile',
      text: 'You can change your name, phone number and email in your account.',
    ),
    (
      topic: 'Account',
      title: 'Change password',
      text: 'You can change your password in the settings of your account.',
    ),
    (topic: 'Goodbye', title: 'Anything else', text: 'Is there anything else I can help with?'),
    (topic: 'Goodbye', title: 'Goodbye', text: 'Happy to help, $name. Have a good day.'),
  ];
}

/// Lets support pick an answer, by topic or by a word from it. Completes with the words.
Future<String?> showSavedReplies(
  BuildContext context, {
  required ChatThread thread,
  Order? order,
}) => showAppSheet<String>(
  context,
  title: 'Saved replies',
  tall: true,
  builder: (context) => _Replies(savedReplies(thread, order: order), topic: thread.topic),
);

class _Replies extends StatefulWidget {
  const _Replies(this.replies, {required this.topic});

  final List<SavedReply> replies;

  /// What the conversation is about. Answers to that come first.
  final String topic;

  @override
  State<_Replies> createState() => _RepliesState();
}

class _RepliesState extends State<_Replies> {
  final _search = TextEditingController();
  String _typed = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = _typed.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final topics = <String, List<SavedReply>>{};
    for (final r in widget.replies) {
      final all = '${r.topic} ${r.title} ${r.text}'.toLowerCase();
      if (words.every(all.contains)) (topics[r.topic] ??= []).add(r);
    }
    final order = [
      ...topics.keys.where((t) => t == widget.topic),
      ...topics.keys.where((t) => t != widget.topic),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A white field on a white sheet needs an edge.
        DecoratedBox(
          decoration: ShapeDecoration(
            shape: StadiumBorder(
              side: BorderSide(color: context.pal.line, strokeAlign: BorderSide.strokeAlignOutside),
            ),
          ),
          child: SearchPill(
            controller: _search,
            hint: 'Search replies',
            heroTag: null,
            onChanged: (typed) => setState(() => _typed = typed.trim()),
          ),
        ),
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(bottom: Gap.xl + MediaQuery.paddingOf(context).bottom),
            children: [
              if (topics.isEmpty)
                EmptyState(art: const Spot(SpotKind.search, size: 130), title: 'No results'),
              for (final topic in order) ...[
                const SizedBox(height: Gap.xl),
                SectionTitle(topic),
                const SizedBox(height: Gap.s),
                for (final r in topics[topic]!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.s),
                    child: Panel(
                      color: context.pal.sunken,
                      radius: Corner.m,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      onTap: () => Navigator.pop(context, r.text),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(r.title, style: context.text.titleMedium),
                          Text(r.text, style: context.text.bodyMedium),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
