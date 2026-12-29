import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/backends.dart';
import '../../app/reveal.dart';
import '../../core/art/role_emblem.dart';
import '../../core/backend/local_backend.dart';
import '../../core/state/reads.dart';
import '../../core/state/unsent.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/capsule_button.dart';
import '../../core/widgets/panel.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/toast.dart';

/// Steps into the demo account of [role]. The doors grow from [from], usually the
/// capsule that was tapped. With [accentFirst] the accent is on the left, as in a [RoleCapsule].
Future<void> enterRole(
  BuildContext context,
  WidgetRef ref,
  Role role, {
  Rect? from,
  bool accentFirst = false,
}) async {
  final pal = Pal.of(role, Theme.of(context).brightness);
  final demo = ref.read(backendProvider) as LocalBackend;
  try {
    await RevealHost.of(context).doors(
      from: from,
      a: accentFirst ? pal.accent : pal.primary,
      b: accentFirst ? pal.primary : pal.accent,
      work: () => _finishFirst(ref, () => demo.enter(role)),
    );
  } on Object catch (error) {
    if (context.mounted) showFault(context, error);
  }
}

/// Signs out behind closing doors.
Future<void> leaveRole(BuildContext context, WidgetRef ref) async {
  final pal = context.pal;
  final backend = ref.read(backendProvider);
  try {
    await RevealHost.of(context)
        .doors(a: pal.primary, b: pal.accent, work: () => _finishFirst(ref, backend.signOut));
  } on Object catch (error) {
    if (context.mounted) showFault(context, error);
  }
}

/// Moves the app to [shop], or to the demo when that is null. Everything changes behind closed
/// doors.
Future<void> moveTo(BuildContext context, WidgetRef ref, Pharmacy? shop) async {
  final pal = context.pal, backends = ref.read(backendsProvider);
  Future<void> move() => shop == null ? backends.useDemo() : backends.connect(shop);
  await attempt(
    context,
    () =>
        RevealHost.of(context)
            .doors(a: pal.primary, b: pal.accent, work: () => _finishFirst(ref, move)),
  );
}

/// What was done a moment ago still waits for an "Undo". It has to go before the account is
/// gone, but nobody waits long for that without a connection.
Future<void> _finishFirst(WidgetRef ref, Future<void> Function() leave) async {
  // In front of the next person this "Undo" would do nothing.
  Toast.clear();
  final sent = Future.wait([for (final send in ref.read(unsentProvider).toList()) send()]);
  await sent.timeout(const Duration(seconds: 3), onTimeout: () => const []);
  await leave();
}

/// Lets people look at the demo pharmacy through everyone's eyes, and leads back to the pharmacy
/// that the app belongs to. Goes on each role's account page, and shows nothing once the app is
/// connected to a real pharmacy.
class RoleStrip extends ConsumerWidget {
  const RoleStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(backendProvider).isDemo) return const SizedBox.shrink();
    final now = ref.watch(roleProvider), own = ref.watch(backendsProvider).own;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('See it as someone else', style: context.text.titleMedium),
          const SizedBox(height: 2),
          Text(
            'This is a demo pharmacy. Step into another role and the same orders are there.',
            style: context.text.bodySmall,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final role in Role.values)
                Expanded(
                  child: _RoleButton(role: role, active: role == now),
                ),
            ],
          ),
          if (own != null) ...[
            const SizedBox(height: 14),
            CapsuleButton(
              label: 'Go back to ${own.name}',
              icon: context.roomy ? Icons.storefront_rounded : null,
              tone: ButtonTone.soft,
              small: true,
              celebrate: false,
              onPressed: () => moveTo(context, ref, own).ignore(),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoleButton extends ConsumerWidget {
  const _RoleButton({required this.role, required this.active});

  final Role role;
  final bool active;

  /// One word that fits five times next to each other.
  static String _short(Role role) => switch (role) {
    Role.shopkeeper => 'Shop',
    Role.rider => 'Rider',
    _ => role.label,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    return Pressable(
      onTap: active
          ? null
          : () => enterRole(context, ref, role, from: globalRect(context)).ignore(),
      label: active ? '${role.label}, you are here' : 'Switch to ${role.label}',
      depth: 0.92,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                shape: CircleBorder(
                  side: BorderSide(color: active ? pal.primary : Colors.transparent, width: 2.5),
                ),
              ),
              child: Padding(padding: const EdgeInsets.all(4), child: RoleEmblem(role, size: 46)),
            ),
            const SizedBox(height: 6),
            Text(
              _short(role),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
              style: context.text.labelSmall!.copyWith(color: active ? pal.primaryText : pal.muted),
            ),
          ],
        ),
      ),
    );
  }
}
