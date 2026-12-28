import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/tick_mark.dart';
import '../../staff/cautions.dart' show NoticePanel;
import '../../staff/clearing.dart' show BatchKey;
import '../../staff/large_text.dart';
import '../../staff/order_steps.dart' show firstNameOf;
import '../../staff/shelves.dart';
import '../recalls.dart';
import 'batch_sheets.dart';
import 'into_view.dart';
import 'recall_form.dart';

// The sheets for a batch that its maker calls back: choosing the batch, and going through everybody
// who got packs of it.

// ── Any batch of a product ──────────────────────────────────────────────────

/// Calls back a batch of a product by its number, also one that is sold out: whoever bought it
/// still has to hear of it.
Future<void> recallAny(BuildContext context, String productId) =>
    showAppSheet<void>(context, title: 'Recall a batch', builder: (_) => _AnyBatch(productId));

class _AnyBatch extends ConsumerStatefulWidget {
  const _AnyBatch(this.productId);

  final String productId;

  @override
  ConsumerState<_AnyBatch> createState() => _AnyBatchState();
}

class _AnyBatchState extends ConsumerState<_AnyBatch> {
  final _number = TextEditingController();

  /// The number that the form below is about.
  String _asked = '';
  Timer? _pause;

  @override
  void dispose() {
    _pause?.cancel();
    _number.dispose();
    super.dispose();
  }

  /// Half a number is nobody's, so what is typed is only looked up after a pause.
  void _look(List<StockBatch> shelf) {
    _pause?.cancel();
    final typed = _number.text.trim();
    void ask() => setState(() => _asked = typed);
    if (typed.isEmpty || shelf.any((b) => b.batchNo == typed)) return ask();
    setState(() {});
    _pause = Timer(const Duration(milliseconds: 500), ask);
  }

  @override
  Widget build(BuildContext context) {
    final product = ref.watch(onShelfProvider(widget.productId));
    if (product == null) return const Text('This product is no longer here.');
    final shelf = product.inSellingOrder;
    final again = product.calledBack.any((b) => b.batchNo == _asked);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BatchNumberField(
          number: _number,
          batches: shelf,
          problem: again ? 'This batch is recalled already.' : null,
          onChanged: () => _look(shelf),
        ),
        Unfold(
          child: _asked.isEmpty || again
              ? null
              : Padding(
                  key: const ValueKey('form'),
                  padding: const EdgeInsets.only(top: Gap.l),
                  child: RecallForm(product: product, batchNo: _asked),
                ),
        ),
      ],
    );
  }
}

// ── On the product's page ───────────────────────────────────────────────────

/// A batch that was called back, with the one thing to do next about it. Opens what is left to
/// do.
class RecalledBatch extends ConsumerWidget {
  const RecalledBatch({super.key, required this.product, required this.batch});

  final Product product;
  final StockBatch batch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, recall = batch.recalled!;
    final key = (productId: product.id, batchNo: batch.batchNo);
    final buyers = ref.watch(batchBuyersProvider(key)).value ?? const [];
    final toTell = buyers.where((b) => b.canHear(recall) && b.toldBy(recall) != Told.yes).length;
    final aside = batch.qty == 0 ? null : 'put ${count(batch.qty, 'pack')} aside';
    final tell = toTell == 0 ? null : 'tell ${count(toTell, 'person', 'people')}';
    final toDo = [?aside, ?tell];
    final done = toDo.isEmpty, words = joinWords(toDo);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: done ? pal.surface : pal.badSoft,
        borderRadius: Corner.medium,
      ),
      child: Pressable(
        onTap: () => openRecall(context, key),
        hint: 'Opens what is left to do',
        depth: 0.985,
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(batch.batchNo, style: context.text.titleMedium),
                        _Stamp(
                          fresh: ref.watch(clockProvider)().difference(recall.at) < _new,
                          child: Tag(
                            'Recalled',
                            icon: Icons.front_hand_rounded,
                            color: done ? pal.sunken : pal.bad,
                            ink: done ? pal.muted : pal.surface,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      recall.reason,
                      style: context.text.bodySmall!.copyWith(color: done ? pal.muted : pal.ink),
                    ),
                    Text(
                      done
                          ? 'Nothing left to do'
                          : '${words[0].toUpperCase()}${words.substring(1)}',
                      style: context.text.titleSmall!.copyWith(color: done ? pal.muted : pal.bad),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Gap.s),
              Icon(Icons.chevron_right_rounded, color: pal.muted, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  /// How long after the recall it still counts as something that has just happened.
  static const _new = Duration(seconds: 5);
}

/// The red word comes down on the batch, once the sheet that asked for it is out of the way.
class _Stamp extends StatefulWidget {
  const _Stamp({required this.fresh, required this.child});

  final bool fresh;
  final Widget child;

  @override
  State<_Stamp> createState() => _StampState();
}

class _StampState extends State<_Stamp> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
    value: widget.fresh ? 0 : 1,
  );

  static const _falls = Interval(0.55, 1, curve: Curves.easeInCubic);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_run.value == 1 || _run.isAnimating) return;
    // A recalled batch goes to the top of the list, which may lie above the edge of the screen.
    comeIntoView(context, heading: true).ignore();
    if (Motion.reduced(context)) {
      _run.value = 1;
    } else {
      _run.forward().then((_) => Haptics.snap()).ignore();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _run,
    builder: (context, child) {
      final t = _falls.transform(_run.value);
      return Opacity(
        opacity: (t * 3).clamp(0, 1),
        child: Transform.scale(scale: 1 + (1 - t) * 0.9, child: child),
      );
    },
    child: Semantics(liveRegion: widget.fresh, child: widget.child),
  );
}

