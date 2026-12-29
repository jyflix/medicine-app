import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import 'folding_header.dart';
import 'message_card.dart';

/// Small phones with a message on them, one for each role that gets it and in the colours of
/// that role. Words show up while they are typed, and the phones buzz each time [sent] goes
/// up. A sliver that stays at the top of the page, where only the message is left of it.
class PhonesPreview extends StatefulWidget {
  const PhonesPreview({
    super.key,
    required this.roles,
    required this.shop,
    required this.title,
    required this.body,
    required this.now,
    required this.sent,
  });

  final Set<Role> roles;
  final String shop, title, body;
  final DateTime now;
  final int sent;

  @override
  State<PhonesPreview> createState() => _PhonesPreviewState();
}

class _PhonesPreviewState extends State<PhonesPreview> {
  final _shaker = GlobalKey<ShakerState>();

  @override
  void didUpdateWidget(PhonesPreview old) {
    super.didUpdateWidget(old);
    if (widget.sent == old.sent) return;
    Haptics.snap();
    _shaker.currentState?.play();
  }

  /// Where the phones stand: the first in front, the others looking out from behind it.
  static const _places = [0, 1, -1, 2, -2];

  /// The words on them are part of a picture, so they grow less than those of the page.
  static const _largest = 1.12;

  @override
  Widget build(BuildContext context) {
    // A message of three lines is always there to the end, also below the clock.
    final words = 89 * context.letters.clamp(1.0, _largest);
    return FoldingHeader(
      full: math.max(MediaQuery.sizeOf(context).height * 0.31, 147 + words).clamp(0, 262),
      least: 75 + words,
      builder: (context, height, fold) => SizedBox(
        height: height,
        child: Semantics(
          container: true,
          excludeSemantics: true,
          label: widget.title.isEmpty && widget.body.isEmpty
              ? 'A phone without a message yet'
              : 'How it looks on a phone: ${[widget.title, widget.body].join('. ')}',
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: _largest,
            child: Shaker(
              key: _shaker,
              child: LayoutBuilder(builder: (context, box) => _phones(box.maxWidth, fold)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _phones(double room, double fold) {
    final chosen = [
      for (final role in Role.values)
        if (widget.roles.contains(role)) role,
    ];
    // The front one last, so that it is on top.
    final order = [...Role.values.where((r) => !chosen.contains(r)), ...chosen.reversed];
    final wide = math.min(room - 2 * Gap.page, 268.0), step = math.min(46.0, (room - wide) / 4);
    return ClipRect(
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          // With an even number of them one side has more, so they all move over a little.
          Springy(
            target: chosen.length.isEven ? -step / 2 : 0,
            builder: (context, by, phones) =>
                Transform.translate(offset: Offset(by, 0), child: phones),
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                for (final role in order)
                  Springy(
                    key: ValueKey(role),
                    target: chosen.contains(role) ? _places[chosen.indexOf(role)].toDouble() : 0,
                    spring: Motion.bouncy,
                    builder: (context, at, child) => Springy(
                      target: chosen.contains(role) ? 1 : 0,
                      builder: (context, there, _) {
                        final back = at.abs().clamp(0.0, 2.0);
                        return Opacity(
                          opacity: there.clamp(0, 1),
                          child: Transform.translate(
                            offset: Offset(at * step, 4 + back * 15 + 60 * (1 - there)),
                            child: Transform.rotate(
                              angle: at * 0.035,
                              alignment: Alignment.bottomCenter,
                              child: Transform.scale(
                                scale: 1 - back * 0.05,
                                alignment: Alignment.topCenter,
                                child: child,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    // Taller than the header, so that it runs off its lower edge.
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      maxHeight: _Phone.height,
                      child: _Phone(
                        role: role,
                        width: wide,
                        front: chosen.firstOrNull == role,
                        fold: fold,
                        preview: widget,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            // A little lower than the edge, where half a pixel of the phones would show.
            bottom: -2,
            height: 26 - 12 * fold,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.9],
                  colors: [context.pal.bg.withValues(alpha: 0), context.pal.bg],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Phone extends StatelessWidget {
  const _Phone({
    required this.role,
    required this.width,
    required this.front,
    required this.fold,
    required this.preview,
  });

  final Role role;
  final double width;

  /// Whether the whole of it can be seen.
  final bool front;

  /// How far the clock has made way for the message.
  final double fold;
  final PhonesPreview preview;

  static const double height = 420;
  static const _case = Color(0xFF15191D);

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(role, Brightness.light);
    final deep = Color.lerp(pal.primary, Colors.black, 0.18)!;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: _case,
        // In the dark a phone is told from the page by its rim.
        border: Border.all(
          color: Colors.white.withValues(alpha: context.pal.isDark ? 0.24 : 0),
          width: 1.5,
        ),
        borderRadius: BorderRadius.circular(40),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(33),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [pal.primary, deep],
            ),
          ),
          child: Stack(
            children: [
              // The capsule of the logo, far too large for the screen.
              Positioned(
                right: -96,
                top: 40,
                child: Opacity(
                  opacity: 0.2,
                  child: CapsuleMark(size: 250, a: pal.accent, b: Colors.white),
                ),
              ),
              Column(
                children: [
                  SizedBox(height: 10 - 5 * fold),
                  Container(
                    width: 62,
                    height: 17,
                    decoration: const ShapeDecoration(color: _case, shape: StadiumBorder()),
                  ),
                  SizedBox(height: 8 - 3 * fold),
                  Align(
                    heightFactor: 1 - fold,
                    child: Opacity(
                      opacity: (1 - 2 * fold).clamp(0, 1),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          clockLabel(preview.now).split(' ').first,
                          style: numberStyle(
                            40,
                            weight: FontWeight.w500,
                            color: Colors.white,
                          ).copyWith(height: 1.1),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Stack(
                      children: [
                        const MessageWaiting(),
                        MessageLanding(
                          shown: preview.title.isNotEmpty || preview.body.isNotEmpty,
                          child: MessageCard(
                            role: role,
                            shop: preview.shop,
                            title: preview.title,
                            body: preview.body,
                            lines: !front
                                ? 0
                                : fold > 0.5
                                ? 3
                                : 4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
