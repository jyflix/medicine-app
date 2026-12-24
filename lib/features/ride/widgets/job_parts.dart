import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../rides.dart';
import 'glance.dart';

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
  final Widget pill;
  final bool riding;

  /// Something to know about what the map shows.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * 0.36).clamp(210.0, 420.0);
    final side = pageInset(MediaQuery.sizeOf(context).width);
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          LiveMap(
            shop: shop,
            home: order.address?.at,
            path: order.path,
            rider: riding ? order.riderAt : null,
            heading: order.riderHeading,
            follow: riding,
            padding: riding ? const EdgeInsets.only(bottom: Glance.height / 2) : EdgeInsets.zero,
          ),
          Positioned(
            top: Gap.m,
            left: side,
            right: side,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (note != null) Flexible(child: Tag(note!, icon: Icons.play_arrow_rounded)),
                const Spacer(),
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

/// Calling and writing, wide enough for a glove.
class ReachRow extends ConsumerWidget {
  const ReachRow({super.key, required this.order, required this.who, required this.phone});

  final Order order;
  final String who, phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    final unread = me == null ? 0 : ref.watch(jobChatProvider(order.id))?.unreadFor(me) ?? 0;
    return Row(
      spacing: Gap.m,
      children: [
        if (phone.isNotEmpty)
          Expanded(
            child: CapsuleButton(
              label: 'Call',
              icon: Icons.call_rounded,
              tone: ButtonTone.soft,
              onPressed: () => Launch.call(context, phone).ignore(),
            ),
          ),
        Expanded(
          child: CapsuleButton(
            label: 'Chat',
            icon: Icons.chat_bubble_rounded,
            tone: ButtonTone.soft,
            trailing: unread > 0 ? '$unread' : null,
            onPressed: () => openOrderChat(context, ref, order.id).ignore(),
          ),
        ),
      ],
    );
  }
}
