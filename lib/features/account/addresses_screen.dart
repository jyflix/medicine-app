import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/address_words.dart';
import '../common/living_list.dart';
import 'widgets/button_card.dart';

/// The places the customer has orders brought to.
class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(addressesProvider);
    final shop = ref.row(Col.settings, 'shop');
    void add() => context.push<void>(Paths.newAddress).ignore();
    return AppPage(
      title: 'Addresses',
      bottom: all.isEmpty
          ? null
          : CapsuleButton(label: 'Add address', icon: Icons.add_rounded, onPressed: add),
      children: [
        if (all.isEmpty)
          EmptyState(
            art: const Spot(SpotKind.map),
            title: 'No addresses yet',
            action: 'Add address',
            onAction: add,
          ),
        if (shop != null)
          LivingList(
            items: all,
            idOf: (a) => a.id,
            corner: Corner.large,
            builder: (context, address) => _AddressCard(address: address, shop: shop),
          ),
      ],
    );
  }
}

class _AddressCard extends ConsumerWidget {
  const _AddressCard({required this.address, required this.shop});

  final Address address;
  final ShopSettings shop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outside = !shop.delivers(address.at);
    void more() => _more(context, ref).ignore();
    return ButtonCard(
      label: [
        address.title,
        if (address.isDefault) _chosen,
        _where,
        if (outside) _tooFar,
      ].join(', '),
      hint: 'Edit',
      onTap: () => context.push<void>(Paths.address(address.id)).ignore(),
      onLongPress: more,
      button: RoundButton(
        icon: Icons.more_horiz_rounded,
        label: 'More for ${address.title}',
        color: Colors.transparent,
        onTap: more,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Mark(icon: address.icon, chosen: address.isDefault),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: ButtonCard.corner),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: Gap.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(address.title, style: context.text.titleLarge),
                      if (address.isDefault)
                        Tag(_chosen, color: context.pal.accent, ink: context.pal.onAccent),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.m),
          Text(_where, style: context.text.bodyMedium!.copyWith(color: context.pal.muted)),
          if (outside) ...[
            const SizedBox(height: Gap.m),
            const Tag(_tooFar, icon: Icons.wrong_location_rounded, tone: Tone.bad),
          ],
        ],
      ),
    );
  }

  static const _chosen = 'Default', _tooFar = 'Outside our delivery area';

  /// As much of it as tells one place from another. The landmark is for the rider, and the PIN
  /// code never stands alone on a line.
  String get _where => [
    address.line1,
    address.line2,
    [address.city, address.pincode].join('\u00A0').trim(),
  ].where((part) => part.isNotEmpty).join(', ');

  Future<void> _more(BuildContext context, WidgetRef ref) async {
    final act = await showAppSheet<_Act>(
      context,
      title: address.title,
      padding: EdgeInsets.zero,
      builder: (context) => Column(
        children: [
          if (!address.isDefault)
            PanelRow(
              icon: Icons.check_rounded,
              title: 'Set as default',
              onTap: () => Navigator.pop(context, _Act.choose),
            ),
          PanelRow(
            icon: Icons.edit_rounded,
            title: 'Edit',
            onTap: () => Navigator.pop(context, _Act.edit),
          ),
          PanelRow(
            icon: Icons.delete_rounded,
            title: 'Delete',
            tone: Tone.bad,
            onTap: () => Navigator.pop(context, _Act.delete),
          ),
        ],
      ),
    );
    if (act == null || !context.mounted) return;
    switch (act) {
      case _Act.choose:
        await attempt(
          context,
          () => ref.read(apiProvider).saveAddress(address.copyWith(isDefault: true)),
        );
      case _Act.edit:
        await context.push<void>(Paths.address(address.id));
      case _Act.delete:
        await _delete(context, ref);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    // Undo still works after the person has left this page.
    final overlay = Overlay.of(context, rootOverlay: true);
    final api = ref.read(apiProvider);
    final cart = ref.read(cartProvider.notifier);
    final wasChosen = ref.read(cartProvider).addressId == address.id;
    Future<void> undo() async {
      try {
        final back = await api.saveAddress(address.copyWith(id: ''));
        if (wasChosen) cart.change((c) => c.copyWith(addressId: () => back.id));
      } on Object catch (error) {
        if (overlay.mounted) showFault(overlay.context, error);
      }
    }

    if (!await attempt(context, () => api.deleteAddress(address.id)) || !overlay.mounted) return;
    Toast.show(
      overlay.context,
      '${address.title} deleted',
      on: overlay,
      icon: Icons.delete_rounded,
      action: 'Undo',
      onAction: () => unawaited(undo()),
      stay: const Duration(seconds: 6),
    );
  }
}

enum _Act { choose, edit, delete }

/// The address's own icon. The one orders go to is a full capsule of the brand's colours.
class _Mark extends StatelessWidget {
  const _Mark({required this.icon, required this.chosen});

  final IconData icon;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      target: chosen ? 1 : 0,
      spring: Motion.bouncy,
      builder: (context, t, _) => Transform.scale(
        // Swells on the way, like a tick going in.
        scale: 1 + 0.12 * (t * (1 - t) * 4).clamp(0, 1),
        child: IconWell(
          icon,
          size: 48,
          color: Color.lerp(pal.soft, pal.primary, t.clamp(0, 1)),
          ink: Color.lerp(pal.onSoft, pal.onPrimary, t.clamp(0, 1)),
        ),
      ),
    );
  }
}
