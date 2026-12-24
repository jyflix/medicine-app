import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// Sends the pharmacy a question about [subject] and opens the conversation. [text] is a
/// first draft that the person can change.
Future<void> askPharmacist(
  BuildContext context,
  WidgetRef ref, {
  required String subject,
  required String text,
}) async {
  final question = await askText(
    context,
    title: 'Ask the pharmacist',
    body: 'The answer comes as a message in the app.',
    hint: 'What would you like to know?',
    confirm: 'Send',
    initial: text,
    maxLength: 500,
  );
  if (question == null || !context.mounted) return;
  await attempt(context, () async {
    final ticket = await ref
        .read(apiProvider)
        .openTicket(
          subject: subject.length > 80 ? subject.substring(0, 80) : subject,
          text: question,
          topic: 'Order',
        );
    if (context.mounted) context.push<void>(Paths.chat(ticket.id)).ignore();
  });
}

/// A quiet way to a person, at the end of what the app can say itself.
class AskLine extends StatelessWidget {
  const AskLine(this.words, {super.key, required this.onTap});

  final String words;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
    child: Pressable(
      onTap: onTap,
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 14),
        child: Text(
          words,
          textAlign: TextAlign.center,
          style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
        ),
      ),
    ),
  );
}
