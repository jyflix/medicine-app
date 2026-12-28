import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

/// The invitation: a capsule pulled in two, one half for the customer and one for the
/// friend, above a strip with the code. It opens by itself once it has arrived, and again
/// whenever somebody plays with it.
class InviteTicket extends StatefulWidget {
  const InviteTicket({super.key, required this.code, required this.reward, required this.shopName});

  final String code;

  /// What each of the two gets. Zero when the pharmacy gives nothing.
  final Money reward;
  final String shopName;

  @override
  State<InviteTicket> createState() => _InviteTicketState();
}

class _InviteTicketState extends State<InviteTicket> {
  late final Timer _wait;
  bool _open = false;
  bool _held = false;

  @override
  void initState() {
    super.initState();
    _wait = Timer(Motion.slow, () => setState(() => _open = true));
  }

  @override
  void dispose() {
    _wait.cancel();
    super.dispose();
  }

  void _hold(bool held) {
    if (_held == held) return;
    // Closing it is felt, and so is the pop when it is let go.
    Haptics.tick();
    setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final gift = widget.reward.isPositive;
    final open = _open || Motion.reduced(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          color: pal.primary,
          padding: const EdgeInsets.fromLTRB(Gap.l, 28, Gap.l, 26),
          child: Column(
            children: [
              GestureDetector(
                excludeFromSemantics: true,
                onTapDown: (_) => _hold(true),
                onTapUp: (_) => _hold(false),
                onTapCancel: () => _hold(false),
                child: Springy(
                  target: open && !_held ? 1 : 0,
                  spring: Motion.bouncy,
                  builder: (context, split, _) =>
                      _SharedCapsule(split: split, amount: gift ? '${widget.reward}' : null),
                ),
              ),
              const SizedBox(height: Gap.xl),
              Text(
                gift
                    ? '${widget.reward} for you,\n${widget.reward} for your friend'
                    : 'Bring a friend along',
                textAlign: TextAlign.center,
                style: context.text.headlineMedium!.copyWith(color: pal.onPrimary),
              ),
              const SizedBox(height: Gap.xs),
              Text(
                gift
                    ? 'It lands in both wallets with their first order.'
                    : 'They get their medicines from ${widget.shopName} the way you do.',
                textAlign: TextAlign.center,
                style: context.text.bodyMedium!.copyWith(color: pal.onPrimary),
              ),
            ],
          ),
        ),
        Stack(
          children: [
            CodeBlister(code: widget.code, caption: 'Your invite code', startOpen: open),
            // Where the blister keeps its own button for as long as it is shut.
            if (open)
              Positioned(
                right: 14,
                bottom: 9,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: CapsuleButton(
                    label: 'Copy',
                    icon: Icons.copy_rounded,
                    tone: ButtonTone.soft,
                    small: true,
                    expand: false,
                    onPressed: () => Clipboard.setData(ClipboardData(text: widget.code)),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A capsule whose halves each hold a share.
class _SharedCapsule extends StatelessWidget {
  const _SharedCapsule({required this.split, required this.amount});

  /// 0 closed, 1 pulled apart.
  final double split;

  /// Written on both halves. Without one they carry a person each.
  final String? amount;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    Widget share(IconData icon, Color ink) => amount == null
        ? Icon(icon, size: 34, color: ink)
        : FittedBox(
            child: Text(amount!, style: numberStyle(27, color: ink)),
          );
    return Center(
      child: SizedBox(
        width: 264,
        height: 88,
        child: MediaQuery.withNoTextScaling(
          child: CustomPaint(
            painter: _SharedPainter(a: pal.accent, b: pal.surface, split: split),
            child: Row(
              children: [
                Expanded(
                  child: Transform.translate(
                    offset: Offset(_SharedPainter.pull * (1 - split) + 6, 0),
                    child: Center(child: share(Icons.person_rounded, pal.onAccent)),
                  ),
                ),
                SizedBox(width: 2 * _SharedPainter.pull),
                Expanded(
                  child: Transform.translate(
                    offset: Offset(-_SharedPainter.pull * (1 - split) - 6, 0),
                    child: Center(child: share(Icons.person_add_rounded, pal.ink)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SharedPainter extends CustomPainter {
  const _SharedPainter({required this.a, required this.b, required this.split});

  final Color a, b;
  final double split;

  /// How far each half moves.
  static const pull = 20.0;

  /// Where in the gap each grain comes to lie, its radius, and how late it comes.
  static final _grains = [
    for (var i = 0, r = math.Random(11); i < 14; i++)
      (
        x: r.nextDouble() * 2 - 1,
        y: r.nextDouble() * 2 - 1,
        size: 3.0 + r.nextDouble() * 3.6,
        late: r.nextDouble(),
      ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.height / 2;
    final middle = size.center(Offset.zero);
    final gap = pull * split;
    // The medicine inside spills into the space between the halves.
    for (final (i, g) in _grains.indexed) {
      final out = ((split - 0.25 * g.late) / 0.75).clamp(0.0, 1.3);
      if (out == 0) continue;
      canvas.drawCircle(
        middle + Offset(g.x * (gap + 4), g.y * r * (0.35 + 0.5 * out)),
        g.size * math.min(1, out),
        Paint()..color = i.isEven ? a : b,
      );
    }
    final lip = Radius.circular(7 * split.clamp(0, 1));
    final cap = Radius.circular(r);
    // Closed, one half reaches a little under the other, or the ground shines through.
    final tuck = math.max(0.0, 0.8 - gap);
    _half(
      canvas,
      RRect.fromLTRBAndCorners(
        pull - gap,
        0,
        middle.dx - gap + tuck,
        size.height,
        topLeft: cap,
        bottomLeft: cap,
        topRight: lip,
        bottomRight: lip,
      ),
      a,
      shine: (r * 0.8, 12),
    );
    _half(
      canvas,
      RRect.fromLTRBAndCorners(
        middle.dx + gap,
        0,
        size.width - pull + gap,
        size.height,
        topRight: cap,
        bottomRight: cap,
        topLeft: lip,
        bottomLeft: lip,
      ),
      b,
      shine: (12, r * 0.8),
    );
  }

  void _half(Canvas canvas, RRect shape, Color color, {required (double, double) shine}) {
    final box = shape.outerRect, r = box.height / 2;
    final under = Path()
      ..addRect(box)
      ..addRRect(
        RRect.fromRectAndRadius(box.inflate(r).translate(0, -r * 1.24), Radius.circular(r * 2)),
      )
      ..fillType = PathFillType.evenOdd;
    canvas
      ..drawRRect(shape, Paint()..color = color)
      ..save()
      ..clipRRect(shape)
      ..drawPath(under, Paint()..color = Colors.black.withValues(alpha: 0.09))
      ..drawLine(
        Offset(box.left + shine.$1, box.top + 13),
        Offset(box.right - shine.$2, box.top + 13),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SharedPainter old) => a != old.a || b != old.b || split != old.split;
}
