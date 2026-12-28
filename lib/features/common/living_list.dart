import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// A short list of cards that make room for each other: a new one unfolds, one that was
/// taken away folds up, and one that changes places glides there.
class LivingList<T> extends StatefulWidget {
  const LivingList({
    super.key,
    required this.items,
    required this.idOf,
    required this.builder,
    this.gap = Gap.m,
    this.corner,
    this.firstOnTop = false,
  });

  final List<T> items;
  final String Function(T item) idOf;
  final Widget Function(BuildContext context, T item) builder;
  final double gap;

  /// The corners of the cards, which then rise while they change places. Leave it out for
  /// rows that lie on one panel: they have no edges of their own.
  final BorderRadius? corner;

  /// Whether a card higher up passes in front of the ones below it, for lists in which cards go
  /// up. Otherwise it passes behind them.
  final bool firstOnTop;

  @override
  State<LivingList<T>> createState() => _LivingListState<T>();
}

typedef _Card<T> = ({String id, T item, bool leaving});

class _LivingListState<T> extends State<LivingList<T>> {
  late List<_Card<T>> _cards = _present;

  /// Cards from the first build are simply there. Later ones unfold, also in a list that was
  /// empty until then.
  late final Set<String> _first;

  /// Goes up each time cards change places.
  int _shuffles = 0;

  List<_Card<T>> get _present => [
    for (final item in widget.items) (id: widget.idOf(item), item: item, leaving: false),
  ];

  @override
  void initState() {
    super.initState();
    _first = {for (final c in _cards) c.id};
  }

  @override
  void didUpdateWidget(LivingList<T> old) {
    super.didUpdateWidget(old);
    final next = _present, ids = {for (final c in next) c.id};
    final stayed = [
      for (final c in _cards)
        if (ids.contains(c.id)) c.id,
    ];
    final now = [
      for (final c in next)
        if (stayed.contains(c.id)) c.id,
    ];
    if (stayed.join('|') != now.join('|')) _shuffles++;
    // Whoever leaves folds up beside the neighbour it had.
    for (final (i, card) in _cards.indexed) {
      if (ids.contains(card.id)) continue;
      final before = _cards.take(i).map((c) => c.id).toList();
      final at = next.lastIndexWhere((c) => before.contains(c.id)) + 1;
      next.insert(at, (id: card.id, item: card.item, leaving: true));
    }
    _cards = next;
  }

  void _gone(String id) {
    if (!mounted) return;
    setState(() => _cards = [..._cards.where((c) => c.id != id || !c.leaving)]);
    _first.remove(id);
  }

  @override
  Widget build(BuildContext context) {
    final cards = [
      for (final card in _cards)
        _Glide(
          key: ValueKey(card.id),
          shuffles: _shuffles,
          gap: widget.gap,
          corner: widget.corner,
          child: _Fold(
            open: !card.leaving,
            fresh: !_first.contains(card.id),
            onShut: () => _gone(card.id),
            child: Padding(
              padding: EdgeInsets.only(bottom: widget.gap),
              child: widget.builder(context, card.item),
            ),
          ),
        ),
    ];
    // A column paints its last child on top, so this one starts with it.
    return widget.firstOnTop
        ? Column(verticalDirection: VerticalDirection.up, children: cards.reversed.toList())
        : Column(children: cards);
  }
}

/// Unfolds when it comes in, and folds up when [open] turns false.
class _Fold extends StatefulWidget {
  const _Fold({required this.open, required this.fresh, required this.onShut, required this.child});

  final bool open;
  final bool fresh;
  final VoidCallback onShut;
  final Widget child;

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
    vsync: this,
    duration: Motion.slow,
    reverseDuration: Motion.base,
    value: widget.fresh ? 0 : 1,
  )..addStatusListener(_onStatus);
  late final _t = CurvedAnimation(
    parent: _run,
    curve: Motion.out,
    reverseCurve: Motion.out.flipped,
  );

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.open) widget.onShut();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.open && _run.value == 0) _go();
  }

  @override
  void didUpdateWidget(_Fold old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) _go();
  }

  void _go() {
    if (!Motion.reduced(context)) {
      widget.open ? _run.forward() : _run.reverse();
    } else if (widget.open) {
      _run.value = 1;
    } else {
      // The list is being built right now, so it can only let go of the card afterwards.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _run.value = 0;
      });
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !widget.open,
    child: ExcludeSemantics(
      excluding: !widget.open,
      child: AnimatedBuilder(
        animation: _t,
        builder: (context, child) => ClipRect(
          // A card in place may shrink and cast shadows as it likes.
          clipBehavior: _t.value == 1 ? Clip.none : Clip.hardEdge,
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: _t.value,
            child: Opacity(opacity: _t.value.clamp(0, 1), child: child),
          ),
        ),
        child: widget.child,
      ),
    ),
  );
}

