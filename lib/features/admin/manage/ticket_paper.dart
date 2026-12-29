import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A coupon ticket like the one customers tear off: what it gives on the left, and the stub
/// with the code on the right. On a phone set to very large letters the stub goes under it.
class TicketPaper extends StatelessWidget {
  const TicketPaper({
    super.key,
    required this.words,
    required this.stub,
    this.quiet = false,
    this.hangs = false,
    this.onTap,
    this.label,
  });

  final Widget words;
  final Widget stub;

  /// Still in the printer, so its upper edge is straight.
  final bool hangs;

  /// Drawn in grey, for a coupon nobody can use.
  final bool quiet;

  /// What a tap on the large part does.
  final VoidCallback? onTap;
  final String? label;

  /// Whether the stub hangs under the ticket at this width.
  static bool isTall(BuildContext context, double width) => !context.roomy || width < 270;

  /// How wide the stub is beside the ticket. The words need the room more than the code does, so
  /// it hardly grows with them.
  static double stubOf(BuildContext context) => 112 * context.letters.clamp(1.0, 1.12);

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return LayoutBuilder(
      builder: (context, box) {
        final tall = isTall(context, box.maxWidth);
        final main = ClipPath(
          clipper: TicketClipper(tall ? TicketEdge.bottom : TicketEdge.right, hangs: hangs),
          child: _Tinted(
            color: quiet ? pal.sunken : pal.surface,
            child: Padding(padding: const EdgeInsets.fromLTRB(20, 18, 18, 18), child: words),
          ),
        );
        final end = SizedBox(
          width: tall ? box.maxWidth : stubOf(context),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: tall ? 76 : 0),
            child: ClipPath(
              clipper: TicketClipper(
                tall ? TicketEdge.top : TicketEdge.left,
                hangs: hangs && !tall,
              ),
              child: _Tinted(
                color: quiet ? pal.sunken : pal.accent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Center(child: stub),
                ),
              ),
            ),
          ),
        );
        final front = onTap == null
            ? main
            : Pressable(onTap: onTap, label: label, depth: 0.985, child: main);
        return tall
            ? Column(
                children: [
                  SizedBox(width: double.infinity, child: front),
                  end,
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: front),
                    end,
                  ],
                ),
              );
      },
    );
  }
}

/// Paper that changes its colour gently.
class _Tinted extends StatelessWidget {
  const _Tinted({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: ColorTween(end: color),
    duration: Motion.reduced(context) ? Duration.zero : Motion.base,
    curve: Motion.out,
    builder: (context, color, child) => ColoredBox(color: color!, child: child),
    child: child,
  );
}

/// The side of a part of a ticket that is perforated.
enum TicketEdge { left, top, right, bottom }

/// Round corners on three sides, and a row of half holes on the fourth, where the other
/// part is. Two of them side by side make the perforation.
class TicketClipper extends CustomClipper<Path> {
  const TicketClipper(this.edge, {this.hangs = false});

  final TicketEdge edge;

  /// Cut straight at the top, where it comes out of a printer.
  final bool hangs;

  static const double _notch = 9, _hole = 2.2, _step = 9;

  @override
  Path getClip(Size size) {
    const round = Radius.circular(24);
    final down = edge == TicketEdge.left || edge == TicketEdge.right;
    Radius corner(TicketEdge a, TicketEdge b) =>
        edge == a || edge == b || (hangs && b == TicketEdge.top) ? Radius.zero : round;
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
    final holes = Path()..addOval(Rect.fromCircle(center: at(long), radius: _notch));
    if (!hangs || !down) holes.addOval(Rect.fromCircle(center: at(0), radius: _notch));
    final n = math.max(1, ((long - 2 * _notch - 6) / _step).round());
    for (var i = 0; i <= n; i++) {
      final along = lerpDouble(_notch + 5, long - _notch - 5, i / n)!;
      holes.addOval(Rect.fromCircle(center: at(along), radius: _hole));
    }
    return Path.combine(PathOperation.difference, sheet, holes);
  }

  @override
  bool shouldReclip(TicketClipper old) => old.edge != edge || old.hangs != hangs;
}

/// The code on a stub, always on one line.
class TicketCode extends StatelessWidget {
  const TicketCode(this.code, {super.key, this.size = 12.5, this.color});

  final String code;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      code,
      style: numberStyle(
        size,
        weight: FontWeight.w600,
        color: color ?? context.pal.onAccent,
      ).copyWith(letterSpacing: 0.4),
    ),
  );
}
