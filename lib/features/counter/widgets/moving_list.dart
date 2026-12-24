import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A sliver of cards that keeps up with the shop. A new card slides in from above and makes
/// its own room, one that left folds up behind itself, and the rest stays where it was.
class MovingList<T> extends StatefulWidget {
  const MovingList({
    super.key,
    required this.items,
    required this.idOf,
    required this.builder,
    this.gap = Gap.m,
  });

  final List<T> items;
  final String Function(T item) idOf;
  final Widget Function(BuildContext context, T item) builder;
  final double gap;

  @override
  State<MovingList<T>> createState() => _MovingListState<T>();
}

class _MovingListState<T> extends State<MovingList<T>> {
  final _list = GlobalKey<SliverAnimatedListState>();
  late final List<T> _shown = [...widget.items];

  /// Those that were there from the start arrive one after another.
  late final Map<String, int> _first = {
    for (final (i, item) in widget.items.take(8).indexed) widget.idOf(item): i,
  };

  int _placeOf(String id) => _shown.indexWhere((item) => widget.idOf(item) == id);

  @override
  void didUpdateWidget(MovingList<T> old) {
    super.didUpdateWidget(old);
    final list = _list.currentState;
    if (list == null) return;
    final still = Motion.reduced(context);
    final here = {for (final item in widget.items) widget.idOf(item)};
    for (var i = _shown.length - 1; i >= 0; i--) {
      final item = _shown[i];
      if (here.contains(widget.idOf(item))) continue;
      _shown.removeAt(i);
      list.removeItem(
        i,
        (context, way) => _fold(way, widget.builder(context, item), leaves: true),
        duration: still ? Duration.zero : Motion.base,
      );
    }
    for (final (i, item) in widget.items.indexed) {
      final at = _placeOf(widget.idOf(item));
      if (at == i) {
        _shown[i] = item;
        continue;
      }
      if (at >= 0) {
        _shown.removeAt(at);
        list.removeItem(at, (_, _) => const SizedBox.shrink(), duration: Duration.zero);
      }
      _shown.insert(i, item);
      list.insertItem(i, duration: still ? Duration.zero : Motion.slow);
    }
  }

  Widget _fold(Animation<double> way, Widget card, {bool leaves = false}) {
    final t = CurvedAnimation(parent: way, curve: Motion.out, reverseCurve: Motion.out.flipped);
    return AnimatedBuilder(
      animation: t,
      builder: (context, child) => ClipRect(
        clipBehavior: t.value == 1 ? Clip.none : Clip.hardEdge,
        child: Align(
          alignment: leaves ? Alignment.topCenter : Alignment.bottomCenter,
          heightFactor: t.value,
          // What left is already on its way to where it belongs now.
          child: Opacity(opacity: leaves ? 0 : t.value.clamp(0, 1), child: child),
        ),
      ),
      child: IgnorePointer(
        ignoring: leaves,
        child: ExcludeSemantics(
          excluding: leaves,
          child: Padding(
            padding: EdgeInsets.only(bottom: widget.gap),
            child: card,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SliverAnimatedList(
    key: _list,
    initialItemCount: _shown.length,
    findChildIndexCallback: (key) {
      final at = key is ValueKey<String> ? _placeOf(key.value) : -1;
      return at < 0 ? null : at;
    },
    itemBuilder: (context, i, way) {
      final item = _shown[i], id = widget.idOf(item);
      final card = widget.builder(context, item);
      return KeyedSubtree(
        key: ValueKey(id),
        child: _fold(way, _first.containsKey(id) ? Arrive(index: _first[id]!, child: card) : card),
      );
    },
  );
}
