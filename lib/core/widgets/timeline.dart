import 'dart:math' as math;
import 'dart:ui' show ClipOp;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../art/scooter.dart';
import '../format.dart';
import '../theme/app_theme.dart';
import 'capsule.dart';
import 'motion.dart';
import 'panel.dart';

/// The whole story of an order from top to bottom: what happened when, what is still to come and,
/// for the people who work here, who did it. For the page about one order. Use [OrderTrack] where
/// there is less room.
///
/// The line is a tube that fills up as the order moves on. When a step completes while
/// someone is watching, it runs down to the next one.
///
/// ```dart
/// Panel(child: OrderTimeline(order: order, me: me.id, now: clock()))
/// ```
class OrderTimeline extends StatefulWidget {
  const OrderTimeline({super.key, required this.order, this.me, this.now, this.nameOf});

  final Order order;

  /// Id of whoever is looking. Their own steps say "You". The customer reads only what happened
  /// and when.
  final String? me;

  /// The present moment, so other days can be named. Defaults to the phone's clock.
  final DateTime? now;

  /// Tells who somebody in the shop is by their id, where that matters. Without it, and for
  /// anybody it does not know, it was "The pharmacy".
  final String? Function(String id)? nameOf;

  @override
  State<OrderTimeline> createState() => _OrderTimelineState();
}

class _OrderTimelineState extends State<OrderTimeline> with TickerProviderStateMixin {
  late final _flow = _Flow(this);

  /// The last step the liquid has got to.
  final _reached = ValueNotifier(-1);

  /// The steps that were there from the start. Others make an entrance.
  late Set<OrderStatus> _known;
  late List<_Step> _steps;
  int _current = -1;

  @override
  void initState() {
    super.initState();
    // It counts as there a moment before the spring has settled.
    _flow.front.addListener(
      () => _reached.value = math.min((_flow.front.value + 0.04).floor(), _current),
    );
  }

  void _read() {
    _steps = _story(
      widget.order,
      me: widget.me,
      now: widget.now ?? DateTime.now(),
      nameOf: widget.nameOf,
    );
    final before = _current;
    _current = _steps.lastIndexWhere((s) => s.stage != _Stage.ahead);
    if (before == -1) _known = {for (final s in _steps) s.status};
    if (before != _current) _flow.go(_current, still: Motion.reduced(context));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _read();
  }

  @override
  void didUpdateWidget(OrderTimeline old) {
    super.didUpdateWidget(old);
    if (old.order.id != widget.order.id) {
      // Another story, so it is told from the start.
      _current = -1;
      _flow.go(-1, still: true);
    }
    _read();
  }

  @override
  void dispose() {
    _flow.dispose();
    _reached.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, step) in _steps.indexed)
          ValueListenableBuilder(
            key: ValueKey(step.status),
            valueListenable: _reached,
            builder: (context, reached, _) => _Row(
              step: step,
              index: i,
              next: i + 1 < _steps.length ? _steps[i + 1].stage : null,
              current: i == _current && reached == i,
              passed: reached > i,
              isNew: !_known.contains(step.status),
              flow: _flow,
            ),
          ),
      ],
    );
    return Stretch(child: rows);
  }
}

enum _Stage { done, now, ahead, failed }

/// One line of the story. Whatever there is nothing to say about is an empty string.
typedef _Step = ({
  OrderStatus status,
  _Stage stage,
  String title,
  String time,
  String day,
  String who,
  String note,
  String refund,
});

