import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/form_parts.dart' show FaultNote;
import '../../staff/cautions.dart' show NoticePanel;
import '../../staff/shelves.dart';
import 'cost_field.dart';
import 'count_field.dart';
import 'month_picker.dart';
import 'recall_form.dart';

// The sheets around one batch of a product: adding packs, counting those that are there, and
// correcting what they cost. The form for a batch stands here too, and other pages use it.

// ── A delivery ──────────────────────────────────────────────────────────────

/// Puts packs that arrived on the shelf: the batch and month that are printed on them, and
/// how many there are.
Future<void> addStock(BuildContext context, String productId) =>
    showAppSheet<void>(context, title: 'Add stock', builder: (_) => _AddStock(productId));

class _AddStock extends ConsumerStatefulWidget {
  const _AddStock(this.productId);

  final String productId;

  @override
  ConsumerState<_AddStock> createState() => _AddStockState();
}

class _AddStockState extends ConsumerState<_AddStock> {
  final _form = GlobalKey<FormState>();
  final _batch = BatchEntry();

  @override
  void initState() {
    super.initState();
    // It mostly costs what it cost the last time.
    _batch.cost = ref.read(onShelfProvider(widget.productId))?.lastCost;
  }

  @override
  void dispose() {
    _batch.dispose();
    super.dispose();
  }

  Future<void>? _save(Product product) {
    final batch = _batch.read(_form, product.batches);
    setState(() {});
    if (batch == null) return null;
    return _send(product, batch);
  }

  Future<void> _send(Product product, StockBatch batch) async {
    await ref.read(apiProvider).addStock(product.id, batch);
    if (!mounted) return;
    popIfOnTop(context);
    Toast.show(context, '${packs(batch.qty)} added', tone: Tone.good);
  }

  @override
  Widget build(BuildContext context) {
    final product = ref.watch(onShelfProvider(widget.productId));
    if (product == null) return const Text('Product not found');
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BatchForm(
            entry: _batch,
            shelf: product.inSellingOrder,
            recalled: product.calledBack,
            price: product.price,
            gstPercent: product.gstPercent,
            now: ref.watch(clockProvider)(),
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: _batch.qty == 0 ? 'Add stock' : 'Add ${packs(_batch.qty)}',
            celebrate: false,
            onPressed: () => _save(product),
          ),
        ],
      ),
    );
  }
}

/// What has been filled in about a batch so far.
final class BatchEntry {
  final number = TextEditingController();

  /// The last day of the month that is printed on the pack. Null until somebody has said it.
  DateTime? expiry;
  int qty = 0;

  /// What a pack cost the shop. Null when nobody wrote it down, which is fine.
  Money? cost;

  /// Somebody tried to save it, so what is missing may be pointed out.
  bool checked = false;

  bool get isEmpty => number.text.trim().isEmpty && expiry == null && qty == 0 && cost == null;

  void dispose() => number.dispose();

  /// The batch on [shelf] that these packs join. One number has one expiry date.
  StockBatch? twinOn(List<StockBatch> shelf) {
    final typed = number.text.trim().toUpperCase();
    return shelf.where((b) => b.batchNo.toUpperCase() == typed).firstOrNull;
  }

  /// The batch, or null when something is missing. Then the [form] says what.
  StockBatch? read(GlobalKey<FormState> form, List<StockBatch> shelf) {
    checked = true;
    final fine = checkForm(form);
    final ends = twinOn(shelf)?.expiry ?? expiry;
    if (!fine || ends == null || qty == 0) {
      if (fine) Haptics.error();
      return null;
    }
    return StockBatch(
      batchNo: number.text.trim().toUpperCase(),
      expiry: ends,
      qty: qty,
      cost: cost,
    );
  }
}

/// The three things to know about a batch, and what a pack of it cost.
class BatchForm extends StatelessWidget {
  const BatchForm({
    super.key,
    required this.entry,
    required this.shelf,
    this.recalled = const [],
    required this.price,
    required this.gstPercent,
    required this.now,
    required this.onChanged,
  });

