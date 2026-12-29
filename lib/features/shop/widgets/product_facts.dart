// What the page of a product says about it in words: the prescription, what to watch out for, and
// the leaflet.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/ask.dart';
import '../../common/layout.dart' show paired, wholeFigures;
import '../../common/shelf.dart';
import '../reading.dart';
import 'shelf_parts.dart' show nameScaler;
import 'shop_note.dart';

/// Says that a prescription is needed, or that the pharmacy already has one.
class RxNote extends ConsumerWidget {
  const RxNote({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!product.needsRx) return const SizedBox.shrink();
    final sent = ref.watch(onPrescriptionProvider(product.id));
    final used = ref.watch(usedUpProvider(product.id));
    final here = product.schedule.counterOnly;
    final (icon, title, text) = here
        ? (
            Icons.storefront_rounded,
            'Store only',
            'Bring your paper prescription to the store.',
          )
        : sent != null
        ? (
            Icons.task_alt_rounded,
            'Prescription on file',
            'Valid for this order',
          )
        : used != null
        ? (
            Icons.description_rounded,
            'New prescription required',
            'Your last one is used up',
          )
        : (
            Icons.description_rounded,
            'Prescription required',
            'The pharmacist checks it before packing.',
          );
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Panel(
        color: context.pal.infoSoft,
        padding: ShopNote.pad,
        child: ShopNote(
          icon: icon,
          title: title,
          text: text,
          action: here || sent != null
              ? null
              : CapsuleButton(
                  label: 'Upload prescription',
                  icon: Icons.photo_camera_rounded,
                  tone: ButtonTone.light,
                  small: true,
                  expand: false,
                  onPressed: () => context.push<void>(Paths.newPrescription).ignore(),
                ),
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
                padding: ShopNote.pad,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Gap.m,
                  children: [
                    for (final note in notes)
                      ShopNote(
                        icon: Icons.health_and_safety_rounded,
                        ink: pal.warn,
                        title: note.title,
                        text: note.text,
                        // One button for all of it.
                        action: note == notes.last ? AskButton.notes(notes) : null,
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// The leaflet in plain words: what it is and what it helps with at a glance, the rest one line
/// each until it is opened.
class Facts extends StatefulWidget {
  const Facts({super.key, required this.product});

  final Product product;

  @override
  State<Facts> createState() => _FactsState();
}

class _FactsState extends State<Facts> {
  static const _warnings = 'Warnings';

  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    bool says(List<String> lines) => lines.any((line) => line.trim().isNotEmpty);
    final facts = [
      ('How to use', Icons.schedule_rounded, [p.howToUse]),
      ('Side effects', Icons.sick_rounded, p.sideEffects),
      (_warnings, Icons.warning_rounded, p.warnings),
      ('Storage', Icons.inventory_2_rounded, [p.storage]),
    ].where((f) => says(f.$3)).toList();
    final reading = readingAbout(p);
    final glance = [
      if (_contains(p) case final contains?)
        _Contains(contains, medicine: p.form != DosageForm.care),
      if (p.about.isNotEmpty) Text(paired(p.about), style: context.text.bodyMedium),
      if (says(p.uses)) _Uses(p.uses),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (glance.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: Gap.l, bottom: Gap.m),
            child: SectionTitle('About'),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.l,
              children: glance,
            ),
          ),
        ],
        if (facts.isNotEmpty || reading.isNotEmpty) ...[
          SizedBox(height: glance.isEmpty ? Gap.xl : Gap.m),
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
      ],
    );
  }

  /// "Paracetamol 650 mg". Null for a device, and where nobody has filled it in.
  static String? _contains(Product p) => p.form == DosageForm.device || p.salt.trim().isEmpty
      ? null
      : [p.salt, wholeFigures(p.strength)].where((part) => part.isNotEmpty).join(' ');
}

/// What is in it, which is what a doctor or another pharmacy would ask for.
class _Contains extends StatelessWidget {
  const _Contains(this.words, {required this.medicine});

  final String words;
  final bool medicine;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        if (context.roomy) ...[
          const IconWell(Icons.science_rounded),
          const SizedBox(width: Gap.m),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(medicine ? 'Active ingredient' : 'Contains', style: context.text.bodySmall),
              LayoutBuilder(
                builder: (context, box) => Text(
                  words,
                  textScaler: nameScaler(
                    context,
                    words,
                    style: context.text.titleMedium!,
                    room: box.maxWidth,
                  ),
                  style: context.text.titleMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// What it helps with. Short uses stand side by side, a long one has a line of its own.
class _Uses extends StatelessWidget {
  const _Uses(this.uses);

  final List<String> uses;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      Semantics(header: true, child: Text('Uses', style: context.text.titleMedium)),
      Wrap(spacing: Gap.l, runSpacing: 6, children: [for (final use in uses) _Use(use)]),
    ],
  );
}

class _Use extends StatelessWidget {
  const _Use(this.words);

  final String words;

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodyMedium!;
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        SizedBox(
          height: line,
          child: Icon(Icons.check_circle_rounded, size: 18, color: context.pal.primaryText),
        ),
        Flexible(child: Text(paired(words), style: style)),
      ],
    );
  }
}

/// Leads out of the app, to what a library for patients says about something in the medicine.
class _ReadMore extends StatelessWidget {
  const _ReadMore(this.page);

  final Reading page;

  @override
  Widget build(BuildContext context) => PanelRow(
    title: 'About ${page.about}',
    icon: Icons.menu_book_rounded,
    // The name it goes by there stays in one piece.
    subtitle: page.there == null
        ? 'MedlinePlus'
        : 'MedlinePlus, as\u00a0${page.there!.replaceAll(' ', '\u00a0')}',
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
          subtitle: warns && !open ? paired(lines.first) : null,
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
                              child: Text(paired(line), style: context.text.bodyMedium),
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
        Expanded(child: Text(paired(words), style: style)),
      ],
    );
  }
}
