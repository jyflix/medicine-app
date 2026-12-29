import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../core/format.dart';
import '../core/kit.dart';
import '../core/state/reads.dart';
import '../features/counter/widgets/order_card.dart';
import '../features/ride/rides.dart';
import '../features/ride/widgets/offer_card.dart';
import '../features/staff/order_steps.dart';
import '../features/staff/prescriptions.dart';
import '../features/staff/rx_look.dart';
import 'new_work.dart';

/// Lets new work drop in from the top edge of every tab, like a bag that is put on the counter.
/// It stays until somebody says yes to it, opens it or pushes it up.
///
/// The tab that lists it has no need for that, and whoever was there has seen it.
class WorkTray extends ConsumerStatefulWidget {
  const WorkTray({super.key, required this.tab, required this.child});

  /// The path of the tab on show.
  final String tab;
  final Widget child;

  @override
  ConsumerState<WorkTray> createState() => _WorkTrayState();
}

class _WorkTrayState extends ConsumerState<WorkTray> {
  static const _orderLists = {Paths.shopOrders, Paths.adminOrders};

  /// Offers that the rider has seen, in the list of them or here.
  final _seen = <String>{};

  /// The offer whose swipe is still clicking shut. It is the rider's by then and no offer any
  /// more, but it must not vanish from under their thumb.
  ShownOffer? _taking;

  /// How long the swipe takes to click shut and to show its tick.
  static const _shut = Duration(milliseconds: 490);

  /// A phone on its side has little room above the bar.
  bool get _isLow => MediaQuery.sizeOf(context).height < 480;

  @override
  void didUpdateWidget(WorkTray old) {
    super.didUpdateWidget(old);
    if (old.tab == widget.tab || !{old.tab, widget.tab}.any(_orderLists.contains)) return;
    // Nothing else may change while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _putAway((n) => n.route.startsWith(Paths.shopOrder('')));
    });
  }

  void _putAway(bool Function(Notice notice) which) =>
      ref.read(newWorkProvider.notifier).putAway(which);

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      MediaQuery.withClampedTextScaling(
        // Larger letters would make the whole card so small there that nobody could hit its button.
        maxScaleFactor: _isLow ? 1.3 : double.infinity,
        child: _Pile(
          // Whoever is typing has their eyes and hands on something up there.
          cards: MediaQuery.viewInsetsOf(context).bottom > 0
              ? const []
              : switch (ref.watch(roleProvider)) {
                  Role.shopkeeper || Role.admin => _work(),
                  Role.rider => _offers(),
                  _ => const [],
                },
        ),
      ),
    ],
  );

  List<_Card> _work() {
    final listed = _orderLists.contains(widget.tab);
    final items = [
      for (final item in ref.watch(waitingWorkProvider))
        if (!listed || item.paper != null) item,
    ];
    void all() {
      if (items.every((item) => item.paper != null)) {
        context.push<void>(Paths.shopPrescriptions).ignore();
      } else {
        ref.read(stageProvider.notifier).show(Stage.fresh);
        context.go(ref.read(roleProvider) == Role.admin ? Paths.adminOrders : Paths.shopOrders);
      }
    }

    return [
      for (final item in items)
        (
          id: item.notice.route,
          title: item.paper == null ? 'New order' : 'New prescription',
          more: '${items.length - 1} more waiting',
          onMore: all,
          onAway: () => _putAway((n) => n.route == item.notice.route),
          child: switch (item) {
            WorkItem(:final paper?) => _PaperCard(paper),
            WorkItem(:final order) => OrderCard(order!, pictures: !_isLow),
          },
        ),
    ];
  }

  List<_Card> _offers() {
    final shown = ref.watch(shownOffersProvider), taking = _taking;
    if (widget.tab == Paths.riderHome) {
      _seen
        ..clear()
        ..addAll(shown.map((o) => o.order.id));
      return const [];
    }
    final clock = ref.watch(clockProvider);
    final offers = [
      ?taking,
      for (final o in shown)
        if (o.order.id != taking?.order.id && !_seen.contains(o.order.id)) o,
    ];
    return [
      for (final offer in offers)
        (
          id: offer.order.id,
          title: 'New delivery',
          more: count(offers.length - 1, 'more offer'),
          onMore: () => context.go(Paths.riderHome),
          onAway: () => setState(() => _seen.add(offer.order.id)),
          child: OfferCard(
            order: offer.order,
            until: offer.until,
            now: clock(),
            clock: clock,
            withMap: false,
            onTake: () => _take(offer),
            onPass: () => _pass(offer.order.id),
            onRanOut: () => ref.read(offerBoardProvider.notifier).ranOut(offer.order.id),
          ),
        ),
    ];
  }

  Future<void> _take(ShownOffer offer) async {
    setState(() => _taking = offer);
    final shut = Future<void>.delayed(_shut);
    try {
      await ref.read(apiProvider).takeJob(offer.order.id);
    } on Object {
      if (mounted) setState(() => _taking = null);
      rethrow;
    }
    shut.then((_) => _goOn(offer.order.id)).ignore();
  }

  /// To the job, or to the list of them when there is another one to finish first.
  void _goOn(String id) {
    if (!mounted) return;
    setState(() => _taking = null);
    if (!TickerMode.valuesOf(context).enabled) return;
    final now = ref.read(clockProvider)();
    final first = ref.read(jobsProvider).where((o) => !o.isForLater(now)).firstOrNull;
    first?.id == id ? context.push<void>(Paths.riderJob(id)).ignore() : context.go(Paths.riderHome);
  }

  void _pass(String id) {
    final board = ref.read(offerBoardProvider.notifier)..pass(id);
    Toast.show(
      context,
      'Order declined',
      icon: Icons.waving_hand_rounded,
      action: 'Undo',
      onAction: () => board.keep(id),
      stay: OfferBoard.regret,
    );
  }
}

