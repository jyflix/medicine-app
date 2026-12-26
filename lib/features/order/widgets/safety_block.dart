import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/ask.dart';

/// What a pharmacist would point out about this basket. It never stands in the way.
class SafetyBlock extends ConsumerWidget {
  const SafetyBlock(this.notes, {super.key});

  final List<SafetyNote> notes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    return Panel(
      color: pal.infoSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final note in notes) ...[
            Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 20, color: pal.info),
                const SizedBox(width: 8),
                Expanded(child: Text(note.title, style: context.text.titleSmall)),
              ],
            ),
            const SizedBox(height: 4),
            Text(note.text, style: context.text.bodySmall!.copyWith(color: pal.ink)),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: Gap.s,
            runSpacing: Gap.s,
            children: [
              AskButton.notes(notes),
              CapsuleButton(
                label: 'Call',
                icon: Icons.call_outlined,
                tone: ButtonTone.light,
                small: true,
                expand: false,
                celebrate: false,
                onPressed: () => Launch.call(context, ref.read(shopProvider).phone),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
