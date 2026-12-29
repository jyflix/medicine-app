import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'decisions.dart';
import 'large_text.dart';
import 'order_steps.dart';
import 'ring_row.dart';

/// A rider at the counter, and what they came for.
@immutable
final class RiderHere {
  const RiderHere(this.rider, this.bags);

  final Contact rider;

  /// What they have not been given yet: bags that are ready first, then the one they have
  /// waited for longest.
  final List<Order> bags;

  /// The bag to hand out first.
  Order get next => bags.first;

  /// Since when they wait for it.
  DateTime get since => next.riderHereAt!;

  /// Whether it is packed, so that it can go with them at once.
  bool get isReady => next.status == OrderStatus.packed;
  String get name => firstNameOf(rider.name, unknown: 'The rider');
}

/// "Kiran is here". The last two words stay together where all of them need a second line.
String isHere(String name) => '$name is\u00a0here';

/// "Kiran is here, 3 min", about an order whose rider stands at the counter.
String hereLabel(Order order, DateTime now) {
  final waited = now.difference(order.riderHereAt!);
  return [
    isHere(firstNameOf(order.rider?.name ?? '', unknown: 'The rider')),
    if (waited.inMinutes > 0) spanLabel(waited),
  ].join(', ');
}

/// Everybody who stands at the counter for a bag. Whoever can have one at once comes first,
/// then whoever waits longest.
final ridersHereProvider = Provider<List<RiderHere>>((ref) {
  final bags = <String, List<Order>>{};
  for (final o in ref.watch(openOrdersNowProvider)) {
    if (o.riderHereAt == null || o.rider == null || o.isOut) continue;
    (bags[o.rider!.id] ??= []).add(o);
  }
  int inOrder(Order a, Order b) {
    final ready = b.status.index - a.status.index;
    return ready != 0 ? ready : a.riderHereAt!.compareTo(b.riderHereAt!);
  }

  final here = [for (final own in bags.values) RiderHere(own.first.rider!, own..sort(inOrder))];
  return here..sort((a, b) => inOrder(a.next, b.next));
});

/// Those that somebody has pushed up at the top edge, by rider and by when they came, so that their
/// next visit shows again.
final _awayProvider = NotifierProvider<_Away, Set<(String, DateTime)>>(_Away.new);

class _Away extends Notifier<Set<(String, DateTime)>> {
  @override
  Set<(String, DateTime)> build() => const {};

  void put(RiderHere who) => state = {...state, (who.rider.id, who.since)};
}

/// Those that call for whoever hands out the bags. The first one is on show.
final _callingProvider = Provider<List<RiderHere>>((ref) {
  final isCalled = switch (ref.watch(roleProvider)) {
    Role.shopkeeper || Role.admin => ref.watch(getsWorkProvider),
    _ => false,
  };
  if (!isCalled) return const [];
  final away = ref.watch(_awayProvider);
  return [
    for (final here in ref.watch(ridersHereProvider))
      if (!away.contains((here.rider.id, here.since))) here,
  ];
});

/// Tells every page of the shop that a rider stands at the counter. Their name and the code
/// they ask for drop in at the top edge, and stay until they have the bag or somebody pushes
/// them up. The page makes room, so that nothing is covered.
///
/// The order's own page tells it itself.
class RidersHere extends ConsumerStatefulWidget {
  const RidersHere({super.key, required this.router, required this.child});

  /// Knows which page is on show, and leads to the order.
  final GoRouter router;
  final Widget child;

  /// Everybody at the counter who is not on show at the top edge, for a page that lists them.
  static List<RiderHere> others(BuildContext context, WidgetRef ref) {
    final all = ref.watch(ridersHereProvider);
    if (context.findAncestorWidgetOfExactType<RidersHere>() == null) return all;
    final onTop = ref.watch(_callingProvider).firstOrNull?.rider.id;
    return [...all.where((here) => here.rider.id != onTop)];
  }

  @override
  ConsumerState<RidersHere> createState() => _RidersHereState();
}

