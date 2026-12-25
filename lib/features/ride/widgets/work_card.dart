import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// What a card on the rider's first page stands for.
enum WorkPlace {
  /// The delivery to go on with: the whole card has the colour of the role.
  now,

  /// One that waits for its turn: a row with an icon.
  next,

  /// A bag that nobody took and that goes back to the shop: a row that warns.
  back,

  /// A job they could take, with a swipe at its foot.
  offer,
}

/// A card that can turn into another one where it lies.
///
/// Each kind has one coloured part, its heart: the swipe of an offer, all of the delivery under
/// way, the icon of one that waits. When the [place] changes the old heart grows or shrinks into
/// the new one, so the orange under the rider's thumb becomes the job they have just taken.
class WorkCard extends StatefulWidget {
  const WorkCard({super.key, required this.place, required this.card});

  final WorkPlace place;

  /// The card itself. A bare one comes without its surface, which is drawn here while it turns.
  final Widget Function({required bool bare}) card;

  /// How long it takes to turn into another card.
  static const turn = Duration(milliseconds: 320);

  /// The empty edge around the swipe of an offer and in front of the icon of a row.
  static const margin = 18.0;

  @override
  State<WorkCard> createState() => _WorkCardState();
}

class _WorkCardState extends State<WorkCard> with SingleTickerProviderStateMixin {
  late final _way = AnimationController(vsync: this, duration: WorkCard.turn);

  /// What it was, until it has turned.
  WorkCard? _was;

  @override
  void didUpdateWidget(WorkCard old) {
    super.didUpdateWidget(old);
    if (old.place == widget.place || Motion.reduced(context)) return;
    _was = old;
    _way.forward(from: 0).whenComplete(() => setState(() => _was = null)).ignore();
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, was = _was;
    _Heart heart(WorkPlace place) => (
      place: place,
      ink: switch (place) {
        WorkPlace.next => pal.soft,
        WorkPlace.back => pal.warnSoft,
        WorkPlace.now || WorkPlace.offer => pal.primary,
      },
      // A row leaves its icon out when the words need the room.
      icon: context.roomy,
    );
    return _Turn(
      way: _way,
      from: heart((was ?? widget).place),
      to: heart(widget.place),
      paper: pal.surface,
      children: [
        if (was != null) _layer(was, leaving: true),
        _layer(widget, bare: was != null),
      ],
    );
  }

  /// Both have the same widgets around them, so nothing in a card starts again as it leaves.
  static Widget _layer(WorkCard from, {bool leaving = false, bool bare = true}) => IgnorePointer(
    key: ValueKey(from.place),
    ignoring: leaving,
    child: ExcludeSemantics(
      excluding: leaving,
      child: from.card(bare: bare),
    ),
  );
}

/// The coloured part of a card.
typedef _Heart = ({WorkPlace place, Color ink, bool icon});

/// Shows the last of its children. While there are two the first turns into it.
class _Turn extends MultiChildRenderObjectWidget {
  const _Turn({
    required this.way,
    required this.from,
    required this.to,
    required this.paper,
    required super.children,
  });

  final Animation<double> way;
  final _Heart from, to;
  final Color paper;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTurn(way)
    ..from = from
    ..to = to
    ..paper = paper;

  @override
  void updateRenderObject(BuildContext context, _RenderTurn box) => box
    ..from = from
    ..to = to
    ..paper = paper;
}

class _Layer extends ContainerBoxParentData<RenderBox> {}

class _RenderTurn extends RenderBox with ContainerRenderObjectMixin<RenderBox, _Layer> {
  _RenderTurn(this._way);

  final Animation<double> _way;

  // Only looked at on the way, when every frame is laid out anew.
  late _Heart from, to;
  late Color paper;

  RenderBox get _now => lastChild!;
  RenderBox? get _was => firstChild == lastChild ? null : firstChild;

  /// The old words are gone before the new ones come.
  static const _old = Interval(0, 0.32);
  Interval get _new =>
      to.place == WorkPlace.now ? const Interval(0.2, 0.7) : const Interval(0.36, 0.9);

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Layer) child.parentData = _Layer();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _way.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _way.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => _was != null;

  @override
  void performLayout() {
    final wide = BoxConstraints.tightFor(width: constraints.maxWidth);
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(wide, parentUsesSize: true);
    }
    final end = _now.size.height, start = _was?.size.height ?? end;
    final height = lerpDouble(start, end, Motion.travel.transform(_way.value))!;
    size = constraints.constrain(Size(constraints.maxWidth, _was == null ? end : height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final was = _was;
    if (was == null) return context.paintChild(_now, offset);
    // The colour runs ahead: it has filled the card before the card is in its new shape.
    final way = _way.value, filling = to.place == WorkPlace.now;
    final t = (filling ? Motion.out : Motion.travel).transform(way);
    final heart = RRect.lerp(_shape(from, was.size), _shape(to, filling ? size : _now.size), t)!;
    final card = Corner.large.toRRect(Offset.zero & size);
    context.pushClipRRect(needsCompositing, offset, Offset.zero & size, card, (context, offset) {
      context.canvas
        ..drawRect(offset & size, Paint()..color = paper)
        ..drawRRect(heart.shift(offset), Paint()..color = Color.lerp(from.ink, to.ink, t)!);
      _fade(context, offset, was, 1 - _old.transform(way));
      if (filling) {
        // Its words are made for the colour, so they show no sooner than it has reached them.
        context.pushClipRRect(needsCompositing, offset, heart.outerRect, heart, (context, offset) {
          _fade(context, offset, _now, _new.transform(way));
        });
      } else {
        _fade(context, offset, _now, _new.transform(way));
      }
    });
  }

  static void _fade(PaintingContext context, Offset offset, RenderBox child, double strength) =>
      context.pushOpacity(offset, (strength * 255).round(), (context, offset) {
        context.paintChild(child, offset);
      });

  /// Where the heart of a card is when the card has this [size].
  static RRect _shape(_Heart heart, Size size) {
    // As high as a [SwipeToConfirm], and as large as an [IconWell].
    const margin = WorkCard.margin, track = 68.0, icon = 42.0;
    return switch (heart.place) {
      WorkPlace.now => Corner.large.toRRect(Offset.zero & size),
      WorkPlace.offer => RRect.fromLTRBR(
        margin,
        size.height - margin - track,
        size.width - margin,
        size.height - margin,
        const Radius.circular(track / 2),
      ),
      WorkPlace.next || WorkPlace.back when heart.icon => RRect.fromRectAndRadius(
        Rect.fromLTWH(margin, (size.height - icon) / 2, icon, icon),
        const Radius.circular(icon / 2),
      ),
      WorkPlace.next || WorkPlace.back => RRect.fromRectAndRadius(
        Offset(margin, size.height / 2) & Size.zero,
        Radius.zero,
      ),
    };
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _now.hitTest(result, position: position);
}
