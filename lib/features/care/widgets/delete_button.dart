import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/removals.dart';

/// The bin in the corner of a page about one record. It asks first. Then the page closes, and for
/// a few seconds the record can be brought back.
class DeleteButton extends ConsumerWidget {
  const DeleteButton({
    super.key,
    required this.what,
    required this.id,
    required this.delete,
    required this.onLeave,
  });

  /// What it is, such as "Reminder".
  final String what;

  /// Of the record.
  final String id;
  final Future<void> Function() delete;

  /// Closes the page.
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = what.toLowerCase();
    return RoundButton(
      icon: Icons.delete_outline_rounded,
      label: 'Delete $name',
      onTap: () async {
        final sure = await askFirst(
          context,
          title: 'Delete $name?',
          confirm: 'Delete',
          cancel: 'Keep',
          danger: true,
        );
        if (!sure || !context.mounted) return;
        deleteWithUndo(context, ref, id: id, said: '$what deleted', delete: delete);
        onLeave();
      },
    );
  }
}
