import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart';
import '../staff/day_bar.dart';
import '../staff/day_calendar.dart';
import '../staff/figures.dart';
import '../staff/older_orders.dart';
import '../staff/past_orders.dart' show askForPastOrders;
import '../staff/pulse.dart';
import '../staff/words.dart';
import 'widgets/order_views.dart';

/// Every order of the pharmacy, day by day, with what each day brought in.
class AdminOrdersScreen extends ConsumerStatefulWidget {
  const AdminOrdersScreen({super.key});

  @override
  ConsumerState<AdminOrdersScreen> createState() => _AdminOrdersScreenState();
}

class _AdminOrdersScreenState extends ConsumerState<AdminOrdersScreen> with MinutePage {
  final _search = TextEditingController();
  String _typed = '';

  /// Orders that were on the list before. One that comes in while it is open unfolds.
  late final Set<String> _known = {for (final o in ref.read(ordersProvider)) o.id};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    _search.clear();
    setState(() => _typed = '');
  }

  void _show(DateTime? day) => ref.read(orderDayProvider.notifier).show(day);

  Future<void> _chooseDay(DateTime? shown) async {
    final day = await showDayCalendar(context, day: shown ?? dayOf(now));
    if (day != null) _show(day);
  }

  @override
  Widget build(BuildContext context) {
    final now = this.now, view = ref.watch(orderViewProvider), day = ref.watch(orderDayProvider);
    final counts = ref.watch(openCountsProvider(now));
    final answer = ref.watch(orderDaysProvider((view: view, typed: _typed, now: now, day: day)));
    final days = answer.hasError ? const <OrderDay>[] : answer.value ?? const [];
    final rows = [
      for (final day in days) ...[day, ...day.orders],
    ];
    final places = {
      for (final (i, row) in rows.indexed)
        if (row is Order) row.id: i,
    };
    return AppPage(
      title: 'Orders',
      actions: [
        RoundButton(
          icon: Icons.calendar_month_rounded,
          label: 'Select date',
          onTap: () => _chooseDay(day).ignore(),
        ),
      ],
      slivers: [
        PageSliver(
          child: SliverToBoxAdapter(
            child: SearchPill(
              controller: _search,
              hint: 'Search orders',
              heroTag: null,
              onChanged: (typed) => setState(() => _typed = typed.trim()),
            ),
          ),
        ),
        PageSliver(
          top: 0,
          bottom: 0,
          child: SliverToBoxAdapter(
            child: Unfold(
              child: day == null
                  ? null
                  : Padding(
                      key: const ValueKey('day'),
                      padding: const EdgeInsets.only(top: Gap.m),
                      child: DayBar(day: day, onChanged: _show, onAll: () => _show(null)),
                    ),
            ),
          ),
        ),
        PageSliver(
          top: Gap.m,
          bottom: Gap.s,
          child: SliverToBoxAdapter(
            child: ChoiceChips<OrderView>(
              options: [
                for (final v in OrderView.values)
                  Choice(
                    v,
                    v.label,
                    badge: switch (v) {
                      OrderView.open => counts.open,
                      OrderView.late => counts.late,
                      _ => null,
                    },
                  ),
              ],
              value: view,
              onChanged: ref.read(orderViewProvider.notifier).show,
            ),
          ),
        ),
        if (rows.isEmpty)
          PageSliver(
            child: SliverToBoxAdapter(
              child: switch (answer) {
                AsyncError(:final error, isLoading: false) => ErrorState(
                  error: error,
                  onRetry: () => askForPastOrders(ref, only(day!)),
                ),
                AsyncData() => _Nothing(
                  view,
                  typed: _typed,
                  onClear: _clear,
                  onAll: () => ref.read(orderViewProvider.notifier).show(OrderView.all),
                ),
                _ => const SkeletonList(4),
              },
            ),
          )
        else
          _FadeIn(
            key: ValueKey((view, day)),
            sliver: PageSliver(
              child: SliverList.builder(
                itemCount: rows.length,
                findChildIndexCallback: (key) => places[(key as ValueKey<String>).value],
                itemBuilder: (context, i) => switch (rows[i]) {
                  final Order o => _OrderRow(
                    o,
                    key: ValueKey(o.id),
                    now: now,
                    fresh: !_known.contains(o.id) && now.difference(o.createdAt).inMinutes < 10,
                    onShown: () => _known.add(o.id),
                  ),
                  final row => _DayHead(row as OrderDay, view: view, now: now, alone: day != null),
                },
              ),
            ),
          ),
        if (day == null) const PageSliver(top: 0, child: SliverToBoxAdapter(child: _Older())),
      ],
    );
  }
}

/// Another selection comes in softly, so it is clear that the list has changed.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.sliver});

  final Widget sliver;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(begin: 0.0, end: 1.0),
    duration: Motion.reduced(context) ? Duration.zero : Motion.base,
    curve: Motion.out,
    builder: (context, t, child) => SliverOpacity(opacity: t, sliver: child),
    child: sliver,
  );
}

