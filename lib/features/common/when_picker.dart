import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';

/// Chooses between delivery right away and a two-hour window: a day first, then a pill out
/// of a strip with the start on its upper half and the end on its lower half.
class WhenPicker extends StatelessWidget {
  const WhenPicker({
    super.key,
    required this.shop,
    required this.now,
    required this.slot,
    required this.onChanged,
    this.anytime = false,
  });

  final ShopSettings shop;
  final DateTime now;

  /// Null for as soon as possible.
  final DeliverySlot? slot;
  final ValueChanged<DeliverySlot?> onChanged;

  /// Whether right away is possible while the shop is closed as well, because somebody who is
  /// there takes the order.
  final bool anytime;

  @override
  Widget build(BuildContext context) {
    final slots = slotsFrom(shop, now), extra = shop.expressFee;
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
              if (anytime || shop.openOn(now))
                Choice(
                  null,
                  // What it costs stands where it is chosen, not only on the bill.
                  extra.isPositive ? 'As soon as possible, +\u2060$extra' : 'As soon as possible',
                  icon: Icons.bolt_rounded,
                ),
              for (final (:day, :until) in _inARow(days))
                until == null
                    ? Choice(day, dayLabel(day, now))
                    : Choice(day, _closed(day, until), off: true),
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
        if (shop.otherClock(now) case final there?)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            child: Text(
              'These times are by the clock on your phone. In the shop it is ${clockLabel(there)} '
              'now.',
              style: context.text.bodySmall,
            ),
          ),
        const SizedBox(height: 14),
      ],
    );
  }

  /// The [days] with a window, and between them those on which the shop stays closed, so that
  /// nobody thinks one was forgotten. Several of these in a row are one, with the last as `until`.
  List<({DateTime day, DateTime? until})> _inARow(Iterable<DateTime> days) {
    DateTime near(DateTime day, int by) => DateTime(day.year, day.month, day.day + by);
    final all = <({DateTime day, DateTime? until})>[];
    // Whoever can have it right away looks for tomorrow next.
    var before = anytime || shop.openOn(now) ? dayOf(now) : null;
    for (final day in days) {
      if (before != null && near(before, 1).isBefore(day)) {
        all.add((day: near(before, 1), until: near(day, -1)));
      }
      all.add((day: day, until: null));
      before = day;
    }
    return all;
  }

  String _closed(DateTime from, DateTime until) => from == until
      ? '${dayLabel(from, now)}, closed'
      : '${dayLabel(from, now)} to ${midSentence(dayLabel(until, now))}, closed';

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
