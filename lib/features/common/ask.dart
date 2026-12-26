import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';

/// Sends the pharmacist a question about [subject] and opens the conversation. [text] is a
/// first draft that the person can change.
Future<void> askPharmacist(
  BuildContext context,
  WidgetRef ref, {
  required String subject,
  required String text,
  String? productId,
}) async {
  final question = await askText(
    context,
    title: 'Ask the pharmacist',
    body: 'The answer comes as a message in the app. The help team can read along.',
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
          topic: pharmacistTopic,
          productId: productId,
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
        padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 15),
        child: Text(
          words,
          textAlign: TextAlign.center,
          style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
        ),
      ),
    ),
  );
}

/// "Ask the pharmacist", right where the app says that somebody should. The question is written
/// already, and can be changed before it goes.
class AskButton extends ConsumerWidget {
  /// About one medicine.
  const AskButton.about(Product this.product, {super.key}) : notes = const [];

  /// About what the app has pointed out.
  const AskButton.notes(this.notes, {super.key}) : product = null;

  final Product? product;
  final List<SafetyNote> notes;

  Future<void> _ask(BuildContext context, WidgetRef ref) {
    final product = this.product, db = ref.read(backendProvider).db;
    if (product != null) {
      return askPharmacist(
        context,
        ref,
        subject: product.name,
        text: 'I have a question about ${product.name}. ',
        productId: product.id,
      );
    }
    String names(SafetyNote note) {
      final all = [for (final id in note.productIds) ?db.find(Col.products, id)];
      return joinWords([for (final p in all) nameAmong(all, p)]);
    }

    return askPharmacist(
      context,
      ref,
      subject: names(notes.first),
      text: [
        for (final note in notes)
          switch (note.kind) {
            SafetyKind.sameIngredient => 'Can I take ${names(note)} together?',
            // It begins with "Lakshmi Rao is allergic to penicillin."
            SafetyKind.allergy =>
              '${note.text.split(' Check ').first} Is ${names(note)} all right?',
          },
      ].join(' '),
      productId: notes.first.productIds.firstOrNull,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => CapsuleButton(
    label: 'Ask the pharmacist',
    icon: Icons.chat_bubble_outline_rounded,
    tone: ButtonTone.light,
    small: true,
    expand: false,
    celebrate: false,
    onPressed: () => _ask(context, ref).ignore(),
  );
}