// ── What is left to do ──────────────────────────────────────────────────────

/// Opens a recalled batch: put the packs aside, and see to it that everybody who has some knows.
Future<void> openRecall(BuildContext context, BatchKey batch) => showAppSheet<void>(
  context,
  title: 'Batch ${batch.batchNo}',
  tall: true,
  padding: EdgeInsets.zero,
  builder: (_) => _RecallSheet(batch),
);

class _RecallSheet extends ConsumerStatefulWidget {
  const _RecallSheet(this.batch);

  final BatchKey batch;

  @override
  ConsumerState<_RecallSheet> createState() => _RecallSheetState();
}

class _RecallSheetState extends ConsumerState<_RecallSheet> {
  /// What was just ticked, until the shop's records say the same.
  final _taps = <String, bool>{};

  /// People keep their place while somebody works through them, whatever is ticked.
  final _places = <String, int>{};

  /// Whether those who left no number are on show.
  bool _strangers = false;

  /// Whom the shop spoke to about a recall that was then taken back. Null before that.
  List<Buyer>? _misled;
  final _calledAgain = <String>{};

  BatchKey get _key => widget.batch;

  Future<void> _tick(Buyer buyer, Recall recall, bool on) async {
    setState(() => _taps[buyer.id] = on);
    final api = ref.read(apiProvider);
    await attempt(context, () async {
      if (on) {
        await api.setTold(_key.productId, _key.batchNo, buyer.times.first.orderId, true);
      } else {
        for (final order in buyer.tickedIn(recall)) {
          await api.setTold(_key.productId, _key.batchNo, order, false);
        }
      }
      // The records are being read again. Until then the tap counts.
      if (mounted) await ref.read(batchBuyersProvider(_key).future);
    });
    if (mounted) setState(() => _taps.remove(buyer.id));
  }

  Future<void> _sentBack(int packs) async {
    final api = ref.read(apiProvider);
    await api.adjustStock(_key.productId, _key.batchNo, 0, 'Sent back');
    if (!mounted) return;
    Toast.show(
      context,
      '${count(packs, 'pack')} sent back',
      icon: Icons.local_shipping_rounded,
      action: 'Undo',
      onAction: () => attempt(
        context,
        () => api.adjustStock(_key.productId, _key.batchNo, packs, 'Not sent back after all'),
      ),
    );
  }

  Future<void> _takeBack(Recall recall, List<Buyer> buyers) async {
    final sure = await askFirst(
      context,
      title: 'Is ${_key.batchNo} fine after all?',
      body:
          'The packs go on sale again, and the app tells everybody it warned that it was a '
          'mistake.',
      confirm: 'Yes, it was a mistake',
      cancel: 'No, keep it recalled',
    );
    if (!sure || !mounted) return;
    final went = await attempt(
      context,
      () => ref.read(apiProvider).undoRecall(_key.productId, _key.batchNo),
    );
    if (!went || !mounted) return;
    final spoken = [...buyers.where((b) => b.tickedIn(recall).isNotEmpty)];
    if (spoken.isNotEmpty) return setState(() => _misled = spoken);
    popIfOnTop(context);
    Toast.show(context, 'Batch ${_key.batchNo} is not recalled any more', tone: Tone.good);
  }

  List<Buyer> _inPlace(List<Buyer> buyers) {
    for (final b in buyers) {
      _places.putIfAbsent(b.id, () => _places.length);
    }
    return [...buyers]..sort((a, b) => _places[a.id]! - _places[b.id]!);
  }

