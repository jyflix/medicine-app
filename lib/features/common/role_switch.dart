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
import 'demo_restart.dart';

/// Steps into the demo account of [role], with the number [phone] if somebody typed one. The doors
/// grow from [from], usually the capsule that was tapped. With [accentFirst] the accent is on the
/// left, as in a [RoleCapsule].
Future<void> enterRole(
  BuildContext context,
  WidgetRef ref,
  Role role, {
  String phone = '',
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
      work: () => _finishFirst(ref, () => demo.enter(role, phone: phone)),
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

/// Switches between the roles of the demo, takes it back to its first day, and leads back to the
/// pharmacy that the app belongs to. Goes on each role's account page, and shows nothing once the
/// app is connected to a real pharmacy.
class RoleStrip extends ConsumerWidget {
  const RoleStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(backendProvider).isDemo) return const SizedBox.shrink();
    final now = ref.watch(roleProvider), own = ref.watch(backendsProvider).own;
    // The long names are in the row with the wider tiles.
    Widget row(List<Role> roles) => Row(
      spacing: 10,
      children: [for (final role in roles) Expanded(child: _RoleTile(role, active: role == now))],
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Switch role', style: context.text.titleMedium),
          const SizedBox(height: 14),
          row(const [Role.customer, Role.shopkeeper]),
          const SizedBox(height: 10),
          row(const [Role.rider, Role.admin, Role.support]),
          const SizedBox(height: Gap.l),
          CapsuleButton(
            label: 'Reset demo',
            icon: Icons.restart_alt_rounded,
            tone: ButtonTone.soft,
            small: true,
            celebrate: false,
            onPressed: () => restartDemo(context, ref).ignore(),
          ),
          if (own != null) ...[
            const SizedBox(height: 10),
            CapsuleButton(
              label: 'Back to ${own.name}',
              icon: context.roomy ? Icons.storefront_rounded : null,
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

/// One role with its picture, in its own colours. The one that is on is filled and has a check.
class _RoleTile extends ConsumerWidget {
  const _RoleTile(this.role, {required this.active});

  final Role role;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = Pal.of(role, context.pal.brightness);
    return Pressable(
      onTap: active
          ? null
          : () => enterRole(context, ref, role, from: globalRect(context)).ignore(),
      selected: active,
      label: active ? '${role.label}, you are here' : 'Switch to ${role.label}',
      depth: 0.94,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: active ? pal.primary : pal.soft,
          borderRadius: Corner.medium,
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  children: [
                    RoleEmblem(role, size: 60),
                    const SizedBox(height: Gap.s),
                    // A name is never cut, it rather gets a little smaller.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        role.label,
                        style: context.text.titleSmall!.copyWith(
                          color: active ? pal.onPrimary : pal.onSoft,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (active)
              Positioned(
                // In the corner, and small enough to stay off the picture on the narrow tiles.
                top: 5,
                right: 5,
                child: IconWell(
                  Icons.check_rounded,
                  color: pal.accent,
                  ink: pal.onAccent,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
