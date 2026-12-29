import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Widgets below each other, for a list that changes while somebody looks at it: a new one makes
/// its own room, and one that is done folds up in its place.
class FoldingColumn extends StatefulWidget {
  const FoldingColumn({
    super.key,
    this.between = const SizedBox(height: Gap.m),
    required this.children,
  });

  /// Stands above every one of them but the first.
  final Widget between;

  /// Each one needs a key of its own.
  final List<Widget> children;

  @override
  State<FoldingColumn> createState() => _FoldingColumnState();
}

class _FoldingColumnState extends State<FoldingColumn> {
  /// Every child there has been, so that those that left can fold up where they were.
  late final List<Key> _places = [for (final child in widget.children) child.key!];

  @override
  void didUpdateWidget(FoldingColumn old) {
    super.didUpdateWidget(old);
    final now = [for (final child in widget.children) child.key!];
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
    final children = {for (final child in widget.children) child.key!: child};
    return Column(
      children: [
        for (final key in _places)
          Unfold(
            key: ValueKey(key),
            child: switch (children[key]) {
              null => null,
              final child => Column(
                key: key,
                children: [if (child != widget.children.first) widget.between, child],
              ),
            },
          ),
      ],
    );
  }
}

/// Rows that belong together, like a [PanelGroup], and that come and go as in a [FoldingColumn].
class FoldingGroup extends StatelessWidget {
  const FoldingGroup({super.key, required this.rows});

  /// Each one needs a key of its own.
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: FoldingColumn(between: const Divider(indent: 18, endIndent: 18), children: rows),
  );
}
