import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../rides.dart';
import 'glance.dart';

// What the steps of a delivery share: the map, the margins, the place to go to and the ways to
// reach whoever is there.

/// The map of a job, edge to edge.
class JobMap extends StatelessWidget {
  const JobMap({
    super.key,
    required this.order,
    required this.shop,
    required this.pill,
    this.riding = false,
    this.note,
  });

  final Order order;
  final GeoPoint shop;

  /// Floats on the map in the upper right corner.
  final Widget pill;

  /// Whether the map follows the scooter. Otherwise it shows the whole way.
  final bool riding;

  /// Something to know about what the map shows.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context), side = pageInset(screen.width);
    // On a short phone the address below matters more than the map.
    final height = context.roomy
        ? math.min(screen.height * 0.31, screen.height - 490)
        : screen.height * 0.26;
    return SizedBox(
      height: height.clamp(150, 420),
      child: Stack(
        children: [
          LiveMap(
            shop: shop,
            home: order.address?.at,
            path: order.path,
            rider: riding ? order.riderAt : null,
            heading: order.riderHeading,
            follow: riding,
            // The row on top and the distance at the bottom would hide the pins.
            padding: EdgeInsets.only(top: 56, bottom: riding ? Glance.height / 2 : 0),
          ),
          Positioned(
            top: Gap.m,
            left: side,
            right: side,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: Gap.s,
              children: [
                if (note != null) Tag(note!, icon: Icons.play_arrow_rounded) else const SizedBox(),
                pill,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Page margins for a part of a step. The map takes the full width.
class JobInset extends StatelessWidget {
  const JobInset({super.key, required this.child, this.top = 0});

  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) {
    final side = pageInset(MediaQuery.sizeOf(context).width);
    return Padding(padding: EdgeInsets.fromLTRB(side, top, side, 0), child: child);
  }
}

/// Where to go, in large letters. Whoever waits there can be reached on the side of the thumb.
class PlacePanel extends StatelessWidget {
  const PlacePanel({
    super.key,
    required this.order,
    required this.who,
    required this.phone,
    required this.children,
  });

  final Order order;
  final String who, phone;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final place = Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    final beside = context.roomy;
    final reach = Reach(order: order, who: who, phone: phone, round: beside);
    return Panel(
      child: beside
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.m,
              children: [
                Expanded(child: place),
                reach,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.l,
              children: [place, reach],
            ),
    );
  }
}

/// Calling and writing, large enough for a glove: side by side, or [round] and one above the
/// other where the words have to share the width.
class Reach extends ConsumerWidget {
  const Reach({
    super.key,
    required this.order,
    required this.who,
    required this.phone,
    this.round = false,
  });

  final Order order;
  final String who, phone;
  final bool round;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    final unread = me == null ? 0 : ref.watch(jobChatProvider(order.id))?.unreadFor(me) ?? 0;
    void call() => Launch.call(context, phone).ignore();
    void chat() => openOrderChat(context, ref, order.id).ignore();
    if (round) {
      return Column(
        spacing: Gap.s,
        children: [
          if (phone.isNotEmpty) _Round(Icons.call_rounded, 'Call $who', onTap: call),
          if (order.hasAccount)
            _Round(
              Icons.chat_bubble_rounded,
              'Chat about ${order.number}',
              unread: unread,
              onTap: chat,
            ),
        ],
      );
    }
    final ways = [
      if (phone.isNotEmpty)
        CapsuleButton(
          label: 'Call',
          icon: Icons.call_rounded,
          tone: ButtonTone.soft,
          onPressed: call,
        ),
      if (order.hasAccount)
        CapsuleButton(
          label: 'Chat',
          icon: Icons.chat_bubble_rounded,
          tone: ButtonTone.soft,
          trailing: unread > 0 ? '$unread' : null,
          onPressed: chat,
        ),
    ];
    return context.roomy
        ? Row(
            spacing: Gap.m,
            children: [for (final way in ways) Expanded(child: way)],
          )
        : Column(spacing: Gap.s, children: ways);
  }
}

class _Round extends StatelessWidget {
  const _Round(this.icon, this.label, {this.unread = 0, required this.onTap});

  final IconData icon;
  final String label;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Pressable(
      onTap: onTap,
      depth: 0.9,
      shape: const CircleBorder(),
      label: unread > 0 ? '$label, $unread new' : label,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          IconWell(icon, size: 60),
          if (unread > 0)
            Positioned(
              top: -4,
              right: -4,
              child: Tag('$unread', color: context.pal.accent, ink: context.pal.onAccent),
            ),
        ],
      ),
    ),
  );
}
