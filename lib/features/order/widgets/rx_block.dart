import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import 'basket_facts.dart';

/// Opens the form for a new prescription. Completes with the one that comes out of it, or
/// null when there is none.
Future<Prescription?> addRx(BuildContext context, WidgetRef ref) async {
  final before = {for (final rx in ref.read(usableRxProvider)) rx.id};
  await context.push<void>(Paths.newPrescription, extra: const {'then': 'back'});
  if (!context.mounted) return null;
  return ref.read(usableRxProvider).where((rx) => !before.contains(rx.id)).firstOrNull;
}

/// Asks which prescription to use for [needing], by product id. Null when the person changed
/// their mind.
Future<Prescription?> pickRx(BuildContext context, {required Iterable<String> needing}) =>
    showAppSheet<Prescription>(
      context,
      title: 'Choose a prescription',
      padding: EdgeInsets.zero,
      builder: (_) => _RxSheet(needing),
    );

class _RxSheet extends ConsumerWidget {
  const _RxSheet(this.needing);

  final Iterable<String> needing;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.l),
    child: RxStrip(
      inset: 20,
      options: ref.watch(usableRxProvider),
      needing: needing,
      onChosen: (rx) => Navigator.pop(context, rx),
      onAdd: () async {
        final added = await addRx(context, ref);
        if (added != null && context.mounted) popIfOnTop(context, added);
      },
    ),
  );
}

/// What the pharmacist still has to do with [rx], which was chosen for these medicines, or what
/// is wrong with it.
String _aboutRx(Prescription? rx, Map<String, String> needing, FindProduct find) {
  final names = joinWords([...needing.values]);
  if (rx == null || rx.status != RxStatus.approved) {
    return 'For $names. The pharmacist checks it before packing.';
  }
  final open = [
    for (final MapEntry(key: id, value: name) in needing.entries)
      if (!rx.lists(id, find)) name,
  ];
  return open.isEmpty
      ? 'The pharmacist has found $names on it.'
      : 'The pharmacist looks for ${joinWords(open)} on it before packing.';
}

/// Which prescription goes with this order: the ones that can be used side by side, a place
/// to add another, and a way out for people who have none.
class RxBlock extends ConsumerWidget {
  const RxBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needing = ref.watch(needingRxProvider);
    final usable = ref.watch(usableRxProvider), find = ref.watch(findProductProvider);
    final chosen = ref.watch(basketRxProvider);
    final problem = chosen == null ? ref.watch(chosenRxProvider)?.problem : null;
    bool listsAll(Prescription rx) => rx.listsAll(needing.keys, find);
    final (state, tone, sign) = chosen == null
        ? ('Choose one', Tone.warn, null)
        : listsAll(chosen)
        ? ('Added', Tone.good, Icons.check_rounded)
        // It goes along, but nobody can promise yet that it is enough.
        : ('Will be checked', Tone.plain, Icons.hourglass_top_rounded);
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
                  child: Tag(state, key: ValueKey(state), tone: tone, icon: sign),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 12),
            child: Text(
              problem ?? _aboutRx(chosen, needing, find),
              style: context.text.bodySmall!.copyWith(
                color: problem == null ? null : context.pal.warn,
              ),
            ),
          ),
          RxStrip(
            // The one that lists these medicines comes first, where it is seen.
            options: [...usable.where(listsAll), ...usable.where((rx) => !listsAll(rx))],
            needing: needing.keys,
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
                  (c) => c.copyWith(
                    items: {...c.items}..removeWhere((id, _) => needing.containsKey(id)),
                  ),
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

/// Prescriptions side by side, those that are used up behind the others, and a place to add
/// another at the end.
class RxStrip extends ConsumerWidget {
  const RxStrip({
    super.key,
    required this.options,
    this.needing = const [],
    this.chosen,
    this.inset = 18,
    required this.onChosen,
    required this.onAdd,
  });

  final List<Prescription> options;

  /// The products that have to be on the one that is chosen.
  final Iterable<String> needing;

  /// Where the words around it begin.
  final double inset;

  /// Id of the one that is chosen, null when none is.
  final String? chosen;
  final ValueChanged<Prescription> onChosen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
    final find = ref.watch(findProductProvider);
    _RxCard card(Prescription rx, VoidCallback onTap) => _RxCard(
      rx,
      state: rx.stateFor(needing, find),
      chosen: rx.id == chosen,
      width: 116 * scale,
      onTap: onTap,
    );
    return SizedBox(
      height: 156 * scale,
      child: ListView(
        scrollDirection: Axis.horizontal,
        // The ring around the chosen one needs a little room.
        padding: EdgeInsets.symmetric(horizontal: inset + 2, vertical: 2),
        children: [
          for (final rx in options) card(rx, () => onChosen(rx)),
          for (final rx in ref.watch(usedRxProvider).take(3))
            card(
              rx,
              () => Toast.show(
                context,
                rx.whyNotFor(const {}, find, now: ref.read(clockProvider)())!,
                icon: Icons.task_rounded,
                action: 'Add one',
                onAction: onAdd,
              ),
            ),
          _AddCard(width: 116 * scale, onTap: onAdd),
        ],
      ),
    );
  }
}

class _RxCard extends StatelessWidget {
  const _RxCard(
    this.rx, {
    required this.state,
    required this.chosen,
    required this.width,
    required this.onTap,
  });

  final Prescription rx;

  /// How things stand with it.
  final String state;
  final bool chosen;
  final double width;
  final VoidCallback onTap;

  /// Like a photocopy of it.
  static const _faded = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 0.45, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, isUsed = rx.usedOn != null;
    final name = rx.patientName.isEmpty ? 'Prescription' : rx.patientName;
    final photo = rx.photos.isEmpty
        ? Icon(Icons.description_outlined, size: 34, color: pal.muted)
        : StoredPhoto(rx.photos.first, label: 'Prescription for $name');
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Pressable(
        onTap: onTap,
        selected: chosen,
        label: '$name, $state',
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
                    isUsed ? ColorFiltered(colorFilter: _faded, child: photo) : photo,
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
                style: context.text.labelMedium!.copyWith(color: isUsed ? pal.muted : null),
              ),
              Text(
                state,
                maxLines: isUsed ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelSmall!.copyWith(
                  color: isUsed
                      ? pal.muted
                      : state == RxStatus.approved.label
                      ? pal.good
                      : pal.warn,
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
