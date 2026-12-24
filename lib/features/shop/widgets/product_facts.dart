import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../shelf.dart';

/// Says kindly that a prescription is needed, or that the pharmacy already has it.
class RxNote extends ConsumerWidget {
  const RxNote({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!product.needsRx) return const SizedBox.shrink();
    final pal = context.pal;
    final now = ref.watch(clockProvider)();
    final sent = ref.watch(onPrescriptionProvider(product.id));
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Panel(
        color: pal.infoSoft,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        onTap: sent == null ? () => context.push<void>(Paths.newPrescription).ignore() : null,
        label: 'This needs a prescription. Send a photo of it',
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                sent == null ? Icons.description_rounded : Icons.task_rounded,
                color: pal.info,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sent == null ? 'Needs a prescription' : 'Already on your prescription',
                    style: context.text.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sent == null
                        ? 'Add it now and send a photo before you order. '
                              'The pharmacist checks it before anything is packed.'
                        : 'The pharmacist found it on the one you sent on '
                              '${dateLabel(sent.createdAt, now)}. You can use that one again.',
                    style: context.text.bodySmall!.copyWith(color: pal.ink),
                  ),
                  if (sent == null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Send a photo now',
                      style: context.text.labelLarge!.copyWith(color: pal.info),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a pharmacist would point out: the same ingredient twice, or an allergy in the family.
class SafetyPanel extends ConsumerWidget {
  const SafetyPanel({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = ref.watch(safetyOfProvider(product.id));
    final pal = context.pal;
    return Unfold(
      child: notes.isEmpty
          ? null
          : Padding(
              key: ValueKey(notes.length),
              padding: EdgeInsets.only(top: product.needsRx ? Gap.m : Gap.l),
              child: Panel(
                color: pal.warnSoft,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  spacing: Gap.m,
                  children: [
                    for (final note in notes)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(Icons.health_and_safety_rounded, color: pal.warn),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(note.title, style: context.text.titleMedium),
                                const SizedBox(height: 2),
                                Text(
                                  note.text,
                                  style: context.text.bodySmall!.copyWith(color: pal.ink),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// The leaflet in plain words, one line each until it is opened.
class Facts extends StatefulWidget {
  const Facts({super.key, required this.product});

  final Product product;

  @override
  State<Facts> createState() => _FactsState();
}

class _FactsState extends State<Facts> {
  /// The one most people came to read is open.
  final _open = <String>{'What it is for'};

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final facts = [
      ('What it is for', Icons.lightbulb_rounded, p.uses),
      ('How to use', Icons.schedule_rounded, [p.howToUse]),
      ('Side effects', Icons.sick_rounded, p.sideEffects),
      ('Warnings', Icons.warning_rounded, p.warnings),
      ('Storage', Icons.inventory_2_rounded, [p.storage]),
    ].where((f) => f.$3.any((line) => line.trim().isNotEmpty)).toList();
    if (facts.isEmpty && p.about.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Good to know'),
          if (p.about.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(p.about, style: context.text.bodyMedium),
          ],
          const SizedBox(height: Gap.m),
          if (facts.isNotEmpty)
            PanelGroup(
              children: [
                for (final (title, icon, lines) in facts)
                  _Fact(
                    title,
                    icon: icon,
                    lines: lines,
                    open: _open.contains(title),
                    onTap: () => setState(
                      () => _open.contains(title) ? _open.remove(title) : _open.add(title),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(
    this.title, {
    required this.icon,
    required this.lines,
    required this.open,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final List<String> lines;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    expanded: open,
    child: Column(
      children: [
        PanelRow(
          title: title,
          icon: icon,
          onTap: onTap,
          trailing: AnimatedRotation(
            turns: open ? 0.5 : 0,
            duration: Motion.reduced(context) ? Duration.zero : Motion.base,
            curve: Motion.pop,
            child: Icon(Icons.expand_more_rounded, color: context.pal.muted),
          ),
        ),
        Unfold(
          child: !open
              ? null
              : Padding(
                  key: const ValueKey('open'),
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                  child: Column(
                    spacing: 6,
                    children: [
                      for (final line in lines)
                        lines.length == 1
                            ? SizedBox(
                                width: double.infinity,
                                child: Text(line, style: context.text.bodyMedium),
                              )
                            : _Bullet(line),
                    ],
                  ),
                ),
        ),
      ],
    ),
  );
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.words);

  final String words;

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodyMedium!;
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: line,
          width: 18,
          child: Align(
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.pal.primary),
              child: const SizedBox(width: 9, height: 5),
            ),
          ),
        ),
        Expanded(child: Text(words, style: style)),
      ],
    );
  }
}
