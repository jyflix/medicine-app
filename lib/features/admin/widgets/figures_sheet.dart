import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../staff/figures.dart';

/// Explains every figure of the overview in plain words.
Future<void> showFigureNotes(BuildContext context) => showAppSheet<void>(
  context,
  title: 'Definitions',
  tall: true,
  builder: (context) => ListView.separated(
    padding: EdgeInsets.only(top: Gap.xs, bottom: MediaQuery.paddingOf(context).bottom + Gap.xl),
    itemCount: figureNotes.length,
    separatorBuilder: (_, _) => const SizedBox(height: Gap.l),
    itemBuilder: (context, i) {
      final (:name, :note) = figureNotes[i];
      return MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: context.text.titleMedium),
            const SizedBox(height: 2),
            Text(note, style: context.text.bodyMedium!.copyWith(color: context.pal.muted)),
          ],
        ),
      );
    },
  ),
);
