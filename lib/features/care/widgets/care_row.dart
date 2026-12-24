import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final words = TextPainter(
        text: TextSpan(text: '$title $alike', style: context.text.titleMedium),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      // As wide as the longest word, because lines only break between them.
      final longest = words.minIntrinsicWidth;
      words.dispose();

      final free = box.maxWidth - 2 * 18 - (control == null ? 28 : room + 12);
      if (longest < free) {
        return PanelRow(
          leading: longest < free - 62 ? picture : null,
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
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  picture,
                  control ?? Icon(Icons.chevron_right_rounded, color: context.pal.muted, size: 22),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
