import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import 'audience.dart';

/// Shows the notifications that went out, newest first.
Future<void> showSent(BuildContext context) => showAppSheet<void>(
  context,
  title: 'Sent',
  tall: true,
  padding: EdgeInsets.zero,
  builder: (_) => const _Sent(),
);

class _Sent extends ConsumerWidget {
  const _Sent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sent = ref.watch(sentMessagesProvider), now = ref.watch(clockProvider)();
    if (sent.isEmpty) {
      return const Center(
        child: EmptyState(art: Spot(SpotKind.messages), title: 'Nothing sent yet'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: Gap.xl),
      itemCount: sent.length,
      itemBuilder: (context, i) {
        final (:title, :to, :only, :at, id: _) = sent[i];
        return PanelRow(
          leading: only == null ? const IconWell(Icons.groups_rounded) : RoleIcon(only, size: 42),
          title: title,
          subtitle: '$to, ${midSentence(agoLabel(at, now))}',
        );
      },
    );
  }
}
