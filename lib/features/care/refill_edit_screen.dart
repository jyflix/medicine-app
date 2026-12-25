import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/form_parts.dart';
import '../common/leave_guard.dart';
import '../common/pickers.dart';
import 'doses.dart';
import 'widgets/basket_button.dart';
import 'widgets/care_row.dart';
import 'widgets/care_sections.dart';
import 'widgets/coming_dates.dart';
import 'widgets/living_panel.dart';
import 'widgets/removals.dart';

/// A basket that is needed again and again: what is in it and how often. The app reminds and
/// fills the basket, and the person orders.
class RefillEditScreen extends ConsumerWidget {
  const RefillEditScreen({super.key, this.id});

  /// Null for a new plan.
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider), id = this.id;
    if (me == null) return const AppPage(title: 'Refill plan');
    if (id != null) {
      final plan = ref.watch(refillsProvider).where((p) => p.id == id).firstOrNull;
      if (plan != null) return _Editor(plan, key: ValueKey(id));
      return GonePage(
        title: 'Refill plan',
        what: 'This plan',
        back: 'Go to Care',
        onBack: () => context.canPop() ? context.pop() : context.go(Paths.customerCare),
      );
    }
    final now = ref.watch(clockProvider)(), today = dayOf(now);
    return _Editor(
      RefillPlan(
        id: '',
        userId: me.id,
        title: '',
        items: const [],
        nextOn: DateTime(today.year, today.month, today.day + 30),
        createdAt: now,
      ),
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor(this.start, {super.key});

  final RefillPlan start;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  late RefillPlan _draft = widget.start;
  late final _title = TextEditingController(text: _draft.title);
  bool _touched = false;

  /// Whether the next date was chosen by hand, and no longer follows from the days between.
  late bool _dated = !_isNew;

  /// The last basket was bought on this day, so the days count from there.
  late DateTime _since = dayOf(ref.read(clockProvider)());

  static const _usual = [15, 30, 60, 90];

  bool get _isNew => widget.start.id.isEmpty;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _change(RefillPlan next) => setState(() {
    _draft = next;
    _touched = true;
  });

  /// The date that follows from the days between. A plan can only start from tomorrow on.
  DateTime _follow(int every) {
    final today = dayOf(ref.read(clockProvider)());
    final next = DateTime(_since.year, _since.month, _since.day + every);
    return next.isAfter(today) ? next : DateTime(today.year, today.month, today.day + 1);
  }

  void _every(int days) =>
      _change(_draft.copyWith(everyDays: days, nextOn: _dated ? null : _follow(days)));

  void _startFrom(Order order, List<CartItem> items) {
    Haptics.tick();
    _since = dayOf(order.createdAt);
    _change(_draft.copyWith(items: items, nextOn: _dated ? null : _follow(_draft.everyDays)));
  }

  Future<void> _choose() async {
    final items = await pickProducts(
      context,
      start: _draft.items,
      title: 'What do you need each time?',
    );
    if (items != null && mounted) _change(_draft.copyWith(items: items));
  }

  Future<void> _otherDays() async {
    final days = await showAppSheet<int>(
      context,
      title: 'Every how many days?',
      builder: (_) => _DaysSheet(_draft.everyDays),
    );
    if (days != null && mounted) _every(days);
  }

  Future<void> _pickNext() async {
    final today = dayOf(ref.read(clockProvider)());
    final day = await pickDay(
      context,
      start: _draft.nextOn,
      first: today,
      last: DateTime(today.year + 1, today.month, today.day - 1),
    );
    if (day == null || !mounted) return;
    _dated = true;
    _change(_draft.copyWith(nextOn: day));
  }

  Future<void> _save() async {
    final saved = await ref
        .read(apiProvider)
        .saveRefill(_draft.copyWith(title: _title.text.trim()));
    if (!mounted) return;
    final when = _whenNext(saved.nextOn, ref.read(clockProvider)());
    await sayWhatIsNext(
      context,
      ref,
      first: _isNew,
      next: saved.active ? 'Saved. We remind you $when.' : 'Saved and paused',
    );
    if (!mounted) return;
    setState(() => _touched = false);
    _leave();
  }

  static String _whenNext(DateTime day, DateTime now) => switch (daysBetween(now, day)) {
    0 => 'today',
    1 => 'tomorrow',
    _ => 'on ${dayTitle(day, now)}',
  };

  void _leave() => context.canPop() ? context.pop() : context.go(Paths.customerCare);

  void _delete() {
    final api = ref.read(apiProvider), id = widget.start.id;
    deleteWithUndo(
      context,
      ref,
      id: id,
      said: '${widget.start.title} deleted',
      delete: () => api.deleteRefill(id),
    );
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)(), empty = _draft.items.isEmpty;
    return LeaveGuard(
      fields: [_title],
      dirty: () => _touched || _title.text != widget.start.title,
      child: Form(
        key: _form,
        child: AppPage(
          title: _isNew ? 'New refill plan' : 'Refill plan',
          actions: [if (!_isNew) const BasketButton()],
          // The next step is always the button at the bottom.
          bottom: Swap(
            child: empty
                ? CapsuleButton(
                    key: const ValueKey('choose'),
                    label: 'Choose products',
                    icon: Icons.add_rounded,
                    onPressed: () => _choose().ignore(),
                  )
                : CapsuleButton(
                    key: const ValueKey('save'),
                    label: 'Save plan',
                    celebrate: false,
                    onPressed: _save,
                  ),
          ),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  container: true,
                  child: Text(
                    'On the day we remind you and fill your basket. '
                    'Nothing is ordered until you do it.',
                    style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                  ),
                ),
                const SizedBox(height: Gap.xl),
                Swap(
                  alignment: Alignment.topCenter,
                  child: empty
                      ? _StartFrom(key: const ValueKey('orders'), onChosen: _startFrom)
                      : _Contents(
                          key: const ValueKey('items'),
                          items: _draft.items,
                          onChanged: (items) => _change(_draft.copyWith(items: items)),
                          onAdd: _choose,
                        ),
                ),
                if (!_isNew && !empty) ...[
                  const SizedBox(height: Gap.m),
                  Builder(
                    builder: (context) => CapsuleButton(
                      label: 'Add all to basket now',
                      icon: Icons.shopping_basket_outlined,
                      tone: ButtonTone.soft,
                      onPressed: () => fillBasket(context, ref, _draft.items).ignore(),
                    ),
                  ),
                ],
                Ask(
                  'Repeat every',
                  child: ChoiceChips<int?>(
                    wraps: true,
                    value: _draft.everyDays,
                    onChanged: (days) => days == null ? _otherDays().ignore() : _every(days),
                    options: [
                      for (final d in {..._usual, _draft.everyDays}.toList()..sort())
                        Choice(d, count(d, 'day')),
                      const Choice(null, 'Other', icon: Icons.edit_rounded),
                    ],
                  ),
                ),
                Ask(
                  'When?',
                  child: ComingDates(
                    next: _draft.nextOn,
                    every: _draft.everyDays,
                    now: now,
                    onPick: _pickNext,
                  ),
                ),
                const SizedBox(height: Gap.xl),
                AppField(
                  label: 'Name of the plan',
                  hint: 'Regular medicines',
                  icon: Icons.label_outline_rounded,
                  controller: _title,
                  maxLength: 60,
                  capitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                ),
                if (!_isNew) ...[
                  const SizedBox(height: Gap.m),
                  PanelGroup(
                    children: [
                      SwitchRow(
                        icon: Icons.notifications_active_outlined,
                        title: 'Remind me',
                        subtitle: _draft.active ? 'On the day, in the morning.' : 'Paused',
                        value: _draft.active,
                        onChanged: (on) => _change(_draft.copyWith(active: on)),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gap.xl),
                  CapsuleButton(
                    label: 'Delete plan',
                    icon: Icons.delete_outline_rounded,
                    tone: ButtonTone.danger,
                    onPressed: _delete,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Past orders to begin with: the same basket again is what most plans are.
class _StartFrom extends ConsumerWidget {
  const _StartFrom({super.key, required this.onChosen});

  final void Function(Order order, List<CartItem> items) onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)(), orders = ref.watch(_baskets);
    if (orders.isEmpty) {
      return const PanelGroup(
        children: [
          PanelRow(
            icon: Icons.event_repeat_rounded,
            title: 'What do you buy every month?',
            subtitle: 'Choose the products once, and the next time takes one tap.',
          ),
        ],
      );
    }
    final longest = CareRow.longestWord(orders.map((entry) => entry.$1.summary));
    return Ask(
      'Start from a past order',
      top: 0,
      child: PanelGroup(
        children: [
          for (final (order, items) in orders)
            CareRow(
              picture: PackStack(items, size: 46),
              alike: longest,
              title: order.summary,
              subtitle: switch (dayLabel(order.createdAt, now)) {
                final day && ('Today' || 'Yesterday') => 'Ordered ${day.toLowerCase()}',
                final day => 'Ordered on $day',
              },
              onTap: () => onChosen(order, items),
            ),
        ],
      ),
    );
  }
}

/// The newest orders with something in them that is still sold, each basket once.
final _baskets = Provider.autoDispose<List<(Order, List<CartItem>)>>((ref) {
  final sold = {for (final p in ref.watch(productsProvider)) p.id: p}, seen = <String>{};
  return [
    for (final order in ref.watch(ordersProvider))
      if (!order.status.isFailed)
        if ([
              for (final line in order.lines)
                if (sold[line.productId] case final p?)
                  CartItem(productId: p.id, qty: line.qty.clamp(1, p.maxPerOrder)),
            ]
            case final items
            when items.isNotEmpty &&
                seen.add((items.map((i) => i.productId).toList()..sort()).join(' ')))
          (order, items),
  ].take(3).toList();
});

/// What is in the plan, and what it costs at the moment.
class _Contents extends ConsumerWidget {
  const _Contents({super.key, required this.items, required this.onChanged, required this.onAdd});

  final List<CartItem> items;
  final ValueChanged<List<CartItem>> onChanged;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final priced = [
      for (final i in items)
        if (ref.row(Col.products, i.productId) case final p?) (product: p, qty: i.qty),
    ];
    final total = priced.fold(Money.zero, (sum, i) => sum + i.product.price * i.qty);
    final longest = CareRow.longestWord(priced.map((i) => i.product.name));
    void set(String id, int qty) => onChanged([
      for (final i in items)
        if (i.productId != id) i else if (qty > 0) CartItem(productId: id, qty: qty),
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LivingPanel(
          rows: [
            for (final (:product, :qty) in priced)
              CareRow(
                key: ValueKey(product.id),
                picture: MedicineArt.product(product, size: 46),
                alike: longest,
                title: product.name,
                subtitle: product.active ? product.pack : 'Not sold any more',
                onTap: () => context.push<void>(Paths.product(product.id)).ignore(),
                room: 104,
                control: QuantityStepper(
                  small: true,
                  name: product.name,
                  value: qty,
                  max: product.roomBeside(priced),
                  onChanged: (qty) => set(product.id, qty),
                  onFull: () => Toast.show(context, product.limitBeside(priced), tone: Tone.warn),
                ),
              ),
            PanelRow(
              key: const ValueKey('more'),
              icon: Icons.add_rounded,
              title: 'Add more',
              onTap: onAdd,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, Gap.s, 18, 0),
          child: Semantics(
            container: true,
            child: Text(
              'About $total each time, at today\'s prices.',
              style: context.text.bodySmall,
            ),
          ),
        ),
      ],
    );
  }
}

/// Any number of days between two refills.
class _DaysSheet extends StatefulWidget {
  const _DaysSheet(this.days);

  final int days;

  @override
  State<_DaysSheet> createState() => _DaysSheetState();
}

class _DaysSheetState extends State<_DaysSheet> {
  static const _least = 7, _most = 180;

  late int _days = widget.days;

  void _set(int days) {
    if (days < _least || days > _most) return Haptics.error();
    Haptics.tick();
    setState(() => _days = days);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        liveRegion: true,
        label: count(_days, 'day'),
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            children: [
              RollingNumber(
                value: _days,
                style: numberStyle(56, weight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              Text('days', style: context.text.headlineSmall),
            ],
          ),
        ),
      ),
      const SizedBox(height: Gap.l),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final step in const [-7, -1, 1, 7])
            RoundButton(
              icon: switch (step) {
                -7 => Icons.keyboard_double_arrow_left_rounded,
                -1 => Icons.remove_rounded,
                1 => Icons.add_rounded,
                _ => Icons.keyboard_double_arrow_right_rounded,
              },
              label: step < 0 ? '${count(-step, 'day')} less' : '${count(step, 'day')} more',
              onTap: () => _set(_days + step),
            ),
        ],
      ),
      const SizedBox(height: Gap.xl),
      CapsuleButton(label: 'Every $_days days', onPressed: () => Navigator.pop(context, _days)),
    ],
  );
}
