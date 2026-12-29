import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/form_parts.dart' show FaultNote;
import '../common/leave_guard.dart';
import '../common/pickers.dart';
import '../common/removals.dart';
import '../common/tick_mark.dart';
import '../staff/shelves.dart';
import 'till.dart' show sharedNamesProvider;
import 'widgets/batch_sheets.dart' show UpperCase;
import 'widgets/box_scene.dart';
import 'widgets/chip_button.dart';
import 'widgets/cost_field.dart';
import 'widgets/product_name.dart' show shortMaker;

/// Opens the page on which a box from the wholesaler is unpacked.
void openBox(BuildContext context, String purchaseId) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => ReceiveScreen(purchaseId))).ignore();

/// What came in from the wholesaler: batch, month and packs of every product that was ordered.
///
/// Whoever unpacks a box types twenty of these in a row. So the fields stay where they are, "next"
/// leads through them and on to the next product, and only one button at the end puts all of it on
/// the shelves.
class ReceiveScreen extends ConsumerStatefulWidget {
  const ReceiveScreen(this.id, {super.key});

  /// The order this box belongs to.
  final String id;

  @override
  ConsumerState<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends ConsumerState<ReceiveScreen> {
  late final Purchase? _order = ref.read(backendProvider).db.find(Col.purchases, widget.id);
  late final List<_Item> _items = [
    for (final l in _order?.lines ?? const <PurchaseLine>[])
      _Item(l.productId, l.name, l.qty, ref.read(onShelfProvider(l.productId))?.lastCost),
  ];

  /// What the fields are about.
  late _Item? _item = _items.firstOrNull;
  late _Batch? _batch = _item?.batches.first;

  final _number = TextEditingController(), _month = TextEditingController();
  late final _packs = TextEditingController(text: _batch?.packs);
  final _onNumber = FocusNode(), _onMonth = FocusNode(), _onPacks = FocusNode();
  final _onCost = FocusNode();

  final _desk = GlobalKey();

  /// Everything on the shelves, by product.
  var _shelf = const <String, Product>{};

  /// Whether somebody writes down what the packs cost. Then the next products ask for it too.
  bool _asksCost = false;

  /// It is on its way to the shelves, or not coming at all, so nothing can get lost any more.
  bool _isAway = false;

  @override
  void initState() {
    super.initState();
    _number.addListener(() => _type((b) => b.number = _number.text));
    _month.addListener(() => _type((b) => b.month = _month.text));
    _packs.addListener(() => _type((b) => b.packs = _packs.text));
    // A month counts once somebody has left its field, and a number is replaced as a whole.
    _onMonth.addListener(() => setState(() {}));
    _onPacks.addListener(() {
      if (!_onPacks.hasFocus) return;
      _packs.selection = TextSelection(baseOffset: 0, extentOffset: _packs.text.length);
    });
  }

  @override
  void dispose() {
    for (final one in [_number, _month, _packs, _onNumber, _onMonth, _onPacks, _onCost]) {
      one.dispose();
    }
    super.dispose();
  }

  void _type(void Function(_Batch batch) change) {
    if (_batch case final batch?) setState(() => change(batch));
  }

  // ── What is typed ─────────────────────────────────────────────────────────

  List<StockBatch> _shelfOf(_Item item) => _shelf[item.id]?.batches ?? const [];

  /// What is wrong with a batch, or null. What is only missing counts once somebody went on.
  String? _problem(_Item item, _Batch batch) {
    if (batch.isEmpty) return null;
    if (batch == _batch && _onMonth.hasFocus && !batch.checked) return null;
    final shelf = _shelfOf(item), read = batch.read(shelf);
    if (read != null) return batchFault(shelf, read, ref.read(clockProvider)())?.message;
    if (!batch.checked) return null;
    return batch.number.trim().isEmpty
        ? 'Enter the batch number'
        : _lastDay(batch.month) == null
        ? 'Enter the expiry, such as 07/27'
        : 'Enter the number of packs';
  }

  bool _isFine(_Item item, _Batch batch) {
    final shelf = _shelfOf(item), read = batch.read(shelf);
    return read != null && batchFault(shelf, read, ref.read(clockProvider)()) == null;
  }

  /// Everything about it is written down, and it can go on the shelf.
  bool _isDone(_Item item) =>
      !item.isEmpty && item.batches.every((b) => b.isEmpty || _isFine(item, b));

  // ── From one to the next ──────────────────────────────────────────────────

  void _show(_Item item, _Batch batch) {
    setState(() {
      _item = item;
      _batch = batch;
    });
    _number.text = batch.number;
    _month.text = batch.month;
    _packs.text = batch.packs;
    _onNumber.requestFocus();
    _showName();
  }

  /// The field brings itself into view. What it belongs to has to stand above it. Where very large
  /// letters leave no room for both, the field comes back with the first letter.
  Future<void> _showName() async {
    await WidgetsBinding.instance.endOfFrame;
    if (_desk.currentContext case final desk? when desk.mounted) {
      await Scrollable.ensureVisible(
        desk,
        duration: Motion.reduced(desk) ? Duration.zero : Motion.base,
        curve: Motion.out,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
  }

  /// One number has one date, so a batch that is on the shelf already brings it along.
  void _afterNumber() {
    final twin = _batch?.twin(_shelfOf(_item!));
    if (twin == null || _month.text.isNotEmpty) return _onMonth.requestFocus();
    _month.text = '${'${twin.expiry.month}'.padLeft(2, '0')}/${twin.expiry.year % 100}';
    _onPacks.requestFocus();
  }

  /// Stays with a batch while something is wrong with it, and says what.
  bool _holds(_Item item, _Batch batch) {
    if (batch.isEmpty || _isFine(item, batch)) return false;
    if (batch != _batch) _show(item, batch);
    setState(() => batch.checked = true);
    Haptics.error();
    _wrongField(item, batch).requestFocus();
    return true;
  }

  /// Where somebody has to look again.
  FocusNode _wrongField(_Item item, _Batch batch) {
    if (batch.number.trim().isEmpty) return _onNumber;
    if (_lastDay(batch.month) == null) return _onMonth;
    final shelf = _shelfOf(item), read = batch.read(shelf);
    if (read == null) return _onPacks;
    return switch (batchFault(shelf, read, ref.read(clockProvider)())?.code) {
      'recalled' || 'too-many' => _onNumber,
      _ => _onMonth,
    };
  }

  /// The next product that nobody has looked at.
  _Item? _after(_Item item) {
    final at = _items.indexOf(item);
    return [
      ..._items.skip(at + 1),
      ..._items.take(at),
    ].where((i) => i.isEmpty && !i.isSeen).firstOrNull;
  }

  /// On to the next product, or to the button below when that was all.
  void _next() {
    final item = _item!;
    if (_holds(item, _batch!)) return;
    setState(() => item.isSeen = true);
    if (_after(item) case final next?) return _show(next, next.batches.first);
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _another() {
    final item = _item!;
    if (_holds(item, _batch!)) return;
    final came = item.batches.fold(0, (sum, b) => sum + (int.tryParse(b.packs) ?? 0));
    final batch = _Batch(math.max(0, item.ordered - came), _batch!.cost);
    item.batches.add(batch);
    _show(item, batch);
  }

  /// Wholesalers also send what nobody asked for.
  Future<void> _addSomethingElse() async {
    final product = await pickProduct(context, title: 'Add product');
    if (product == null || !mounted) return;
    var item = _items.where((i) => i.id == product.id).firstOrNull;
    if (item == null) _items.add(item = _Item(product.id, product.name, 0, product.lastCost));
    _show(item, item.batches.first);
  }

  // ── Done ──────────────────────────────────────────────────────────────────

  Future<void>? _putAway() {
    for (final item in _items) {
      if (item.batches.any((batch) => _holds(item, batch))) return null;
    }
    return _send();
  }

  Future<void> _send() async {
    _isAway = true;
    try {
      await ref.read(apiProvider).receiveStock([
        for (final item in _items)
          for (final batch in item.batches)
            if (batch.read(_shelfOf(item)) case final read?) (item.id, read),
      ], purchaseId: widget.id);
    } catch (_) {
      if (mounted) setState(() => _isAway = false);
      rethrow;
    }
    if (!mounted) return;
    final missing = [
      for (final item in _items)
        if (item.came < item.ordered) item.name,
    ];
    Haptics.success();
    popIfOnTop(context);
    Toast.show(
      context,
      missing.isEmpty ? 'Added to stock' : 'Added to stock. Missing: ${shortList(missing)}',
      tone: Tone.good,
    );
  }

  void _isNotComing() {
    final api = ref.read(apiProvider), order = _order!;
    _isAway = true;
    deleteWithUndo(
      context,
      ref,
      id: order.id,
      said: 'Delivery cancelled',
      delete: () => api.deletePurchase(order.id),
    );
    Navigator.pop(context);
  }

  /// The keyboard leaves so little room that the fields need all of it.
  bool _isCramped(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return keyboard > 0 && (!context.roomy || MediaQuery.sizeOf(context).height - keyboard < 500);
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)(), order = _order;
    _shelf = {for (final p in ref.watch(shelvesProvider)) p.id: p};
    final waits = ref.watch(awaitedProvider).any((p) => p.id == widget.id);
    if (order == null || !waits && !_isAway) {
      return AppPage(
        title: 'Receive delivery',
        children: [
          EmptyState(
            art: const Spot(SpotKind.allDone),
            title: order == null ? 'Delivery not found' : 'Already received',
            action: 'Back to stock',
            onAction: () => Navigator.pop(context),
          ),
        ],
      );
    }
    final done = {
      for (final item in _items)
        if (_isDone(item)) item.id,
    };
    return LeaveGuard(
      fields: [_number, _month, _packs],
      dirty: () => !_isAway && _items.any((item) => !item.isEmpty),
      child: AppPage(
        title: 'Receive delivery',
        subtitle: order.supplier.isEmpty ? order.number : order.supplier,
        bottom: _isCramped(context)
            ? null
            : CapsuleButton(
                label: 'Add to stock',
                trailing: context.roomy ? '${done.length} of ${_items.length}' : null,
                onPressed: _putAway,
              ),
        slivers: [
          PageSliver(
            child: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (context.roomy) ...[
                    BoxScene(
                      pictures: {
                        for (final item in _items)
                          if (_shelf[item.id] case final product?)
                            item.id: MedicineArt.product(product, size: BoxScene.picture),
                      },
                      unpacked: done,
                    ),
                    const SizedBox(height: Gap.m),
                  ],
                  if ((_item, _batch) case (final item?, final batch?)) _entry(item, batch),
                  const SizedBox(height: Gap.l),
                  const SectionTitle('Items'),
                  const SizedBox(height: Gap.s),
                  PanelGroup(children: [for (final item in _items) _row(item, done)]),
                  const SizedBox(height: Gap.l),
                  PanelGroup(
                    children: [
                      PanelRow(
                        icon: Icons.add_rounded,
                        title: 'Add another product',
                        onTap: _addSomethingElse,
                      ),
                      PanelRow(
                        icon: Icons.event_busy_rounded,
                        title: 'Cancel delivery',
                        subtitle: 'Ordered ${midSentence(dayLabel(order.createdAt, now))}',
                        tone: Tone.bad,
                        onTap: _isNotComing,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Where it is typed: one product after the other in the same three fields.
  Widget _entry(_Item item, _Batch batch) {
    final product = _shelf[item.id], problem = _problem(item, batch);
    final month = AppField(
      controller: _month,
      focusNode: _onMonth,
      label: 'Expiry',
      hint: 'MM/YY',
      keyboardType: _digits,
      inputFormatters: const [_MonthYear()],
      textInputAction: TextInputAction.next,
      onSubmitted: (_) => _onPacks.requestFocus(),
    );
    final packs = AppField(
      controller: _packs,
      focusNode: _onPacks,
      label: 'Packs',
      keyboardType: _digits,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      textInputAction: TextInputAction.next,
      onSubmitted: (_) => _asksCost && batch.isNamed ? _onCost.requestFocus() : _next(),
    );
    return Panel(
      key: _desk,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stretch(child: Swap(waits: true, child: _face(item, product))),
          Unfold(
            child: item.batches.length < 2
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: ChoiceChips<_Batch>(
                      wraps: true,
                      value: batch,
                      onChanged: (batch) => _show(item, batch),
                      options: [
                        for (final (i, b) in item.batches.indexed)
                          Choice(b, b.number.trim().isEmpty ? 'Batch ${i + 1}' : b.number),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: Gap.l),
          AppField(
            controller: _number,
            focusNode: _onNumber,
            label: 'Batch number',
            icon: context.roomy ? Icons.tag_rounded : null,
            capitalization: TextCapitalization.characters,
            keyboardType: TextInputType.visiblePassword,
            inputFormatters: const [UpperCase()],
            maxLength: 40,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _afterNumber(),
          ),
          const SizedBox(height: Gap.m),
          if (context.roomy)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Gap.m,
              children: [
                Expanded(flex: 6, child: month),
                Expanded(flex: 5, child: packs),
              ],
            )
          else ...[
            month,
            const SizedBox(height: Gap.m),
            packs,
          ],
          Unfold(child: problem == null ? null : FaultNote(problem, key: ValueKey(problem))),
          Unfold(
            child: product == null || !batch.isNamed || !_asksCost
                ? null
                : Padding(
                    key: ObjectKey(batch),
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: CostField(
                      cost: batch.cost,
                      price: product.price,
                      gstPercent: product.gstPercent,
                      focusNode: _onCost,
                      onNext: _next,
                      onChanged: (cost) => setState(() => batch.cost = cost),
                    ),
                  ),
          ),
          Unfold(child: product == null || !batch.isNamed ? null : _extras(item, batch)),
          const SizedBox(height: Gap.l),
          Swap(
            // Small while there is nothing to go on with, so that nobody takes it for the way on.
            child: item.isEmpty
                ? CapsuleButton(
                    key: const ValueKey('none'),
                    label: 'Not received',
                    icon: Icons.close_rounded,
                    tone: ButtonTone.soft,
                    small: true,
                    expand: false,
                    onPressed: _next,
                  )
                : CapsuleButton(
                    key: const ValueKey('next'),
                    label: _after(item) == null ? 'Done' : 'Next',
                    tone: ButtonTone.soft,
                    celebrate: false,
                    onPressed: _next,
                  ),
          ),
        ],
      ),
    );
  }

  /// What only some need: the cost of a pack, for whoever keeps that, and a second batch of the
  /// same product.
  Widget _extras(_Item item, _Batch batch) => Align(
    key: const ValueKey('extras'),
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.only(top: Gap.m),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          spacing: Gap.s,
          children: [
            if (!_asksCost)
              ChipButton(
                icon: batch.cost == null ? Icons.add_rounded : Icons.edit_rounded,
                // It mostly is what it was the last time.
                label: switch (batch.cost) {
                  null => 'Add cost',
                  final cost => 'Cost $cost',
                },
                onTap: () {
                  setState(() => _asksCost = true);
                  _onCost.requestFocus();
                },
              ),
            if (_isFine(item, batch))
              ChipButton(icon: Icons.add_rounded, label: 'Add batch', onTap: _another),
          ],
        ),
      ),
    ),
  );

  /// Two makers of the same thing can only be told apart by the maker.
  bool _hasTwin(_Item item) =>
      ref.watch(sharedNamesProvider.select((names) => names.contains(item.name)));

  /// Which product the fields are about.
  Widget _face(_Item item, Product? product) => Row(
    key: ValueKey(item.id),
    children: [
      if (product != null && context.roomy) ...[
        MedicineArt.product(product, size: 56),
        const SizedBox(width: 14),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // "Next" leads to the same field again, so somebody who only hears it has to be told.
            Semantics(liveRegion: true, child: Text(item.name, style: context.text.titleLarge)),
            if (context.roomy) ...[
              if (product != null) Text(product.pack, style: context.text.bodySmall),
              const SizedBox(height: 6),
              Wrap(
                spacing: Gap.s,
                runSpacing: Gap.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Tag(item.ordered > 0 ? item.howMany : 'Not ordered'),
                  if (product != null && _hasTwin(item))
                    Text(shortMaker(product.maker), style: context.text.bodySmall),
                ],
              ),
            ],
          ],
        ),
      ),
    ],
  );

  /// One product and how far it is. A tap brings it to the fields.
  Widget _row(_Item item, Set<String> done) {
    final product = _shelf[item.id], isDone = done.contains(item.id);
    return PanelRow(
      key: ValueKey(item.id),
      leading: product == null || !context.roomy ? null : MedicineArt.product(product, size: 44),
      title: item.name,
      subtitle: isDone
          ? [
              for (final batch in item.batches)
                if (batch.read(_shelfOf(item)) case final read?)
                  '${packs(read.qty)}, ${read.batchNo}',
            ].join('\n')
          : !item.isEmpty
          ? 'Incomplete'
          : item.isSeen
          ? 'Not received'
          : [
              if (product != null && _hasTwin(item)) shortMaker(product.maker),
              item.ordered > 0 ? item.howMany : 'Not ordered',
            ].join(', '),
      trailing: TickMark(isDone),
      onTap: () => _show(item, item.batches.first),
    );
  }

  /// With a sign, because an iPhone shows digits without a "next" otherwise.
  static const _digits = TextInputType.numberWithOptions(signed: true);
}

/// A product that was ordered, or that came without anybody asking for it.
final class _Item {
  _Item(this.id, this.name, this.ordered, Money? cost) : batches = [_Batch(ordered, cost)];

  final String id, name;

  /// Packs that were ordered.
  final int ordered;
  final List<_Batch> batches;

  /// "40 ordered", which never tears apart at the end of a line.
  String get howMany => '$ordered\u00A0ordered';

  /// Somebody had it in front of them and went on.
  bool isSeen = false;

  /// Nothing is written down, so it was not in the box.
  bool get isEmpty => batches.every((b) => b.isEmpty);

  int get came => batches.fold(0, (sum, b) => sum + (b.isEmpty ? 0 : int.tryParse(b.packs) ?? 0));
}

/// One batch of a product, the way it is typed.
final class _Batch {
  _Batch(int packs, this.cost) : packs = packs > 0 ? '$packs' : '';

  String number = '', month = '', packs;

  /// What a pack cost the shop. Null when nobody wrote it down.
  Money? cost;

  /// Somebody went on, so what is missing is pointed out.
  bool checked = false;

  /// The packs are filled in from the order, so they alone say nothing.
  bool get isEmpty => number.trim().isEmpty && month.isEmpty;

  /// Number and date stand, so the rest can follow.
  bool get isNamed => number.trim().isNotEmpty && _lastDay(month) != null;

  /// The batch on the [shelf] with the same number.
  StockBatch? twin(List<StockBatch> shelf) =>
      shelf.where((b) => b.batchNo.toUpperCase() == batchNoOf(number)).firstOrNull;

  /// The batch, once all of it is there.
  StockBatch? read(List<StockBatch> shelf) {
    final no = batchNoOf(number) ?? '', last = _lastDay(month), qty = int.tryParse(packs) ?? 0;
    if (no.isEmpty || last == null || qty == 0) return null;
    // A pack only names the month. Those that join others get the very same day.
    final day = twin(shelf)?.expiry;
    final same = day != null && day.year == last.year && day.month == last.month;
    return StockBatch(batchNo: no, expiry: same ? day : last, qty: qty, cost: cost);
  }
}

/// The last day of the month that was typed, because that is how long a pack is good for.
DateTime? _lastDay(String typed) {
  final digits = typed.replaceAll('/', '');
  if (digits.length != 4 && digits.length != 6) return null;
  final month = int.parse(digits.substring(0, 2)), year = int.parse(digits.substring(2));
  if (month < 1 || month > 12) return null;
  return DateTime(digits.length == 4 ? 2000 + year : year, month + 1, 0);
}

/// Puts in the stroke between month and year: "727" becomes 07/27, "072027" becomes 07/2027.
class _MonthYear extends TextInputFormatter {
  const _MonthYear();

  static final _others = RegExp(r'\D');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(_others, '');
    // No month starts with a 2 or more.
    if (digits.isNotEmpty && digits.codeUnitAt(0) > 0x31) digits = '0$digits';
    if (digits.length > 6) digits = digits.substring(0, 6);
    final text = digits.length < 3 ? digits : '${digits.substring(0, 2)}/${digits.substring(2)}';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
