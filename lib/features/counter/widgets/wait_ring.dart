import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/minute_builder.dart';

/// How long a customer has been waiting for an answer. The ring empties over the time in
/// which the shop should give one.
class WaitRing extends ConsumerWidget {
  const WaitRing({super.key, required this.since, this.size = 84, this.child});

  final DateTime since;
  final double size;

  /// Shown in place of the minutes.
  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CountdownRing(
    endsAt: since.add(answerWithin),
    total: answerWithin,
    size: size,
    clock: ref.watch(clockProvider),
    child: child ?? MinuteBuilder(since: since, builder: _minutes),
  );

  Widget _minutes(BuildContext context, DateTime now) {
    final waited = now.difference(since);
    final hours = waited.inMinutes > 99;
    return Semantics(
      label: 'Waiting for ${spanLabel(waited)}',
      excludeSemantics: true,
      child: MediaQuery.withNoTextScaling(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RollingNumber(
              value: hours ? waited.inHours : waited.inMinutes,
              style: numberStyle(size * 0.36, color: context.pal.ink).copyWith(height: 1),
            ),
            Text(
              hours ? 'h' : 'min',
              style: numberStyle(
                size * 0.15,
                weight: FontWeight.w600,
                color: context.pal.muted,
              ).copyWith(height: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}