  final BatchEntry entry;

  /// What is there already.
  final List<StockBatch> shelf;

  /// Batches that nothing may be added to.
  final List<StockBatch> recalled;

  /// What the packs will sell for.
  final Money price;
  final int gstPercent;
  final DateTime now;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final twin = entry.twinOn(shelf);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BatchNumberField(
          number: entry.number,
          batches: [...shelf.where((b) => !b.expiredOn(now))],
          problem: entry.twinOn(recalled) == null
              ? null
              : 'Batch recalled. Do not sell these packs.',
          onChanged: onChanged,
        ),
        const SizedBox(height: Gap.l),
        Unfold(
          child: twin != null
              ? _Joins(twin, now, key: const ValueKey('joins'))
              : Column(
                  key: const ValueKey('expiry'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Expiry', style: context.text.titleMedium),
                    const SizedBox(height: Gap.xs),
                    MonthPicker(
                      value: entry.expiry,
                      now: now,
                      onChanged: (last) {
                        Haptics.tick();
                        entry.expiry = last;
                        onChanged();
                      },
                    ),
                    _Missing(
                      entry.checked && entry.expiry == null ? 'Choose the expiry month' : null,
                    ),
                  ],
                ),
        ),
        const SizedBox(height: Gap.xl),
        Text('Packs', style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        CountField(
          label: 'Packs',
          value: entry.qty,
          onChanged: (qty) {
            entry.qty = qty;
            onChanged();
          },
        ),
        _Missing(entry.checked && entry.qty == 0 ? 'Enter the number of packs' : null),
        const SizedBox(height: Gap.xl),
        CostField(
          cost: entry.cost,
          price: price,
          gstPercent: gstPercent,
          onChanged: (cost) {
            entry.cost = cost;
            onChanged();
          },
        ),
      ],
    );
  }
}

/// The number of a batch, the way it is printed on the pack, with those that are there already
/// to choose from.
class BatchNumberField extends StatelessWidget {
  const BatchNumberField({
    super.key,
    required this.number,
    required this.batches,
    this.problem,
    required this.onChanged,
  });

  final TextEditingController number;
  final List<StockBatch> batches;

  /// What is wrong with the number that stands there now.
  final String? problem;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final typed = number.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          controller: number,
          label: 'Batch number',
          icon: Icons.tag_rounded,
          capitalization: TextCapitalization.characters,
          keyboardType: TextInputType.visiblePassword,
          inputFormatters: const [UpperCase()],
          maxLength: 40,
          textInputAction: TextInputAction.done,
          error: problem,
          onChanged: (_) => onChanged(),
          validator: (typed) => typed!.trim().isEmpty ? 'Enter the batch number' : null,
        ),
        if (batches.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Gap.s),
            child: ChoiceChips<String>(
              value: batches.where((b) => b.batchNo.toUpperCase() == typed).firstOrNull?.batchNo,
              onChanged: (no) {
                number.text = no;
                onChanged();
              },
              options: [for (final b in batches) Choice(b.batchNo, b.batchNo)],
            ),
          ),
      ],
    );
  }
}

/// Says that the packs go to others with the same number.
class _Joins extends StatelessWidget {
  const _Joins(this.batch, this.now, {super.key});

  final StockBatch batch;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final bad = batch.expiredOn(now);
    return Row(
      children: [
        Icon(
          bad ? Icons.event_busy_rounded : Icons.event_available_rounded,
          color: bad ? context.pal.bad : context.pal.good,
        ),
        const SizedBox(width: Gap.m),
        Expanded(
          child: Text(
            bad
                ? 'Expired ${monthLabel(batch.expiry)}. Cannot be sold.'
                : '${batch.qty} in stock, expires ${monthLabel(batch.expiry)}',
            style: context.text.titleSmall,
          ),
        ),
      ],
    );
  }
}

