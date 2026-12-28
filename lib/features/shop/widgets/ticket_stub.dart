import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The end of a ticket with the code on it. Once it is torn off, a way to take the code out of the
/// basket lies in its place.
class TicketStub extends StatelessWidget {
  const TicketStub({
    super.key,
    required this.code,
    required this.off,
    required this.edge,
    required this.isIn,
    required this.quiet,
    required this.onUse,
    required this.onTakeOut,
  });

  final String code;

  /// 0 on the ticket, 1 torn off and hanging by its corner, 2 gone.
  final Animation<double> off;

  /// The side it is torn along.
  final TicketEdge edge;

  /// The code is in the basket.
  final bool isIn;

  /// It has nothing to give now, so it is grey and cannot be torn off.
  final bool quiet;
  final VoidCallback? onUse;
  final VoidCallback onTakeOut;

  /// How far it turns while it hangs, in radians.
  static const hang = 0.2;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: off,
    builder: (context, stub) {
      final hang = off.value.clamp(0.0, 1.0), fall = (off.value - 1).clamp(0.0, 1.0);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          if (isIn)
            Positioned.fill(
              child: Opacity(
                opacity: fall,
                child: _InBasket(code: code, onTakeOut: onTakeOut),
              ),
            ),
          if (fall < 1)
            Positioned.fill(
              child: Transform.translate(
                offset: Offset(8 * hang + 26 * fall, 5 * hang + 150 * fall * fall),
                child: Transform.rotate(
                  angle: TicketStub.hang * hang + 0.5 * fall,
                  alignment: Alignment.topLeft,
                  child: Opacity(opacity: 1 - fall, child: stub),
                ),
              ),
            ),
        ],
      );
    },
    child: Pressable(
      onTap: onUse,
      label: quiet ? null : 'Use $code',
      depth: 0.96,
      child: StubFace(code, edge: edge, quiet: quiet),
    ),
  );
}

/// The stub itself. A copy of it flies to the basket.
class StubFace extends StatelessWidget {
  const StubFace(this.code, {super.key, required this.edge, this.quiet = false});

  final String code;
  final TicketEdge edge;

  /// Grey, and without the word "Use".
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final ink = quiet ? pal.muted : pal.onAccent;
    return ClipPath(
      clipper: TicketClipper(edge),
      child: AnimatedContainer(
        duration: Motion.reduced(context) ? Duration.zero : Motion.base,
        color: quiet ? pal.sunken : pal.accent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!quiet) Text('Use', style: context.text.headlineSmall!.copyWith(color: ink)),
                  Text(
                    code,
                    style: numberStyle(
                      12.5,
                      weight: FontWeight.w600,
                      color: ink,
                    ).copyWith(letterSpacing: 0.4),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the stub was. A tap takes the code out of the basket again.
class _InBasket extends StatelessWidget {
  const _InBasket({required this.code, required this.onTakeOut});

  final String code;
  final VoidCallback onTakeOut;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTakeOut,
    label: '$code is in your basket. Take it out',
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shopping_basket_rounded, size: 24, color: context.pal.good),
              const SizedBox(height: 3),
              Text(
                code,
                style: numberStyle(12.5, weight: FontWeight.w600, color: context.pal.ink),
              ),
              const SizedBox(height: 3),
              Text(
                'Take out',
                style: context.text.labelMedium!.copyWith(color: context.pal.primaryText),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The side on which one part of a ticket hangs on the other, or hung before it was torn off.
enum TicketEdge { left, top, right, bottom }

/// Round corners on three sides, and a row of half holes on the fourth, where the other
/// part was or is. Two of them side by side make the perforation.
class TicketClipper extends CustomClipper<Path> {
  const TicketClipper(this.edge);

  final TicketEdge edge;

  static const double _notch = 9, _hole = 2.2, _step = 9;

  @override
  Path getClip(Size size) {
    const round = Radius.circular(24);
    final down = edge == TicketEdge.left || edge == TicketEdge.right;
    Radius corner(TicketEdge a, TicketEdge b) => edge == a || edge == b ? Radius.zero : round;
    final sheet = Path()
      ..addRRect(
        RRect.fromRectAndCorners(
          Offset.zero & size,
          topLeft: corner(TicketEdge.left, TicketEdge.top),
          topRight: corner(TicketEdge.right, TicketEdge.top),
          bottomLeft: corner(TicketEdge.left, TicketEdge.bottom),
          bottomRight: corner(TicketEdge.right, TicketEdge.bottom),
        ),
      );
    final long = down ? size.height : size.width;
    final across = switch (edge) {
      TicketEdge.left || TicketEdge.top => 0.0,
      TicketEdge.right => size.width,
      TicketEdge.bottom => size.height,
    };
    Offset at(double along) => down ? Offset(across, along) : Offset(along, across);
    final holes = Path()
      ..addOval(Rect.fromCircle(center: at(0), radius: _notch))
      ..addOval(Rect.fromCircle(center: at(long), radius: _notch));
    final row = long - 2 * _notch - 6;
    final n = math.max(1, (row / _step).round());
    for (var i = 0; i <= n; i++) {
      holes.addOval(
        Rect.fromCircle(
          center: at(lerpDouble(_notch + 5, long - _notch - 5, i / n)!),
          radius: _hole,
        ),
      );
    }
    return Path.combine(PathOperation.difference, sheet, holes);
  }

  @override
  bool shouldReclip(TicketClipper old) => old.edge != edge;
}
