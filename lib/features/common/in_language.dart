import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/dose_languages.dart';
import '../../core/kit.dart';

/// A line about a dose in the language that somebody reads better. It stands under the English
/// one, never instead of it, and is as easy to see.
class InLanguage extends StatelessWidget {
  const InLanguage(this.language, this.words, {super.key, this.align});

  final DoseLanguage language;
  final String words;
  final TextAlign? align;

  static final _afterNumber = RegExp(r'(?<=[\d½)]) '), _figure = RegExp(r'1?½ \((.+?)\)');

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      // A number never stands at the end of a line, away from what it counts.
      text: words.replaceAll(_afterNumber, '\u00a0'),
      // Read out, "½ (half) tablet" would be half of a half.
      semanticsLabel: words.contains('½') ? words.replaceAllMapped(_figure, (m) => m[1]!) : null,
      locale: localeOf(language),
    ),
    locale: localeOf(language),
    textAlign: align,
    // These letters have parts above and below the line.
    style: context.text.bodyMedium!.copyWith(fontWeight: FontWeight.w500, height: 1.45),
  );
}
