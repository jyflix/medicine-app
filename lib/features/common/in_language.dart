import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/dose_languages.dart';
import '../../core/kit.dart';

/// A line about a dose in the language that somebody reads better. It stands under the English
/// one, never instead of it, and is as easy to see.
class InLanguage extends StatelessWidget {
  const InLanguage(this.language, this.words, {super.key, this.align});

  final DoseLanguage language;
  final String words;
  final TextAlign? align;

  static final _afterNumber = RegExp(r'(?<=\d) ');

  @override
  Widget build(BuildContext context) => Text(
    // A number never stands at the end of a line, away from what it counts.
    words.replaceAll(_afterNumber, '\u00a0'),
    locale: localeOf(language),
    textAlign: align,
    // These letters have parts above and below the line.
    style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w500, height: 1.45),
  );
}
