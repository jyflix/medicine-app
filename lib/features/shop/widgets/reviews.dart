import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/shelf.dart';

/// What others said about a product, and a way to add to it once it was delivered. Takes no
/// room when there is nothing to read and nothing to write.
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
    if (all.isEmpty && !mayWrite) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            'Reviews',
            action: all.length > _few ? 'See all' : null,
            onAction: () => showAppSheet<void>(
              context,
              title: count(all.length, 'review'),
              tall: true,
              padding: EdgeInsets.zero,
              builder: (_) => ListView.separated(
                padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.xl),
                itemCount: all.length,
                separatorBuilder: (_, _) =>
                    const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
                itemBuilder: (_, i) => _Review(all[i], isMine: all[i] == mine),
              ),
            ).ignore(),
          ),
          const SizedBox(height: Gap.s),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (product.ratingCount > 0)
                  StarRating(value: product.rating, size: 22, count: product.ratingCount)
                else
                  Text('Nobody has reviewed it yet', style: context.text.bodyMedium),
                for (final r in all.take(_few)) ...[
                  const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
                  _Review(r, isMine: r == mine),
                ],
                if (mayWrite) ...[
                  const SizedBox(height: Gap.l),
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

class _Review extends ConsumerWidget {
  const _Review(this.review, {required this.isMine});

  final Review review;
  final bool isMine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final when = dayLabel(review.createdAt, ref.watch(clockProvider)());
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(isMine ? 'You' : review.userName, style: context.text.titleSmall),
              ),
              const SizedBox(width: Gap.s),
              Text(when, style: context.text.bodySmall),
            ],
          ),
          StarRating(value: review.stars.toDouble(), size: 14),
          if (review.text.isNotEmpty) Text(review.text, style: context.text.bodyMedium),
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
    Navigator.pop(context);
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