/// The steps of [order] from first to last: those that happened and, while it is open, those still
/// to come. A step names its day only when that differs from the one before, and the first step
/// when it was not today.
List<_Step> _story(
  Order order, {
  required String? me,
  required DateTime now,
  required String? Function(String id)? nameOf,
}) {
  final status = order.status;
  final own = me == order.customer.id, staff = me != null && !own;
  final happened = {for (final e in order.events) e.status: e};
  final path = OrderStatus.values.where(
    (s) =>
        happened.containsKey(s) ||
        s == status ||
        (status.isOpen && !s.isFailed && s.index > status.index),
  );
  // The "pm" stays on the line of its number.
  String clock(DateTime t) => clockLabel(t).replaceAll(' ', '\u00A0');
  var day = now;

  _Step tell(OrderStatus s) {
    final event = happened[s];
    final at = event?.at ?? (s == OrderStatus.delivered && status.isOpen ? _due(order, now) : null);
    final sameDay = at == null || DateUtils.isSameDay(at, day);
    day = at ?? day;
    return (
      status: s,
      stage: s.isFailed
          ? _Stage.failed
          : s == status && status.isOpen
          ? _Stage.now
          : s.index <= status.index
          ? _Stage.done
          : _Stage.ahead,
      title: s.labelFor(order, staff: staff),
      time: event != null
          ? clock(event.at)
          : at == null
          ? ''
          : order.isScheduled
          ? '${clock(order.slot!.start)} to ${clock(order.slot!.end)}'
          : 'by ${clock(at)}',
      day: sameDay ? '' : dayLabel(at, now),
      who: event == null || own ? '' : _by(order, event, me, nameOf),
      note: event == null
          ? ''
          : event.note.isEmpty && s.isFailed
          ? order.cancelReason
          : event.note,
      refund: s == status && status.isDone ? order.moneyBack : '',
    );
  }

  return [for (final s in path) tell(s)];
}

/// When it should be there. Null once that has passed, as an old promise helps nobody.
DateTime? _due(Order order, DateTime now) {
  final due = order.isScheduled ? order.slot!.end : order.arrivesAt(now);
  return due != null && due.isAfter(now) ? due : null;
}

String _by(Order order, OrderEvent event, String? me, String? Function(String id)? nameOf) {
  final id = event.byUserId;
  String named(Contact who, String otherwise) => who.name.isEmpty ? otherwise : who.name;
  if (id.isEmpty) return '';
  if (id == me) return 'You';
  if (id == order.customer.id) return named(order.customer, 'The customer');
  if (order.rider case final rider? when id == rider.id) return named(rider, 'The rider');
  if (nameOf?.call(id) case final name? when name.isNotEmpty) return name;
  return switch (event.status) {
    OrderStatus.pickedUp || OrderStatus.arrived => 'The rider',
    _ => 'The pharmacy',
  };
}

/// The bright part of a tube. [front] runs ahead and [seam] follows, so it stretches on
/// its way to the next stop and gathers itself there. Positions count in stops, and the
/// tube is empty at -1.
final class _Flow {
  _Flow(TickerProvider vsync)
    : front = AnimationController.unbounded(vsync: vsync, value: -1),
      seam = AnimationController.unbounded(vsync: vsync, value: -1);

  final AnimationController front, seam;
  late final Listenable moving = Listenable.merge([front, seam]);

  static final lead = _spring(460), follow = _spring(700);

  /// Positions of the rider arrive one after another. This is slow enough to run them together
  /// into one ride.
  static final drive = _spring(1100);

  static SpringDescription _spring(int ms) =>
      SpringDescription.withDurationAndBounce(duration: Duration(milliseconds: ms));

  void go(num to, {required bool still, SpringDescription? together}) {
    final onwards = to >= front.value;
    send(front, to, still ? null : together ?? (onwards ? lead : follow));
    send(seam, to, still ? null : together ?? (onwards ? follow : lead));
  }

  /// Without a [spring] it is there at once.
  static void send(AnimationController end, num to, SpringDescription? spring) {
    if (spring == null) {
      end.value = to.toDouble();
      return;
    }
    end
        .animateWith(
          SpringSimulation(
            spring,
            end.value,
            to.toDouble(),
            end.velocity,
            snapToEnd: true,
            tolerance: const Tolerance(distance: 0.002, velocity: 0.01),
          ),
        )
        .ignore();
  }

  void dispose() {
    front.dispose();
    seam.dispose();
  }
}

/// Shows only a [part] of its child, worked out again whenever the liquid moves. The edges
/// are not smoothed, so two parts meet without a line between them.
class _Cut extends CustomClipper<Rect> {
  const _Cut(this.part, {super.reclip});

  final Rect Function(Size size) part;

  @override
  Rect getClip(Size size) => part(size);

  @override
  bool shouldReclip(_Cut old) => true;
}

