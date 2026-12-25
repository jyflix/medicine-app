import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../product_draft.dart';

/// What the pack looks like: its two colours and, if there is one, a photo.
class LookFields extends StatelessWidget {
  const LookFields(this.product, this.edit, {super.key, required this.before});

  final Product product;

  /// As it was when the page opened.
  final Product before;
  final void Function(Product Function(Product p) change) edit;

  Future<void> _photo(BuildContext context) async {
    final id = await Photos.pick(context, title: 'Photo of the pack', samples: false);
    if (id != null) edit((p) => p.copyWith(photo: () => id));
  }

  @override
  Widget build(BuildContext context) {
    final p = product;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Palette(
          title: 'Main colour',
          colours: packColours,
          first: before.colorA,
          value: p.colorA,
          onChanged: (c) => edit((p) => p.copyWith(colorA: c)),
        ),
        const SizedBox(height: Gap.l),
        _Palette(
          title: 'Second colour',
          colours: trimColours,
          first: before.colorB,
          value: p.colorB,
          onChanged: (c) => edit((p) => p.copyWith(colorB: c)),
        ),
        const SizedBox(height: Gap.l),
        Text('Photo, if you like', style: context.text.titleMedium),
        const SizedBox(height: Gap.s),
        if (p.photo case final photo?)
          Row(
            children: [
              Pressable(
                onTap: () => PhotoViewer.open(context, [photo]).ignore(),
                label: 'Photo of the pack. Tap to look closer',
                shape: const RoundedRectangleBorder(borderRadius: Corner.small),
                child: StoredPhoto(photo, width: 84, height: 112, label: 'Photo of the pack'),
              ),
              const SizedBox(width: Gap.l),
              Expanded(
                child: Wrap(
                  spacing: Gap.s,
                  runSpacing: Gap.s,
                  children: [
                    CapsuleButton(
                      label: 'Change',
                      small: true,
                      expand: false,
                      tone: ButtonTone.soft,
                      celebrate: false,
                      onPressed: () => _photo(context),
                    ),
                    CapsuleButton(
                      label: 'Remove',
                      small: true,
                      expand: false,
                      tone: ButtonTone.light,
                      celebrate: false,
                      onPressed: () => edit((p) => p.copyWith(photo: () => null)),
                    ),
                  ],
                ),
              ),
            ],
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: CapsuleButton(
              label: 'Add a photo',
              icon: Icons.add_a_photo_rounded,
              small: true,
              expand: false,
              tone: ButtonTone.soft,
              celebrate: false,
              onPressed: () => _photo(context),
            ),
          ),
      ],
    );
  }
}

/// Dots of paint. The chosen one opens up into a ring with a tick.
class _Palette extends StatelessWidget {
  const _Palette({
    required this.title,
    required this.colours,
    required this.first,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final List<(int, String)> colours;

  /// What it was before. It stays on offer, even if it is from before there was a palette.
  final int first;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    // A colour from before there was a palette takes the place of the one closest to it.
    final all = [
      for (final (colour, name) in colours)
        name == colourName(first, among: colours) ? (first, name) : (colour, name),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        LayoutBuilder(
          builder: (context, box) {
            final perRow = (box.maxWidth / 52).floor().clamp(4, 12);
            return Wrap(
              children: [
                for (final (colour, name) in all)
                  SizedBox(
                    width: box.maxWidth / perRow,
                    height: 52,
                    child: _Dot(
                      Color(colour),
                      name: name,
                      chosen: colour == value,
                      onTap: () => onChanged(colour),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.colour, {required this.name, required this.chosen, required this.onTap});

  final Color colour;
  final String name;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final onIt = colour.computeLuminance() > 0.4 ? const Color(0xFF10231C) : Colors.white;
    return Center(
      child: Pressable(
        onTap: onTap,
        label: name,
        selected: chosen,
        depth: 0.88,
        shape: const CircleBorder(),
        child: SizedBox.square(
          dimension: 48,
          child: Springy(
            target: chosen ? 1 : 0,
            spring: Motion.bouncy,
            builder: (context, t, _) => Stack(
              alignment: Alignment.center,
              children: [
                if (t > 0.02)
                  Transform.scale(
                    scale: t.clamp(0, 1.15),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: CircleBorder(side: BorderSide(color: pal.primaryText, width: 2.5)),
                      ),
                      child: const SizedBox.square(dimension: 46),
                    ),
                  ),
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colour,
                    // White paint on a white card needs an edge.
                    shape: CircleBorder(side: BorderSide(color: pal.ink.withValues(alpha: 0.14))),
                  ),
                  child: SizedBox.square(
                    dimension: 38 - 3 * t.clamp(0, 1),
                    child: Opacity(
                      opacity: t.clamp(0, 1),
                      child: Icon(Icons.check_rounded, size: 20, color: onIt),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The kinds of product, each drawn as a pack in the chosen colours.
class KindPicker extends StatelessWidget {
  const KindPicker(this.product, {super.key, required this.onChanged});

  final Product product;
  final ValueChanged<DosageForm> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final large = MediaQuery.textScalerOf(context).scale(16) >= 23;
      final perRow = ((box.maxWidth + Gap.s) / (large ? 112 : 78)).floor().clamp(2, 11);
      final width = (box.maxWidth - (perRow - 1) * Gap.s) / perRow;
      return Wrap(
        spacing: Gap.s,
        runSpacing: Gap.s,
        children: [
          for (final form in DosageForm.values)
            SizedBox(
              width: width,
              child: _Kind(
                form,
                product: product,
                chosen: form == product.form,
                onTap: () => onChanged(form),
              ),
            ),
        ],
      );
    },
  );
}

class _Kind extends StatelessWidget {
  const _Kind(this.form, {required this.product, required this.chosen, required this.onTap});

  final DosageForm form;
  final Product product;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Pressable(
      onTap: onTap,
      label: form.label,
      selected: chosen,
      depth: 0.93,
      shape: const RoundedRectangleBorder(borderRadius: Corner.small),
      child: AnimatedContainer(
        duration: Motion.quick,
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        decoration: BoxDecoration(
          color: chosen ? pal.soft : pal.sunken,
          borderRadius: Corner.small,
          border: Border.all(color: chosen ? pal.primaryText : pal.sunken, width: 2),
        ),
        child: Column(
          children: [
            Springy(
              target: chosen ? 1.12 : 1,
              spring: Motion.bouncy,
              builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
              child: MedicineArt(
                form: form,
                a: Color(product.colorA),
                b: Color(product.colorB),
                hint: '${product.name} ${product.pack}',
                size: 44,
                onWell: true,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              form.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodySmall!.copyWith(
                color: chosen ? pal.onSoft : pal.ink,
                fontWeight: chosen ? FontWeight.w700 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
