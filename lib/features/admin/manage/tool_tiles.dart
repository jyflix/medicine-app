import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../shop/widgets/promo_pager.dart' show promosProvider;
import 'audience.dart';
import 'audit_reads.dart';
import 'coupon_reads.dart';
import 'hours_strip.dart';
import 'places.dart';
import 'review_facts.dart';
import 'tool_glances.dart';

/// One of the admin's tools: what it is called, what is going on in it, and a small picture
/// of the same.
typedef _Tool = ({IconData icon, String title, String fact, String path, Widget? glance});

/// The tools of an admin, as many beside each other as can be read. What they say, and the
/// small picture that says it again, are always up to date.
class ToolGrid extends ConsumerWidget {
  const ToolGrid({super.key, required this.now});

  /// To the minute.
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tools = [
      _coupons(ref),
      _banners(ref),
      _settings(ref),
      _message(ref),
      _reviews(context, ref),
      _log(ref),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final large = math.max(1, MediaQuery.textScalerOf(context).scale(1) * 0.8);
        final columns = ((box.maxWidth + Gap.m) / (150 * large + Gap.m)).floor().clamp(1, 3);
        if (columns == 1) {
          return Column(
            spacing: Gap.s,
            children: [for (final (i, tool) in tools.indexed) Arrive(index: i, child: _Line(tool))],
          );
        }
        return Column(
          spacing: Gap.m,
          children: [
            for (var i = 0; i < tools.length; i += columns)
              Arrive(
                index: i ~/ columns,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Gap.m,
                    children: [
                      for (final tool in tools.skip(i).take(columns)) Expanded(child: _Tile(tool)),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  _Tool _coupons(WidgetRef ref) {
    final all = ref.rows(Col.coupons);
    return (
      icon: Icons.confirmation_number_rounded,
      title: 'Coupons',
      fact: couponFact(all, now),
      path: Paths.adminCoupons,
      glance: TicketGlance([...all.where((c) => c.liveOn(now))]),
    );
  }

  _Tool _banners(WidgetRef ref) {
    final shown = ref.watch(promosProvider);
    return (
      icon: Icons.view_carousel_rounded,
      title: 'Banners',
      fact: shown.isEmpty ? 'None showing' : '${shown.length} showing',
      path: Paths.adminPromos,
      glance: BannerGlance(shown),
    );
  }

  _Tool _settings(WidgetRef ref) {
    final shop = ref.watch(shopProvider), open = shop.openOn(now);
    return (
      icon: Icons.storefront_rounded,
      title: 'Shop settings',
      fact: !shop.at.isSomewhere
          ? 'Not on the map yet'
          : open
          ? isAllDay(shop)
                ? 'Open day and night'
                : 'Open until ${minuteLabel(shop.closesAt)}'
          : shop.withinHours(now)
          ? 'Closed for now'
          : 'Opens at ${minuteLabel(shop.opensAt)}',
      path: Paths.adminSettings,
      glance: DoorSign(open: open),
    );
  }

  _Tool _message(WidgetRef ref) {
    final last = ref.watch(sentMessagesProvider).firstOrNull;
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    final customers = [
      for (final u in ref.rows(Col.users))
        if (u.role == Role.customer && u.isActive && u.id != me) (name: u.name, tint: u.tint),
    ];
    return (
      icon: Icons.campaign_rounded,
      title: 'Message everyone',
      fact: last == null
          ? customers.isEmpty
                ? 'No customers yet'
                : count(customers.length, 'customer')
          : 'Last one ${midSentence(dayLabel(last.at, now))}',
      path: Paths.adminBroadcast,
      glance: AvatarStack(people: customers, size: 30, max: 3),
    );
  }

  _Tool _reviews(BuildContext context, WidgetRef ref) {
    final facts = ref.watch(reviewFactsProvider);
    final since = DateTime(now.year, now.month, now.day - 6);
    final fresh = ref.rows(Col.reviews).where((r) => !r.createdAt.isBefore(since)).length;
    return (
      icon: Icons.star_rounded,
      title: 'Reviews',
      fact: fresh > 0
          ? '${count(fresh, 'review')} this week'
          : facts.shown == 0
          ? 'None yet'
          : 'None this week',
      path: Paths.adminReviews,
      glance: facts.shown == 0
          ? null
          : Text(
              facts.average.toStringAsFixed(1),
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
              style: numberStyle(25, color: context.pal.ink),
            ),
    );
  }

  _Tool _log(WidgetRef ref) {
    final last = ref.watch(activityProvider).firstOrNull;
    final person = ref.row(Col.users, last?.entry.actorId);
    return (
      icon: Icons.history_rounded,
      title: 'Activity log',
      fact: last == null ? 'Nothing yet' : '${last.who.split(' ').first}, ${_when(last.entry.at)}',
      path: Paths.adminAudit,
      glance: last == null
          ? null
          : Avatar(
              name: last.entry.actorName,
              tint: person?.tint ?? tintOf(last.entry.actorId),
              size: 32,
            ),
    );
  }

  /// To the minute today, and to the day before that.
  String _when(DateTime t) =>
      midSentence(dayOf(t) == dayOf(now) ? agoLabel(t, now) : dayLabel(t, now));
}

/// A tool as a tile.
class _Tile extends StatelessWidget {
  const _Tile(this.tool);

  final _Tool tool;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
    onTap: () => context.push<void>(tool.path).ignore(),
    label: '${tool.title}, ${tool.fact}',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 44,
          child: Row(
            children: [
              IconWell(tool.icon),
              const SizedBox(width: Gap.s),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: tool.glance),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _Words(tool),
      ],
    ),
  );
}

/// A tool from edge to edge, where there is no room for two.
class _Line extends StatelessWidget {
  const _Line(this.tool);

  final _Tool tool;

  @override
  Widget build(BuildContext context) {
    final roomy = MediaQuery.textScalerOf(context).scale(10) < 15;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      onTap: () => context.push<void>(tool.path).ignore(),
      label: '${tool.title}, ${tool.fact}',
      child: Row(
        spacing: 14,
        children: [
          IconWell(tool.icon),
          Expanded(child: _Words(tool)),
          if (roomy) ?tool.glance,
        ],
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words(this.tool);

  final _Tool tool;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(tool.title, style: context.text.titleMedium),
      const SizedBox(height: 1),
      Swap(
        alignment: Alignment.centerLeft,
        child: Text(tool.fact, key: ValueKey(tool.fact), style: context.text.bodySmall),
      ),
    ],
  );
}