  @override
  Widget build(BuildContext context) {
    final product = ref.watch(onShelfProvider(_key.productId));
    final batch = product?.batches.where((b) => b.batchNo == _key.batchNo).firstOrNull;
    if (_misled case final people?) return _again(people);
    final recall = batch?.recalled;
    if (recall == null) {
      return ListView(
        padding: _edge,
        children: const [Text('This batch is not recalled any more.')],
      );
    }
    final now = ref.watch(clockProvider)();
    final answer = ref.watch(batchBuyersProvider(_key));
    final buyers = _inPlace(answer.value ?? const []);
    bool knows(Buyer b) => _taps[b.id] ?? b.toldBy(recall) == Told.yes;
    final toTell = buyers.where((b) => b.canHear(recall) && !knows(b)).length;
    final strangers = [...buyers.where((b) => b.phone.isEmpty)];
    Widget row(Buyer b) => _Person(
      b,
      now: now,
      knows: knows(b),
      // Whoever has read it knows, whatever is ticked here.
      read: b.toldBy(recall) == Told.yes && b.tickedIn(recall).isEmpty && _taps[b.id] != true,
      state: b.toldBy(recall).label,
      hasMail: b.toldBy(recall) == Told.sent,
      onTick: (on) => _tick(b, recall, on),
    );
    return ListView(
      padding: _edge,
      children: [
        NoticePanel(
          icon: Icons.front_hand_rounded,
          title: 'Recalled ${midSentence(dayTimeLabel(recall.at, now))}',
          text: recall.reason,
          tone: Tone.bad,
        ),
        Unfold(
          child: batch!.qty == 0
              ? null
              : _Aside(batch.qty, onGone: () => _sentBack(batch.qty), key: const ValueKey('aside')),
        ),
        for (final o in ref.watch(openOrdersProvider))
          if (o.packsOf(_key.productId, _key.batchNo).any((b) => b.recalled)) _InABag(o),
        const SizedBox(height: Gap.l),
        switch (answer) {
          AsyncValue(hasValue: true) => _HowMany(toTell: toTell, people: buyers.length),
          AsyncValue(hasError: true, isLoading: false, :final error?) => ErrorState(
            error: error,
            onRetry: () => ref.invalidate(batchBuyersProvider(_key)),
          ),
          _ => const SkeletonList(3),
        },
        for (final b in buyers)
          if (b.phone.isNotEmpty) row(b),
        if (strangers.isNotEmpty) ...[
          _Strangers(
            strangers.length,
            open: _strangers,
            onTap: () => setState(() => _strangers = !_strangers),
          ),
          Unfold(
            child: !_strangers
                ? null
                : Column(key: const ValueKey('strangers'), children: [...strangers.map(row)]),
          ),
        ],
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: 'It was a mistake',
          tone: ButtonTone.soft,
          celebrate: false,
          onPressed: () => _takeBack(recall, buyers),
        ),
      ],
    );
  }

  /// The app has told whoever uses it. The others heard it on the phone, and nobody but the
  /// person who called them can set that right.
  Widget _again(List<Buyer> people) => ListView(
    padding: _edge,
    children: [
      NoticePanel(
        icon: Icons.phone_callback_rounded,
        title: 'It is not recalled any more',
        text:
            'You told ${people.length == 1 ? 'one person' : 'these ${people.length} people'} not '
            'to use it. Call them again.',
        tone: Tone.plain,
      ),
      const SizedBox(height: Gap.s),
      for (final b in people)
        _Person(
          b,
          now: ref.watch(clockProvider)(),
          knows: _calledAgain.contains(b.id),
          read: false,
          state: 'Thinks it is recalled',
          onTick: (on) => setState(() => on ? _calledAgain.add(b.id) : _calledAgain.remove(b.id)),
        ),
      const SizedBox(height: Gap.xl),
      CapsuleButton(label: 'Done', celebrate: false, onPressed: () => Navigator.pop(context)),
    ],
  );

  static const _edge = EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.xl);
}

/// The packs that lie on the shelf, until they are out of the house.
class _Aside extends StatelessWidget {
  const _Aside(this.packs, {super.key, required this.onGone});

  final int packs;
  final Future<void> Function() onGone;

  @override
  Widget build(BuildContext context) {
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Put ${count(packs, 'pack')} aside', style: context.text.titleMedium),
        Text('Nobody can buy them any more.', style: context.text.bodySmall),
      ],
    );
    final gone = CapsuleButton(
      label: 'Sent back',
      small: true,
      tone: ButtonTone.soft,
      expand: isLargeText(context),
      celebrate: false,
      onPressed: onGone,
    );
    return Padding(
      padding: const EdgeInsets.only(top: Gap.l),
      child: isLargeText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.m,
              children: [words, gone],
            )
          : Row(
              spacing: Gap.m,
              children: [
                Expanded(child: words),
                gone,
              ],
            ),
    );
  }
}

