import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/sales.dart';
import '../../staff/pulse.dart';
import '../../staff/words.dart';

/// The pulse of the pharmacy: the amount of a new sale pops up on the map, falls into the
/// total and comes apart there. Until it lands the sale is in none of the figures, so the
/// number, the bar of this hour and all the rest move in that very moment.
///
/// Lay it over the whole page. Sales that come in at the same time fall together. When there
/// is nothing to fall into, or less movement is asked for, they are counted straight away.
class SaleDrop extends ConsumerStatefulWidget {
  const SaleDrop({super.key, required this.from, required this.into, required this.onLand});

  /// The map, and the number.
  final GlobalKey from, into;
  final VoidCallback onLand;

  @override
  ConsumerState<SaleDrop> createState() => _SaleDropState();
}

/// The sales that are falling right now.
typedef _Load = ({List<String> ids, Money amount, bool counter});

class _SaleDropState extends ConsumerState<SaleDrop> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: _Fall.time)..addListener(_onStep);
  late final _filled = _run.drive(_Fall.filled);
  _Load? _load;
  bool _landed = false;

  /// What the status bar and the tabs cover.
  EdgeInsets _covered = EdgeInsets.zero;

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  void _start() {
    if (!mounted || _load != null) return;
    final sales = ref.read(arrivingProvider);
    if (sales.isEmpty) return;
    final load = (
      ids: [for (final o in sales) o.id],
      amount: whole(Money.sum(sales.map((o) => o.sale))),
      counter: sales.every((o) => o.isCounter),
    );
    if (Motion.reduced(context) || _route() == null) {
      _count(load);
      return;
    }
    _landed = false;
    setState(() => _load = load);
    _run.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _load = null);
    }).ignore();
  }

  void _onStep() {
    final load = _load;
    if (load == null || _landed || _run.value < _Fall.landsAt) return;
    _landed = true;
    Haptics.snap();
    _count(load);
    widget.onLand();
  }

  void _count(_Load load) => ref.read(landedProvider.notifier).add(load.ids);

  /// From the middle of what can be seen of the map, above where the number begins, to the
  /// middle of the number. Null when the number is not on the screen.
  (Offset, Offset)? _route() {
    final page = context.findRenderObject();
    final into = _boxOf(widget.into);
    if (page is! RenderBox || !page.hasSize || into == null) return null;
    final here = page.localToGlobal(Offset.zero);
    final screen = _covered.deflateRect(Offset.zero & page.size);
    final number = into.shift(-here), end = number.center;
    // Below the title and above the tabs.
    if (end.dy < screen.top + 70 || end.dy > screen.bottom - 20) return null;
    final map = _boxOf(widget.from)?.shift(-here);
    final top = math.max(screen.top + 60, map?.top ?? 0);
    final start = map == null || map.bottom < top + 60 ? top + 30 : (top + map.bottom) / 2 - 12;
    return (Offset(number.left, math.min(start, end.dy)), end);
  }

  static Rect? _boxOf(GlobalKey key) => switch (key.currentContext?.findRenderObject()) {
    final RenderBox box when box.attached && box.hasSize =>
      box.localToGlobal(Offset.zero) & box.size,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    _covered = MediaQuery.paddingOf(context);
    // What comes in while another tab is open waits until somebody is looking.
    final onShow = TickerMode.valuesOf(context).enabled;
    if (ref.watch(arrivingProvider).isNotEmpty && onShow && _load == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
    final load = _load, pal = context.pal;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox.expand(
          child: load == null
              ? null
              : Flow(
                  delegate: _Fall(_run, _route),
                  children: [
                    _Half(
                      left: true,
                      color: pal.accent,
                      filled: _filled,
                      child: load.ids.length > 1
                          ? Text('${load.ids.length}', style: numberStyle(20, color: pal.onAccent))
                          : Icon(
                              load.counter ? Icons.storefront_rounded : Icons.shopping_bag_rounded,
                              color: pal.onAccent,
                              size: 22,
                            ),
                    ),
                    _Half(
                      left: false,
                      color: pal.primary,
                      filled: _filled,
                      child: Text('+${load.amount}', style: numberStyle(22, color: pal.onPrimary)),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// One half of the capsule that carries the amount.
class _Half extends StatelessWidget {
  const _Half({required this.left, required this.color, required this.filled, required this.child});

  final bool left;
  final Color color;

  /// Goes to zero when the amount has gone over into the number.
  final Animation<double> filled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const end = Radius.circular(26);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: left
              ? const BorderRadius.horizontal(left: end)
              : const BorderRadius.horizontal(right: end),
          boxShadow: [
            BoxShadow(color: context.pal.shadow, blurRadius: 18, offset: const Offset(0, 8)),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(left ? 18 : 14, 0, left ? 12 : 20, 0),
          child: SizedBox(
            height: 50,
            child: Center(
              widthFactor: 1,
              child: FadeTransition(opacity: filled, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pops up, holds still long enough to be read, lifts a little, lets go, and opens where it
/// lands.
class _Fall extends FlowDelegate {
  _Fall(this.run, this.route) : super(repaint: run);

  static const _ms = 1400;
  static const time = Duration(milliseconds: _ms);

  /// When it touches the number, as a share of [time].
  static const landsAt = 1040 / _ms;

  /// Whether the amount is still in the capsule.
  static final filled = Tween(
    begin: 1.0,
    end: 0.0,
  ).chain(CurveTween(curve: const Interval(landsAt, 1110 / _ms)));

  final Animation<double> run;
  final (Offset, Offset)? Function() route;

  double _between(int from, int to, [Curve curve = Curves.linear]) =>
      curve.transform(((run.value * _ms - from) / (to - from)).clamp(0, 1).toDouble());

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) => constraints.loosen();

  @override
  void paintChildren(FlowPaintingContext context) {
    final way = route();
    if (way == null) return;
    final (start, end) = way;
    final left = context.getChildSize(0)!, right = context.getChildSize(1)!;
    final wide = left.width + right.width;
    final pop = _between(0, 320, Motion.pop), lift = _between(600, 780, Curves.easeInOut);
    final fall = _between(780, 1040), hit = math.sin(_between(1040, 1180) * math.pi);
    final part = _between(1090, _ms, Motion.out), hop = _between(1090, _ms);
    // Sideways at an even pace, downwards faster and faster: that is how things fall.
    final at = Offset(
      lerpDouble(start.dx + wide / 2, end.dx, fall)!,
      lerpDouble(start.dy - 14 * lift, end.dy, fall * fall)!,
    );
    final rush = fall < 1 ? fall : 0;
    final x = pop * (1 - 0.06 * rush + 0.14 * hit), y = pop * (1 + 0.1 * rush - 0.3 * hit);
    // The empty halves hop off to both sides, tipping over, and are gone before they land.
    final up = 170 * hop - 150 * hop * hop, small = 1 - 0.4 * hop;
    for (final (i, side) in const [(0, -1), (1, 1)]) {
      final half = i == 0 ? left : right;
      context.paintChild(
        i,
        transform:
            Matrix4.translationValues(
                at.dx + (i == 0 ? left.width - wide : left.width) / 2 * x + side * 64 * part,
                at.dy - up,
                0,
              )
              ..rotateZ(side * 1.2 * part)
              ..scaleByDouble(x * small, y * small, 1, 1)
              ..translateByDouble(-half.width / 2, -half.height / 2, 0, 1),
        opacity: _between(0, 90) * (1 - _between(1180, _ms)),
      );
    }
  }

  @override
  bool shouldRepaint(_Fall old) => old.run != run;
}

/// Gives way for a moment each time [hits] goes up, as if something had landed on it.
class Bump extends StatefulWidget {
  const Bump({super.key, required this.hits, required this.child});

  final int hits;
  final Widget child;

  @override
  State<Bump> createState() => _BumpState();
}

class _BumpState extends State<Bump> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: Motion.slow, value: 1);

  @override
  void didUpdateWidget(Bump old) {
    super.didUpdateWidget(old);
    if (widget.hits > old.hits && !Motion.reduced(context)) _run.forward(from: 0).ignore();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _run,
    builder: (context, child) {
      final t = _run.value;
      final give = math.sin(t * math.pi * 2.4) * (1 - t) * (1 - t);
      return Transform.scale(
        scaleX: 1 + 0.05 * give,
        scaleY: 1 - 0.16 * give,
        alignment: Alignment.bottomLeft,
        child: child,
      );
    },
    child: widget.child,
  );
}
