// Help with what is in a bag: ticking what is missing or wrong, the message that comes of it, and
// what happens next with a question.

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import 'open_hours.dart';
import 'tick_mark.dart';

/// What can be wrong with something in a bag. The first word of the message, so whoever reads it
/// knows at once.
const wrongWays = ['Wrong medicine', 'Broken or leaking', 'Too old'];

const _missing = 'Missing', _wrong = 'Wrong or damaged';

/// "Missing: Vitamin C 500 (1 of 2), Zinc 20": what was ticked of [lines], with the packs of
/// each by its place in the order. [way] is one of [wrongWays], if somebody said that. Empty when
/// nothing is ticked.
String bagWords(List<OrderLine> lines, Map<int, int> packs, {required bool missing, String? way}) {
  final names = [for (final line in lines) line.name];
  String of(int i) {
    final line = lines[i], n = packs[i]!;
    final twins = names.where((name) => name == line.name).length > 1;
    return [
      line.name,
      if (twins && line.maker.isNotEmpty) 'from ${line.maker}',
      if (line.qty > 1) '($n of ${line.qty})',
    ].join(' ');
  }

  final ticked = [
    for (final i in packs.keys.toList()..sort())
      if (i < lines.length && packs[i]! > 0) of(i),
  ];
  if (ticked.isEmpty) return '';
  return '${missing ? _missing : way ?? _wrong}: ${ticked.join(', ')}';
}

/// Whether [thread] is about something that was missing from a bag or wrong with it.
bool isAboutBag(ChatThread thread) {
  final first = thread.messages.firstOrNull?.text ?? '';
  return const [_missing, _wrong, ...wrongWays].any((way) => first.startsWith('$way:'));
}

/// What happens next with a question that nobody has answered yet, for whoever asked it. Null
/// once somebody has.
String? whatComesNext(ChatThread thread, ShopSettings shop, DateTime now) {
  if (thread.kind != ThreadKind.support || thread.status != TicketStatus.open) return null;
  // The pharmacist is there while the shop is open. Whoever asks once more waits just as long.
  if (thread.isForPharmacist && !shop.openOn(now)) {
    final moment = opensWhen(shop, now);
    return moment == null ? 'Answers when we are open again.' : 'Answers $moment.';
  }
  if (thread.messages.any((m) => m.senderId != thread.customerId)) return null;
  if (thread.isReport) return 'The owner of the pharmacy looks at it and answers here.';
  return [
    lookedAtWhen(shop, now),
    if (isAboutBag(thread)) 'You get the right one or your money back.',
  ].join(' ');
}

/// The items of an order, to tick those that were missing or wrong.
class BagTicks extends StatelessWidget {
  const BagTicks({
    super.key,
    required this.lines,
    required this.packs,
    required this.missing,
    required this.onChanged,
  });

  final List<OrderLine> lines;

  /// How many packs of each line are meant, by its place in the order.
  final Map<int, int> packs;

  /// What was not in the bag goes pale once it is ticked. What is wrong with something else is
  /// knocked askew.
  final bool missing;
  final void Function(int line, int packs) onChanged;

  @override
  Widget build(BuildContext context) => RowsAlike(
    child: Column(
      children: [for (final (i, line) in lines.indexed) _row(context, i, line, packs[i] ?? 0)],
    ),
  );

  Widget _row(BuildContext context, int i, OrderLine line, int ticked) {
    final on = ticked > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            checked: on,
            child: PanelRow(
              leading: Springy(
                target: on ? 1 : 0,
                spring: Motion.bouncy,
                builder: (context, t, picture) => missing
                    ? Opacity(
                        opacity: (1 - 0.68 * t).clamp(0, 1),
                        child: Transform.scale(scale: 1 - 0.14 * t, child: picture),
                      )
                    : Transform.rotate(angle: -0.2 * t, child: picture),
                child: MedicineArt.line(line, size: 46),
              ),
              title: line.name,
              subtitle: line.qty == 1 ? line.pack : packWords(line.qty, line.pack),
              trailing: TickMark(on),
              onTap: () => onChanged(i, on ? 0 : line.qty),
            ),
          ),
        ),
        Unfold(
          child: !on || line.qty == 1
              ? null
              : Padding(
                  key: const ValueKey('packs'),
                  padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page - 6, Gap.s),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('How many of the ${line.qty}?', style: context.text.bodyMedium),
                      ),
                      QuantityStepper(
                        value: ticked,
                        max: line.qty,
                        small: true,
                        name: line.name,
                        onChanged: (n) => onChanged(i, n),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
