// What the page of a product says about it in words: the prescription, what to watch out for, and
// the leaflet.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/ask.dart';
import '../../common/shelf.dart';
import '../reading.dart';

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
    final used = ref.watch(usedUpProvider(product.id));
    final here = product.schedule.counterOnly;
    final (icon, title, text) = here
        ? (
            Icons.storefront_rounded,
            'Only in the shop',
            'We hand it to you against the paper prescription. Please bring that with you.',
          )
        : sent == null
        ? (
            Icons.description_rounded,
            used == null ? 'Needs a prescription' : 'Needs a new prescription',
            used == null
                ? 'Add it now and send a photo before you order. '
                      'The pharmacist checks it before anything is packed.'
                : 'The one you sent on ${dateLabel(used.createdAt, now)} was good for one order. '
                      'Send a photo of a new one before you order again.',
          )
        : (
            Icons.task_rounded,
            'Already on your prescription',
            'The pharmacist found it on the one you sent on '
                '${dateLabel(sent.createdAt, now)}. You can use that one again.',
          );
    final asks = !here && sent == null;
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Panel(
        color: pal.infoSoft,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        onTap: asks ? () => context.push<void>(Paths.newPrescription).ignore() : null,
        label: 'This needs a prescription. Send a photo of it',
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, color: pal.info),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.titleMedium),
                  const SizedBox(height: 2),
                  Text(text, style: context.text.bodySmall!.copyWith(color: pal.ink)),
                  if (asks) ...[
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
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                    AskButton.notes(notes),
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
  static const _warnings = 'Warnings';

  /// The one most people came to read is open.
  final _open = <String>{'What it is for'};

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final facts = [
      ('What it is for', Icons.lightbulb_rounded, p.uses),
      ('How to use', Icons.schedule_rounded, [p.howToUse]),
      ('Side effects', Icons.sick_rounded, p.sideEffects),
      (_warnings, Icons.warning_rounded, p.warnings),
      ('Storage', Icons.inventory_2_rounded, [p.storage]),
    ].where((f) => f.$3.any((line) => line.trim().isNotEmpty)).toList();
    final reading = readingAbout(p);
    if (facts.isEmpty && p.about.isEmpty && reading.isEmpty) return const SizedBox.shrink();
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
          if (facts.isNotEmpty || reading.isNotEmpty)
            PanelGroup(
              children: [
                for (final (title, icon, lines) in facts)
                  _Fact(
                    title,
                    icon: icon,
                    lines: lines,
                    warns: title == _warnings,
                    open: _open.contains(title),
                    onTap: () => setState(
                      () => _open.contains(title) ? _open.remove(title) : _open.add(title),
                    ),
                  ),
                for (final page in reading) _ReadMore(page),
              ],
            ),
        ],
      ),
    );
  }
}

/// Leads out of the app, to what a library for patients says about something in the medicine.
class _ReadMore extends StatelessWidget {
  const _ReadMore(this.page);

  final Reading page;

  @override
  Widget build(BuildContext context) => PanelRow(
    title: 'Read about ${page.about}',
    icon: Icons.menu_book_rounded,
    subtitle: page.there == null
        ? 'MedlinePlus, from the US National Library of Medicine'
        : 'MedlinePlus calls it ${page.there}',
    trailing: Icon(Icons.open_in_new_rounded, size: 18, color: context.pal.muted),
    onTap: () => Launch.web(context, page.url).ignore(),
  );
}

class _Fact extends StatelessWidget {
  const _Fact(
    this.title, {
    required this.icon,
    required this.lines,
    required this.warns,
    required this.open,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final List<String> lines;
  final bool warns;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Stretch(
        child: PanelRow(
          title: title,
          icon: icon,
          // Whoever does not open it has read the most important one all the same.
          subtitle: warns && !open ? lines.first : null,
          open: open,
          onTap: onTap,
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
