import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../common/doses.dart';
import '../../common/on_paper.dart';

/// Prescriptions that were checked in the week before a day and have something to start, each with
/// how many reminders that is.
final freshPapersProvider = Provider.autoDispose.family<List<(Prescription, int)>, DateTime>((
  ref,
  today,
) {
  final since = DateTime(today.year, today.month, today.day - 6);
  return [
    for (final rx in ref.watch(papersProvider))
      if (rx.status == RxStatus.approved && (rx.reviewedAt?.isAfter(since) ?? false))
        if (ref.watch(toStartProvider(rx.id)) case final open when open > 0) (rx, open),
  ];
});