/// How many orders a day had, and what they add up to.
class _DayHead extends StatelessWidget {
  const _DayHead(this.day, {required this.view, required this.now, required this.alone});

  final OrderDay day;
  final OrderView view;
  final DateTime now;

  /// Whether it is the only day of the list. Then the bar above says which one it is.
  final bool alone;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(4, Gap.l, 4, Gap.m),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: alone
                ? Text(count(day.orders.length, 'order'), style: context.text.titleMedium)
                : Text.rich(
                    TextSpan(
                      text: dayLabel(day.day, now),
                      children: [
                        TextSpan(
                          text: '   ${count(day.orders.length, 'order')}',
                          style: context.text.bodySmall,
                        ),
                      ],
                    ),
                    style: context.text.titleMedium,
                  ),
          ),
          const SizedBox(width: Gap.m),
          RollingMoney(
            value: view == OrderView.all ? whole(day.total) : day.total,
            style: numberStyle(18, weight: FontWeight.w700, color: context.pal.ink),
          ),
        ],
      ),
    ),
  );
}

/// One order. A new one makes room for itself first.
class _OrderRow extends StatefulWidget {
  const _OrderRow(
    this.order, {
    super.key,
    required this.now,
    required this.fresh,
    required this.onShown,
  });

  final Order order;
  final DateTime now;
  final bool fresh;
  final VoidCallback onShown;

  @override
  State<_OrderRow> createState() => _OrderRowState();
}

class _OrderRowState extends State<_OrderRow> {
  late bool _open = !widget.fresh;

  @override
  void initState() {
    super.initState();
    if (_open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _open = true);
      widget.onShown();
    });
  }

  @override
  Widget build(BuildContext context) => Unfold(
    child: !_open
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: Gap.m),
            child: OrderTile(
              order: widget.order,
              now: widget.now,
              showCustomer: true,
              footer: _news(context),
              onTap: () => context
                  .push<void>(Paths.adminOrder(widget.order.id), extra: widget.order)
                  .ignore(),
            ),
          ),
  );

  /// What makes this order stand out.
  Widget? _news(BuildContext context) {
    final o = widget.order, now = widget.now;
    if (o.status.isFailed) {
      return o.cancelReason.isEmpty
          ? null
          : _line(Text(o.cancelReason, maxLines: 2, overflow: TextOverflow.ellipsis));
    }
    final late = o.status.isOpen && o.lateBy(now);
    if (!late && !o.refunded.isPositive) return null;
    return _line(
      Wrap(
        spacing: Gap.s,
        runSpacing: Gap.xs,
        children: [
          if (late)
            Tag(
              '${spanLabel(now.difference(o.slot!.end))} late',
              tone: Tone.bad,
              icon: Icons.schedule_rounded,
            ),
          if (o.refunded.isPositive) Tag('${o.refunded} refunded'),
        ],
      ),
    );
  }

  /// In line with the words of the tile, which begin after its picture.
  Widget _line(Widget child) => Container(
    alignment: AlignmentDirectional.centerStart,
    padding: EdgeInsetsDirectional.only(start: context.roomy ? 70 : 0),
    child: child,
  );
}

/// The end of the list: the way to orders that are not on this phone any more.
class _Older extends ConsumerWidget {
  const _Older();

  @override
  Widget build(BuildContext context, WidgetRef ref) => !ref.watch(hasOlderOrdersProvider)
      ? const SizedBox(width: double.infinity)
      : Padding(
          padding: const EdgeInsets.only(top: Gap.l),
          child: CapsuleButton(
            label: 'Show older orders',
            tone: ButtonTone.soft,
            icon: Icons.history_rounded,
            onPressed: ref.read(olderOrdersProvider.notifier).more,
          ),
        );
}

/// An empty list. A search that found nothing goes on in all orders.
class _Nothing extends StatelessWidget {
  const _Nothing(this.view, {required this.typed, required this.onClear, required this.onAll});

  final OrderView view;
  final String typed;
  final VoidCallback onClear, onAll;

  @override
  Widget build(BuildContext context) {
    final searching = typed.isNotEmpty, narrow = view != OrderView.all;
    return EmptyState(
      art: Spot(
        searching
            ? SpotKind.search
            : view == OrderView.late || view == OrderView.open
            ? SpotKind.allDone
            : SpotKind.orders,
      ),
      title: switch (view) {
        _ when searching => 'No results',
        OrderView.all => 'No orders',
        OrderView.open => 'No open orders',
        OrderView.late => 'No late orders',
        OrderView.cancelled => 'No cancelled orders',
        OrderView.refunded => 'No refunds',
        OrderView.counter => 'No counter sales',
      },
      body: !searching
          ? null
          : narrow
          ? 'Searched ${view.label.toLowerCase()} orders only'
          : 'Try a name, phone number or product',
      action: !searching
          ? null
          : narrow
          ? 'Search all orders'
          : 'Clear search',
      onAction: narrow ? onAll : onClear,
    );
  }
}
