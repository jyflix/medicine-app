import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/settings.dart';

/// What the picture shows, in words: the counter, the ride and the front door. The lines break where
/// it looks best, and at the same words whatever the size of the text.
const _tour = [
  (title: 'Order in\na few taps', body: 'Search for a medicine or upload\u00A0a\u00A0prescription'),
  (title: 'Delivered\nto your door', body: 'Track your order live on\u00A0the\u00A0map'),
  (title: 'Never miss\na dose', body: 'Reminders and refills, right\u00A0on\u00A0time'),
];

/// The first thing anyone sees: what the app does, told by one picture. The finger that turns
/// the page also packs the bag, rides the scooter and rings at the door.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  final _pager = PageController();
  int _page = 0;

  /// Where a tap on the button is taking us, until we are there.
  int? _heading;

  static const _last = 2;

  /// The least height at which the picture is still worth looking at.
  static const _smallest = 170.0;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  /// Which page is on show, and how far it has been dragged.
  double _at() =>
      _pager.hasClients && _pager.position.haveDimensions ? _pager.page! : _page.toDouble();

  void _next() {
    if (_page == _last) return _finish();
    // Quick taps add up, but never skip past the last page.
    final to = _heading = math.min((_heading ?? _page) + 1, _last);
    if (Motion.reduced(context)) {
      _heading = null;
      return _pager.jumpToPage(to);
    }
    // Slow enough to see the bag being packed on the way. Nobody has to wait for it.
    unawaited(
      _pager
          .animateToPage(to, duration: Motion.scene * 1.4, curve: Curves.easeInOutSine)
          .whenComplete(() => _heading == to ? _heading = null : null),
    );
  }

  void _finish() {
    ref.read(settingsProvider.notifier).change((s) => s.copyWith(welcomed: true));
    context.go(Paths.signIn);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final side = pageInset(box.maxWidth);
                final words = _heightOfWords(context, box.maxWidth - 2 * side);
                // The words get what they need and the picture what is left.
                final room = box.maxHeight - words - 2 * Gap.xl;
                final art = room < _smallest ? null : room;
                return Stack(
                  children: [
                    if (art != null)
                      AnimatedBuilder(
                        animation: _pager,
                        builder: (context, _) => WelcomeScenes(page: _at(), height: art),
                      ),
                    PageView.builder(
                      controller: _pager,
                      itemCount: _tour.length,
                      onPageChanged: (page) => setState(() => _page = page),
                      itemBuilder: (context, i) => SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          side,
                          (art ?? top + _Skip.room) + Gap.xl,
                          side,
                          Gap.xl,
                        ),
                        child: AnimatedBuilder(
                          animation: _pager,
                          builder: (context, _) => _Words(i, away: i - _at()),
                        ),
                      ),
                    ),
                    PositionedDirectional(top: top + Gap.s, end: side, child: _skip()),
                  ],
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: Gap.m),
            child: LayoutBuilder(
              builder: (context, box) => Padding(
                padding: EdgeInsets.symmetric(horizontal: pageInset(box.maxWidth)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      label: 'Page ${_page + 1} of ${_tour.length}',
                      child: CustomPaint(
                        size: _MarkerPainter.size,
                        painter: _MarkerPainter(
                          at: _at,
                          repaint: _pager,
                          rest: Color.lerp(pal.line, pal.muted, 0.35)!,
                          a: pal.primary,
                          b: pal.accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    CapsuleButton(
                      label: _page == _last ? 'Get started' : 'Next',
                      step: _page == _last,
                      onPressed: _next,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Leaves with the last page, where the main button does the same.
  Widget _skip() => AnimatedBuilder(
    animation: _pager,
    builder: (context, child) {
      final here = (_last - _at()).clamp(0.0, 1.0);
      return IgnorePointer(
        ignoring: here < 0.5,
        child: ExcludeSemantics(
          excluding: here < 0.5,
          child: Opacity(opacity: here, child: child),
        ),
      );
    },
    child: _Skip(onTap: _finish),
  );

  /// How tall the tallest page is, so that the picture stays put while they go by.
  static double _heightOfWords(BuildContext context, double width) {
    double tall(String words, TextStyle style, TextScaler scaler) {
      final painter = TextPainter(
        text: TextSpan(text: words, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout(maxWidth: width);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    return _tour
        .map(
          (page) =>
              tall(
                page.title,
                context.text.displayMedium!,
                _titleScaler(context, page.title, width),
              ) +
              _Words.gap +
              tall(page.body, context.text.bodyLarge!, MediaQuery.textScalerOf(context)),
        )
        .reduce(math.max);
  }

  static TextScaler _titleScaler(BuildContext context, String title, double room) =>
      wholeWords(context, title, style: context.text.displayMedium!, room: room, most: 1.5);
}

/// Leads past the tour. It lies on the picture, so it brings a background of its own.
class _Skip extends StatelessWidget {
  const _Skip({required this.onTap});

  final VoidCallback onTap;

  static const _high = 44.0;

  /// What the words below keep free for it when there is no picture.
  static const room = Gap.s + _high;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Pressable(
      onTap: onTap,
      shape: const StadiumBorder(),
      depth: 0.94,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: StadiumBorder(side: BorderSide(color: pal.line)),
          color: pal.surface,
          shadows: pal.lift,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _high),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text('Skip', style: context.text.labelLarge),
            ),
          ),
        ),
      ),
    );
  }
}

/// The words of one page. The sentence trails behind the title, as if it hung on it.
class _Words extends StatelessWidget {
  const _Words(this.index, {required this.away});

  final int index;

  /// Pages between this one and the middle of the screen, less than 0 once it has left.
  final double away;

  static const gap = 10.0;

  @override
  Widget build(BuildContext context) {
    final (:title, :body) = _tour[index];
    final still = Motion.reduced(context);
    final shown = (1 - away.abs() * 1.7).clamp(0.0, 1.0);
    return Opacity(
      opacity: still ? 1 : shown,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                semanticsLabel: title.replaceAll('\n', ' '),
                textScaler: _WelcomeScreenState._titleScaler(context, title, box.maxWidth),
                style: context.text.displayMedium,
              ),
            ),
            const SizedBox(height: gap),
            Transform.translate(
              offset: Offset(still ? 0 : away * 90, 0),
              child: Text(body, style: context.text.bodyLarge!.copyWith(color: context.pal.muted)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three small capsules. The front of the one that is lit runs ahead of the finger and its
/// tail follows, the way the tabs move.
class _MarkerPainter extends CustomPainter {
  _MarkerPainter({
    required this.at,
    required Listenable repaint,
    required this.rest,
    required this.a,
    required this.b,
  }) : super(repaint: repaint);

  final double Function() at;
  final Color rest, a, b;

  static const _high = 9.0, _short = 16.0, _long = 42.0, _gap = 7.0;
  static const _step = _short + _gap;
  static final size = Size(_long + _step * (_tour.length - 1), _high);

  @override
  void paint(Canvas canvas, Size size) {
    final now = at().clamp(0.0, _tour.length - 1.0);
    const r = Radius.circular(_high / 2);
    final fill = Paint()..color = rest;
    for (var i = 0; i < _tour.length; i++) {
      // Those ahead stand further along, because the long one is still behind them.
      final left = i * _step + (now < i ? _long - _short : 0);
      canvas.drawRRect(RRect.fromLTRBR(left, 0, left + _short, _high, r), fill);
    }
    final from = now.floor(), t = now - from;
    final tail = from * _step + _step * math.pow(t, 2.4);
    final front = from * _step + _long + _step * (1 - math.pow(1 - t, 2.4));
    final seam = (tail + front) / 2;
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(tail, 0, seam + 0.4, _high, topLeft: r, bottomLeft: r),
        Paint()..color = a,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(seam, 0, front, _high, topRight: r, bottomRight: r),
        Paint()..color = b,
      );
  }

  @override
  bool shouldRepaint(_MarkerPainter old) => rest != old.rest || a != old.a || b != old.b;
}
