import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/living_list.dart';
import '../../common/pickers.dart';
import '../../staff/order_steps.dart' show customerOf;
import '../../staff/sales_figures.dart' show daysAfter;
import '../../staff/section.dart';
import '../admin_paths.dart';
import 'settings_draft.dart';
import 'settings_words.dart';

/// The holidays that are still to come, each as a leaf of a calendar.
class HolidayFields extends StatelessWidget {
  const HolidayFields(this.draft, this.edit, {super.key, required this.at});

  final SettingsDraft draft;
  final EditSettings edit;

  /// The time now.
  final DateTime at;

  Future<void> _add(BuildContext context) async {
    final day = await pickDay(
      context,
      start: daysAfter(dayOf(at), 1),
      first: dayOf(at),
      last: daysAfter(dayOf(at), 365),
    );
    if (day == null) return;
    edit((s) => s.copyWith(closedDates: {...s.closedDates, dayOf(day)}.toList()..sort()));
  }

  void _remove(DateTime day) => edit(
    (s) => s.copyWith(
      closedDates: [
        for (final d in s.closedDates)
          if (d != day) d,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final shop = draft.now, holidays = shop.holidaysFrom(at);
    final next = draft.saved.holidaysFrom(at).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Unfold(
          child: holidays.isEmpty
              ? Padding(
                  key: const ValueKey('none'),
                  padding: const EdgeInsets.symmetric(vertical: Gap.xl),
                  child: Column(
                    spacing: Gap.l,
                    children: [
                      ExcludeSemantics(child: DayLeaf(dayOf(at), size: 104)),
                      Text('No holidays added', style: context.text.titleLarge),
                    ],
                  ),
                )
              : null,
        ),
        LivingList<DateTime>(
          items: holidays,
          idOf: (day) => '$day',
          gap: Gap.m,
          builder: (context, day) => _Holiday(day, at: at, onRemove: () => _remove(day)),
        ),
        if (holidays.length < maxHolidays)
          Padding(
            padding: const EdgeInsets.only(top: Gap.m),
            child: CapsuleButton(
              label: 'Add holiday',
              icon: Icons.add_rounded,
              tone: ButtonTone.soft,
              celebrate: false,
              onPressed: () => _add(context).ignore(),
            ),
          ),
        PromisedOrders(shop, at: at),
        // Once it is saved, so that nobody hears of a day that stays open after all.
        if (next != null && draft.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Gap.xl),
            child: PanelGroup(
              children: [
                PanelRow(
                  icon: Icons.campaign_rounded,
                  title: 'Notify customers',
                  onTap: () => context.push<void>(AdminPaths.closedNews(next)).ignore(),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Orders that were promised for a day on which the [shop] is going to be closed. Whoever waits for
/// one has to hear of it from a person.
class PromisedOrders extends ConsumerWidget {
  const PromisedOrders(this.shop, {super.key, required this.at});

  final ShopSettings shop;

  /// The time now.
  final DateTime at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(openOrdersProvider);
    final days = {
      for (final o in orders)
        if (o.slot case final slot? when o.isScheduled) dayOf(slot.start),
    }.where((day) => !shop.opensOnDay(day)).toList()..sort();
    final promised = [for (final day in days) ...promisedFor(day, orders)];
    return Unfold(
      child: promised.isEmpty
          ? null
          : Padding(
              key: const ValueKey('promised'),
              padding: const EdgeInsets.only(top: Gap.xl),
              child: Section(
                'Orders on closed days',
                child: PanelGroup(
                  children: [
                    for (final order in promised)
                      PanelRow(
                        key: ValueKey(order.id),
                        icon: Icons.priority_high_rounded,
                        title: customerOf(order),
                        subtitle: '${dayLabel(order.slot!.start, at)}, ${order.number}',
                        onTap: () => context.push<void>(Paths.adminOrder(order.id)).ignore(),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// One holiday, with a button that takes it out again.
class _Holiday extends StatelessWidget {
  const _Holiday(this.day, {required this.at, required this.onRemove});

  final DateTime day, at;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final name = '${weekdayLabel(day.weekday)}, ${dateLabel(day, at)}';
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        spacing: Gap.l,
        children: [
          ExcludeSemantics(child: DayLeaf(day)),
          Expanded(
            child: Semantics(
              label: name,
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(weekdayLabel(day.weekday), style: context.text.titleMedium),
                  Text(dayLabel(day, at), style: context.text.bodySmall),
                ],
              ),
            ),
          ),
          RoundButton(icon: Icons.close_rounded, label: 'Remove $name', onTap: onRemove),
        ],
      ),
    );
  }
}

/// A leaf of a tear-off calendar: the month on a coloured strip, and the day in large figures.
class DayLeaf extends StatelessWidget {
  const DayLeaf(this.day, {super.key, this.size = 56});

  final DateTime day;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    Widget line(String words, double height, Color ink) => Center(
      child: Text(
        words,
        textScaler: TextScaler.noScaling,
        style: numberStyle(height, color: ink),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.24),
      child: SizedBox.square(
        dimension: size,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 3,
              child: ColoredBox(
                color: pal.primary,
                child: line(monthLabel(day).split(' ').first, size * 0.22, pal.onPrimary),
              ),
            ),
            Expanded(
              flex: 5,
              child: ColoredBox(color: pal.soft, child: line('${day.day}', size * 0.4, pal.onSoft)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The week as seven little shops. A tap pulls the shutter of a day down, or up again.
class WeekShutters extends StatelessWidget {
  const WeekShutters({super.key, required this.closed, required this.onChanged});

  /// Monday is 1.
  final List<int> closed;
  final ValueChanged<List<int>> onChanged;

  void _toggle(int day) => onChanged([
    for (var d = 1; d <= 7; d++)
      if (closed.contains(d) != (d == day)) d,
  ]);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Wide enough for a thumb and for the name of the day. Otherwise the week takes two lines.
      final least = math.max(44.0, 32 * context.letters);
      final inRow = box.maxWidth / 7 >= least ? 7 : 4;
      return Wrap(
        runSpacing: Gap.xs,
        children: [
          for (var d = 1; d <= 7; d++)
            SizedBox(
              width: box.maxWidth / inRow,
              child: _Day(d, isOpen: !closed.contains(d), onTap: () => _toggle(d)),
            ),
        ],
      );
    },
  );
}

class _Day extends StatelessWidget {
  const _Day(this.day, {required this.isOpen, required this.onTap});

  final int day;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    toggled: isOpen,
    label: 'Open on ${weekdayLabel(day)}s',
    onTap: onTap,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          spacing: 4,
          children: [
            Springy(
              target: isOpen ? 0 : 1,
              spring: isOpen ? Motion.snappy : Motion.bouncy,
              builder: (context, down, _) => CustomPaint(
                size: const Size(38, 44),
                painter: _ShopPainter(down: down, pal: context.pal),
              ),
            ),
            Text(
              weekdayShort(day),
              maxLines: 1,
              softWrap: false,
              style: context.text.labelMedium!.copyWith(
                color: isOpen ? context.pal.ink : context.pal.muted,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A small shop front. Its light goes out as the shutter comes down.
class _ShopPainter extends CustomPainter {
  const _ShopPainter({required this.down, required this.pal});

  /// 0 is open, 1 is shut. A little more for the moment in which it bounces.
  final double down;
  final Pal pal;

  static const _awning = 13.0, _sag = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final shut = down.clamp(0.0, 1.0), wide = size.width, high = size.height;
    final wall = RRect.fromRectAndCorners(
      Rect.fromLTRB(2, 6, wide - 2, high),
      bottomLeft: const Radius.circular(5),
      bottomRight: const Radius.circular(5),
    );
    final room = Rect.fromLTRB(7, _awning, wide - 7, high);
    canvas
      ..drawRRect(wall, Paint()..color = Color.lerp(pal.soft, pal.line, shut)!)
      ..save()
      ..clipRect(room)
      ..drawRect(room, Paint()..color = pal.accent);
    // The cross over the counter.
    final cross = Paint()..color = pal.onAccent, middle = Offset(wide / 2, _awning + 16);
    for (final (w, h) in const [(4.0, 13.0), (13.0, 4.0)]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: middle, width: w, height: h),
          const Radius.circular(2),
        ),
        cross,
      );
    }
    // The shutter, slat by slat.
    final edge = room.top + room.height * down;
    canvas.drawRect(
      Rect.fromLTRB(room.left, room.top, room.right, edge),
      Paint()..color = pal.track,
    );
    final slat = Paint()
      ..color = pal.muted.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (var y = edge - 4; y > room.top; y -= 5) {
      canvas.drawLine(Offset(room.left, y), Offset(room.right, y), slat);
    }
    canvas.restore();
    // The awning hangs over all of it, in stripes with a round hem.
    const stripes = 5;
    final each = wide / stripes, shade = Color.lerp(pal.primary, pal.muted, shut * 0.75)!;
    for (var i = 0; i < stripes; i++) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(i * each, 0, (i + 1) * each, _awning + _sag),
          topLeft: Radius.circular(i == 0 ? 5 : 0),
          topRight: Radius.circular(i == stripes - 1 ? 5 : 0),
          bottomLeft: Radius.circular(each / 2),
          bottomRight: Radius.circular(each / 2),
        ),
        Paint()..color = i.isEven ? shade : pal.surface,
      );
    }
  }

  @override
  bool shouldRepaint(_ShopPainter old) => down != old.down || pal != old.pal;
}
