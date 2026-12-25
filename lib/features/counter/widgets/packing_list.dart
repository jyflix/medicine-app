import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/large_text.dart';

/// Which batch to take and until when it can be sold: "Batch CP2417, Mar 2027".
String batchWords(OrderLine line) => [
  for (final b in line.batches)
    '${line.batches.length == 1 ? 'Batch' : '${b.qty} from'} ${b.batchNo}, '
        '${monthLabel(b.expiry)}',
].join('\n');

/// The items of an order, to be ticked off one by one while the bag is packed. The whole
/// row is the button. A ticked item leaves an empty place behind: its pack is in the bag.
class PackingList extends StatelessWidget {
  const PackingList({
    super.key,
    required this.lines,
    required this.packed,
    required this.pictureOf,
    required this.onTick,
    required this.onMissing,
    this.flagged = const {},
  });

  final List<OrderLine> lines;
  final Set<String> packed;

  /// The key for an item's picture, so that the bag knows where a pack comes from.
  final GlobalKey Function(String productId) pictureOf;
  final void Function(OrderLine line, bool packed) onTick;

  /// Holding a row says that it is not on the shelf.
  final void Function(OrderLine line)? onMissing;

  /// Items to look at twice, because of an allergy or a double dose.
  final Set<String> flagged;

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final line in lines)
        _PackingRow(
          line: line,
          packed: packed.contains(line.productId),
          picture: pictureOf(line.productId),
          flagged: flagged.contains(line.productId),
          onTap: () => onTick(line, !packed.contains(line.productId)),
          onLongPress: onMissing == null ? null : () => onMissing!(line),
        ),
    ],
  );
}

class _PackingRow extends StatelessWidget {
  const _PackingRow({
    required this.line,
    required this.packed,
    required this.picture,
    required this.flagged,
    required this.onTap,
    required this.onLongPress,
  });

  final OrderLine line;
  final bool packed;
  final Key picture;
  final bool flagged;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final batch = batchWords(line);
    final large = isLargeText(context);
    final still = Motion.reduced(context);

    final art = DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: pal.sunken),
      child: SizedBox.square(
        dimension: 60,
        child: Center(
          child: SizedBox.square(
            key: picture,
            dimension: 52,
            child: AnimatedOpacity(
              // The pack that flies takes over at once, and hands back as it lands.
              opacity: packed ? 0.16 : 1,
              duration: packed || still ? Duration.zero : const Duration(milliseconds: 600),
              curve: const Interval(0.86, 1),
              child: MedicineArt.line(line, size: 52, onWell: true),
            ),
          ),
        ),
      ),
    );
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: line.name,
            children: [
              if (flagged)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(Icons.warning_amber_rounded, size: 18, color: pal.warn),
                  ),
                ),
            ],
          ),
          style: context.text.titleMedium,
        ),
        const SizedBox(height: 1),
        Text(line.pack, style: context.text.bodySmall!.copyWith(color: pal.ink)),
      ],
    );
    final shelf = batch.isEmpty ? null : Text(batch, style: context.text.bodySmall);
    final many = line.qty > 1;
    final amount = Text.rich(
      TextSpan(
        text: '${line.qty}',
        children: [
          TextSpan(
            text: ' x',
            style: numberStyle(15, weight: FontWeight.w600, color: pal.muted),
          ),
        ],
      ),
      style: numberStyle(24, color: many ? pal.primaryText : pal.ink),
    );
    final tick = _Tick(packed);

    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      depth: 0.985,
      haptic: false,
      selected: packed,
      label: [
        '${line.qty} x ${line.name}',
        line.pack,
        if (batch.isNotEmpty) batch.replaceAll('\n', ', '),
        if (flagged) 'See the warning above',
        packed ? 'In the bag' : 'Not in the bag yet',
      ].join(', '),
      hint: onLongPress == null ? null : 'Hold if it is not available',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [art, const SizedBox(width: 14), amount, const Spacer(), tick]),
                  const SizedBox(height: 10),
                  name,
                  ?shelf,
                ],
              )
            : Row(
                children: [
                  art,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: name),
                            const SizedBox(width: 10),
                            amount,
                          ],
                        ),
                        ?shelf,
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  tick,
                ],
              ),
      ),
    );
  }
}

/// A round box that fills up when it is ticked, and the check draws itself.
class _Tick extends StatelessWidget {
  const _Tick(this.on);

  final bool on;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      target: on ? 1 : 0,
      spring: Motion.bouncy,
      builder: (context, t, _) => CustomPaint(
        size: const Size.square(36),
        painter: _TickPainter(t: t, ring: pal.muted, fill: pal.primary, ink: pal.onPrimary),
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  const _TickPainter({required this.t, required this.ring, required this.fill, required this.ink});

  final double t;
  final Color ring, fill, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas.drawCircle(
      middle,
      r - 1.25,
      Paint()
        ..color = Color.lerp(ring.withValues(alpha: 0.7), fill, t.clamp(0, 1))!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    if (t <= 0) return;
    canvas
      ..drawCircle(middle, r * t, Paint()..color = fill)
      ..save()
      ..translate(size.width * 0.21, size.height * 0.21);
    CheckPainter(t: part(t, 0.35, 1), color: ink).paint(canvas, size * 0.58);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TickPainter old) => t != old.t || ring != old.ring || fill != old.fill;
}
