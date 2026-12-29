import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';
import '../staff/moving_list.dart';
import '../staff/pulse.dart';
import '../staff/review_card.dart';
import 'manage/review_facts.dart';
import 'manage/review_views.dart';
import 'manage/tool_art.dart';

/// What customers wrote about products, newest first. One that should not be there can be
/// hidden, and the average moves at once.
class ReviewsScreen extends ConsumerStatefulWidget {
  const ReviewsScreen({super.key});

  @override
  ConsumerState<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends ConsumerState<ReviewsScreen> with MinutePage {
  ReviewFilter _filter = allReviews;

  void _show(ReviewFilter filter) => setState(() => _filter = filter);

  @override
  Widget build(BuildContext context) {
    final facts = ref.watch(reviewFactsProvider);
    if (facts.shown + facts.hidden == 0) {
      return const AppPage(
        title: 'Reviews',
        children: [
          EmptyState(
            art: ToolPicture(ToolArt.reviews, size: 168),
            title: 'No reviews yet',
            body: 'Customers can rate what was delivered to them.',
          ),
        ],
      );
    }
    // The last hidden one was just shown again, so there is nothing behind that filter.
    final filter = _filter.hidden && facts.hidden == 0 ? allReviews : _filter;
    final list = ref.watch(reviewListProvider(filter));
    return AppPage(
      title: 'Reviews',
      slivers: [
        PageSliver(
          bottom: Gap.m,
          child: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.m,
              children: [
                ReviewSpread(
                  facts,
                  stars: filter.stars,
                  onStars: (stars) => _show((stars: stars, hidden: false)),
                ),
                ChoiceChips<ReviewFilter>(
                  options: [
                    Choice(allReviews, 'All', badge: facts.shown + facts.hidden),
                    if (filter.stars case final stars?)
                      Choice(filter, stars == 1 ? '1 star' : '$stars stars', badge: list.length),
                    if (facts.hidden > 0)
                      Choice((stars: null, hidden: true), 'Hidden', badge: facts.hidden),
                  ],
                  value: filter,
                  onChanged: _show,
                ),
              ],
            ),
          ),
        ),
        if (list.isEmpty)
          PageSliver(
            child: SliverToBoxAdapter(child: EmptyState(title: 'No ${filter.stars} star reviews')),
          )
        else
          PageSliver(
            key: ValueKey(filter),
            top: 0,
            child: MovingList(
              items: list,
              idOf: (review) => review.id,
              builder: (context, review) => ReviewCard(review, now: now),
            ),
          ),
      ],
    );
  }
}