class _Row extends StatelessWidget {
  const _Row({
    required this.step,
    required this.index,
    required this.next,
    required this.current,
    required this.passed,
    required this.isNew,
    required this.flow,
  });

  final _Step step;
  final int index;

  /// The step after this one, null for the last.
  final _Stage? next;

  /// The liquid rests here.
  final bool current;

  /// The liquid has gone on.
  final bool passed;
  final bool isNew;
  final _Flow flow;

  @override
  Widget build(BuildContext context) {
    final title = context.text.titleMedium!;
    final line = MediaQuery.textScalerOf(context).scale(title.fontSize!) * title.height!;
    // The middle of the first line of words, where the bead sits.
    final middle = math.max(_Rail.full, line / 2);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [
        step.title,
        switch (step.stage) {
          _Stage.now => 'now',
          _Stage.ahead => 'still to come',
          _ => '',
        },
        step.day,
        step.time,
        step.who,
        step.note,
        step.refund,
      ].where((s) => s.isNotEmpty).join(', '),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: _Rail.width,
            child: _Rail(
              step: step,
              index: index,
              next: next,
              middle: middle,
              current: current,
              passed: passed,
              flow: flow,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              _Rail.width + Gap.m,
              middle - line / 2,
              0,
              next == null ? 0 : 20,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: middle + line / 2),
              child: Springy(
                target: 1,
                from: isNew ? 0 : null,
                builder: (context, t, child) => Opacity(
                  opacity: t.clamp(0, 1),
                  child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: child),
                ),
                child: _Words(step),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words(this.step);

  final _Step step;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final small = context.text.bodySmall!;
    final (:title, :time, :day, :who, :note, :refund, :stage, status: _) = step;
    // Very large words get a line each. Otherwise the times stand in a column of their own.
    final large = context.letters > 1.42;

    final what = AnimatedDefaultTextStyle(
      duration: Motion.base,
      style: context.text.titleMedium!.copyWith(
        color: switch (stage) {
          _Stage.ahead => pal.muted,
          _Stage.failed => pal.bad,
          _ => pal.ink,
        },
      ),
      child: Text(title),
    );
    final when = large && day.isNotEmpty ? '$day, $time' : time;
    final clock = AnimatedSwitcher(
      duration: Motion.base,
      // The old time goes at once, so it never holds on to room the new one does not need.
      layoutBuilder: (current, _) => current ?? const SizedBox(),
      child: Text(
        when,
        key: ValueKey(when),
        style: numberStyle(
          14,
          weight: FontWeight.w500,
          color: stage == _Stage.ahead ? pal.muted : pal.ink,
        ),
      ),
    );
    Widget sides(Widget left, Widget right) => SizedBox(
      width: double.infinity,
      // The right side drops below when a long name leaves no room for it.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Gap.m,
        children: [left, right],
      ),
    );

    final below = who.isEmpty && (day.isEmpty || large)
        ? null
        : large
        ? SizedBox(
            width: double.infinity,
            child: Text(who, style: small),
          )
        : sides(who.isEmpty ? const SizedBox() : Text(who, style: small), Text(day, style: small));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (large) ...[what, if (when.isNotEmpty) clock] else sides(what, clock),
        if (Motion.reduced(context)) ?below else Unfold(child: below),
        if (note.isNotEmpty) _Aside(note, color: pal.sunken, ink: pal.ink),
        if (refund.isNotEmpty)
          _Aside(
            refund,
            icon: Icons.account_balance_wallet_rounded,
            color: pal.goodSoft,
            ink: pal.good,
          ),
      ],
    );
  }
}

/// Something worth knowing about a step, in a box of its own.
class _Aside extends StatelessWidget {
  const _Aside(this.words, {required this.color, required this.ink, this.icon});

