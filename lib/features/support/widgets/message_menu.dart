import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/report.dart';
import '../../common/tickets.dart';
import '../chats.dart';

void copyMessage(BuildContext context, ChatMessage message) {
  Haptics.tick();
  unawaited(Clipboard.setData(ClipboardData(text: message.text)));
  Toast.show(context, 'Message copied', icon: Icons.copy_rounded);
}

/// What can be done with a [message] that somebody else wrote in the conversation [threadId]: copy
/// it, or report it. One that was reported leads to what became of it.
Future<void> showMessageMenu(
  BuildContext context,
  WidgetRef ref,
  ChatMessage message, {
  required String threadId,
}) async {
  final report = ref.read(ticketsProvider).where((t) => t.reportedId == message.id).firstOrNull;
  final chosen = await showAppSheet<VoidCallback>(
    context,
    title: 'Message from ${firstNameOf(message.senderName)}',
    padding: EdgeInsets.zero,
    builder: (sheet) => RowsAlike(
      child: Column(
        children: [
          if (message.text.isNotEmpty)
            PanelRow(
              icon: Icons.copy_rounded,
              title: 'Copy',
              onTap: () => Navigator.pop(sheet, () => copyMessage(context, message)),
            ),
          if (report == null)
            PanelRow(
              icon: Icons.flag_outlined,
              title: 'Report',
              subtitle: 'If it does not belong here',
              onTap: () => Navigator.pop(
                sheet,
                () => showReport(context, message.id, threadId: threadId).ignore(),
              ),
            )
          else
            PanelRow(
              icon: Icons.flag_rounded,
              title: 'You reported it',
              subtitle: report.state.label,
              onTap: () =>
                  Navigator.pop(sheet, () => context.push<void>(Paths.chat(report.id)).ignore()),
            ),
        ],
      ),
    ),
  );
  if (context.mounted) chosen?.call();
}