/// How somebody leaves the top edge.
enum _Exit {
  /// Pushed up, or not worth a word any more.
  up,

  /// They have typed the code, so the capsule has done its work.
  used,
}

class _RidersHereState extends ConsumerState<RidersHere> with SingleTickerProviderStateMixin {
  /// The page only moves when no finger is on its way to something.
  static const _calm = Duration(milliseconds: 600);

  /// How much room the page has made.
  late final _room = AnimationController(
    vsync: this,
    duration: Motion.slow,
    reverseDuration: Motion.base,
  );

  /// Who is on show. They keep their room until it has closed.
  RiderHere? _now;

  /// How they leave. Null while they are wanted.
  _Exit? _exit;

  /// Whether nobody is to be seen. The room of the last one may still be open.
  bool _isGone = true;

  /// The fingers on the page, and what waits until they have been gone for [_calm].
  var _fingers = 0;
  Timer? _still;
  VoidCallback? _later;

  /// The keyboard leaves so little of the screen that the page needs all of it.
  bool _isTight = false;

  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_look);
    ref.listenManual(_callingProvider, (_, _) => _look(), fireImmediately: true);
    _room.addStatusListener((_) => _tidy());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final isTight = keyboard > 0 && MediaQuery.sizeOf(context).height - keyboard < 480;
    if (isTight == _isTight) return;
    _isTight = isTight;
    _look();
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_look);
    _still?.cancel();
    _room.dispose();
    super.dispose();
  }

  /// Whom to show on this page.
  RiderHere? get _wanted {
    if (_isTight) return null;
    final page = widget.router.state.uri.path;
    return ref
        .read(_callingProvider)
        .where((here) => page != Paths.shopOrder(here.next.id))
        .firstOrNull;
  }

  void _look() {
    // Pages come and go in the middle of a frame, when nothing else may change.
    Future.microtask(() {
      if (mounted) _follow();
    }).ignore();
  }

  /// Brings the top edge in line with [_wanted]: lets somebody come, or sends whoever is on show
  /// away first.
  void _follow() {
    final now = _now, next = _wanted;
    if (_isGone) {
      if (next != null) _room.isDismissed ? _whenCalm(_come) : _come();
      return;
    }
    // Whoever is on the way out goes first.
    if (_exit != null || now == null) return;
    if (next?.next.id == now.next.id) {
      if (next != now) setState(() => _now = next);
      return;
    }
    final bag = ref.read(orderNowProvider(now.next.id));
    final hasIt = bag != null && bag.isOut && bag.rider?.id == now.rider.id;
    setState(() => _exit = hasIt ? _Exit.used : _Exit.up);
    if (!hasIt && next == null) _close();
  }

  void _come() {
    final next = _wanted;
    if (next == null) return;
    setState(() {
      _now = next;
      _exit = null;
      _isGone = false;
    });
    Motion.reduced(context) ? _room.value = 1 : _room.forward().ignore();
  }

  void _close() => Motion.reduced(context) ? _room.value = 0 : _room.reverse().ignore();

  /// Whoever was there is out of sight.
  void _gone() {
    _isGone = true;
    if (_wanted != null) return _come();
    if (_room.isDismissed) return _tidy();
    if (_room.status != AnimationStatus.reverse) _whenCalm(_close);
  }

  /// Nobody is left above the edge once the room has closed.
  void _tidy() {
    if (_isGone && _room.isDismissed && _now != null && mounted) setState(() => _now = null);
  }

  void _whenCalm(VoidCallback then) {
    if (_fingers == 0 && _still == null) return then();
    _later = then;
  }

  void _lifted() {
    _fingers = math.max(0, _fingers - 1);
    _still?.cancel();
    _still = Timer(_calm, () {
      _still = null;
      final later = _later;
      if (_fingers > 0 || later == null) return;
      _later = null;
      later();
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context), now = _now;
    final others = ref.watch(_callingProvider).where((r) => r.rider.id != now?.rider.id);
    final page = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _fingers++,
      onPointerUp: (_) => _lifted(),
      onPointerCancel: (_) => _lifted(),
      child: widget.child,
    );
    final capsule = Padding(
      padding: EdgeInsets.fromLTRB(Gap.m, media.padding.top + 6, Gap.m, 10),
      child: now == null
          ? const SizedBox(width: double.infinity)
          : Center(
              heightFactor: 1,
              child: _Capsule(
                now,
                key: ValueKey((now.rider.id, now.next.id)),
                next: others.firstOrNull?.name,
                exit: _exit,
                onTap: () =>
                    widget.router.push<void>(Paths.shopOrder((_now ?? now).next.id)).ignore(),
                onAway: () => ref.read(_awayProvider.notifier).put(now),
                onGone: _gone,
              ),
            ),
    );
    return TellsNews(
      (news) => news.id.startsWith('ntc_here_'),
      child: ColoredBox(
        color: context.pal.bg,
        child: AnimatedBuilder(
          animation: _room,
          child: page,
          builder: (context, page) {
            final open = Motion.out.transform(_room.value), left = 1 - open;
            return CustomMultiChildLayout(
              delegate: _Room(open),
              children: [
                LayoutId(
                  id: _Part.page,
                  child: MediaQuery(
                    data: media.copyWith(
                      padding: media.padding.copyWith(top: media.padding.top * left),
                      viewPadding: media.viewPadding.copyWith(top: media.viewPadding.top * left),
                    ),
                    child: page!,
                  ),
                ),
                LayoutId(id: _Part.capsule, child: capsule),
              ],
            );
          },
        ),
      ),
    );
  }
}

