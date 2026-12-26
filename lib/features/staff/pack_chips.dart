import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';

/// "Zinc 20", or "2 packs of Zinc 20", for the middle of a sentence.
String packsOf(OrderLine line, int packs) =>
    packs == 1 ? line.name : '$packs packs of ${line.name}';

/// What was in a bag, as chips with a small picture of each pack. The value of a chip is the
/// place of its line in the order. [packs] says how many of a line it is about, which is all of
/// them if nothing else is said. A line without any is left out.
List<Choice<int>> packChoices(
  BuildContext context,
  Order order, {
  int Function(OrderLine line)? packs,
}) => [
  for (final (i, line) in order.lines.indexed)
    if (packs?.call(line) ?? line.qty case final qty when qty > 0)
      Choice(
        i,
        qty == 1 ? line.name : '$qty x ${line.name}',
        // With large letters the name needs all of the room.
        art: context.roomy ? _Pack(line) : null,
      ),
];

/// As high as a line of words, with the picture reaching a little beyond it.
class _Pack extends StatelessWidget {
  const _Pack(this.line);

  final OrderLine line;

  static const _size = 32.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _size - 4,
    height: 20,
    child: OverflowBox(
      maxWidth: _size,
      maxHeight: _size,
      child: MedicineArt.line(line, size: _size, onWell: true),
    ),
  );
}
