import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/clearing.dart';

/// Takes [batches] of each product off the shelf in one tap, with a few seconds to take it
/// back. Give it the products as they stand there now.
void clearExpired(BuildContext context, WidgetRef ref, Map<Product, List<StockBatch>> batches) {
  final keys = [
    for (final MapEntry(key: p, value: expired) in batches.entries)
      for (final b in expired) (productId: p.id, batchNo: b.batchNo),
  ];
  if (keys.isEmpty) return;
  final units = batches.values.expand((b) => b).fold(0, (sum, b) => sum + b.qty);
  final what = batches.length == 1
      ? '$units expired ${batches.keys.first.name}'
      : '$units expired packs of ${count(batches.length, 'product')}';
  final clearing = ref.read(clearingProvider.notifier)
    ..clear(
      keys,
      onFault: (error) {
        if (context.mounted) showFault(context, error);
      },
    );
  Haptics.snap();
  Toast.show(
    context,
    '$what taken off the shelf',
    icon: Icons.delete_sweep_rounded,
    action: 'Undo',
    onAction: () => clearing.undo(keys),
    stay: Clearing.regret,
  );
}
