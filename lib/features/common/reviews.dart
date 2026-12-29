import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'layout.dart' show paired;
import 'report.dart';
import 'shelf.dart' show reviewsProvider;

/// Opens every review of a product, for whoever wants to read more than its page has room for.
Future<void> showAllReviews(BuildContext context, String productId) => showAppSheet<void>(
  context,
  title: 'All reviews',
  tall: true,
  padding: EdgeInsets.zero,
  builder: (_) => _All(productId),
);

class _All extends ConsumerWidget {
  const _All(this.productId);

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(reviewsProvider(productId));
    // Whoever reports a review does not see it any more, and it may have been the last one.
    if (all.isEmpty) {
      return const EmptyState(art: Spot(SpotKind.messages), title: 'No reviews yet');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.xl),
      itemCount: all.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (_, i) => ReviewLines(all[i]),
    );
  }
}

/// What somebody wrote about a product, with a flag to report it.
class ReviewLines extends ConsumerWidget {
  const ReviewLines(this.review, {super.key});

  final Review review;

  static const double _flag = 48;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = review, text = context.text, me = ref.watch(meProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Stack(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _flag, minWidth: double.infinity),
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.only(right: _flag),
                    child: Text(r.userId == me?.id ? 'You' : r.userName, style: text.titleSmall),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    spacing: Gap.s,
                    children: [
                      StarRating(value: r.stars.toDouble(), size: 14),
                      Expanded(
                        child: Text(
                          dayLabel(r.createdAt, ref.watch(clockProvider)()),
                          style: text.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  if (r.text.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(paired(r.text), style: text.bodyMedium),
                  ],
                ],
              ),
            ),
          ),
          if (mayReport(me, r.userId))
            Positioned(
              top: 0,
              right: 0,
              child: Pressable(
                onTap: () => showReport(context, r.id).ignore(),
                shape: const CircleBorder(),
                label: 'Report the review of ${r.userName}',
                child: SizedBox.square(
                  dimension: _flag,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Icon(Icons.flag_outlined, size: 20, color: context.pal.muted),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