  final String words;
  final Color color, ink;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.s),
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: Corner.small),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: Gap.s,
          children: [
            if (icon != null) Icon(icon, size: 18, color: ink),
            Flexible(
              child: Text(words, style: context.text.bodyMedium!.copyWith(color: ink)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The bead of one step and the piece of tube down to the next.
class _Rail extends StatelessWidget {
  const _Rail({
    required this.step,
    required this.index,
    required this.next,
    required this.middle,
    required this.current,
    required this.passed,
    required this.flow,
  });

  static const width = 40.0;

  /// Radius of a bead, and of the one that is current.
  static const bead = 14.0, full = 18.0;

  final _Step step;
  final int index;
  final _Stage? next;

  /// Height of the bead's centre.
  final double middle;
  final bool current;
  final bool passed;
  final _Flow flow;

  /// Where the bright part starts and ends in a row of this height.
  static ({double seam, double front}) span(_Flow flow, int index, double middle, double height) =>
      (
        seam: middle + (flow.seam.value - index) * height - full,
        front: middle + (flow.front.value - index) * height + full,
      );

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final failed = step.stage == _Stage.failed;
    Widget check(Color ink) => CustomPaint(
      size: const Size.square(16),
      painter: CheckPainter(t: 1, color: ink, width: 0.15),
    );
    Widget mark(Color ink) => switch (step.status) {
      // The bead is a disc already, so these two go without theirs.
      OrderStatus.delivered => check(ink),
      OrderStatus.cancelled => Icon(Icons.close_rounded, size: 18, color: ink),
      OrderStatus.pickedUp => ScooterMark(size: 21, a: ink, b: ink, ink: ink),
      final status => Icon(status.icon, size: 16, color: ink),
    };

    /// The bead in one colour, on the part of the way between two heights.
    Widget pour(
      double swell,
      Color color,
      Widget mark,
      (double, double) Function(double seam, double front) between,
    ) => ClipRect(
      clipper: _Cut(reclip: flow.moving, (size) {
        final (:seam, :front) = span(flow, index, middle, size.height);
        final (from, to) = between(seam, front);
        return Rect.fromLTRB(-width, from, width * 2, math.max(from, to));
      }),
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: middle - bead),
          child: Transform.scale(
            scale: 1 + (full / bead - 1) * swell,
            child: DecoratedBox(
              decoration: ShapeDecoration(color: color, shape: const CircleBorder()),
              child: SizedBox.square(
                dimension: bead * 2,
                child: Center(child: mark),
              ),
            ),
          ),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        if (current && step.stage == _Stage.now)
          RepaintBoundary(
            child: Ambient(
              builder: (context, seconds, _) => CustomPaint(
                painter: _PingPainter(
                  t: seconds / 2.4 % 1,
                  middle: middle,
                  below: index > 0,
                  color: pal.accent,
                ),
              ),
            ),
          ),
        if (next != null)
          Springy(
            target: next == _Stage.failed && passed ? 1 : 0,
            spring: Motion.bouncy,
            builder: (context, split, _) => CustomPaint(
              painter: _TubePainter(
                flow: flow,
                index: index,
                middle: middle,
                breaks: next == _Stage.failed,
                split: split,
                pal: pal,
              ),
            ),
          ),
        Springy(
          target: current ? 1 : 0,
          spring: Motion.bouncy,
          builder: (context, swell, _) => Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              pour(swell, pal.sunken, mark(pal.muted), (seam, front) => (front, middle + width)),
              pour(
                swell,
                failed ? pal.bad : pal.accent,
                mark(failed ? pal.badSoft : pal.onAccent),
                (seam, front) => (seam, front),
              ),
              pour(swell, pal.primary, check(pal.onPrimary), (seam, front) => (-width, seam)),
            ],
          ),
        ),
      ],
    );
  }
}

/// A ring that leaves the current step now and then.
class _PingPainter extends CustomPainter {
  const _PingPainter({
    required this.t,
    required this.middle,
    required this.below,
    required this.color,
  });

  final double t;
  final double middle;

  /// There is a step above this one, with a tube coming down from it.
  final bool below;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final out = t / 0.6;
    if (out <= 0 || out >= 1) return;
    final x = size.width / 2;
    if (below) {
      // That tube is painted already. The ring should pass behind it.
      canvas.clipRect(
        Rect.fromLTRB(x - _TubePainter.half, middle - 40, x + _TubePainter.half, middle),
        clipOp: ClipOp.difference,
      );
    }
    canvas.drawCircle(
      Offset(x, middle),
      _Rail.full + 11 * Motion.out.transform(out),
      Paint()..color = color.withValues(alpha: 0.45 * (1 - out)),
    );
  }

  @override
  bool shouldRepaint(_PingPainter old) =>
      t != old.t || middle != old.middle || below != old.below || color != old.color;
}

