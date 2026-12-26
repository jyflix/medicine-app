import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'offer_card.dart';

/// The moment after the door code was right. The door opens, the bag hops over, and what the
/// rider earned flies out of the house into the total of the day.
class JobDone extends ConsumerStatefulWidget {
  const JobDone(this.order, {super.key});

  final Order order;

  @override
  ConsumerState<JobDone> createState() => _JobDoneState();
}

class _JobDoneState extends ConsumerState<JobDone> with SingleTickerProviderStateMixin {
  static const _length = Duration(milliseconds: 3000);

  late final _play = AnimationController(vsync: this, duration: _length);
  late final _scene = _play.drive(CurveTween(curve: const Interval(0, 0.74)));

  /// The pay pops out of the door, stays long enough to be read, and flies.
  late final _pop = _play.drive(CurveTween(curve: const Interval(0.5, 0.62, curve: Motion.pop)));
  late final _fly = _play.drive(CurveTween(curve: const Interval(0.72, 0.9, curve: Motion.travel)));

  final _all = GlobalKey(), _total = GlobalKey();
  bool _landed = false;

  @override
  void initState() {
    super.initState();
    _play.addListener(() {
      if (!_landed && _fly.value >= 1) _land();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_play.value > 0 || _landed) return;
    if (Motion.reduced(context)) {
      _landed = true;
      _play.value = 1;
    } else {
      _play.forward().ignore();
    }
  }

  void _land() {
    setState(() => _landed = true);
    Haptics.success();
    final total = _total.currentContext;
    if (total != null) PillBurst.play(total);
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, order = widget.order;
    final size = MediaQuery.sizeOf(context);
    // Large letters need the room, and the total matters more than the picture.
    final height = (size.height * (context.roomy ? 0.4 : 0.24)).clamp(150.0, 420.0);
    final today = ref.watch(dayProvider(dayOf(ref.watch(clockProvider)())));
    // Nothing counts this trip before its money has landed.
    final earned = _landed ? today.earned : Money.max(today.earned - order.earned, Money.zero);
    final trips = today.trips.length - (_landed || today.trips.isEmpty ? 0 : 1);
    // More than was due when the rest went into the customer's wallet.
    final took = Money.sum([
      for (final e in ref.rows(Col.ledger))
        if (e.orderId == order.id && e.kind == LedgerKind.cash) Money(e.amount),
    ]);
    final cash = Money(ref.watch(balanceProvider(LedgerKind.cash))) - (_landed ? Money.zero : took);
    return Stack(
      key: _all,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedBuilder(
              animation: _scene,
              builder: (context, _) => ArrivalScene(t: _scene.value, height: height),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(pageInset(size.width), Gap.l, pageInset(size.width), 0),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Earned today',
                      style: context.text.titleMedium!.copyWith(color: pal.muted),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Springy(
                        key: _total,
                        target: _landed ? 1 : 0,
                        spring: Motion.bouncy,
                        builder: (context, t, child) => Transform.scale(
                          // Swells as the money drops in, and settles again.
                          scale: 1 + 0.12 * math.sin(math.pi * t.clamp(0, 1)),
                          alignment: Alignment.centerLeft,
                          child: child,
                        ),
                        child: RollingMoney(
                          value: earned,
                          style: numberStyle(56, color: pal.ink),
                        ),
                      ),
                    ),
                    const SizedBox(height: Gap.m),
                    Wrap(
                      spacing: Gap.xl,
                      runSpacing: Gap.xs,
                      children: [
                        JobFact(Icons.two_wheeler_rounded, count(trips, 'trip')),
                        if (order.tipEarned.isPositive)
                          JobFact(Icons.favorite_rounded, '${order.tipEarned} tip'),
                        JobFact(Icons.payments_rounded, '$cash cash in hand'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _play,
                builder: (context, child) => _landed || _pop.value == 0
                    ? const SizedBox()
                    : CustomSingleChildLayout(
                        delegate: _Flight(
                          from: _door(size.width, height),
                          to: _home(),
                          t: _fly.value,
                        ),
                        child: Transform.scale(
                          scale: _pop.value * (1 - 0.35 * _fly.value),
                          child: child,
                        ),
                      ),
                child: _Pay(order.earned),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// In the open door of the picture, which fits its height and fills the width.
  static Offset _door(double width, double height) {
    final zoom = math.min(width / 356, height / 238);
    return Offset(width / 2 + 88 * zoom, height - 118 * zoom);
  }

  /// The middle of the total, wherever the panel ended up.
  Offset _home() {
    final all = _all.currentContext?.findRenderObject(), total = _total.currentContext;
    final box = total?.findRenderObject();
    if (all is! RenderBox || box is! RenderBox || !box.hasSize) return Offset.zero;
    return box.localToGlobal(box.size.center(Offset.zero), ancestor: all);
  }
}

/// Puts the middle of its child on an arc from one spot to another.
class _Flight extends SingleChildLayoutDelegate {
  const _Flight({required this.from, required this.to, required this.t});

  final Offset from, to;
  final double t;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final lift = Offset(0, -70 * math.sin(math.pi * t));
    final at = Offset.lerp(from, to, t)! + lift - childSize.center(Offset.zero);
    return Offset(
      at.dx.clamp(8, math.max(8, size.width - childSize.width - 8)),
      math.max(8, at.dy),
    );
  }

  @override
  bool shouldRelayout(_Flight old) => t != old.t || from != old.from || to != old.to;
}

/// What this trip paid, on its way to the rest.
class _Pay extends StatelessWidget {
  const _Pay(this.amount);

  final Money amount;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: pal.accent,
        shape: StadiumBorder(side: BorderSide(color: pal.surface, width: 4)),
        shadows: pal.lift,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        child: Text(
          '+$amount',
          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
          style: numberStyle(30, color: pal.onAccent),
        ),
      ),
    );
  }
}
