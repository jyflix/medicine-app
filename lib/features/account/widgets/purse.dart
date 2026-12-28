import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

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
    required this.moneyNote,
    required this.pointsNote,
  });

  final Money money;
  final int points;
  final bool showPoints;

  /// One quiet line below each figure.
  final String moneyNote;
  final String pointsNote;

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

  /// How many coins fall for that money.
  int _dropped = 0;

  /// How many of them are down.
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
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Springy(
          from: 0,
          target: 1,
          spring: Motion.bouncy,
          builder: (context, risen, _) => Springy(
            target: widget.showPoints ? 1 : 0,
            builder: (context, turned, _) {
              final mode = turned.clamp(0.0, 1.0);
              return AnimatedBuilder(
                animation: _fall,
                builder: (context, front) => CustomPaint(
                  painter: PursePainter(
                    pal: context.pal,
                    sign: Money.symbol,
                    risen: risen,
                    mode: mode,
                    coins: _pile(widget.money.minor ~/ 100),
                    tablets: _pile(widget.points),
                    before: _before,
                    seconds: _fall.isAnimating ? _fall.value * _span.inMilliseconds / 1000 : null,
                    dropped: _dropped,
                  ),
                  child: front,
                ),
                child: _fronts(mode),
              );
            },
          ),
        ),
      ),
    );
  }

  /// The words change at the seam, together with the colour under them.
  Widget _fronts(double mode) => Stack(
    children: [
      for (final (points, from, to) in [(false, 0.0, 1 - mode), (true, 1 - mode, 1.0)])
        if (to - from > 0.005)
          ClipRect(
            key: ValueKey(points),
            clipper: _Between(from, to),
            child: _Front(
              ink: points ? context.pal.onAccent : context.pal.onPrimary,
              caption: points ? 'Your points' : 'In your wallet',
              note: points ? widget.pointsNote : widget.moneyNote,
              figure: (style) => points
                  ? RollingNumber(value: _points, style: style)
                  : RollingMoney(value: _money, style: style),
            ),
          ),
    ],
  );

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

/// Shows only what lies between two shares of the width.
class _Between extends CustomClipper<Rect> {
  const _Between(this.from, this.to);

  final double from;
  final double to;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(size.width * from, 0, size.width * to, size.height);

  @override
  bool shouldReclip(_Between old) => from != old.from || to != old.to;
}

class _Front extends StatelessWidget {
  const _Front({
    required this.ink,
    required this.caption,
    required this.note,
    required this.figure,
  });

  final Color ink;
  final String caption;
  final String note;
  final Widget Function(TextStyle style) figure;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(26, Coins.headroom + 38, 26, 26),
    child: SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(caption, style: context.text.titleMedium!.copyWith(color: ink)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: figure(numberStyle(56, color: ink)),
          ),
          const SizedBox(height: 2),
          Text(note, style: context.text.bodyMedium!.copyWith(color: ink)),
        ],
      ),
    ),
  );
}
