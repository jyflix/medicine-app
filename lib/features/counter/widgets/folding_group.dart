import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Rows that belong together, like a [PanelGroup], for a list that changes while somebody
/// looks at it: a new row makes its own room, and one that is done folds up in its place.
class FoldingGroup extends StatefulWidget {
  const FoldingGroup({super.key, required this.rows});

  /// Each one needs a key of its own.
  final List<Widget> rows;

  @override
  State<FoldingGroup> createState() => _FoldingGroupState();
}

class _FoldingGroupState extends State<FoldingGroup> {
  /// Every row there has been, so that those that left can fold up where they were.
  late final List<Key> _places = [for (final row in widget.rows) row.key!];

  @override
  void didUpdateWidget(FoldingGroup old) {
    super.didUpdateWidget(old);
    final now = [for (final row in widget.rows) row.key!];
    final here = now.toSet();
    final gone = {
      for (final (i, key) in _places.indexed)
        if (!here.contains(key)) key: i,
    };
    _places
      ..clear()
      ..addAll(now);
    // From the top down, so that each place counts those above it.
    for (final MapEntry(key: key, value: at) in gone.entries) {
      _places.insert(at.clamp(0, _places.length), key);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = {for (final row in widget.rows) row.key!: row};
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (final key in _places)
            Unfold(
              key: ValueKey(key),
              child: switch (rows[key]) {
                null => null,
                final row => Column(
                  key: key,
                  children: [
                    if (row != widget.rows.first) const Divider(indent: 18, endIndent: 18),
                    row,
                  ],
                ),
              },
            ),
        ],
      ),
    );
  }
}