enum _Part { page, capsule }

/// Moves the top edge of the page down by what the capsule needs.
class _Room extends MultiChildLayoutDelegate {
  _Room(this.open);

  final double open;

  @override
  void performLayout(Size size) {
    final all = layoutChild(_Part.capsule, BoxConstraints(maxWidth: size.width)).height;
    final top = all * open;
    layoutChild(_Part.page, BoxConstraints.tight(Size(size.width, size.height - top)));
    positionChild(_Part.page, Offset(0, top));
    positionChild(_Part.capsule, Offset(0, top - all));
  }

  @override
  bool shouldRelayout(_Room old) => old.open != open;
}

/// Both halves of the capsule: who is here, and the code they ask for.
class _Capsule extends StatefulWidget {
  const _Capsule(
    this.who, {
    super.key,
    required this.next,
    required this.exit,
    required this.onTap,
    required this.onAway,
    required this.onGone,
  });

  final RiderHere who;

  /// The name of another one who waits as well.
  final String? next;

  /// Null while they wait.
  final _Exit? exit;
  final VoidCallback onTap, onAway, onGone;

  @override
  State<_Capsule> createState() => _CapsuleState();
}

class _CapsuleState extends State<_Capsule> with TickerProviderStateMixin {
  /// 0 above the edge, 1 in its place.
  late final _y = AnimationController.unbounded(vsync: this);

  /// The tick, and then the two halves on their way down.
  late final _end = AnimationController(vsync: this, duration: const Duration(milliseconds: 1180));

  /// When the halves come apart, as a share of [_end].
  static const _parts = 0.46;

  static const _round = Radius.circular(34), _seam = Radius.circular(9);

