import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A place at the till that things travel to and from: the picture on a line of the bill, the
/// amount to pay, a bill that was put aside.
///
/// What is on its way is not there yet, so until it lands its place stays empty.
class Landing extends StatefulWidget {
  const Landing(
    this.id, {
    super.key,
    this.under,
    this.bounces = false,
    this.long = false,
    required this.child,
  });

  final String id;

  /// The place this one goes under when its page scrolls.
  final String? under;

  /// Whether things drop onto it, which it feels.
  final bool bounces;

  /// May be longer than the screen, so whatever part of it can be seen will do.
  final bool long;
  final Widget child;

  static final _all = <_LandingState>[];
  static final _expected = _Expected();

  static _LandingState? _find(String id) =>
      _all.where((l) => l.widget.id == id && l.rect != null).lastOrNull;

  /// Where the place with this [id] is on the screen. Null while nobody can see it.
  static Rect? of(String id) => _find(id)?.rect;

  /// Moves what is at [from] over to [to], for something that is on this page and on the next
  /// one. [draw] shows it at every point of its way, from 0 to 1.
  static void travel(
    BuildContext context, {
    required String from,
    required String to,
    required Widget Function(double t) draw,
  }) => _carry(context, of(from), [to], hiding: [from, to], time: Motion.base, draw: draw);

  /// Drops something from [start] onto the first of [onto] that can be seen. The first one stays
  /// [empty] until then.
  static void drop(
    BuildContext context, {
    required Rect? start,
    required List<String> onto,
    required bool empty,
    required VoidCallback onLanded,
    required Widget child,
  }) {
    final far = start == null ? 0 : (start.center - (of(onto.last) ?? start).center).distance;
    _carry(
      context,
      start,
      onto,
      hiding: [if (empty) onto.first],
      // On a tablet the bill is on the other side of the screen.
      time: Duration(milliseconds: (180 + far * 0.3).clamp(220, 340).round()),
      draw: (_) => child,
      onLanded: onLanded,
    );
  }

  /// With less movement, or with nowhere to start from, it is there at once.
  static void _carry(
    BuildContext context,
    Rect? start,
    List<String> to, {
    required List<String> hiding,
    required Duration time,
    required Widget Function(double t) draw,
    VoidCallback? onLanded,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (start == null || overlay == null || Motion.reduced(context)) return onLanded?.call();
    _expected.add(hiding);
    Flight.launch(
      overlay,
      time: time,
      at: 1,
      onReach: () {
        _expected.remove(hiding);
        to.map(_find).nonNulls.firstOrNull?._feel();
        onLanded?.call();
      },
      builder: (way) => _Carried(way: way, start: start, to: to, draw: draw),
    );
  }

  @override
  State<Landing> createState() => _LandingState();
}

/// The places that stay empty for now, each as often as something is on its way there.
class _Expected extends ChangeNotifier {
  final _ids = <String>[];

  bool has(String id) => _ids.contains(id);

  void add(List<String> ids) {
    _ids.addAll(ids);
    notifyListeners();
  }

  void remove(List<String> ids) {
    ids.forEach(_ids.remove);
    notifyListeners();
  }
}

class _LandingState extends State<Landing> with SingleTickerProviderStateMixin {
  /// How far it is pressed down.
  late final _press = AnimationController.unbounded(vsync: this, value: 0);
  bool _onShow = true;

  static final _spring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 340),
    bounce: 0.5,
  );

  void _feel() {
    if (!widget.bounces) return;
    _press.animateWith(SpringSimulation(_spring, _press.value, 0, 14, snapToEnd: true)).ignore();
  }

  /// Null while it is on another page, or has scrolled away.
  Rect? get rect {
    final box = mounted && _onShow ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    final screen = MediaQuery.sizeOf(context);
    final seen = Rect.fromLTRB(
      0,
      widget.under == null ? 0 : Landing.of(widget.under!)?.bottom ?? 0,
      screen.width,
      screen.height - MediaQuery.paddingOf(context).bottom,
    );
    if (widget.long) return rect.overlaps(seen) ? rect.intersect(seen) : null;
    return seen.contains(rect.center) ? rect : null;
  }

  @override
  void initState() {
    super.initState();
    Landing._all.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onShow = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    Landing._all.remove(this);
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Landing._expected,
    builder: (context, child) => Opacity(
      opacity: Landing._expected.has(widget.id) ? 0 : 1,
      alwaysIncludeSemantics: true,
      child: child,
    ),
    child: widget.bounces
        ? AnimatedBuilder(
            animation: _press,
            builder: (context, child) => Transform.scale(
              scaleX: 1 + _press.value * 0.16,
              scaleY: 1 - _press.value * 0.2,
              alignment: Alignment.bottomCenter,
              child: child,
            ),
            child: widget.child,
          )
        : widget.child,
  );
}

class _Carried extends StatefulWidget {
  const _Carried({required this.way, required this.start, required this.to, required this.draw});

  final Animation<double> way;
  final Rect start;
  final List<String> to;
  final Widget Function(double t) draw;

  @override
  State<_Carried> createState() => _CarriedState();
}

class _CarriedState extends State<_Carried> {
  /// Followed all the way, because the place may still be moving, or only just appear.
  late Rect _end = widget.start;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.way,
    builder: (context, _) {
      _end = widget.to.map(Landing.of).nonNulls.firstOrNull ?? _end;
      final t = Motion.travel.transform(widget.way.value);
      return Stack(
        children: [
          Positioned.fromRect(rect: Rect.lerp(widget.start, _end, t)!, child: widget.draw(t)),
        ],
      );
    },
  );
}

/// Where the picture of the pack is that the widget at [from] shows. Null when it has none.
Rect? packIn(BuildContext from) {
  RenderBox? box;
  void look(Element element) {
    if (box != null) return;
    if (element.widget is MedicineArt) {
      box = element.findRenderObject() as RenderBox?;
    } else {
      element.visitChildElements(look);
    }
  }

  from.visitChildElements(look);
  return switch (box) {
    final box? => MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size),
    null => null,
  };
}