/// The tube from one bead to the next and the liquid in it.
class _TubePainter extends CustomPainter {
  _TubePainter({
    required this.flow,
    required this.index,
    required this.middle,
    required this.breaks,
    required this.split,
    required this.pal,
  }) : super(repaint: flow.moving);

  final _Flow flow;
  final int index;
  final double middle;

  /// The order ended early right after this step.
  final bool breaks;

  /// 1 when the tube has come apart there.
  final double split;
  final Pal pal;

  /// Half the thickness.
  static const half = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2, end = size.height + middle;
    void piece(double from, double to, Color color, {double upper = 0, double lower = 0}) {
      if (to <= from) return;
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          x - half,
          from,
          x + half,
          to,
          topLeft: Radius.circular(upper),
          topRight: Radius.circular(upper),
          bottomLeft: Radius.circular(lower),
          bottomRight: Radius.circular(lower),
        ),
        Paint()..color = color,
      );
    }

    final crack = (middle + _Rail.bead + end - _Rail.full) / 2;
    final (:seam, :front) = _Rail.span(flow, index, middle, size.height);
    final done = math.min(seam, breaks ? crack : end), lit = math.min(front, end);
    // Turns red on its way to a bad end.
    final live = breaks
        ? Color.lerp(pal.accent, pal.bad, (flow.front.value - index).clamp(0, 1))!
        : pal.accent;

    canvas.save();
    if (split > 0) {
      final gap = 5.5 * split, lip = 2 * split.clamp(0.0, 1.0);
      piece(crack + gap, end, Color.lerp(pal.bad, pal.badSoft, split.clamp(0, 1))!, upper: lip);
      canvas.clipRRect(
        RRect.fromLTRBAndCorners(
          x - half,
          middle,
          x + half,
          crack - gap,
          bottomLeft: Radius.circular(lip),
          bottomRight: Radius.circular(lip),
        ),
      );
    }
    piece(math.max(middle, lit - half), end, pal.sunken);
    // Reaches a little under the other colour, so no light comes through where they meet.
    piece(math.max(middle, done - 1), lit, live, lower: lit < end ? half : 0);
    piece(middle, done, pal.primary);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TubePainter old) =>
      index != old.index ||
      middle != old.middle ||
      breaks != old.breaks ||
      split != old.split ||
      pal != old.pal;
}

/// How far an order has come, as one wide capsule: shop, bag, scooter, home. For cards, lists
/// and the top of the tracking page.
///
/// It fills from the left in the role's two colours, and the second one always sits on what
/// is happening now. On the last stretch it rides along with the scooter as [ride] grows.
class OrderTrack extends StatefulWidget {
  const OrderTrack({
    super.key,
    required this.status,
    this.ride = 0,
    this.compact = false,
    this.startsHere = false,
    this.heroTag,
  }) : _height = compact ? 36 : 56;

  /// Between two pages, on its way from one size to the other.
  const OrderTrack._flying({required this.status, required this.ride, required this._height})
    : compact = false,
      startsHere = true,
      heroTag = null;

  final OrderStatus status;

  /// How much of the way from the shop to the door the rider has done, 0 to 1. Counts only
  /// while the order is on the way.
  final double ride;

  /// A slimmer one for rows and small cards.
  final bool compact;

  /// Whether the page before showed this track already. Then everything is where it was from the
  /// start, and only news moves it. Otherwise the scooter sets off from the shop to its place.
  final bool startsHere;

  /// The id of the order, on both of two pages that show its track. Then it goes along from one
  /// to the other while everything around it changes. The page above also [startsHere].
  final Object? heroTag;
  final double _height;

  @override
  State<OrderTrack> createState() => _OrderTrackState();
}

