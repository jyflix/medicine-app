import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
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
      return const EmptyState(art: Spot(SpotKind.messages), title: 'Nothing else to read here');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.xl),
      itemCount: all.length,
      separatorBuilder: (_, _) =>
          const Padding(padding: EdgeInsets.only(bottom: 14), child: Divider()),
      itemBuilder: (_, i) => ReviewLines(all[i]),
    );
  }
}

/// What somebody wrote about a product, and a quiet way to report it. The room that a finger needs
/// for that is also the room before whatever comes next.
class ReviewLines extends ConsumerWidget {
  const ReviewLines(this.review, {super.key});

  final Review review;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = review, text = context.text, me = ref.watch(meProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(r.userId == me?.id ? 'You' : r.userName, style: text.titleSmall),
                  ),
                  const SizedBox(width: Gap.s),
                  Text(dayLabel(r.createdAt, ref.watch(clockProvider)()), style: text.bodySmall),
                ],
              ),
              StarRating(value: r.stars.toDouble(), size: 14),
              if (r.text.isNotEmpty) Text(r.text, style: text.bodyMedium),
            ],
          ),
        ),
        if (!mayReport(me, r.userId))
          const SizedBox(height: 14)
        else
          Pressable(
            onTap: () => showReport(context, r.id).ignore(),
            shape: const StadiumBorder(),
            label: 'Report the review of ${r.userName}',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: 1,
                heightFactor: 1,
                child: Text('Report', style: text.labelMedium!.copyWith(color: context.pal.muted)),
              ),
            ),
          ),
      ],
    );
  }
}