/// What still has to be chosen, under a choice that is no text field.
class _Missing extends StatelessWidget {
  const _Missing(this.words);

  final String? words;

  @override
  Widget build(BuildContext context) =>
      Unfold(child: words == null ? null : FaultNote(words!, key: const ValueKey('missing')));
}

/// Batch numbers are kept in capitals, so they are typed that way too.
class UpperCase extends TextInputFormatter {
  const UpperCase();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}

// ── Counting ────────────────────────────────────────────────────────────────

/// Why a count changed, as it is written into the shop's log.
enum CountReason {
  counted('Counted', Icons.fact_check_outlined),
  damaged('Damaged', Icons.broken_image_outlined),
  expired('Expired', Icons.event_busy_outlined),
  returned('Returned', Icons.keyboard_return_rounded),

  /// Then the count does not matter: none of it is sold any more.
  recalled('Recalled', Icons.front_hand_outlined);

  const CountReason(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Corrects how many of a batch are there.
Future<void> countBatch(BuildContext context, String productId, String batchNo) =>
    showAppSheet<void>(
      context,
      title: 'Batch $batchNo',
      builder: (_) => _CountBatch(productId, batchNo),
    );

class _CountBatch extends ConsumerStatefulWidget {
  const _CountBatch(this.productId, this.batchNo);

  final String productId;
  final String batchNo;

  @override
  ConsumerState<_CountBatch> createState() => _CountBatchState();
}

class _CountBatchState extends ConsumerState<_CountBatch> {
  /// Null until somebody changes it. A sale in the meantime moves the count along.
  int? _count;
  CountReason _reason = CountReason.counted;

  Future<void> _save(Product product, int count) async {
    await ref.read(apiProvider).adjustStock(product.id, widget.batchNo, count, _reason.label);
    if (!mounted) return;
    popIfOnTop(context);
    Toast.show(
      context,
      count == 0
          ? 'Batch ${widget.batchNo} removed'
          : 'Batch ${widget.batchNo}: $count in stock',
      tone: Tone.good,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final now = ref.watch(clockProvider)();
    final product = ref.watch(onShelfProvider(widget.productId));
    final batch = product?.batches.where((b) => b.batchNo == widget.batchNo).firstOrNull;
    if (product == null || batch == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Batch not found'),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: 'Close',
            tone: ButtonTone.soft,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      );
    }
    final count_ = _count ?? batch.qty, change = count_ - batch.qty;
    final waiting = notPackedYet(ref.watch(openOrdersProvider), product.id, batch.batchNo);
    // Also while the sheet leaves, when the batch is recalled already.
    final recalls = _reason == CountReason.recalled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Facts(product, batch, now),
        const SizedBox(height: Gap.xl),
        Unfold(
          child: recalls
              ? null
              : Column(
                  key: const ValueKey('count'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Packs that are sold but not in a bag yet lie on the shelf without being on the
                    // count. Who counts them too would sell them twice.
                    if (waiting.units > 0) ...[
                      NoticePanel(
                        icon: Icons.shopping_bag_outlined,
                        title: 'Leave out ${packs(waiting.units)}',
                        text: 'Sold in ${joinWords(waiting.orders)}, not packed yet',
                      ),
                      const SizedBox(height: Gap.xl),
                    ],
                    Text('Packs in stock', style: context.text.titleMedium),
                    const SizedBox(height: Gap.xs),
                    CountField(
                      label: 'Packs in stock',
                      value: count_,
                      jumps: const [],
                      onChanged: (count) => setState(() => _count = count),
                    ),
                    Unfold(
                      child: change == 0
                          ? null
                          : Center(
                              key: const ValueKey('before'),
                              child: Text(
                                'Was ${batch.qty}',
                                style: context.text.titleSmall!.copyWith(color: pal.muted),
                              ),
                            ),
                    ),
                    const SizedBox(height: Gap.xl),
                  ],
                ),
        ),
        Text('Reason', style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        ChoiceChips(
          wraps: true,
          value: _reason,
          onChanged: (reason) => setState(() => _reason = reason),
          options: [
            for (final r in CountReason.values)
              if (r != CountReason.recalled || recalls || batch.recalled == null)
                Choice(r, r.label, icon: r.icon),
          ],
        ),
        const SizedBox(height: Gap.xl),
        Unfold(
          child: recalls
              ? RecallForm(key: const ValueKey('recall'), product: product, batchNo: batch.batchNo)
              : CapsuleButton(
                  key: const ValueKey('save'),
                  label: count_ == 0 ? 'Remove batch' : 'Save',
                  celebrate: false,
                  onPressed: change == 0 ? null : () => _save(product, count_),
                ),
        ),
      ],
    );
  }
}

/// How long the batch can be sold and what a pack of it cost. A tap puts the cost right, or writes
/// it down when nobody has.
class _Facts extends StatelessWidget {
  const _Facts(this.product, this.batch, this.now);

