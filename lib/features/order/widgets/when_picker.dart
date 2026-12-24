import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// Chooses between delivery right away and a two-hour window: a day first, then a pill out
/// of a strip with the start on its upper half and the end on its lower half.
class WhenPicker extends StatelessWidget {
  const WhenPicker({
    super.key,
    required this.shop,
    required this.now,
    required this.slot,
    required this.onChanged,
  });

  final ShopSettings shop;
  final DateTime now;

  /// Null for as soon as possible.
  final DeliverySlot? slot;
  final ValueChanged<DeliverySlot?> onChanged;

  @override
  Widget build(BuildContext context) {
    final slots = slotsFrom(shop, now);
    final days = {for (final s in slots) dayOf(s.start)};
    final day = slot == null ? null : dayOf(slot!.start);
    final windows = [
      for (final s in slots)
        if (dayOf(s.start) == day) s,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: ChoiceChips<DateTime?>(
            wraps: true,
            options: [
              if (shop.openOn(now))
                const Choice(null, 'As soon as possible', icon: Icons.bolt_rounded),
              for (final d in days) Choice(d, dayLabel(d, now)),
            ],
            value: day,
            onChanged: (d) => onChanged(d == null ? null : _firstOn(slots, d)),
          ),
        ),
        Unfold(
          child: day == null
              ? null
              : _Strip(
                  key: ValueKey(day),
                  windows: windows,
                  chosen: slot!.start,
                  onChosen: onChanged,
                ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  /// The first window of [day] that is not in the middle of the night, if there is one.
  static DeliverySlot _firstOn(List<DeliverySlot> slots, DateTime day) {
    final windows = [...slots.where((s) => dayOf(s.start) == day)];
    return windows.where((s) => s.start.hour >= 8).firstOrNull ?? windows.first;
  }
}

class _Strip extends StatefulWidget {
  const _Strip({super.key, required this.windows, required this.chosen, required this.onChosen});

  final List<DeliverySlot> windows;
  final DateTime chosen;
  final ValueChanged<DeliverySlot> onChosen;

  @override
  State<_Strip> createState() => _StripState();
}

class _StripState extends State<_Strip> {
  static const _pill = Size(66, 92);

  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final size = _pill * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8);
    final at = widget.windows.indexWhere((s) => s.start == widget.chosen);
    // Opens with the chosen window in sight, and one before it to show there are more.
    _scroll ??= ScrollController(
      initialScrollOffset: math.max(0, (at - 1) * (size.width + 8)).toDouble(),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SizedBox(
        height: size.height,
        child: ListView.separated(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          itemCount: widget.windows.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final window = widget.windows[i];
            final from = clockLabel(window.start), to = clockLabel(window.end);
            return Pressable(
              onTap: () {
                Haptics.snap();
                widget.onChosen(window);
              },
              haptic: false,
              depth: 0.9,
              shape: const StadiumBorder(),
              selected: i == at,
              label: '$from to $to',
              child: Springy(
                target: i == at ? 1 : 0,
                spring: Motion.bouncy,
                builder: (context, t, _) {
                  final on = t.clamp(0.0, 1.0);
                  Widget half(String time, Color ink) => Expanded(
                    child: Center(
                      child: Text(
                        time,
                        style: numberStyle(13.5, color: Color.lerp(pal.ink, ink, on)),
                      ),
                    ),
                  );
                  return Transform.scale(
                    scale: 0.94 + 0.06 * t,
                    child: CustomPaint(
                      size: size,
                      // On its end: the left half is the lower one.
                      painter: CapsulePainter(
                        a: Color.lerp(pal.sunken, pal.accent, on)!,
                        b: Color.lerp(pal.sunken, pal.primary, on)!,
                        angle: -math.pi / 2,
                        aspect: _pill.aspectRatio < 1 ? 1 / _pill.aspectRatio : _pill.aspectRatio,
                        gloss: on > 0.5,
                      ),
                      child: SizedBox.fromSize(
                        size: size,
                        child: Column(
                          children: [half(from, pal.onPrimary), half(to, pal.onAccent)],
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
