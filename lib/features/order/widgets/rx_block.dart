import 'dart:math' as math;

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
      title: 'Select prescription',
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

/// Which prescription goes with this order: a place to upload one, the ones that can be used side
/// by side, and a way out for people who have none.
class RxBlock extends ConsumerWidget {
  const RxBlock({super.key});

  void _removeAll(BuildContext context, WidgetRef ref, Map<String, String> needing) {
    final cart = ref.read(cartProvider.notifier), before = ref.read(cartProvider);
    cart.change(
      (c) => c.copyWith(items: {...c.items}..removeWhere((id, _) => needing.containsKey(id))),
    );
    Toast.show(
      context,
      '${count(needing.length, 'item')} removed',
      icon: Icons.delete_outline_rounded,
      action: 'Undo',
      onAction: () => cart.change((_) => before),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needing = ref.watch(needingRxProvider);
    final usable = ref.watch(usableRxProvider), find = ref.watch(findProductProvider);
    final chosen = ref.watch(basketRxProvider);
    final problem = chosen == null ? ref.watch(chosenRxProvider)?.problem : null;
    bool listsAll(Prescription rx) => rx.listsAll(needing.keys, find);
    final (state, tone, sign) = chosen == null
        ? ('Required', Tone.warn, null)
        : listsAll(chosen)
        ? ('Added', Tone.good, Icons.check_rounded)
        // It goes along, but nobody can promise yet that it is enough.
        : ('Needs review', Tone.plain, Icons.hourglass_top_rounded);
    void use(Prescription rx) =>
        ref.read(cartProvider.notifier).change((c) => c.copyWith(prescriptionId: () => rx.id));
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              spacing: Gap.m,
              children: [
                Expanded(
                  child: WholeWords(child: Text('Prescription', style: context.text.titleMedium)),
                ),
                Swap(
                  child: Tag(state, key: ValueKey(state), tone: tone, icon: sign),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
            child: Text(
              // A name keeps its number at the end of a line, "Telmisartan 40".
              problem ??
                  'For ${joinWords([...needing.values])}'.replaceAll(RegExp(r' (?=\d)'), '\u00a0'),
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
          Unfold(
            child: chosen != null
                ? null
                : Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: CapsuleButton(
                        label: needing.length == 1 ? 'Remove item' : 'Remove items',
                        icon: Icons.delete_outline_rounded,
                        tone: ButtonTone.soft,
                        small: true,
                        expand: false,
                        onPressed: () => _removeAll(context, ref, needing),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// A place to upload a prescription, and beside it those there are, the ones that are used up
/// behind the others.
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
    final find = ref.watch(findProductProvider);
    final used = [...ref.watch(usedRxProvider).take(3)];
    _RxCard card(Prescription rx, double width, VoidCallback onTap) => _RxCard(
      rx,
      state: rx.stateFor(needing, find),
      chosen: rx.id == chosen,
      width: width,
      onTap: onTap,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final width = _tileIn(context, box.maxWidth, count: 1 + options.length + used.length);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // The ring around the chosen one needs a little room.
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 2),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [
                _AddCard(width: width, onTap: onAdd),
                for (final rx in options) card(rx, width, () => onChosen(rx)),
                for (final rx in used)
                  card(
                    rx,
                    width,
                    () => Toast.show(
                      context,
                      rx.whyNotFor(const {}, find, now: ref.read(clockProvider)())!,
                      icon: Icons.task_rounded,
                      action: 'Upload',
                      onAction: onAdd,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static const _gap = 10.0;

  /// How wide each of [count] tiles is where there is [room]. Three stand side by side. When there
  /// are more, or their words need a wider one, the last is cut by the edge and shows that it goes
  /// on.
  double _tileIn(BuildContext context, double room, {required int count}) {
    final letters = math.max(1.0, context.letters), least = 98 * letters;
    final third = (room - 2 * inset - 2 * _gap) / 3;
    final width = count <= 3 && third >= least
        ? third
        : math.max(least, (room - inset - 2 * _gap) / 2.6);
    return math.min(width, math.min(132 * letters, room * 0.44));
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
    return Pressable(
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
            SizedBox(
              height: width * 0.92,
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
            const SizedBox(height: Gap.s),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelMedium!.copyWith(color: isUsed ? pal.muted : null),
            ),
            Text(
              state,
              maxLines: 1,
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
      label: 'Upload prescription',
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(Gap.s),
        decoration: BoxDecoration(borderRadius: Corner.medium, color: pal.soft),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconWell(Icons.add_a_photo_rounded, color: pal.primary, ink: pal.onPrimary),
            const SizedBox(height: 10),
            Text('Upload', style: context.text.labelMedium!.copyWith(color: pal.onSoft)),
          ],
        ),
      ),
    );
  }
}
