import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../shelves.dart';
import 'count_field.dart';
import 'month_picker.dart';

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
    Navigator.pop(context);
    Toast.show(context, '${batch.qty} of ${product.name} added', tone: Tone.good);
  }

  @override
  Widget build(BuildContext context) {
    final product = ref.watch(onShelfProvider(widget.productId));
    if (product == null) return const Text('This product is no longer here.');
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BatchForm(
            entry: _batch,
            shelf: product.inSellingOrder,
            now: ref.watch(clockProvider)(),
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: _batch.qty == 0 ? 'Add to the shelf' : 'Add ${_batch.qty} to the shelf',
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
  DateTime? expiry;
  int qty = 0;

  /// Somebody tried to save it, so what is missing may be pointed out.
  bool checked = false;

  bool get isEmpty => number.text.trim().isEmpty && expiry == null && qty == 0;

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
    return StockBatch(batchNo: number.text.trim().toUpperCase(), expiry: ends, qty: qty);
  }
}

/// The three things to know about a batch.
class BatchForm extends StatelessWidget {
  const BatchForm({
    super.key,
    required this.entry,
    required this.shelf,
    required this.now,
    required this.onChanged,
  });

  final BatchEntry entry;

  /// What is there already.
  final List<StockBatch> shelf;
  final DateTime now;
  final VoidCallback onChanged;

  void _join(StockBatch batch) {
    entry.number.text = batch.batchNo;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final twin = entry.twinOn(shelf);
    final open = [...shelf.where((b) => !b.expiredOn(now))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          controller: entry.number,
          label: 'Batch number on the pack',
          icon: Icons.tag_rounded,
          capitalization: TextCapitalization.characters,
          keyboardType: TextInputType.visiblePassword,
          inputFormatters: const [_UpperCase()],
          maxLength: 40,
          textInputAction: TextInputAction.done,
          onChanged: (_) => onChanged(),
          validator: (typed) => typed!.trim().isEmpty ? 'Enter the batch number.' : null,
        ),
        if (open.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Gap.s),
            child: ChoiceChips<String>(
              value: twin?.batchNo ?? '',
              onChanged: (no) => _join(open.firstWhere((b) => b.batchNo == no)),
              options: [
                for (final b in open) Choice(b.batchNo, '${b.batchNo}, ${monthLabel(b.expiry)}'),
              ],
            ),
          ),
        const SizedBox(height: Gap.l),
        Unfold(
          child: twin != null
              ? _Joins(twin, now, key: const ValueKey('joins'))
              : Column(
                  key: const ValueKey('expiry'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Good until', style: context.text.titleMedium),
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
                      entry.checked && entry.expiry == null
                          ? 'Choose the year and month on the pack.'
                          : null,
                    ),
                  ],
                ),
        ),
        const SizedBox(height: Gap.l),
        Text('How many packs', style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        CountField(
          label: 'Packs that arrived',
          value: entry.qty,
          onChanged: (qty) {
            entry.qty = qty;
            onChanged();
          },
        ),
        _Missing(entry.checked && entry.qty == 0 ? 'Enter how many arrived.' : null),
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
                ? 'This batch expired in ${monthLabel(batch.expiry)}. It cannot be sold.'
                : 'Joins ${batch.qty} that are good until ${monthLabel(batch.expiry)}.',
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
  Widget build(BuildContext context) => Unfold(
    child: words == null
        ? null
        : Padding(
            key: const ValueKey('missing'),
            padding: const EdgeInsets.only(top: Gap.s, left: Gap.xs),
            child: Row(
              children: [
                Icon(Icons.error_rounded, size: 17, color: context.pal.bad),
                const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      words!,
                      style: context.text.bodySmall!.copyWith(color: context.pal.bad),
                    ),
                  ),
                ),
              ],
            ),
          ),
  );
}

/// Batch numbers are kept in capitals, so they are typed that way too.
class _UpperCase extends TextInputFormatter {
  const _UpperCase();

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
  returned('Returned', Icons.keyboard_return_rounded);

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
    Navigator.pop(context);
    Toast.show(
      context,
      count == 0
          ? 'Batch ${widget.batchNo} is off the shelf'
          : 'Batch ${widget.batchNo} is now $count',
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
          const Text('This batch is no longer on the shelf.'),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          batch.expiredOn(now)
              ? 'Expired in ${monthLabel(batch.expiry)}'
              : 'Good until ${monthLabel(batch.expiry)}',
          style: context.text.bodyMedium!.copyWith(color: pal.muted),
        ),
        if (waiting.units > 0) ...[const SizedBox(height: Gap.m), _LeaveOut(waiting)],
        const SizedBox(height: Gap.l),
        Text('How many are there?', style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        CountField(
          label: 'Packs on the shelf',
          value: count_,
          jumps: const [],
          onChanged: (count) => setState(() => _count = count),
        ),
        Center(
          child: Swap(
            duration: Motion.quick,
            child: Text(
              switch (change) {
                0 => 'As counted before',
                < 0 => '${-change} fewer than before',
                _ => '$change more than before',
              },
              key: ValueKey(change.sign),
              style: context.text.titleSmall!.copyWith(color: change == 0 ? pal.muted : pal.ink),
            ),
          ),
        ),
        const SizedBox(height: Gap.l),
        Text('Why', style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        ChoiceChips(
          wraps: true,
          value: _reason,
          onChanged: (reason) => setState(() => _reason = reason),
          options: [for (final r in CountReason.values) Choice(r, r.label, icon: r.icon)],
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: count_ == 0 ? 'Take the batch off the shelf' : 'Save count',
          celebrate: false,
          onPressed: change == 0 ? null : () => _save(product, count_),
        ),
      ],
    );
  }
}

/// Packs that are sold but not in a bag yet lie on the shelf without being on the count. Who
/// counts them too would sell them twice.
class _LeaveOut extends StatelessWidget {
  const _LeaveOut(this.waiting);

  final ({int units, List<String> orders}) waiting;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.warnSoft, borderRadius: Corner.medium),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.shopping_bag_outlined, size: 22, color: pal.warn),
            const SizedBox(width: Gap.m),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: 'Leave out ${waiting.units}. ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  children: [
                    TextSpan(
                      text:
                          'They are sold and wait to be packed for '
                          '${joinWords(waiting.orders)}.',
                      style: const TextStyle(fontWeight: FontWeight.w400),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
