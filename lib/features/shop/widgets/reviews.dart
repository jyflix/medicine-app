import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/reviews.dart';
import '../../common/shelf.dart';

/// What others said about a product, and a way to add to it once it was delivered. Takes no
/// room when there is nothing to read and nothing to write. The stars stay for somebody who
/// reported the only words there were, because the ones at the top of the page lead here.
class Reviews extends ConsumerWidget {
  const Reviews({super.key, required this.product});

  final Product product;

  static const _few = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(reviewsProvider(product.id));
    final me = ref.watch(sessionProvider.select((s) => s?.userId));
    final mine = all.where((r) => r.userId == me && me != null).firstOrNull;
    final mayWrite = ref.watch(hadDeliveredProvider(product.id));
    if (product.ratingCount == 0 && all.isEmpty && !mayWrite) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            'Reviews',
            action: all.length > _few ? 'See all' : null,
            onAction: () => showAllReviews(context, product.id).ignore(),
          ),
          const SizedBox(height: Gap.s),
          Panel(
            // The last review brings most of the room below it along.
            padding: EdgeInsets.fromLTRB(18, 18, 18, all.isEmpty || mayWrite ? 18 : 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (product.ratingCount > 0)
                  StarRating(value: product.rating, size: 22, count: product.ratingCount)
                else
                  Text('Nobody has reviewed it yet', style: context.text.bodyMedium),
                if (all.isNotEmpty) const SizedBox(height: 14),
                for (final r in all.take(_few)) ...[
                  const Padding(padding: EdgeInsets.only(bottom: 14), child: Divider()),
                  ReviewLines(r),
                ],
                if (mayWrite) ...[
                  SizedBox(height: all.isEmpty ? Gap.l : 2),
                  CapsuleButton(
                    label: mine == null ? 'Write a review' : 'Change your review',
                    icon: Icons.edit_rounded,
                    tone: ButtonTone.soft,
                    small: true,
                    onPressed: () => showAppSheet<void>(
                      context,
                      title: mine == null ? 'How was it?' : 'Your review',
                      builder: (_) => _Form(product, mine: mine),
                    ).ignore(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stars first, words if you like.
class _Form extends ConsumerStatefulWidget {
  const _Form(this.product, {required this.mine});

  final Product product;
  final Review? mine;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late int _stars = widget.mine?.stars ?? 0;
  late final _text = TextEditingController(text: widget.mine?.text);

  static const _words = ['Tap a star', 'Not good', 'Could be better', 'Fine', 'Good', 'Very good'];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    await ref
        .read(apiProvider)
        .reviewProduct(widget.product.id, stars: _stars, text: _text.text.trim());
    if (!mounted) return;
    popIfOnTop(context);
    Toast.show(context, 'Thank you. Others can read it now');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.product.name, textAlign: TextAlign.center, style: context.text.bodyMedium),
        const SizedBox(height: Gap.s),
        Center(
          child: StarPicker(value: _stars, onChanged: (stars) => setState(() => _stars = stars)),
        ),
        const SizedBox(height: 4),
        Swap(
          child: Text(
            _words[_stars],
            key: ValueKey(_stars),
            style: context.text.titleSmall!.copyWith(color: context.pal.muted),
          ),
        ),
        const SizedBox(height: Gap.l),
        AppField(
          controller: _text,
          label: 'What should others know?',
          hint: 'The pack, the expiry date, how fast it came',
          helper: me == null ? null : 'Shown with the name ${publicName(me.name)}',
          capitalization: TextCapitalization.sentences,
          maxLines: 4,
          maxLength: 500,
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: widget.mine == null ? 'Send review' : 'Save changes',
          onPressed: _stars == 0 ? null : _send,
        ),
      ],
    );
  }
}