/// A prescription that came without an order.
class _PaperCard extends StatelessWidget {
  const _PaperCard(this.paper);

  final Prescription paper;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(14),
    onTap: () => openPrescription(context, paper.id),
    label: ['New prescription for ${paper.patientName}', ?paper.sender].join(', '),
    child: Row(
      children: [
        if (context.roomy) ...[RxThumb(paper, width: 54), const SizedBox(width: 14)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text('New prescription', style: context.text.titleMedium),
              Text(paper.patientName, style: context.text.bodySmall),
            ],
          ),
        ),
        const SizedBox(width: Gap.m),
        DecoratedBox(
          decoration: BoxDecoration(color: context.pal.primary, shape: BoxShape.circle),
          child: SizedBox.square(
            dimension: 44,
            child: Icon(Icons.arrow_forward_rounded, size: 22, color: context.pal.onPrimary),
          ),
        ),
      ],
    ),
  );
}

// ── The pile ────────────────────────────────────────────────────────────────

/// Something that came in, as a card for the pile. The [_Pile] tells its cards apart by their id.
typedef _Card = ({
  String id,

  /// What it is, for whoever cannot see it drop.
  String title,

  /// What to say about the ones behind it, if there are any, and where they are.
  String more,
  VoidCallback onMore,

  /// Pushed up.
  VoidCallback onAway,
  Widget child,
});

/// The first card in front, and an edge of the others behind it. When it leaves, the next one is
/// already there.
class _Pile extends ConsumerStatefulWidget {
  const _Pile({required this.cards});

  final List<_Card> cards;

  @override
  ConsumerState<_Pile> createState() => _PileState();
}

