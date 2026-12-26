import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/brand.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';

/// Whether new work comes to whoever is signed in. New orders go to the owner too, for as long
/// as nobody else stands at the counter.
final getsWorkProvider = Provider<bool>(
  (ref) => switch (ref.watch(roleProvider)) {
    Role.shopkeeper || Role.rider => true,
    Role.admin => !ref.rows(Col.users).any((u) => u.role == Role.shopkeeper && u.isActive),
    _ => false,
  },
);

/// Whether the phone rings when something new comes in while the app is open.
final willRingProvider = Provider<bool>(
  (ref) =>
      Bell.exists &&
      ref.watch(getsWorkProvider) &&
      ref.watch(settingsProvider.select((s) => s.ringForWork)),
);

/// Switches the bell for new work on and off, and rings it once to try it. For a `PanelGroup`,
/// and only when [isUseful]:
///
/// ```dart
/// if (RingRow.isUseful(ref)) const RingRow(),
/// ```
class RingRow extends ConsumerStatefulWidget {
  const RingRow({super.key});

  /// A browser cannot ring, and to some people no work comes that it could ring for.
  static bool isUseful(WidgetRef ref) => Bell.exists && ref.watch(getsWorkProvider);

  @override
  ConsumerState<RingRow> createState() => _RingRowState();
}

class _RingRowState extends ConsumerState<RingRow> with SingleTickerProviderStateMixin {
  late final _swing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: 1,
  );

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  Future<void> _try() async {
    if (!Motion.reduced(context)) _swing.forward(from: 0).ignore();
    if (await ref.read(bellProvider).ring() || !mounted) return;
    Toast.show(
      context,
      'Your phone is silent now. Turn up the volume of its notifications.',
      tone: Tone.warn,
      icon: Icons.volume_off_rounded,
    );
  }

  void _switch(bool on) {
    ref.read(settingsProvider.notifier).change((s) => s.copyWith(ringForWork: on));
    // So that you hear what you have just switched on.
    if (on) _try().ignore();
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(settingsProvider.select((s) => s.ringForWork));
    final rides = ref.watch(roleProvider) == Role.rider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchRow(
          title: rides ? 'Ring for new jobs' : 'Ring for new orders',
          subtitle: rides
              ? 'Keep $appName open. The screen stays on while you are online.'
              : 'Keep $appName open on the counter. The screen stays on until the shop closes.',
          leading: context.roomy
              ? AnimatedBuilder(
                  animation: _swing,
                  builder: (context, well) =>
                      Transform.rotate(angle: _angleAt(_swing.value), child: well),
                  child: const IconWell(Icons.notifications_active_rounded),
                )
              : null,
          value: on,
          onChanged: _switch,
        ),
        Unfold(
          alignment: Alignment.centerLeft,
          child: on
              ? Padding(
                  padding: EdgeInsets.fromLTRB(context.roomy ? 74 : 18, 0, 18, 10),
                  child: Semantics(
                    container: true,
                    child: CapsuleButton(
                      label: 'Try it',
                      icon: Icons.volume_up_rounded,
                      tone: ButtonTone.soft,
                      small: true,
                      expand: false,
                      onPressed: () => _try().ignore(),
                    ),
                  ),
                )
              : null,
        ),
      ],
    );
  }

  /// Hit twice, then it hangs still again.
  static double _angleAt(double t) {
    double hit(double at) =>
        t < at ? 0 : math.sin((t - at) * 8 * math.pi) * math.pow(1 - (t - at) / (1 - at), 3);
    return 0.32 * hit(0) + 0.24 * hit(0.16);
  }
}
