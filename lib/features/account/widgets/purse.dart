import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import 'purse_painter.dart';

/// What the customer has, as a purse: the balance on its front, and coins looking out of the
/// top, more of them the more there is. When money comes in, coins drop into it and the
/// balance rolls up as they land. Points are the same purse with tablets in it.
class Purse extends StatefulWidget {
  const Purse({
    super.key,
    required this.money,
    required this.points,
    required this.showPoints,
    required this.caption,
    required this.note,
  });

  final Money money;
  final int points;
  final bool showPoints;

  /// Above the figure, and one quiet line below it.
  final String caption;
  final String note;

  @override
  State<Purse> createState() => _PurseState();
}

class _PurseState extends State<Purse> with SingleTickerProviderStateMixin {
  late final _fall = AnimationController(vsync: this, duration: _span, value: 1)
    ..addListener(_onFall);

  /// What the figures show. They wait for the first coin to land.
  late Money _money = widget.money;
  late int _points = widget.points;

  /// How many looked out of the purse before the newest money came in.
  int _before = 0;
  int _dropped = 0;
  int _landed = 0;

  static const _span = Duration(milliseconds: 1300);

  @override
  void didUpdateWidget(Purse old) {
    super.didUpdateWidget(old);
    final more = widget.showPoints
        ? widget.points - old.points
        : (widget.money - old.money).minor ~/ 100;
    if (more <= 0 || widget.showPoints != old.showPoints || Motion.reduced(context)) {
      // Money that leaves while coins are still in the air counts from the first one down.
      if (!_fall.isAnimating || _landed > 0) _showFigures();
      return;
    }
    _before = _pile(widget.showPoints ? _points : _money.minor ~/ 100);
    _dropped = math.max(
      _pile(widget.showPoints ? widget.points : widget.money.minor ~/ 100) - _before,
      switch (more) {
        < 20 => 1,
        < 50 => 2,
        < 200 => 3,
        < 700 => 5,
        _ => 7,
      },
    );
    _landed = 0;
    _fall.forward(from: 0);
  }

  void _showFigures() {
    _money = widget.money;
    _points = widget.points;
  }

  void _onFall() {
    final landed = Coins.landed(_fall.value * _span.inMilliseconds / 1000, _dropped);
    if (landed == _landed) return;
    if (_landed == 0) setState(_showFigures);
    _landed = landed;
    Haptics.tick();
  }

  @override
  void dispose() {
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Springy(
          from: 0,
          target: 1,
          spring: Motion.bouncy,
          builder: (context, risen, front) => Springy(
            target: widget.showPoints ? 1 : 0,
            builder: (context, points, front) => AnimatedBuilder(
              animation: _fall,
              builder: (context, front) => CustomPaint(
                painter: PursePainter(
                  pal: pal,
                  sign: Money.symbol,
                  risen: risen,
                  mode: points.clamp(0, 1),
                  coins: _pile(widget.money.minor ~/ 100),
                  tablets: _pile(widget.points),
                  before: _before,
                  seconds: _fall.isAnimating ? _fall.value * _span.inMilliseconds / 1000 : null,
                  dropped: _dropped,
                ),
                child: front,
              ),
              child: front,
            ),
            child: front,
          ),
          child: _Front(
            money: _money,
            points: _points,
            showPoints: widget.showPoints,
            caption: widget.caption,
            note: widget.note,
          ),
        ),
      ),
    );
  }

  /// How many look out of the purse. Nothing at all when it is empty.
  static int _pile(int worth) => switch (worth) {
    <= 0 => 0,
    < 20 => 1,
    < 60 => 2,
    < 200 => 3,
    < 500 => 4,
    < 1000 => 5,
    < 3000 => 6,
    _ => 7,
  };
}

class _Front extends StatelessWidget {
  const _Front({
    required this.money,
    required this.points,
    required this.showPoints,
    required this.caption,
    required this.note,
  });

  final Money money;
  final int points;
  final bool showPoints;
  final String caption;
  final String note;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final ink = showPoints ? pal.onAccent : pal.onPrimary;
    final figure = numberStyle(56, color: ink);
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, Coins.headroom + 38, 26, 26),
      child: SizedBox(
        width: double.infinity,
        child: Swap(
          alignment: Alignment.topLeft,
          child: Column(
            key: ValueKey(showPoints),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(caption, style: context.text.titleMedium!.copyWith(color: ink)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: showPoints
                    ? RollingNumber(value: points, style: figure)
                    : RollingMoney(value: money, style: figure),
              ),
              const SizedBox(height: 2),
              Text(note, style: context.text.bodyMedium!.copyWith(color: ink)),
            ],
          ),
        ),
      ),
    );
  }
}
