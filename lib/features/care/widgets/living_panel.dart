import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/living_list.dart';

/// A [PanelGroup] whose rows come and go while somebody looks: a new one unfolds and one that
/// leaves folds up, so nothing below them jumps.
class LivingPanel extends StatelessWidget {
  const LivingPanel({super.key, required this.rows});

  /// Each has a key of its own.
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: LivingList<Widget>(
      items: rows,
      idOf: (row) => '${row.key}',
      gap: 0,
      builder: (context, row) => Column(
        children: [
          if (rows.isNotEmpty && row.key != rows.first.key)
            const Divider(indent: 18, endIndent: 18),
          row,
        ],
      ),
    ),
  );
}