class _OrderTrackState extends State<OrderTrack> with TickerProviderStateMixin {
  late final _flow = _Flow(this);
  late final _scooter = AnimationController.unbounded(
    vsync: this,
    // On its way it starts from the shop, everywhere else it is there already.
    value: _riding ? _Road.scooter : _spot,
  );
  bool _started = false;

  bool get _riding => widget.status == OrderStatus.pickedUp;

  /// Where the scooter belongs.
  double get _spot => switch (widget.status) {
    OrderStatus.pickedUp => _Road.scooter + widget.ride.clamp(0, 1),
    OrderStatus.arrived || OrderStatus.delivered => _Road.kerb,
    OrderStatus.returned => _Road.bag,
    _ => _Road.scooter,
  };

  void _go({bool atOnce = false}) {
    final still = atOnce || Motion.reduced(context);
    // Once the liquid has caught up with the scooter they go on together.
    final joined = _riding && (_flow.front.value - _scooter.value).abs() < 0.2;
    _flow.go(still: still, together: joined ? _Flow.drive : null, switch (widget.status) {
      OrderStatus.placed => _Road.shop,
      OrderStatus.accepted => _Road.bag,
      OrderStatus.packed => _Road.scooter,
      OrderStatus.pickedUp => _spot,
      OrderStatus.arrived || OrderStatus.delivered => _Road.home,
      OrderStatus.cancelled || OrderStatus.returned => _Road.empty,
    });
    _Flow.send(
      _scooter,
      _spot,
      still
          ? null
          : joined
          ? _Flow.drive
          : _Flow.lead,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _go(atOnce: widget.startsHere);
  }

  @override
  void didUpdateWidget(OrderTrack old) {
    super.didUpdateWidget(old);
    if (old.status != widget.status || old.ride != widget.ride) _go();
  }

  @override
  void dispose() {
    _flow.dispose();
    _scooter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final status = widget.status;
    final road = _Road(widget._height);

    /// [child] on the part of the way between two places.
    Widget between(
      (double, double) Function(double seam, double front) places, {
      required Widget child,
    }) => ClipRect(
      clipper: _Cut(reclip: _flow.moving, (size) {
        final (from, to) = places(
          road.at(_flow.seam.value, size.width) - road.r,
          road.at(_flow.front.value, size.width) + road.r,
        );
        return Rect.fromLTRB(from, 0, to.clamp(from, math.max(from, size.width)), size.height);
      }),
      child: child,
    );

    final track = Semantics(
      label: _riding
          ? '${status.label}, ${(widget.ride.clamp(0, 1) * 100).round()} percent there'
          : status.label,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: SizedBox(
          height: road.h,
          width: double.infinity,
          child: Springy(
            target: status.isFailed ? 1 : 0,
            spring: Motion.bouncy,
            builder: (context, split, _) {
              // Every picture is there in three colours, each showing where the liquid has
              // got that far. Made here, so the loop below does not make them again.
              Widget stops(Color ink, Color parcel) => _Stops(
                road: road,
                scooter: _scooter,
                status: status,
                broken: split.clamp(0, 1),
                ink: ink,
                parcel: parcel,
              );
              final ahead = between(
                (seam, front) => (front, double.infinity),
                child: stops(pal.muted, pal.muted),
              );
              final now = stops(pal.onAccent, pal.primary);
              final behind = between(
                (seam, front) => (0, seam),
                child: stops(pal.onPrimary, pal.accent),
              );
              return Ambient(
                playing: _riding,
                builder: (context, seconds, _) => CustomPaint(
                  painter: _TrackPainter(
                    road: road,
                    flow: _flow,
                    split: split,
                    riding: _riding,
                    seconds: seconds,
                    pal: pal,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ahead,
                      behind,
                      between(
                        (seam, front) => (seam, front),
                        child: Transform.translate(
                          offset: Offset(0, _riding ? -road.h * 0.05 * _bump(seconds) : 0),
                          child: now,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    if (widget.heroTag == null || Motion.reduced(context)) return track;
    return Hero(
      tag: ('track', widget.heroTag),
      createRectTween: (from, to) => RectTween(begin: from, end: to),
      flightShuttleBuilder: (_, _, _, _, _) => LayoutBuilder(
        builder: (context, box) =>
            OrderTrack._flying(status: status, ride: widget.ride, height: box.maxHeight),
      ),
      child: track,
    );
  }

  /// Now and then the scooter hits a bump. Its height at this moment, 0 to 1.
  static double _bump(double seconds) {
    final t = (seconds + 1.4) % 2.3 / 0.34;
    return t < 1 ? math.sin(t * math.pi) : 0;
  }
}

/// Where things are along a track this high, counted in stops.
final class _Road {
  const _Road(this.h);

  static const empty = -1.0, shop = 0.0, bag = 1.0, scooter = 2.0, kerb = 3.0, home = 4.0;

  final double h;

  /// The rim of the tube around the liquid.
  double get rim => h * 0.11;

  /// Half the thickness of the liquid.
  double get r => h / 2 - rim;

  double at(double stop, double width) {
    final first = h / 2, last = width - h / 2, way = last - first;
    final stops = [rim - r, first, first + way * 0.25, first + way * 0.5, last - 1.9 * r, last];
    final i = (stop + 1).floor().clamp(0, stops.length - 2);
    return stops[i] + (stops[i + 1] - stops[i]) * (stop + 1 - i);
  }
}

/// The pictures along the track, all in one colour.
class _Stops extends StatelessWidget {
  const _Stops({
    required this.road,
    required this.scooter,
    required this.status,
    required this.broken,
    required this.ink,
    required this.parcel,
  });

  final _Road road;
  final Animation<double> scooter;
  final OrderStatus status;

  /// 1 when the order has ended early.
  final double broken;
  final Color ink;

  /// Second colour of the capsule on the back of the scooter.
  final Color parcel;

  @override
  Widget build(BuildContext context) {
    final bad = context.pal.bad;
    final color = Color.lerp(ink, bad, broken)!;
    final size = road.r * 1.1, returned = status == OrderStatus.returned;
    Widget icon(IconData data, [double fade = 0]) => Icon(
      data,
      size: size,
      color: color.withValues(alpha: color.a * (1 - fade)),
    );
    return CustomMultiChildLayout(
      delegate: _StopsLayout(road, scooter),
      children: [
        LayoutId(id: _Road.shop, child: icon(Icons.storefront_rounded)),
        LayoutId(id: _Road.bag, child: icon(Icons.shopping_bag_rounded, broken)),
        LayoutId(
          id: _Road.home,
          child: Springy(
            target: status == OrderStatus.delivered ? 1 : 0,
            spring: Motion.bouncy,
            builder: (context, done, _) => Stack(
              alignment: Alignment.center,
              children: [
                Transform.scale(
                  scale: (1 - done * 2.4).clamp(0, 1),
                  child: icon(Icons.home_rounded),
                ),
                Transform.scale(
                  scale: 0.6 + 0.4 * done,
                  child: CustomPaint(
                    size: Size.square(size * 1.1),
                    painter: CheckPainter(t: (done - 0.3) / 0.7, color: color, width: 0.14),
                  ),
                ),
              ],
            ),
          ),
        ),
        LayoutId(
          id: _Road.scooter,
          child: Opacity(
            // A cancelled order never got as far as a scooter.
            opacity: returned ? 1 : 1 - broken,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..translateByDouble(0, -road.h * 0.02, 0, 1)
                // Turns round to go back to the shop.
                ..scaleByDouble(returned ? 1 - 2 * broken : 1, 1, 1, 1),
              child: ScooterMark(
                size: road.r * 1.4,
                a: color,
                b: Color.lerp(parcel, bad, broken),
                ink: color,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StopsLayout extends MultiChildLayoutDelegate {
  _StopsLayout(this.road, this.scooter) : super(relayout: scooter);

  final _Road road;
  final Animation<double> scooter;

  @override
  void performLayout(Size size) {
    for (final stop in [_Road.shop, _Road.bag, _Road.scooter, _Road.home]) {
      final box = layoutChild(stop, BoxConstraints.loose(size));
      final at = road.at(stop == _Road.scooter ? scooter.value : stop, size.width);
      positionChild(stop, Offset(at, size.height / 2) - box.center(Offset.zero));
    }
  }

  @override
  bool shouldRelayout(_StopsLayout old) => road.h != old.road.h || scooter != old.scooter;
}

/// The tube, the two colours that fill it and the road the scooter has still to go.
class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.road,
    required this.flow,
    required this.split,
    required this.riding,
    required this.seconds,
    required this.pal,
  }) : super(repaint: flow.moving);

  final _Road road;
  final _Flow flow;

  /// 1 when the capsule has come apart, because the order ended early.
  final double split;
  final bool riding;
  final double seconds;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    final broken = split.clamp(0.0, 1.0);
    final seam = road.at(flow.seam.value, w) - road.r;
    final front = road.at(flow.front.value, w) + road.r;

    _tube(canvas, size, broken);
    if (broken < 1) _dashes(canvas, w, front, broken);

    // A drop at first, then a capsule that gets longer.
    final thick = math.min(road.r, (front - road.rim) / 2);
    if (thick <= 0) return;
    final liquid = RRect.fromLTRBR(
      road.rim,
      h / 2 - thick,
      front,
      h / 2 + thick,
      Radius.circular(thick),
    );
    void fill(double from, double to, Color color) => canvas
      ..save()
      // Not smoothed, so the colours meet without a line between them.
      ..clipRect(Rect.fromLTRB(from, 0, to, h), doAntiAlias: false)
      ..drawRRect(liquid, Paint()..color = color)
      ..restore();
    fill(math.max(0, seam), w, pal.accent);
    if (seam <= road.rim) return;
    fill(0, seam, pal.primary);
    if (riding) _wind(canvas, w, seam);
  }

  void _tube(Canvas canvas, Size size, double broken) {
    final Size(width: w, height: h) = size;
    final paint = Paint()..color = Color.lerp(pal.sunken, pal.badSoft, broken)!;
    final round = Radius.circular(h / 2), lip = Radius.circular(h * 0.07 * broken);
    final gap = h * 0.09 * split;
    if (gap <= 0) {
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, round), paint);
      return;
    }
    final half = RRect.fromLTRBAndCorners(
      0,
      0,
      w / 2 - gap,
      h,
      topLeft: round,
      bottomLeft: round,
      topRight: lip,
      bottomRight: lip,
    );
    canvas
      ..drawRRect(half, paint)
      ..save()
      ..translate(w, 0)
      ..scale(-1, 1)
      ..drawRRect(half, paint)
      ..restore();
  }

  /// The road ahead. It runs towards the scooter while that rides.
  void _dashes(Canvas canvas, double w, double front, double broken) {
    final h = road.h, long = h * 0.1, step = h * 0.26;
    final from = math.max(front, road.at(_Road.scooter, w) + road.r) + h * 0.09;
    final to = road.at(_Road.home, w) - road.r * 1.1;
    final paint = Paint()
      ..strokeWidth = h * 0.045
      ..strokeCap = StrokeCap.round;
    for (var x = to + step - seconds * h * 0.6 % step; x > from; x -= step) {
      final a = math.max(from, x - long), b = math.min(to, x);
      if (b <= a) continue;
      paint.color = pal.muted.withValues(alpha: 0.4 * (1 - broken) * (b - a) / long);
      canvas.drawLine(Offset(a, h / 2), Offset(b, h / 2), paint);
    }
  }

  /// Short lines that fall back behind the scooter. They stop short of the bag.
  void _wind(Canvas canvas, double w, double seam) {
    final h = road.h;
    final room = math.min(h * 1.1, seam - road.at(_Road.bag, w) - road.r * 0.8);
    if (room < h * 0.2) return;
    final paint = Paint()
      ..strokeWidth = h * 0.036
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final t = (seconds * 1.1 + i * 0.37) % 1, long = h * (0.11 + 0.04 * i);
      final x = seam - h * 0.07 - t * (room - long), y = h * (0.36 + 0.14 * i);
      paint.color = pal.onPrimary.withValues(alpha: 0.55 * math.sin(math.pi * t));
      canvas.drawLine(Offset(x - long, y), Offset(x, y), paint);
    }
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      road.h != old.road.h ||
      split != old.split ||
      riding != old.riding ||
      seconds != old.seconds ||
      pal != old.pal;
}