/// An order that has some of the packs and is still in the house, or on its way back to it.
class _InABag extends ConsumerWidget {
  const _InABag(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = order.status.index >= OrderStatus.pickedUp.index;
    final path = Paths.orderFor(ref.watch(sessionProvider)!.role, order.id);
    return Padding(
      padding: const EdgeInsets.only(top: Gap.m),
      child: Pressable(
        onTap: () {
          final router = GoRouter.of(context);
          Navigator.pop(context);
          router.push<void>(path).ignore();
        },
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${order.number} has ${left ? 'some' : 'some of them'}',
                    style: context.text.titleMedium,
                  ),
                  Text(
                    left
                        ? '${firstNameOf(order.rider?.name ?? '', unknown: 'The rider')} brings '
                              'it back.'
                        : 'Swap them before it leaves.',
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: context.pal.muted, size: 22),
          ],
        ),
      ),
    );
  }
}

/// How many people still have to hear of it: the number to bring down to nothing.
class _HowMany extends StatelessWidget {
  const _HowMany({required this.toTell, required this.people});

  final int toTell, people;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, done = toTell == 0;
    final words = switch ((people, toTell)) {
      (0, _) => 'Nobody has got it',
      (_, 0) => 'Everybody you can reach knows',
      (_, 1) => 'person does not know yet',
      _ => 'people do not know yet',
    };
    return MergeSemantics(
      child: Row(
        spacing: 14,
        children: [
          Swap(
            child: done
                ? const TickMark(true, size: 44, key: ValueKey('done'))
                : MediaQuery.withClampedTextScaling(
                    key: const ValueKey('many'),
                    maxScaleFactor: 1.3,
                    child: RollingNumber(
                      value: toTell,
                      style: numberStyle(44, color: pal.bad),
                    ),
                  ),
          ),
          Expanded(
            child: Swap(
              alignment: Alignment.centerLeft,
              child: Text(words, key: ValueKey(words), style: context.text.titleLarge),
            ),
          ),
        ],
      ),
    );
  }
}

/// People whom nobody can call. They stay folded away, because there is nothing to do about them
/// until one of them comes in.
class _Strangers extends StatelessWidget {
  const _Strangers(this.many, {required this.open, required this.onTap});

  final int many;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      expanded: open,
      child: Pressable(
        onTap: onTap,
        depth: 0.985,
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$many left no number', style: context.text.titleMedium),
                    Text(
                      many == 1 ? 'Tell them when they come in.' : 'Tell them when one comes in.',
                      style: context.text.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Gap.m),
              FoldArrow(open: open),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Somebody who was handed packs of it: one tap to call them, and one to tick them off.
class _Person extends StatelessWidget {
  const _Person(
    this.buyer, {
    required this.now,
    required this.knows,
    required this.read,
    required this.state,
    this.hasMail = false,
    required this.onTick,
  });

  final Buyer buyer;
  final DateTime now;
  final bool knows;

  /// They have read it in their app, so there is nothing to tick.
  final bool read;

  /// What they know so far.
  final String state;

  /// A message waits in their app, so whoever has none is called first.
  final bool hasMail;
  final ValueChanged<bool> onTick;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, last = buyer.times.first, waits = hasMail && !knows;
    final ink = knows
        ? pal.good
        : waits
        ? pal.warn
        : pal.bad;
    final said = switch ((knows, read)) {
      (_, true) => 'Has read our message',
      (true, _) => Told.yes.label,
      _ => state,
    };
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(buyer.name, style: context.text.titleMedium),
        Text(
          '${count(buyer.packs, 'pack')}, ${midSentence(dayLabel(last.at, now))}, ${last.number}',
          style: context.text.bodySmall,
        ),
        Swap(
          duration: Motion.quick,
          alignment: Alignment.centerLeft,
          child: Row(
            key: ValueKey(said),
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (waits) Icon(Icons.mark_email_unread_rounded, size: 16, color: ink),
              Flexible(
                child: Text(said, style: context.text.titleSmall!.copyWith(color: ink)),
              ),
            ],
          ),
        ),
      ],
    );
    final tick = MergeSemantics(
      child: Semantics(
        checked: knows,
        child: Pressable(
          onTap: read ? null : () => onTick(!knows),
          depth: 0.985,
          shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              spacing: 14,
              children: [
                TickMark(knows),
                Expanded(child: words),
              ],
            ),
          ),
        ),
      ),
    );
    if (buyer.phone.isEmpty) return tick;
    void call() => Launch.call(context, buyer.phone).ignore();
    if (isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tick,
          CapsuleButton(
            label: 'Call',
            icon: Icons.call_rounded,
            small: true,
            tone: ButtonTone.soft,
            onPressed: call,
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: tick),
        const SizedBox(width: Gap.s),
        RoundButton(icon: Icons.call_rounded, label: 'Call ${buyer.name}', onTap: call),
      ],
    );
  }
}
