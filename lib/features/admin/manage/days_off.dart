import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/living_list.dart';
import '../../common/open_hours.dart';
import '../../common/pickers.dart';
import '../../staff/order_steps.dart' show customerOf;
import '../../staff/sales_figures.dart' show daysAfter;
import '../../staff/settings_parts.dart';
import '../admin_paths.dart';
import 'settings_draft.dart';

/// The days on which the shop stays closed: those of every week, and holidays by their date.
class DaysOffFields extends ConsumerWidget {
  const DaysOffFields(this.draft, this.edit, {super.key, required this.at});

  final SettingsDraft draft;
  final EditSettings edit;

  /// The time now.
  final DateTime at;

  /// The rows reach from edge to edge, so the rest keeps its own distance.
  static const _side = EdgeInsets.symmetric(horizontal: 18);

  /// Those that are still to come.
  List<DateTime> _coming(ShopSettings shop) => [
    for (final d in shop.closedDates)
      if (!d.isBefore(dayOf(at))) d,
  ];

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = draft.now, words = daysOffWords(shop, at);
    final holidays = _coming(shop), orders = ref.watch(openOrdersProvider);
    // Whoever was promised one of these days has to hear of it from a person.
    final days = {
      for (final o in orders)
        if (o.slot case final slot? when o.isScheduled) dayOf(slot.start),
    }.where((day) => !shop.opensOnDay(day)).toList()..sort();
    final promised = [for (final day in days) ...promisedFor(day, orders)];
    final next = _coming(draft.saved).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _side + const EdgeInsets.only(top: Gap.l, bottom: Gap.m),
          child: Text('Open on these days', style: context.text.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: WeekShutters(
            closed: shop.closedWeekdays,
            onChanged: (days) => edit((s) => s.copyWith(closedWeekdays: days)),
          ),
        ),
        const SizedBox(height: Gap.s),
        LivingList<DateTime>(
          items: holidays,
          idOf: (day) => '$day',
          gap: 0,
          builder: (context, day) {
            final name = '${weekdayLabel(day.weekday)}, ${dateLabel(day, at)}';
            return PanelRow(
              title: name,
              subtitle: 'Holiday',
              trailing: RoundButton(
                icon: Icons.close_rounded,
                label: 'Open on $name',
                onTap: () => edit(
                  (s) => s.copyWith(
                    closedDates: [
                      for (final d in s.closedDates)
                        if (d != day) d,
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        if (holidays.length < maxHolidays)
          PanelRow(
            title: 'Add a holiday',
            trailing: Icon(Icons.add_rounded, color: context.pal.primaryText),
            onTap: () => _add(context).ignore(),
          ),
        for (final order in promised.take(3))
          PanelRow(
            key: ValueKey(order.id),
            icon: Icons.priority_high_rounded,
            title: '${order.number} is promised for ${weekdayLabel(order.slot!.start.weekday)}',
            subtitle: 'Talk to ${customerOf(order)} before you close on that day',
            onTap: () => context.push<void>(Paths.adminOrder(order.id)).ignore(),
          ),
        if (promised.length > 3)
          Padding(
            padding: _side,
            child: Text('and ${promised.length - 3} more', style: context.text.bodySmall),
          ),
        // Once it is saved, so that nobody hears of a day that stays open after all.
        if (next != null && !draft.groups.contains(SettingsGroup.hours))
          PanelRow(
            title: 'Tell customers',
            subtitle: 'The message is written already',
            onTap: () => context.push<void>(AdminPaths.closedNews(next)).ignore(),
          ),
        Unfold(
          child: words == null
              ? null
              : Padding(
                  key: const ValueKey('words'),
                  padding: _side + const EdgeInsets.only(top: Gap.s),
                  child: InWords(
                    '$words Customers choose another day then. You can always pull the shutter up '
                    'for one day.',
                  ),
                ),
        ),
      ],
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
      final least = math.max(48.0, MediaQuery.textScalerOf(context).scale(36));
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
