import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import 'letters.dart';

/// A [PanelRow] with a picture and a control, in which the name of a medicine is never broken
/// in the middle. Where there is too little room for it, on a small phone or with large
/// letters, first the picture goes and then the control moves under the words.
class CareRow extends StatelessWidget {
  const CareRow({
    super.key,
    required this.picture,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.control,
    this.room = 0,
    this.alike = '',
  });

  final Widget picture;
  final String title, subtitle;
  final VoidCallback onTap;

  /// Replaces the arrow on the right, and takes about this much [room].
  final Widget? control;
  final double room;

  /// The [longestWord] in the rows around this one, so that all of them look the same.
  final String alike;

  static String longestWord(Iterable<String> titles) => titles
      .expand((title) => title.split(' '))
      .fold('', (longest, word) => word.length > longest.length ? word : longest);

  /// [words] that go on to the next line after a comma rather than in the middle of a part, so
  /// that "about 2 days" is only torn where it is longer than a line.
  static String _tied(String words, bool Function(String part) fits) => [
    for (final line in words.split('\n'))
      if (line.split(', ') case final parts when parts.length > 1)
        [
          for (final part in parts)
            if (part.replaceAll(' ', '\u00a0') case final whole) fits('$whole,') ? whole : part,
        ].join(', ')
      else
        line,
  ].join('\n');

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // As wide as the longest word, because lines only break between them.
      double widest(String words, TextStyle? style) {
        final painter = TextPainter(
          text: TextSpan(text: words, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final width = painter.minIntrinsicWidth;
        painter.dispose();
        return width;
      }

      final small = context.text.bodySmall;
      final longest = math.max(
        widest('$title $alike', context.text.titleMedium),
        widest(this.subtitle, small),
      );
      final whole = box.maxWidth - 2 * 18;
      final free = whole - (control == null ? 28 : room + 12);
      final pictured = longest < free - 62, below = longest >= free;
      final line = below
          ? whole
          : pictured
          ? free - 62
          : free;
      final subtitle = wholeTimes(_tied(this.subtitle, (part) => widest(part, small) < line));
      if (!below) {
        return PanelRow(
          leading: pictured ? picture : null,
          title: title,
          subtitle: subtitle,
          trailing: control,
          onTap: onTap,
        );
      }
      return Pressable(
        onTap: onTap,
        depth: 0.985,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.text.titleMedium),
              Text(subtitle, style: context.text.bodySmall),
              const SizedBox(height: 10),
              Row(
                spacing: 12,
                children: [
                  picture,
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child:
                          control ??
                          Icon(Icons.chevron_right_rounded, color: context.pal.muted, size: 22),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
