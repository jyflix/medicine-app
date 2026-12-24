import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../kept.dart';
import '../shelf.dart';
import 'capsule_face.dart';
import 'glide.dart';
import 'shop_page.dart';

/// Take turns in the empty search box.
const _examples = ['paracetamol', 'cough syrup', 'vitamin C', 'bandages', 'ORS'];

/// What the empty search box says, on its own page and on the home page. It has to fit the
/// narrowest box there is, the one that has risen into the bar of the home page.
({String hint, List<String> examples}) searchWords(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final bar = width - pageInset(width) - ShopBar.side(width) - 2 * ShopBar.button - 4;
  final room = bar - ShopBar.pillEnds(context);
  bool fits(String words) {
    final line = TextPainter(
      text: TextSpan(text: words, style: context.text.bodyLarge),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
    )..layout();
    final wide = line.width;
    line.dispose();
    return wide <= room;
  }

  if (_examples.every((words) => fits('Find $words'))) return (hint: 'Find', examples: _examples);
  if (_examples.every(fits)) return (hint: '', examples: _examples);
  return (hint: fits('Search') ? 'Search' : 'Find', examples: const []);
}

/// Words people come in with. Those that would find nothing are left out.
const _needs = [
  ('Fever', Icons.thermostat_rounded),
  ('Cough', Icons.air_rounded),
  ('Cold', Icons.ac_unit_rounded),
  ('Headache', Icons.bolt_rounded),
  ('Acidity', Icons.local_fire_department_rounded),
  ('First aid', Icons.medical_services_rounded),
  ('Loose motion', Icons.water_drop_rounded),
  ('Sore throat', Icons.mic_rounded),
  ('Dehydration', Icons.local_drink_rounded),
  ('Diabetes', Icons.bloodtype_rounded),
];

/// What this person searched for before, and what most people come in for.
class SearchIdeas extends ConsumerWidget {
  const SearchIdeas({super.key, required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentSearchesProvider);
    final keeper = ref.read(recentSearchesProvider.notifier);
    final side = pageInset(MediaQuery.sizeOf(context).width);
    final needs = [
      for (final need in _needs)
        if (ref.watch(foundProvider(need.$1)).isNotEmpty) need,
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(side, Gap.s, side, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Unfold(
            child: recent.isEmpty
                ? null
                : Column(
                    key: const ValueKey('recent'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionTitle('Searched before', action: 'Clear', onAction: keeper.clear),
                      AnimatedSize(
                        duration: Motion.reduced(context) ? Duration.zero : Motion.base,
                        curve: Motion.out,
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: Gap.s,
                            children: [
                              for (final words in recent)
                                Glide(
                                  key: ValueKey(words),
                                  child: _Recent(
                                    words,
                                    onTap: () => onPick(words),
                                    onRemove: () => keeper.remove(words),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: Gap.l),
                    ],
                  ),
          ),
          const SectionTitle('What is it for?'),
          const SizedBox(height: Gap.s),
          Wrap(
            spacing: Gap.s,
            children: [
              for (final (i, (words, icon)) in needs.indexed)
                Arrive(
                  index: i,
                  child: _Need(words, icon: icon, onTap: () => onPick(words)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Need extends StatelessWidget {
  const _Need(this.words, {required this.icon, required this.onTap});

  final String words;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: words,
    depth: 0.94,
    shape: const StadiumBorder(),
    child: CapsuleFace(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, CapsuleFace.pad, 16, CapsuleFace.pad),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 7,
          children: [
            Icon(icon, size: 19, color: context.pal.primaryText),
            Flexible(child: Text(words, style: context.text.titleSmall)),
          ],
        ),
      ),
    ),
  );
}

/// An earlier search: tap the words to do it again, or the cross to forget it.
class _Recent extends StatelessWidget {
  const _Recent(this.words, {required this.onTap, required this.onRemove});

  final String words;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => CapsuleFace(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Pressable(
            onTap: onTap,
            label: 'Search for $words again',
            depth: 0.96,
            shape: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, CapsuleFace.pad, 0, CapsuleFace.pad),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    words,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall,
                  ),
                ),
              ),
            ),
          ),
        ),
        Pressable(
          onTap: onRemove,
          label: 'Forget $words',
          depth: 0.86,
          shape: const CircleBorder(),
          child: SizedBox.square(
            dimension: 48,
            child: Icon(Icons.close_rounded, size: 18, color: context.pal.muted),
          ),
        ),
      ],
    ),
  );
}
