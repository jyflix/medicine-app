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
      title: 'Say hello',
      text: 'Hello $name, thank you for writing. Let me check that for you.',
    ),
    (
      topic: 'Hello',
      title: 'Ask for details',
      text: 'Hello $name, could you tell me a little more, so that I can help?',
    ),
    (
      topic: 'Order',
      title: 'Something is missing',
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
      title: 'Where to follow it',
      text:
          'You can follow $bag on the order page. It shows when it leaves the shop and where the '
          'rider is.',
    ),
    (
      topic: 'Order',
      title: 'Offer a refund',
      text: 'Would a refund be fine? It goes to your wallet straight away.',
    ),
    (
      topic: 'Payment',
      title: 'Refund is done',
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
      title: 'Where the invoice is',
      text: 'Once it is delivered, you can share or print the invoice at the bottom of the order page.',
    ),
    (
      topic: 'Payment',
      title: 'Ways to pay',
      text: 'You can pay at the door in cash, by UPI or by card, or from your wallet.',
    ),
    (
      topic: 'Delivery',
      title: 'It is late',
      text: 'I am sorry that $bag is late. I am asking the rider now and will write to you here.',
    ),
    (
      topic: 'Delivery',
      title: 'Help the rider find you',
      text: 'You can save a landmark with your address on your account page. Every rider sees it then.',
    ),
    (
      topic: 'Account',
      title: 'Change your details',
      text: 'You can change your name, phone number and email from your account page.',
    ),
    (
      topic: 'Account',
      title: 'New password',
      text: 'You can change your password from your account page.',
    ),
    (topic: 'Goodbye', title: 'Anything else', text: 'Is there anything else I can help with?'),
    (topic: 'Goodbye', title: 'Say goodbye', text: 'Happy to help, $name. Have a good day.'),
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
            hint: 'Search the replies',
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
                EmptyState(
                  art: const Spot(SpotKind.search, size: 130),
                  title: 'No reply matches "$_typed"',
                  body: 'Try another word, or write it yourself.',
                ),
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