/// Travels from its old place in a [Column] to its new one when the order changes.
class _Glide extends StatefulWidget {
  const _Glide({
    super.key,
    required this.shuffles,
    required this.gap,
    required this.corner,
    required this.child,
  });

  final int shuffles;

  /// Empty space at the foot of [child], which is not part of the card.
  final double gap;
  final BorderRadius? corner;
  final Widget child;

  @override
  State<_Glide> createState() => _GlideState();
}

class _GlideState extends State<_Glide> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: Motion.slow, value: 1);
  late final _t = CurvedAnimation(parent: _run, curve: Motion.travel);

  @override
  void dispose() {
    _t.dispose();
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _GlideBox(
    way: _t,
    shuffles: widget.shuffles,
    gap: widget.gap,
    corner: widget.corner,
    edge: context.pal.line,
    shadow: context.pal.shadow,
    still: Motion.reduced(context),
    onMoved: () {
      if (mounted) _run.forward(from: 0);
    },
    child: widget.child,
  );
}

class _GlideBox extends SingleChildRenderObjectWidget {
  const _GlideBox({
    required this.way,
    required this.shuffles,
    required this.gap,
    required this.corner,
    required this.edge,
    required this.shadow,
    required this.still,
    required this.onMoved,
    required super.child,
  });

  final Animation<double> way;
  final int shuffles;
  final double gap;
  final BorderRadius? corner;
  final Color edge;
  final Color shadow;
  final bool still;
  final VoidCallback onMoved;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlide(way, shuffles, still, onMoved)
        ..gap = gap
        ..corner = corner
        ..edge = edge
        ..shadow = shadow;

  @override
  void updateRenderObject(BuildContext context, _RenderGlide box) => box
    ..gap = gap
    ..corner = corner
    ..edge = edge
    ..shadow = shadow
    ..still = still
    ..onMoved = onMoved
    ..shuffles = shuffles;
}

/// Paints a card where it stood before and lets the distance to its new place run out. Only the
/// painting and the taps follow this: in the layout it is in the new place at once.
class _RenderGlide extends RenderProxyBox {
  _RenderGlide(this._way, this._shuffles, this.still, this.onMoved);

  final Animation<double> _way;
  bool still;
  VoidCallback onMoved;

  // Only looked at on the way, when every frame is painted anew.
  double gap = 0;
  BorderRadius? corner;
  Color edge = Colors.transparent;
  Color shadow = Colors.transparent;

  int _shuffles;
  set shuffles(int value) {
    if (value == _shuffles) return;
    _shuffles = value;
    _armed = !still;
    markNeedsPaint();
  }

  /// The next change of place is a journey. Without this it only made way for a neighbour
  /// that grows or shrinks, and must not lag behind.
  bool _armed = false;

  /// About to set off: the journey starts with the next frame.
  bool _waiting = false;
  Offset _from = Offset.zero;
  Offset? _place;

  Offset get _shift => _waiting ? _from : _from * (1 - _way.value);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _way.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _way.removeListener(markNeedsPaint);
    super.detach();
  }

  void _lookWhereWeAre() {
    final place = (parentData! as BoxParentData).offset;
    if (_armed && _place != null && _place != place) {
      _from = _shift + (_place! - place);
      _waiting = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!attached) return;
        _waiting = false;
        onMoved();
      });
    }
    _armed = false;
    _place = place;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _lookWhereWeAre();
    final shift = _shift;
    final height = (shift.distance / 40).clamp(0.0, 1.0);
    if (corner case final corner? when height > 0) {
      _lift(context.canvas, offset + shift, corner, height);
    }
    super.paint(context, offset + shift);
  }

  /// White cards that cross white cards would lose their edges, so they rise on the way.
  void _lift(Canvas canvas, Offset at, BorderRadius corner, double height) {
    final card = corner.toRRect(at & Size(size.width, size.height - gap));
    final soft = BoxShadow(
      color: shadow.withValues(alpha: shadow.a * height),
      blurRadius: 18,
      offset: const Offset(0, 4),
    );
    canvas
      ..drawRRect(card.shift(soft.offset), soft.toPaint())
      ..drawRRect(card.inflate(1), Paint()..color = edge.withValues(alpha: edge.a * height));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final shift = _shift;
    transform.translateByDouble(shift.dx, shift.dy, 0, 1);
    super.applyPaintTransform(child, transform);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift,
        position: position,
        hitTest: (result, position) => super.hitTestChildren(result, position: position),
      );
}