  final Product product;
  final StockBatch batch;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final expired = batch.expiredOn(now), cost = batch.cost;
    final facts = [
      _Fact(
        expired ? 'Expired' : 'Expires',
        monthLabel(batch.expiry),
        ink: expired ? context.pal.bad : null,
      ),
      _Fact(
        'Cost per pack',
        cost == null ? 'Add' : '$cost',
        onTap: () => _correctCost(context, product.id, batch.batchNo).ignore(),
      ),
    ];
    if (!context.roomy) return Column(spacing: Gap.m, children: facts);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gap.m,
        children: [for (final fact in facts) Expanded(child: fact)],
      ),
    );
  }
}

/// One of them, with a pencil when it can be changed.
class _Fact extends StatelessWidget {
  const _Fact(this.name, this.value, {this.ink, this.onTap});

  final String name;
  final String value;
  final Color? ink;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return MergeSemantics(
      child: Panel(
        color: pal.sunken,
        radius: Corner.s,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(name, style: context.text.bodySmall),
            ),
            Row(
              children: [
                Expanded(
                  child: Swap(
                    duration: Motion.quick,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      key: ValueKey(value),
                      style: context.text.titleMedium!.copyWith(color: ink),
                    ),
                  ),
                ),
                if (onTap != null) Icon(Icons.edit_rounded, size: 20, color: pal.primaryText),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks what a pack of the batch cost. Packs that are sold already count with the answer too.
Future<void> _correctCost(BuildContext context, String productId, String batchNo) =>
    showAppSheet<void>(
      context,
      title: 'Edit cost',
      builder: (_) => _CorrectCost(productId, batchNo),
    );

class _CorrectCost extends ConsumerStatefulWidget {
  const _CorrectCost(this.productId, this.batchNo);

  final String productId;
  final String batchNo;

  @override
  ConsumerState<_CorrectCost> createState() => _CorrectCostState();
}

class _CorrectCostState extends ConsumerState<_CorrectCost> {
  Money? _cost;

  @override
  void initState() {
    super.initState();
    _cost = _writtenDown(ref.read(onShelfProvider(widget.productId)));
  }

  Money? _writtenDown(Product? product) =>
      product?.batches.where((b) => b.batchNo == widget.batchNo).firstOrNull?.cost;

  Future<void> _save() async {
    await ref.read(apiProvider).setCost(widget.productId, widget.batchNo, _cost);
    if (mounted) popIfOnTop(context);
  }

  @override
  Widget build(BuildContext context) {
    final product = ref.watch(onShelfProvider(widget.productId));
    if (product == null) return const Text('Product not found');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CostField(
          cost: _cost,
          price: product.price,
          gstPercent: product.gstPercent,
          autofocus: true,
          onChanged: (cost) => setState(() => _cost = cost),
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: 'Save',
          celebrate: false,
          onPressed: _cost == _writtenDown(product) ? null : _save,
        ),
      ],
    );
  }
}