  /// How far the capsule has to go to be out of sight. Measured when a finger takes hold of it.
  double _reach = 90;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _end.addListener(_onEnd);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _go(1, spring: Motion.bouncy);
  }

  @override
  void didUpdateWidget(_Capsule old) {
    super.didUpdateWidget(old);
    if (widget.exit == old.exit) return;
    switch (widget.exit) {
      case null:
        _go(1);
      case _Exit.up:
        _go(0);
      case _Exit.used:
        Haptics.success();
        _end.forward(from: 0).whenComplete(widget.onGone).ignore();
    }
  }

  @override
  void dispose() {
    _y.dispose();
    _end.dispose();
    super.dispose();
  }

  bool _isApart = false;

  void _onEnd() {
    if (_isApart || _end.value < _parts) return;
    _isApart = true;
    Haptics.snap();
  }

  void _go(double to, {SpringDescription? spring, double? speed}) {
    void there() {
      if (mounted && to == 0) widget.onGone();
    }

    if (Motion.reduced(context)) {
      _y.value = to;
      WidgetsBinding.instance.addPostFrameCallback((_) => there());
      return;
    }
    _y
        .animateWith(
          SpringSimulation(
            spring ?? Motion.snappy,
            _y.value,
            to,
            speed ?? _y.velocity,
            snapToEnd: true,
          ),
        )
        .whenComplete(there)
        .ignore();
  }

  void _drag(DragUpdateDetails d) {
    // It goes along upwards, and gives only a little downwards.
    final by = d.delta.dy / _reach;
    _y.value += _y.value > 1 && by > 0 ? by * 0.2 : by;
  }

  void _letGo(DragEndDetails d) {
    final speed = (d.primaryVelocity ?? 0) / _reach;
    if (_y.value < 0.8 || speed < -1.4) {
      Haptics.tap();
      return widget.onAway();
    }
    _go(1, speed: speed);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, who = widget.who, order = who.next;
    final large = isLargeText(context), code = who.isReady ? order.pickupCode : null;
    final left = _Half(
      color: pal.surface,
      shape: BorderRadius.only(
        topLeft: _round,
        topRight: large ? _round : _seam,
        bottomLeft: large ? _seam : _round,
        bottomRight: _seam,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(large ? 20 : 13, 11, 12, 11),
        child: Row(
          children: [
            if (context.roomy) ...[
              Avatar(name: who.rider.name, tint: tintOf(who.rider.id), size: 42),
              const SizedBox(width: 11),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  WholeWords(child: Text(isHere(who.name), style: context.text.titleMedium)),
                  Text(
                    [
                      order.number,
                      if (widget.next case final next?) '$next is here too',
                    ].join(', '),
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final right = _Half(
      color: code == null ? pal.soft : pal.accent,
      shape: BorderRadius.only(
        topLeft: _seam,
        topRight: large ? _seam : _round,
        bottomLeft: large ? _round : _seam,
        bottomRight: _round,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: large ? 20 : 17, vertical: large ? 8 : 0),
        child: Center(
          widthFactor: 1,
          heightFactor: large ? 1 : null,
          child: AnimatedBuilder(
            animation: _end,
            builder: (context, digits) => _Tick(
              // Still there for a moment, so that eyes find it.
              drawn: Interval(0.06, 0.26, curve: Motion.travel.flipped).transform(_end.value),
              color: pal.onAccent,
              child: digits!,
            ),
            child: Swap(
              child: code == null
                  ? Text(
                      'Pack',
                      key: const ValueKey('pack'),
                      style: context.text.labelLarge!.copyWith(color: pal.onSoft),
                    )
                  : _Digits(code, key: ValueKey(code), color: pal.onAccent, size: large ? 44 : 34),
            ),
          ),
        ),
      ),
    );

    final spoken = [
      '${who.name} is here for ${order.number}',
      code == null ? 'It is not packed yet' : 'The code is ${code.split('').join(', ')}',
      if (widget.next case final next?) '$next is here too',
    ].join('. ');
    final whole = AnimatedBuilder(
      animation: _end,
      builder: (context, _) {
        final away = ((_end.value - _parts) / (1 - _parts)).clamp(0.0, 1.0);
        return CustomPaint(
          painter: _Shadow(pal, 1 - (away * 6).clamp(0, 1)),
          child: large
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 2,
                  children: [_falling(left, -1, away), _falling(right, 1, away)],
                )
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 2,
                    children: [
                      Expanded(child: _falling(left, -1, away)),
                      _falling(right, 1, away),
                    ],
                  ),
                ),
        );
      },
    );
    return IgnorePointer(
      ignoring: widget.exit != null,
      child: Semantics(
        container: true,
        liveRegion: true,
        onDismiss: widget.onAway,
        child: GestureDetector(
          excludeFromSemantics: true,
          onVerticalDragStart: (_) => _reach = context.size!.height + 24,
          onVerticalDragUpdate: _drag,
          onVerticalDragEnd: _letGo,
          child: AnimatedBuilder(
            animation: _y,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, (_y.value - 1) * _reach),
              // Lands wide like a drop, then finds its size.
              child: Transform.scale(scaleX: 0.86 + 0.14 * math.min(_y.value, 1.1), child: child),
            ),
            child: Pressable(
              onTap: widget.onTap,
              label: spoken,
              depth: 0.985,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460, minHeight: 66),
                child: whole,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A half on its way: it clicks off to its side, and then it only falls.
  static Widget _falling(Widget half, int side, double t) {
    final off = Motion.out.transform((t * 5).clamp(0, 1));
    return Opacity(
      opacity: 1 - ((t - 0.62) / 0.38).clamp(0, 1),
      child: Transform.translate(
        offset: Offset(side * (9 * off + 46 * t), 560 * t * t - 34 * math.sin(math.pi * t) * off),
        child: Transform.rotate(angle: side * 0.62 * t * off, child: half),
      ),
    );
  }
}

class _Half extends StatelessWidget {
  const _Half({required this.color, required this.shape, required this.child});

  final Color color;
  final BorderRadius shape;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: Motion.reduced(context) ? Duration.zero : Motion.base,
    curve: Motion.out,
    decoration: BoxDecoration(color: color, borderRadius: shape),
    child: child,
  );
}

/// The shadow under both halves. It would lie on one of them if each had its own.
class _Shadow extends CustomPainter {
  const _Shadow(this.pal, this.strength);

  final Pal pal;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength == 0) return;
    final shape = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(34));
    for (final s in pal.lift) {
      canvas.drawRRect(
        shape.shift(s.offset).inflate(s.spreadRadius),
        s.toPaint()..color = s.color.withValues(alpha: s.color.a * strength),
      );
    }
    canvas.drawRRect(
      shape.inflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = pal.line.withValues(alpha: pal.line.a * strength),
    );
  }

  @override
  bool shouldRepaint(_Shadow old) => old.strength != strength || old.pal != pal;
}

