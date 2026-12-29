import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../staff/coupon_words.dart';
import 'folding_header.dart';
import 'live_ticket.dart';
import 'ticket_paper.dart';

/// The printer at the top of the coupon editor, as a sliver. The ticket is fed out of it when
/// the page opens, follows everything that is typed, and folds up instead of scrolling away.
/// Once it is [torn] off, it falls.
class TicketPrinter extends StatefulWidget {
  const TicketPrinter(this.coupon, {super.key, required this.now, this.torn = false});

  final Coupon coupon;
  final DateTime now;
  final bool torn;

  /// How long the ticket falls.
  static const tear = Duration(milliseconds: 400);

  /// How far the paper stays away from the ends of the printer.
  static const double _inset = 16;

  /// The ticket is a picture of what customers get, and everything on it is in the fields below.
  /// So its words grow less than those of the page.
  static const _largest = 1.15;

  @override
  State<TicketPrinter> createState() => _TicketPrinterState();
}

class _TicketPrinterState extends State<TicketPrinter> with TickerProviderStateMixin {
  late final _feed = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final _tear = AnimationController(vsync: this, duration: TicketPrinter.tear);
  late final _paper = _feed.drive(CurveTween(curve: const Interval(0.2, 1, curve: _Ratchet(4))));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _feed.value = 1;
    } else {
      unawaited(_feed.forward());
    }
  }

  @override
  void didUpdateWidget(TicketPrinter old) {
    super.didUpdateWidget(old);
    if (widget.torn && !old.torn && !Motion.reduced(context)) unawaited(_tear.forward());
  }

  @override
  void dispose() {
    _feed.dispose();
    _tear.dispose();
    super.dispose();
  }

  Widget _printer(Widget ticket) => Semantics(
    container: true,
    excludeSemantics: true,
    label: LiveTicket.spoken(widget.coupon, widget.now),
    child: _Printer(paper: _paper, tear: _tear, child: ticket),
  );

  @override
  Widget build(BuildContext context) => context.roomy
      ? MediaQuery.withClampedTextScaling(
          maxScaleFactor: TicketPrinter._largest,
          child: Builder(builder: _sliver),
        )
      : _sliver(context);

  Widget _sliver(BuildContext context) {
    final page = MediaQuery.sizeOf(context).width, side = pageInset(page);
    final paper = page - 2 * side - 2 * TicketPrinter._inset;
    if (TicketPaper.isTall(context, paper)) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: _printer(LiveTicket(widget.coupon, now: widget.now)),
        ),
      );
    }
    return FoldingHeader(
      full: _Printer.slit + _FoldingTicket.heightOf(context, widget.coupon, paper),
      least: _Printer.slit + _FoldingTicket.folded,
      builder: (context, height, fold) => Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: _printer(
          _FoldingTicket(
            widget.coupon,
            now: widget.now,
            height: height - _Printer.slit,
            fold: fold,
          ),
        ),
      ),
    );
  }
}

/// Paper comes in a few quick pushes, with a short rest between them.
class _Ratchet extends Curve {
  const _Ratchet(this.pushes);

  final int pushes;

  @override
  double transformInternal(double t) {
    final at = t * pushes, push = at.floorToDouble();
    return (push + Motion.out.transform(at - push)) / pushes;
  }
}

/// A bar with a slit. The ticket hangs out of the slit.
class _Printer extends StatelessWidget {
  const _Printer({required this.paper, required this.tear, required this.child});

  /// How much of the ticket is out.
  final Animation<double> paper;

  /// How far the ticket is on its way down.
  final Animation<double> tear;
  final Widget child;

