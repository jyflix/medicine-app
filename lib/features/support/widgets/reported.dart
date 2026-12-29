import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/review_card.dart';
import '../../staff/row_face.dart';
import '../chats.dart';
import 'bubble.dart';

/// What somebody reported, and everything the owner can do about it: hide a review, read what was
/// said around a message, and go to the page where whoever wrote it can be blocked.
class Reported extends ConsumerWidget {
  const Reported(this.report, {super.key});

  final ChatThread report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final review = ref.row(Col.reviews, report.reportedId);
    final chat = ref.row(Col.threads, report.reportedIn);
    final message = chat?.messages.where((m) => m.id == report.reportedId).firstOrNull;
    final writer = ref.row(Col.users, review?.userId ?? message?.senderId);
    if (review == null && message == null) {
      return Panel(
        child: Text(
          // Every review is on the owner's phone, and the only way it goes is with its writer.
          report.reportedIn == null
              ? 'This review is gone, together with the account of whoever wrote it.'
              : 'What was reported is no longer on this phone.',
          style: context.text.bodyMedium,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        if (review != null) ReviewCard(review, now: ref.watch(clockProvider)()),
        if (message != null)
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: MessageBubble(
              SaidLine(
                message.id,
                message: message,
                mine: false,
                first: true,
                last: true,
                named: true,
              ),
              onPhoto: (photo) => PhotoViewer.open(context, [photo], 0).ignore(),
              orderOf: (number) =>
                  ref.read(ordersProvider).where((o) => o.number == number).firstOrNull?.id,
              onOrder: (id) => context.push<void>(Paths.adminOrder(id)).ignore(),
            ),
          ),
        if (chat != null || writer != null)
          PanelGroup(
            children: [
              if (chat != null)
                PanelRow(
                  icon: Icons.forum_outlined,
                  title: 'Read the conversation',
                  subtitle: chat.orderNumber == null ? chat.subject : 'Order ${chat.orderNumber}',
                  onTap: () => context.push<void>(Paths.chat(chat.id)).ignore(),
                ),
              if (writer != null && writer.id != ref.watch(sessionProvider)?.userId)
                PanelRow(
                  leading: rowFace(context, name: writer.name, tint: writer.tint, size: 42),
                  title: writer.name,
                  subtitle: writer.status == UserStatus.blocked
                      ? 'Wrote it, and is blocked'
                      : 'Wrote it. On their page you can block them',
                  onTap: () => context.push<void>(Paths.adminPerson(writer.id)).ignore(),
                ),
            ],
          ),
      ],
    );
  }
}
