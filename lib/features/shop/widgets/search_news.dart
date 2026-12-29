// What the search says beside its results: who to call in an emergency, and why the results are the
// ones they are.

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/layout.dart';
import '../match.dart';
import 'shop_note.dart';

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

  @override
  Widget build(BuildContext context) {
    final why = whyThese(query, shown);
    final asks = why == null && shown.isNotEmpty && shown.every((p) => _onlyDoctor(p, query));
    return Swap(
      alignment: Alignment.topLeft,
      child: switch (why) {
        final why? => Semantics(
          key: ValueKey(why),
          liveRegion: true,
          child: Panel(
            color: context.pal.infoSoft,
            padding: ShopNote.pad,
            child: ShopNote(icon: Icons.info_rounded, text: paired(why)),
          ),
        ),
        _ when asks => Panel(
          key: const ValueKey('ask'),
          color: context.pal.infoSoft,
          padding: ShopNote.pad,
          child: ShopNote(
            icon: Icons.description_rounded,
            title: 'Prescription required',
            text: 'A doctor decides what is right for you.',
            action: AskCapsule(onTap: onAsk, tone: ButtonTone.light),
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

/// How many results there are. Says so when a slip had to be forgiven to find them.
class _Count extends StatelessWidget {
  const _Count(this.found, {super.key, required this.close});

  final int found;
  final bool close;

  @override
  Widget build(BuildContext context) {
    final words = switch ((close, found)) {
      (false, 1) => ' result',
      (false, _) => ' results',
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

/// The way to a person, where the app has found nothing better.
class AskCapsule extends StatelessWidget {
  const AskCapsule({super.key, required this.onTap, this.tone = ButtonTone.soft});

  final VoidCallback onTap;
  final ButtonTone tone;

  @override
  Widget build(BuildContext context) => CapsuleButton(
    label: 'Ask the pharmacist',
    icon: Icons.chat_bubble_outline_rounded,
    tone: tone,
    small: true,
    expand: false,
    onPressed: onTap,
  );
}