  /// The height of the bar, and where in it the paper comes out.
  static const double _bar = 20, slit = 12;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final dark = Color.lerp(pal.primary, Colors.black, 0.62)!;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: _bar,
          child: DecoratedBox(
            decoration: ShapeDecoration(color: pal.primary, shape: const StadiumBorder()),
          ),
        ),
        Positioned(
          left: 9,
          right: 9,
          top: slit - 3,
          height: 6,
          child: DecoratedBox(
            decoration: ShapeDecoration(color: dark, shape: const StadiumBorder()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(TicketPrinter._inset, slit, TicketPrinter._inset, 0),
          child: AnimatedBuilder(
            animation: Listenable.merge([paper, tear]),
            builder: (context, ticket) {
              final down = tear.value;
              // First it is torn off from one end to the other, then it falls.
              final torn = Curves.easeOut.transform((down / 0.3).clamp(0, 1));
              final fallen = ((down - 0.18) / 0.82).clamp(0.0, 1.0);
              return ClipRect(
                clipBehavior: down > 0 ? Clip.none : Clip.hardEdge,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Transform(
                      alignment: Alignment.topRight,
                      transform: Matrix4.translationValues(0, 1100 * fallen * fallen, 0)
                        ..rotateZ(-0.09 * torn - 0.3 * fallen),
                      child: FractionalTranslation(
                        translation: Offset(0, paper.value - 1),
                        child: ticket,
                      ),
                    ),
                    // The bar throws a shadow on the paper.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: 9,
                      child: Opacity(
                        opacity: math.min(paper.value * 8, 1 - down * 4).clamp(0, 1),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x33000000), Color(0x00000000)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
            child: child,
          ),
        ),
      ],
    );
  }
}

/// The ticket at any height between its full one and a strip that only says what it gives and
/// its code.
class _FoldingTicket extends StatelessWidget {
  const _FoldingTicket(this.coupon, {required this.now, required this.height, required this.fold});

  final Coupon coupon;
  final DateTime now;
  final double height;

  /// 0 is open, 1 is a strip.
  final double fold;

  static const double folded = 54;

  static const double _side = 20, _pad = 16, _gap = 10;

  static double _line(BuildContext context, TextStyle style) =>
      MediaQuery.textScalerOf(context).scale(style.fontSize!) * (style.height ?? 1.2);

  /// The words under the large figures, with room for at least two lines, so that the ticket
  /// does not change its size with every letter.
  static double _details(BuildContext context, Coupon coupon, double width) {
    final style = context.text.bodySmall!;
    final words = TextPainter(
      text: TextSpan(text: coupon.details, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width - TicketPaper.stubOf(context) - 2 * _side + 4);
    final height = words.height;
    words.dispose();
    return math.max(height, 2 * _line(context, style));
  }

  /// How tall the open ticket is when it is [width] wide.
  static double heightOf(BuildContext context, Coupon coupon, double width) =>
      2 * _pad +
      _line(context, context.text.headlineMedium!) +
      2 +
      _details(context, coupon, width) +
      _gap +
      math.max(20, _line(context, context.text.labelMedium!));

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, open = (1 - 2.6 * fold).clamp(0.0, 1.0);
    final worth = _line(context, context.text.headlineMedium!);
    final dates = math.max(20.0, _line(context, context.text.labelMedium!));
    final words = _pad + worth + 2;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CustomPaint(
              painter: _PaperPainter(TicketEdge.right, pal.surface),
              child: Stack(
                children: [
                  Positioned(
                    left: _side,
                    right: _side - 4,
                    top: lerpDouble(_pad, (folded - worth) / 2, fold),
                    height: worth,
                    child: Transform.scale(
                      scale: 1 - 0.2 * fold,
                      alignment: Alignment.centerLeft,
                      child: TicketWorth(coupon),
                    ),
                  ),
                  if (open > 0) ...[
                    Positioned(
                      left: _side,
                      right: _side - 4,
                      top: words,
                      height: math.max(0, height - words - _gap - dates - _pad),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          maxHeight: double.infinity,
                          child: Opacity(
                            opacity: open,
                            child: SizedBox(
                              width: double.infinity,
                              child: Text(coupon.details, style: context.text.bodySmall),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: _side,
                      right: _side - 4,
                      bottom: _pad,
                      height: dates,
                      child: Opacity(opacity: open, child: TicketDates(coupon.datesOn(now))),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SizedBox(
            width: TicketPaper.stubOf(context),
            child: CustomPaint(
              painter: _PaperPainter(TicketEdge.left, pal.accent),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ClipRect(
                      child: Align(
                        heightFactor: 1 - fold,
                        child: Opacity(opacity: open, child: const TicketUse()),
                      ),
                    ),
                    Transform.scale(scale: 1 + 0.1 * fold, child: StampedCode(coupon.code)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.edge, this.color);

  final TicketEdge edge;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawPath(TicketClipper(edge, hangs: true).getClip(size), Paint()..color = color);

  @override
  bool shouldRepaint(_PaperPainter old) => edge != old.edge || color != old.color;
}
