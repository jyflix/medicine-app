import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/ask.dart';

/// How to use a medicine from the shop, as its leaflet says it, and the way to somebody who knows
/// more.
class HowTo extends StatelessWidget {
  const HowTo(this.product, {super.key});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, how = product.howToUse.trim();
    return Panel(
      color: pal.soft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            how.isEmpty ? 'Not sure how to use it?' : 'How to use it',
            style: context.text.titleMedium!.copyWith(color: pal.onSoft),
          ),
          if (how.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(how, style: context.text.bodyMedium!.copyWith(color: pal.onSoft)),
          ],
          const SizedBox(height: Gap.m),
          AskButton.about(product),
        ],
      ),
    );
  }
}
