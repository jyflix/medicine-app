import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A part of a page that is there to be read, such as an answer to a common question.
typedef Fold = ({IconData icon, String title, Widget child});

/// Rows that each unfold into what they are about, so that a long page can be taken in at a glance
/// and people only read what they came for.
class Folds extends StatefulWidget {
  const Folds(this.all, {super.key});

  final List<Fold> all;

  @override
  State<Folds> createState() => _FoldsState();
}

class _FoldsState extends State<Folds> {
  final _open = <int>{};

  void _toggle(int i) => setState(() => _open.contains(i) ? _open.remove(i) : _open.add(i));

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final (i, fold) in widget.all.indexed)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelRow(
              icon: fold.icon,
              title: fold.title,
              open: _open.contains(i),
              onTap: () => _toggle(i),
            ),
            Unfold(
              child: !_open.contains(i)
                  ? null
                  : Padding(
                      key: ValueKey(i),
                      padding: const EdgeInsets.fromLTRB(18, Gap.xs, 18, 20),
                      child: fold.child,
                    ),
            ),
          ],
        ),
    ],
  );
}

/// What is in a [Fold]. Each of the [all] says in a word or two what it is about, for whoever only
/// looks for one thing.
class Points extends StatelessWidget {
  const Points(this.all, {super.key});

  final List<(String about, String words)> all;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: Gap.l,
    children: [
      for (final (about, words) in all)
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(about, style: context.text.titleMedium),
              Text(words, style: context.text.bodyMedium!.copyWith(color: context.pal.muted)),
            ],
          ),
        ),
    ],
  );
}

/// The first words of such a page, before its parts.
class ReadFirst extends StatelessWidget {
  const ReadFirst(this.words, {super.key, required this.icon});

  final IconData icon;
  final String words;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      color: pal.soft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          if (context.roomy) IconWell(icon, color: pal.primary, ink: pal.onPrimary),
          Expanded(
            child: Text(words, style: context.text.bodyMedium!.copyWith(color: pal.onSoft)),
          ),
        ],
      ),
    );
  }
}
