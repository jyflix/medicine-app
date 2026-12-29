import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// The way to the settings of the shop: the shop itself, with its shutter up or down.
class ShopCard extends ConsumerWidget {
  const ShopCard({super.key, required this.now});

  /// To the minute.
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, shop = ref.watch(shopProvider), open = shop.openOn(now);
    const shape = RoundedRectangleBorder(borderRadius: Corner.large);
    return Pressable(
      onTap: () => context.push<void>(Paths.adminSettings).ignore(),
      label:
          'Shop settings, '
          '${!shop.onTheMap
              ? 'not on the map yet'
              : open
              ? 'open'
              : 'closed'}',
      depth: 0.98,
      shape: shape,
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: shape),
        child: ColoredBox(
          color: pal.soft,
          child: Stack(
            children: [
              // The street, as in the windows of the tiles.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 20,
                child: ColoredBox(color: pal.inks.mid),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                child: Row(
                  spacing: Gap.m,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          // So narrow that it is two lines with every size of the letters.
                          width: 86 * context.letters,
                          child: Text('Shop settings', style: context.text.headlineSmall),
                        ),
                        const SizedBox(height: Gap.s),
                        shop.onTheMap
                            ? DoorSign(open: open)
                            : const Tag(
                                'Add location',
                                tone: Tone.warn,
                                icon: Icons.add_location_alt_rounded,
                              ),
                      ],
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: ShopFront(open: open ? 1 : 0, name: shop.name, height: 116),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sign on the shop's door. It is turned around when the shop opens or closes.
class DoorSign extends StatelessWidget {
  const DoorSign({super.key, required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 64,
    height: 42,
    child: Springy(
      target: open ? 0 : 1,
      spring: Motion.bouncy,
      builder: (context, turn, _) {
        final back = math.cos(turn * math.pi) < 0;
        return CustomPaint(
          painter: _StringPainter(context.pal.onSoft),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.006)
                // Seen from behind, the other side is the right way round again.
                ..rotateY(turn * math.pi + (back ? math.pi : 0)),
              child: _Side(open: !back),
            ),
          ),
        );
      },
    ),
  );
}

class _Side extends StatelessWidget {
  const _Side({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: open ? pal.good : pal.muted,
        borderRadius: BorderRadius.circular(9),
      ),
      child: SizedBox(
        width: 60,
        height: 27,
        child: Center(
          child: Text(
            open ? 'Open' : 'Closed',
            textScaler: TextScaler.noScaling,
            style: context.text.labelMedium!.copyWith(color: pal.surface),
          ),
        ),
      ),
    );
  }
}

/// The string the sign hangs from, and its nail.
class _StringPainter extends CustomPainter {
  const _StringPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final nail = Offset(size.width / 2, 3), line = Paint()..color = color;
    canvas
      ..drawPath(
        Path()
          ..moveTo(14, 17)
          ..lineTo(nail.dx, nail.dy)
          ..lineTo(size.width - 14, 17),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawCircle(nail, 2.6, line);
  }

  @override
  bool shouldRepaint(_StringPainter old) => color != old.color;
}
