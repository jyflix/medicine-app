import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';

// What a pharmacist should look at twice before medicines leave the shop, and how pages show it.

/// Something to ask about before the medicines leave the shop.
typedef Caution = ({String title, String text, Set<String> productIds});

String _first(String name) => name.trim().split(RegExp(r'\s+')).first;

/// What the pharmacist should look at twice in [products]: an allergy in the [family] of the
/// customer, or the same ingredient in two of them. [patient] is the name on the
/// prescription, when there is one. The [catalogue] knows what is in a brand that somebody is
/// allergic to. [place] is where the products are.
List<Caution> cautionsFor(
  Iterable<Product> products, {
  Iterable<Patient> family = const [],
  String patient = '',
  Iterable<Product> catalogue = const [],
  String place = 'in this basket',
}) {
  final names = {for (final p in products) p.id: nameAmong(products, p)};
  String list(SafetyNote note) => joinWords([for (final id in note.productIds) ?names[id]]);
  return [
    for (final p in family)
      for (final allergy in p.allergies)
        for (final note in safetyNotes(
          products,
          patients: [
            p.copyWith(allergies: [allergy]),
          ],
          catalogue: catalogue,
        ))
          if (note.kind == SafetyKind.allergy)
            (
              title: '${_first(p.name)} is allergic to ${allergy.trim().toLowerCase()}',
              text: patient.trim().toLowerCase() == p.name.trim().toLowerCase()
                  ? 'The prescription for ${list(note)} is for ${_first(p.name)}. Call before '
                        'you pack it.'
                  : '${list(note)} ${note.productIds.length == 1 ? 'is' : 'are'} $place. '
                        'Ask who will take it.',
              productIds: {...note.productIds},
            ),
    for (final note in safetyNotes(products))
      (
        title: note.title,
        text: '${list(note)} are $place. Ask whether both are meant.',
        productIds: {...note.productIds},
      ),
  ];
}

/// The allergies on record for a family, one line for each person. Empty when there are none.
String familyAllergies(Iterable<Patient> family) => [
  for (final p in family)
    if (p.allergies.isNotEmpty)
      '${_first(p.name)}: ${joinWords([for (final a in p.allergies) a.trim().toLowerCase()])}',
].join('\n');

/// A coloured panel for something to know before going on.
class NoticePanel extends StatelessWidget {
  const NoticePanel({
    super.key,
    required this.icon,
    required this.title,
    this.text = '',
    this.tone = Tone.warn,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String text;
  final Tone tone;

  /// What can be done about it, on a button below the words.
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, ink) = switch (tone) {
      Tone.good => (pal.goodSoft, pal.good),
      Tone.warn => (pal.warnSoft, pal.warn),
      Tone.bad => (pal.badSoft, pal.bad),
      Tone.plain => (pal.surface, pal.primaryText),
    };
    final words = MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 24, color: ink),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleMedium),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(text, style: context.text.bodySmall!.copyWith(color: pal.ink)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    return Panel(
      color: back,
      padding: const EdgeInsets.fromLTRB(16, 14, 18, 14),
      child: action == null
          ? words
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                words,
                CapsuleButton(
                  label: action!,
                  small: true,
                  tone: ButtonTone.light,
                  onPressed: onAction,
                ),
              ],
            ),
    );
  }
}

/// Everything to look at twice, or the family's allergies in one quiet line when nothing in
/// the basket touches them.
class CautionList extends StatelessWidget {
  const CautionList({super.key, required this.cautions, this.family = const []});

  final List<Caution> cautions;
  final List<Patient> family;

  @override
  Widget build(BuildContext context) {
    final known = familyAllergies(family);
    return Column(
      spacing: Gap.s,
      children: [
        for (final c in cautions)
          NoticePanel(icon: Icons.warning_amber_rounded, title: c.title, text: c.text),
        if (cautions.isEmpty && known.isNotEmpty)
          NoticePanel(
            icon: Icons.health_and_safety_outlined,
            title: 'Allergies in this family',
            text: known,
            tone: Tone.plain,
          ),
      ],
    );
  }
}
