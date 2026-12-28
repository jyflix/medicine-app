// What the search says beside its results: who to call in an emergency, and why the results are the
// ones they are.

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/layout.dart';
import '../match.dart';

/// For somebody who types what no pharmacy is fast enough for: who to call, and one button
/// that does it.
class HelpNow extends StatelessWidget {
  const HelpNow(this.help, {super.key});

  final Help help;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Panel(
        color: pal.infoSoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (context.roomy) ...[
                  IconWell(Icons.phone_in_talk_rounded, color: pal.surface, ink: pal.info),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final style = context.text.titleMedium!;
                          return SizedBox(
                            width: evenWidth(context, help.words, style, box.maxWidth),
                            child: Text(help.words, style: style),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.l),
            CapsuleButton(
              label: 'Call ${help.number}',
              icon: Icons.call_rounded,
              onPressed: () => Launch.call(context, help.number).ignore(),
            ),
          ],
        ),
      ),
    );
  }
}

/// The line above the results: how many there are, or why these are the answer when their
/// names do not say it.
class ResultLine extends StatelessWidget {
  const ResultLine(this.shown, {super.key, required this.query, required this.onAsk});

  /// What is left of the results after the filters.
  final List<Product> shown;
  final String query;

  /// Asks the pharmacist, for when all of it needs a prescription and nobody asked for it by
  /// name.
  final VoidCallback onAsk;

  static const _rx = 'These need a prescription. Not sure what helps?';

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, style = context.text.bodyMedium!;
    final why = whyThese(query, shown);
    final asks = why == null && shown.isNotEmpty && shown.every((p) => _onlyDoctor(p, query));
    return Swap(
      alignment: Alignment.topLeft,
      child: switch (why) {
        final why? => SizedBox(
          key: ValueKey(why),
          width: double.infinity,
          child: Semantics(
            liveRegion: true,
            child: Text(why, style: style.copyWith(fontWeight: FontWeight.w600)),
          ),
        ),
        _ when asks => Pressable(
          key: const ValueKey('ask'),
          onTap: onAsk,
          label: '$_rx Ask the pharmacist',
          depth: 0.985,
          child: SizedBox(
            width: double.infinity,
            child: Text.rich(
              TextSpan(
                text: '$_rx ',
                children: [
                  TextSpan(
                    text: 'Ask the pharmacist.',
                    style: context.text.labelLarge!.copyWith(color: pal.primaryText),
                  ),
                ],
              ),
              style: style,
            ),
          ),
        ),
        _ => _Count(
          key: const ValueKey('count'),
          shown.length,
          close: shown.isNotEmpty && !isExact(shown.first, query),
        ),
      },
    );
  }

  /// Found by a complaint, and a doctor has to decide about it.
  static bool _onlyDoctor(Product p, String query) => p.needsRx && isForUse(p, query);
}

/// How many products there are. Says so when a slip had to be forgiven to find them.
class _Count extends StatelessWidget {
  const _Count(this.found, {super.key, required this.close});

  final int found;
  final bool close;

  @override
  Widget build(BuildContext context) {
    final words = switch ((close, found)) {
      (false, 1) => ' product',
      (false, _) => ' products',
      (true, 1) => ' close match',
      (true, _) => ' close matches',
    };
    return Semantics(
      liveRegion: true,
      label: '$found$words',
      excludeSemantics: true,
      child: RollingNumber(
        value: found,
        suffix: words,
        style: context.text.titleSmall!.copyWith(color: context.pal.muted),
      ),
    );
  }
}
