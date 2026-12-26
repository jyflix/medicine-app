import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/doses.dart';
import 'person_words.dart';

/// The second language for the doses of the account holder. For everybody else it is chosen
/// where the rest about them is, on the family page.
class LanguageRow extends ConsumerWidget {
  const LanguageRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final reads = me == null ? null : personOf(me, '').reads;
    return PanelRow(
      title: 'Doses in a second language',
      subtitle: reads == null ? 'Under the English words' : reads.label,
      icon: Icons.translate_rounded,
      onTap: () => _choose(context, ref, reads).ignore(),
    );
  }

  Future<void> _choose(BuildContext context, WidgetRef ref, DoseLanguage? now) async {
    final chosen = await showAppSheet<({DoseLanguage? language})>(
      context,
      title: 'Also show doses in',
      padding: const EdgeInsets.symmetric(horizontal: Gap.s),
      builder: (_) => _Languages(now),
    );
    final me = ref.read(meProvider);
    if (chosen == null || chosen.language == now || me == null || !context.mounted) return;
    // What is known about the account holder is on their own card, which may not be there yet.
    final card = patientOf(me, '') ?? Patient(id: '', name: me.name, relation: selfRelation);
    final next = card.copyWith(reads: () => chosen.language);
    await attempt(context, () => ref.read(apiProvider).savePatient(next));
  }
}

class _Languages extends StatelessWidget {
  const _Languages(this.now);

  final DoseLanguage? now;

  @override
  Widget build(BuildContext context) {
    PanelRow row(DoseLanguage? language) => PanelRow(
      title: language?.label ?? 'Only English',
      subtitle: language?.english,
      trailing: language == now
          ? Icon(Icons.check_rounded, color: context.pal.primaryText, semanticLabel: 'Chosen')
          : const SizedBox.shrink(),
      onTap: () => Navigator.pop(context, (language: language)),
    );
    return Column(children: [row(null), for (final l in DoseLanguage.values) row(l)]);
  }
}
