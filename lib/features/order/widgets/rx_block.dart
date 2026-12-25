import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import 'basket_facts.dart';

/// Opens the form for a new prescription. Completes with the one that comes out of it, or
/// null when there is none.
Future<Prescription?> addRx(BuildContext context, WidgetRef ref) async {
  final before = {for (final rx in ref.read(usableRxProvider)) rx.id};
  await context.push<void>(Paths.newPrescription, extra: const {'then': 'back'});
  if (!context.mounted) return null;
  return ref.read(usableRxProvider).where((rx) => !before.contains(rx.id)).firstOrNull;
}

/// Asks which prescription to use. Null when the person changed their mind.
Future<Prescription?> pickRx(BuildContext context, {String title = 'Choose a prescription'}) =>
    showAppSheet<Prescription>(
      context,
      title: title,
      padding: EdgeInsets.zero,
      builder: (_) => const _RxSheet(),
    );

class _RxSheet extends ConsumerWidget {
  const _RxSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.l),
    child: RxStrip(
      inset: 20,
      options: ref.watch(usableRxProvider),
      onChosen: (rx) => Navigator.pop(context, rx),
      onAdd: () async {
        final added = await addRx(context, ref);
        if (added != null && context.mounted) Navigator.pop(context, added);
      },
    ),
  );
}

/// Which prescription goes with this order: the ones that can be used side by side, a place
/// to add another, and a way out for people who have none.
class RxBlock extends ConsumerWidget {
  const RxBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needing = [
      for (final l in ref.watch(cartViewProvider.select((v) => v.lines)))
        if (l.product.needsRx) l.product,
    ];
    final ids = {for (final p in needing) p.id};
    final usable = ref.watch(usableRxProvider);
    final chosen = ref.watch(basketRxProvider);
    final cart = ref.watch(cartProvider.notifier);
    void use(Prescription rx) => cart.change((c) => c.copyWith(prescriptionId: () => rx.id));
    return Panel(
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('Prescription', style: context.text.titleMedium),
                Swap(
                  child: chosen == null
                      ? const Tag('Choose one', key: ValueKey(false), tone: Tone.warn)
                      : const Tag(
                          'Added',
                          key: ValueKey(true),
                          tone: Tone.good,
                          icon: Icons.check_rounded,
                        ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 12),
            child: Text(
              'For ${joinWords([for (final p in needing) p.name])}. '
              'The pharmacist checks it before packing.',
              style: context.text.bodySmall,
            ),
          ),
          RxStrip(
            // The one that lists these medicines comes first, where it is seen.
            options: [
              ...usable.where((rx) => listsAll(rx, ids)),
              ...usable.where((rx) => !listsAll(rx, ids)),
            ],
            chosen: chosen?.id,
            onChosen: use,
            onAdd: () async {
              final added = await addRx(context, ref);
              if (added != null) use(added);
            },
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
            alignment: AlignmentDirectional.centerStart,
            child: Pressable(
              shape: const StadiumBorder(),
              onTap: () {
                final before = ref.read(cartProvider);
                cart.change(
                  (c) => c.copyWith(items: {...c.items}..removeWhere((id, _) => ids.contains(id))),
                );
                Toast.show(
                  context,
                  '${count(needing.length, 'item')} removed',
                  icon: Icons.delete_outline_rounded,
                  action: 'Undo',
                  onAction: () => cart.change((_) => before),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                child: Text(
                  needing.length == 1 ? 'Remove this item instead' : 'Remove these items instead',
                  style: context.text.labelMedium!.copyWith(color: context.pal.muted),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Prescriptions side by side, with a place to add another at the end.
class RxStrip extends StatelessWidget {
  const RxStrip({
    super.key,
    required this.options,
    this.chosen,
    this.inset = 18,
    required this.onChosen,
    required this.onAdd,
  });

  final List<Prescription> options;

  /// Where the words around it begin.
  final double inset;
  final String? chosen;
  final ValueChanged<Prescription> onChosen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
    return SizedBox(
      height: 156 * scale,
      child: ListView(
        scrollDirection: Axis.horizontal,
        // The ring around the chosen one needs a little room.
        padding: EdgeInsets.symmetric(horizontal: inset + 2, vertical: 2),
        children: [
          for (final rx in options)
            _RxCard(rx, chosen: rx.id == chosen, width: 116 * scale, onTap: () => onChosen(rx)),
          _AddCard(width: 116 * scale, onTap: onAdd),
        ],
      ),
    );
  }
}

class _RxCard extends StatelessWidget {
  const _RxCard(this.rx, {required this.chosen, required this.width, required this.onTap});

  final Prescription rx;
  final bool chosen;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final name = rx.patientName.isEmpty ? 'Prescription' : rx.patientName;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Pressable(
        onTap: onTap,
        selected: chosen,
        label: '$name, ${rx.status.label}',
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: AnimatedContainer(
          duration: Motion.quick,
          width: width,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: chosen ? pal.soft : pal.sunken,
            borderRadius: Corner.medium,
            border: Border.all(
              color: chosen ? pal.primaryText : pal.sunken,
              width: 2,
              strokeAlign: BorderSide.strokeAlignOutside,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (rx.photos.isEmpty)
                      Icon(Icons.description_outlined, size: 34, color: pal.muted)
                    else
                      StoredPhoto(rx.photos.first, label: 'Prescription for $name'),
                    Align(
                      alignment: Alignment.topRight,
                      child: Springy(
                        target: chosen ? 1 : 0,
                        spring: Motion.bouncy,
                        builder: (context, t, child) => Transform.scale(scale: t, child: child),
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: IconWell(
                            Icons.check_rounded,
                            size: 26,
                            color: pal.primary,
                            ink: pal.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelMedium,
              ),
              Text(
                rx.status.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelSmall!.copyWith(
                  color: rx.status == RxStatus.approved ? pal.good : pal.warn,
                ),
              ),
              const SizedBox(height: 2),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddCard extends StatelessWidget {
  const _AddCard({required this.width, required this.onTap});

  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Pressable(
      onTap: onTap,
      label: 'Add a prescription',
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: Corner.medium,
          border: Border.all(color: pal.line, width: 2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const IconWell(Icons.add_a_photo_outlined),
            const SizedBox(height: 8),
            Text(
              'Add one',
              textAlign: TextAlign.center,
              style: context.text.labelMedium!.copyWith(color: pal.primaryText),
            ),
          ],
        ),
      ),
    );
  }
}
