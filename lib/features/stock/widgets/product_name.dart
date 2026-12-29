import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../till.dart' show sharedNamesProvider;

/// The name of a product. Two makers of the same thing can only be told apart by the maker, so
/// then it stands behind the name.
class ProductName extends ConsumerWidget {
  const ProductName(this.product, {super.key, this.style, this.maxLines});

  final Product product;

  /// Null uses the one for the title of a row.
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final twin = ref.watch(sharedNamesProvider.select((names) => names.contains(product.name)));
    return Text.rich(
      TextSpan(
        text: product.name,
        children: [
          if (twin)
            TextSpan(text: '  ${shortMaker(product.maker)}', style: context.text.bodySmall),
        ],
      ),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: style ?? context.text.titleMedium,
    );
  }
}

/// What every second company in this business has in its name. It tells nobody which one it is.
const _common = {
  'care',
  'co',
  'corp',
  'corporation',
  'drugs',
  'health',
  'healthcare',
  'inc',
  'india',
  'industries',
  'labs',
  'laboratories',
  'laboratory',
  'lifesciences',
  'limited',
  'ltd',
  'pharma',
  'pharmaceutical',
  'pharmaceuticals',
  'private',
  'products',
  'pvt',
  'remedies',
  'sciences',
};

/// The maker the way a shop calls it: "Kolvanta" for "Kolvanta Pharma Pvt. Ltd.". For rows with
/// room for one word more.
String shortMaker(String maker) {
  final words = maker.trim().split(RegExp(r'\s+'));
  while (words.length > 1 && _common.contains(words.last.toLowerCase().replaceAll('.', ''))) {
    words.removeLast();
  }
  return words.join(' ');
}