class _PileState extends ConsumerState<_Pile> with SingleTickerProviderStateMixin {
  late final _hop = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));

  /// Those on their way up, the one that left last on top.
  final List<_Card> _leaving = [];

  /// Was in front until another one came back and falls on top of it.
  _Card? _under;

  /// How softly the page comes back below the card.
  static const _veil = 56.0;

  _Card? get _front => widget.cards.firstOrNull;

  @override
  void didUpdateWidget(_Pile old) {
    super.didUpdateWidget(old);
    final before = old.cards.firstOrNull, now = _front;
    if (before?.id == now?.id) return;
    _under = null;
    if (before != null) {
      widget.cards.any((c) => c.id == before.id) ? _under = before : _leaving.add(before);
    }
    _leaving.removeWhere((c) => c.id == now?.id);
  }

  @override
  void dispose() {
    _hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // It moves with the bell, so that eyes find what the ears heard.
    ref.listen(ringsProvider, (_, _) {
      if (_front != null && !Motion.reduced(context)) _hop.forward(from: 0).ignore();
    });
    final front = _front, bg = context.pal.bg;
    return Align(
      alignment: Alignment.topCenter,
      child: Stack(
        children: [
          // The page makes way down to the foot of the card, so that nothing peeks out beside it.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: front == null ? 0 : 1,
                duration: Motion.reduced(context) ? Duration.zero : Motion.base,
                child: LayoutBuilder(
                  builder: (context, box) => DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [bg, bg, bg.withValues(alpha: 0)],
                        stops: [0, (1 - _veil / box.maxHeight).clamp(0, 1), 1],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: Align(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: AnimatedBuilder(
                  animation: _hop,
                  builder: (context, child) =>
                      Transform.translate(offset: Offset(0, _hopAt(_hop.value)), child: child),
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      if (_under case final under?) _Drop(key: ValueKey(under.id), card: under),
                      if (front != null)
                        _Drop(
                          key: ValueKey(front.id),
                          card: front,
                          more: widget.cards.length - 1,
                          wasBehind: _leaving.isNotEmpty,
                          onArrived: () {
                            if (_under != null) setState(() => _under = null);
                          },
                        ),
                      for (final card in _leaving)
                        _Drop(
                          key: ValueKey(card.id),
                          card: card,
                          here: false,
                          onArrived: () => setState(() => _leaving.remove(card)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Two little hops, like the two clicks of the bell.
  static double _hopAt(double t) => -9 * math.sin(2 * math.pi * t).abs() * (1 - t);
}

/// One card of the pile: it falls into place, follows the finger that pushes it, and flies off
/// over the top edge.
class _Drop extends StatefulWidget {
  const _Drop({
    super.key,
    required this.card,
    this.more = 0,
    this.here = true,
    this.wasBehind = false,
    this.onArrived,
  });

  final _Card card;

  /// How many there are behind it.
  final int more;

  /// Whether it belongs here, or on the other side of the edge.
  final bool here;

  /// It lay behind another one, so it comes forward instead of falling.
  final bool wasBehind;
  final VoidCallback? onArrived;

  @override
  State<_Drop> createState() => _DropState();
}

class _DropState extends State<_Drop> with TickerProviderStateMixin {
  /// 1 in place, 0 above the edge.
  late final AnimationController _y;

  /// 0 behind another card, 1 at the front.
  late final AnimationController _forward;
  bool _started = false;

  /// The way from above the edge into place, in logical pixels. Turns the way of a finger into a
  /// share of it.
  double _reach = 1;

  /// Runs while it is so new that a tap cannot be an answer to it.
  Timer? _aiming;
  static const _aimed = Duration(milliseconds: 600);

  /// Whether it fell from the edge. Then a tap that comes too soon was meant for the page below,
  /// which gets it. One that came forward stood in the way of a second tap on the one before it.
  late final bool _fell = !widget.wasBehind;

  /// Room below for the shadow, which leaves with the card: nothing stays at the edge.
  static const _shadow = 28.0;

  /// What a message at the top edge takes. The card makes room for that, but not on its way out.
  double _room = Toast.room.value;

  @override
  void initState() {
    super.initState();
    _y = AnimationController.unbounded(vsync: this, value: widget.wasBehind ? 1 : 0);
    _forward = AnimationController(
      vsync: this,
      duration: Motion.base,
      value: widget.wasBehind ? 0 : 1,
    );
    Toast.room.addListener(_makeRoom);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _aiming = Timer(_aimed, () => setState(() => _aiming = null));
    if (_fell) return _settle(spring: Motion.bouncy);
    Motion.reduced(context) ? _forward.value = 1 : _forward.forward().ignore();
  }

  @override
  void didUpdateWidget(_Drop old) {
    super.didUpdateWidget(old);
    if (old.here != widget.here) _settle();
  }

  @override
  void dispose() {
    _aiming?.cancel();
    Toast.room.removeListener(_makeRoom);
    _y.dispose();
    _forward.dispose();
    super.dispose();
  }

  void _makeRoom() {
    if (widget.here) setState(() => _room = Toast.room.value);
  }

  /// To where it belongs, from wherever it is and as fast as it is going.
  void _settle({SpringDescription? spring, double? speed}) {
    final to = widget.here ? 1.0 : 0.0;
    void arrived() {
      if (mounted) widget.onArrived?.call();
    }

    if (Motion.reduced(context)) {
      _y.value = to;
      WidgetsBinding.instance.addPostFrameCallback((_) => arrived());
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
        .whenComplete(arrived)
        .ignore();
  }

  void _drag(DragUpdateDetails d) {
    // It goes along upwards, and gives only a little downwards.
    final by = d.delta.dy / _reach;
    _y.value += _y.value > 1 && by > 0 ? by * 0.25 : by;
  }

  void _letGo(DragEndDetails d) {
    final speed = (d.primaryVelocity ?? 0) / _reach;
    if (_y.value < 0.82 || speed < -1.4) {
      Haptics.tap();
      widget.card.onAway();
    }
    // It goes on from the finger, to its place or over the edge. Which of them is only known
    // when the pile has been built again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _settle(speed: speed);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, card = widget.card;
    final body = Semantics(
      container: true,
      explicitChildNodes: true,
      liveRegion: true,
      label: card.title,
      onDismiss: card.onAway,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onVerticalDragStart: (_) => _reach = context.size!.height,
        onVerticalDragUpdate: _drag,
        onVerticalDragEnd: _letGo,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: Corner.large,
            border: Border.all(color: pal.line, strokeAlign: BorderSide.strokeAlignOutside),
            boxShadow: pal.lift,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              card.child,
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: DecoratedBox(
                  decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.line),
                  child: const SizedBox(width: 36, height: 4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return IgnorePointer(
      ignoring: !widget.here || _aiming != null && _fell,
      child: ExcludeSemantics(
        excluding: !widget.here,
        child: AnimatedBuilder(
          animation: Listenable.merge([_y, _forward]),
          builder: (context, child) {
            final behind = 1 - Motion.out.transform(_forward.value);
            return FractionalTranslation(
              translation: Offset(0, math.min(_y.value, 1.2) - 1),
              child: Transform.translate(
                offset: Offset(0, 14 * behind),
                child: Transform.scale(
                  scale: 1 - 0.05 * behind,
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
              ),
            );
          },
          child: AnimatedPadding(
            duration: Motion.reduced(context) ? Duration.zero : Motion.base,
            curve: Motion.out,
            padding: EdgeInsets.fromLTRB(
              Gap.m,
              MediaQuery.paddingOf(context).top + Gap.s + _room,
              Gap.m,
              _shadow,
            ),
            // With very large letters on a small phone it would reach below the bar, and nobody
            // could say yes any more. Then it is drawn a little smaller.
            child: LayoutBuilder(
              builder: (context, room) => ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: room.maxHeight + _shadow - CapsuleNavBar.clearance(context),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: room.maxWidth,
                    child: AbsorbPointer(
                      absorbing: _aiming != null && !_fell,
                      child: _Behind(
                        words: widget.more > 0 ? card.more : null,
                        onTap: card.onMore,
                        child: body,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The edge of the cards that lie behind [child], with [words] on it.
class _Behind extends StatefulWidget {
  const _Behind({required this.words, required this.onTap, required this.child});

  final String? words;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Behind> createState() => _BehindState();
}

class _BehindState extends State<_Behind> {
  /// They stay on the edge while it slides back.
  late String _words = widget.words ?? '';

  static const _shape = BorderRadius.vertical(bottom: Radius.circular(Corner.m));

  @override
  void didUpdateWidget(_Behind old) {
    super.didUpdateWidget(old);
    _words = widget.words ?? _words;
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, isOut = widget.words != null;
    final style = context.text.labelLarge!.copyWith(color: pal.onSoft);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
    final edge = 22 + scaler.scale(style.fontSize! * 1.35);
    return TweenAnimationBuilder(
      tween: Tween(end: isOut ? 1.0 : 0.0),
      duration: Motion.reduced(context) ? Duration.zero : Motion.base,
      curve: Motion.out,
      builder: (context, out, child) => Stack(
        children: [
          if (out > 0)
            Positioned(
              left: 14,
              right: 14,
              bottom: 0,
              child: Pressable(
                onTap: isOut ? widget.onTap : null,
                depth: 0.985,
                shape: const RoundedRectangleBorder(borderRadius: _shape),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pal.soft,
                    borderRadius: _shape,
                    boxShadow: pal.lift,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: Corner.l),
                    child: SizedBox(
                      height: edge,
                      child: Center(
                        child: Text(_words, maxLines: 1, textScaler: scaler, style: style),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(bottom: edge * out),
            child: child,
          ),
        ],
      ),
      child: widget.child,
    );
  }
}
