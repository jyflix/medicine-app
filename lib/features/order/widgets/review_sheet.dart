import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// What the signed-in person said about each product, by product.
final _myReviewsProvider = Provider<Map<String, Review>>((ref) {
  final me = ref.watch(sessionProvider)?.userId;
  return {
    for (final r in ref.rows(Col.reviews))
      if (r.userId == me) r.productId: r,
  };
});

/// Lets people say what they think of the [bought] products. A tap on a star is enough.
Future<void> reviewProducts(BuildContext context, List<OrderLine> bought) => showAppSheet<void>(
  context,
  title: 'Review what you bought',
  builder: (_) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('It helps your neighbours choose.', style: context.text.bodyMedium),
      const SizedBox(height: Gap.l),
      for (final line in bought)
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.xl),
          child: _Product(line),
        ),
    ],
  ),
);

class _Product extends ConsumerStatefulWidget {
  const _Product(this.line);

  final OrderLine line;

  @override
  ConsumerState<_Product> createState() => _ProductState();
}

class _ProductState extends ConsumerState<_Product> {
  /// Stars that are on their way to the shop.
  int? _sending;

  /// Returns whether the shop took it.
  Future<bool> _send(int stars, String text, {required String done}) async {
    setState(() => _sending = stars);
    final went = await attempt(
      context,
      () => ref.read(apiProvider).reviewProduct(widget.line.productId, stars: stars, text: text),
      done: done,
    );
    if (mounted) setState(() => _sending = null);
    return went;
  }

  Future<void> _write(Review mine) async {
    var words = mine.text;
    // Whoever has to say it without one word gets all the others back.
    do {
      final typed = await askText(
        context,
        title: widget.line.name,
        hint: 'What should others know?',
        confirm: 'Save review',
        initial: words,
        required: false,
        maxLength: 500,
      );
      if (typed == null || !mounted) return;
      words = typed;
    } while (!await _send(mine.stars, words, done: 'Review saved') && mounted);
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final mine = ref.watch(_myReviewsProvider.select((all) => all[line.productId]));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (context.roomy) ...[MedicineArt.line(line, size: 52), const SizedBox(width: 14)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line.name, style: context.text.titleMedium),
              // Hangs out to the left, so the first star stands under the name.
              Transform.translate(
                offset: const Offset(-9, 0),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: StarPicker(
                    value: _sending ?? mine?.stars ?? 0,
                    size: 30,
                    label: 'Rating for ${line.name}',
                    onChanged: (stars) => _send(stars, mine?.text ?? '', done: 'Thank you'),
                  ),
                ),
              ),
              Unfold(
                child: mine == null
                    ? null
                    : Pressable(
                        shape: const StadiumBorder(),
                        onTap: () => _write(mine),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            mine.text.isEmpty ? 'Add a few words' : mine.text,
                            style: mine.text.isEmpty
                                ? context.text.labelLarge!.copyWith(color: context.pal.primaryText)
                                : context.text.bodyMedium,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