/// Four digits that pop up one after the other, big enough to read from a metre away.
class _Digits extends StatefulWidget {
  const _Digits(this.code, {super.key, required this.color, required this.size});

  final String code;
  final Color color;
  final double size;

  @override
  State<_Digits> createState() => _DigitsState();
}

class _DigitsState extends State<_Digits> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 760));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_run.isAnimating || _run.isCompleted) return;
    Motion.reduced(context) ? _run.value = 1 : _run.forward().ignore();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: widget.size * 0.16,
      children: [
        for (final (i, digit) in widget.code.split('').indexed)
          ScaleTransition(
            scale: CurvedAnimation(
              parent: _run,
              curve: Interval(0.3 + 0.1 * i, 0.7 + 0.1 * i, curve: Motion.pop),
            ),
            child: Text(digit, style: numberStyle(widget.size, color: widget.color)),
          ),
      ],
    ),
  );
}

/// A tick that takes the place of [child] while it is [drawn].
class _Tick extends StatelessWidget {
  const _Tick({required this.drawn, required this.color, required this.child});

  final double drawn;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: drawn == 0 ? null : _TickPainter(drawn, color),
    child: Opacity(
      opacity: (1 - drawn * 2.5).clamp(0, 1),
      child: Transform.translate(offset: Offset(0, -10 * drawn), child: child),
    ),
  );
}

class _TickPainter extends CustomPainter {
  const _TickPainter(this.drawn, this.color);

  final double drawn;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final path = Path()
      ..moveTo(c.dx - 14, c.dy + 1)
      ..lineTo(c.dx - 4, c.dy + 11)
      ..lineTo(c.dx + 15, c.dy - 10);
    final line = path.computeMetrics().first;
    canvas.drawPath(
      line.extractPath(0, line.length * drawn),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.drawn != drawn || old.color != color;
}
