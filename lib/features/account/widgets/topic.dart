import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// One topic of a page that is there to be read, such as the terms of use. Each of its [points] says
/// in a few words what it is about, for whoever only looks for one thing.
class Topic extends StatelessWidget {
  const Topic(this.title, this.points, {super.key});

  final String title;
  final List<(String about, String words)> points;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(title),
      const SizedBox(height: Gap.m),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Gap.l,
          children: [
            for (final (about, words) in points)
              MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(about, style: context.text.titleMedium),
                    Text(words, style: context.text.bodyMedium),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

/// The first words of such a page, before its topics.
class TopicsStart extends StatelessWidget {
  const TopicsStart(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Panel(
    color: context.pal.soft,
    child: Text(words, style: context.text.bodyMedium!.copyWith(color: context.pal.onSoft)),
  );
}
