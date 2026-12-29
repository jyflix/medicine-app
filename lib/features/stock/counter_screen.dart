import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/notice_bell.dart';
import '../staff/shelves.dart';
import '../staff/step_button.dart';
import 'bill.dart';
import 'till.dart';
import 'widgets/aside_bills.dart';
import 'widgets/bill_printer.dart';
import 'widgets/landing.dart';
import 'widgets/regular.dart';
import 'widgets/till_bill.dart';
import 'widgets/till_done.dart';
import 'widgets/till_frame.dart';
import 'widgets/till_pay.dart';
import 'widgets/till_products.dart';
import 'widgets/till_sheets.dart';

/// The till for walk-in customers. Scan, search or tap to put things on the bill, take the
/// money, and tear off the receipt: always the same button in the same place.
class CounterScreen extends ConsumerStatefulWidget {
  const CounterScreen({super.key});

  @override
  ConsumerState<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends ConsumerState<CounterScreen> {
  /// From here on products and bill stand side by side.
  static const _wide = 700.0;

  final _scroll = ScrollController();
  final _typed = TextEditingController();
  final _focus = FocusNode();
  final _box = GlobalKey<ShakerState>();
  final _printer = GlobalKey<BillPrinterState>();
  String _query = '';

  /// Whether this page is the one the person looks at, with nothing on top of it.
  bool _here = false;

  /// What a scanner has typed so far while a sheet lies over the page, and when it began.
  ({String code, DateTime at})? _heard;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    _scroll.dispose();
    _typed.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ── Finding ───────────────────────────────────────────────────────────────

  List<Product> _find(String query) {
    if (query.trim().isEmpty) return const [];
    final now = ref.read(clockProvider)();
    final found = searchProducts(ref.read(productsProvider), query).toList();
    // What can be handed over comes before what is out of stock.
    return [...found.where((p) => p.stockOn(now) > 0), ...found.where((p) => p.stockOn(now) == 0)];
  }

  /// Shows what fits [query] from the best one on, and without one the newest on the bill.
  void _search(String query) {
    setState(() => _query = query);
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
  }

  void _clearSearch() {
    _typed.clear();
    _search('');
  }

  /// Enter, from the keyboard on the screen or at the end of a barcode.
  void _enter(String typed) {
    final text = typed.trim();
    if (text.isEmpty) return;
    final product = byBarcode(ref.read(productsProvider), text) ?? _find(text).singleOrNull;
    if (product != null) {
      _clearSearch();
      _add(product);
      return;
    }
    // Words with several answers leave the list for a finger to choose from.
    if (!looksLikeBarcode(text) || _find(text).isNotEmpty) return;
    _clearSearch();
    _box.currentState?.play();
    _unknown(text);
  }

  void _unknown(String code) {
    Haptics.error();
    final hidden = byBarcode(ref.read(shelvesProvider), code);
    Toast.show(
      context,
      hidden == null ? 'Unknown barcode $code' : '${hidden.name} is hidden from sale',
      tone: Tone.bad,
    );
  }

  /// A barcode scanner is a keyboard in a hurry. Nobody should have to tap the search box
  /// before each scan, so whatever is typed on a real keyboard goes there by itself.
  KeyEventResult _onKey(KeyEvent event) {
    if (event is KeyUpEvent || _inTextField) return KeyEventResult.ignored;
    if (!_here) return ref.read(tillSheetsProvider) > 0 ? _listen(event) : KeyEventResult.ignored;
    final text = _typed.text;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter when text.isNotEmpty:
        _enter(text);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.backspace when text.isNotEmpty:
        _type(text.substring(0, text.length - 1));
        return KeyEventResult.handled;
    }
    final letter = _letter(event);
    // A space at the start presses the button that has the focus.
    if (letter == null || text.isEmpty && letter == ' ') return KeyEventResult.ignored;
    _type('$text$letter');
    return KeyEventResult.handled;
  }

  /// The next pack is often scanned while the last question is still open. It goes on the bill
  /// behind the sheet, and the words say so.
  KeyEventResult _listen(KeyEvent event) {
    final now = ref.read(clockProvider)();
    // Whoever scans is done within a second. What was typed before that was something else.
    final before = switch (_heard) {
      (:final code, :final at) when now.difference(at) < const Duration(seconds: 1) => code,
      _ => '',
    };
    _heard = null;
    if (event.logicalKey case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter) {
      if (before.isEmpty) return KeyEventResult.ignored;
      final product = byBarcode(ref.read(productsProvider), before);
      if (product == null) {
        _unknown(before);
      } else if (_add(product)) {
        Toast.show(context, '${product.name} added');
      }
      return KeyEventResult.handled;
    }
    final letter = _letter(event);
    if (letter == null || letter == ' ') return KeyEventResult.ignored;
    _heard = (code: '$before$letter', at: now);
    return KeyEventResult.handled;
  }

  static String? _letter(KeyEvent event) {
    final keys = HardwareKeyboard.instance, letter = event.character;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) return null;
    return letter != null && RegExp(r'^[^\x00-\x1F]$').hasMatch(letter) ? letter : null;
  }

  static bool get _inTextField =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() !=
      null;

  void _type(String text) {
    _backToBill();
    _typed.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _search(text);
  }

  // ── The steps of a sale ───────────────────────────────────────────────────

  /// Whoever finds something else to sell is not done with the bill, or has a new one.
  void _backToBill() {
    final till = ref.read(tillProvider.notifier);
    switch (ref.read(tillProvider)) {
      case Filling():
        break;
      case Paying():
        till.backToBill();
      case Sold():
        till.next();
    }
  }

  /// Puts one of [p] on the bill, and says whether that worked. The pack that was seen at [from]
  /// drops onto its line. After a scan there is none, so the line lights up by itself.
  bool _add(Product p, {Rect? from}) {
    _backToBill();
    final fresh = !ref.read(counterBillProvider).items.containsKey(p.id);
    if (!ref.read(counterBillProvider.notifier).add(p)) {
      sayNoMore(context, ref, p);
      return false;
    }
    final falling = ref.read(fallingProvider.notifier)..drop();
    Landing.drop(
      context,
      start: from,
      onto: [lineOf(p.id), 'total'],
      empty: fresh,
      onLanded: falling.land,
      child: FittedBox(child: MedicineArt.product(p, size: 46)),
    );
    return true;
  }

  void _tap(BuildContext tile, Product p) => _add(p, from: packIn(tile));

  /// From the results it is back to the bill, where the new line is on top.
  void _choose(BuildContext result, Product p) {
    final from = packIn(result);
    _focus.unfocus();
    _clearSearch();
    _add(p, from: from);
  }

  void _takePayment() {
    final view = ref.read(billViewProvider);
    if (view.short.firstOrNull case final line?) {
      throw AppFault(
        'short',
        line.stock == 0
            ? '${line.product.name} is out of stock'
            : '${line.product.name}: only ${line.stock} left',
      );
    }
    final bill = ref.read(counterBillProvider);
    if (view.needsRx && !bill.rxSeen || view.missingFor(bill) != null) {
      _askThenPay().ignore();
    } else {
      ref.read(tillProvider.notifier).takePayment();
    }
  }

  Future<void> _askThenPay() async {
    final seen = await askForPrescription(context, ref);
    if (seen && mounted) ref.read(tillProvider.notifier).takePayment();
  }

  void _next() {
    final printer = _printer.currentState;
    printer == null ? ref.read(tillProvider.notifier).next() : printer.tearOff().ignore();
  }

  /// The amount is on every page of a sale, so it goes along from one to the next.
  void _carryAmount(TillStep? before, TillStep after) {
    final pal = context.pal;
    final (from, to, amount, color) = switch ((before, after)) {
      (Filling(), Paying()) => ('total', 'due', ref.read(dueProvider), pal.ink),
      (Paying(), Filling()) => ('due', 'total', ref.read(billViewProvider).total, pal.ink),
      (Paying(), Sold(:final order, :final given)) when given > order.bill.total => (
        'change',
        'back',
        given - order.bill.total,
        pal.good,
      ),
      _ => (null, null, Money.zero, pal.ink),
    };
    if (from == null || to == null) return;
    Landing.travel(
      context,
      from: from,
      to: to,
      draw: (_) => FittedBox(
        fit: BoxFit.fill,
        child: Text('$amount', style: numberStyle(56, color: color)),
      ),
    );
  }

  // ── The page ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(productsProvider)
      ..listen(tillProvider, _carryAmount);
    final step = ref.watch(tillProvider);
    final due = ref.watch(dueProvider);
    final found = _find(_query), searching = _query.trim().isNotEmpty;
    _here =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        (ModalRoute.isCurrentOf(Navigator.of(context).context) ?? true);
    return PopScope(
      canPop: step is Filling,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        step is Sold ? _next() : ref.read(tillProvider.notifier).backToBill();
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= _wide;
          final products = [
            PinnedHeaderSliver(child: _searchBox()),
            if (!searching) SliverToBoxAdapter(child: AsideSlips(onOpen: _backToBill)),
            // Next to the bill where the tiles are few, and before them where they are many.
            if (!searching && wide)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: Gap.l),
                  child: UsualStrip(onAdd: _tap),
                ),
              ),
            if (!searching)
              wide
                  ? _allTiles()
                  : SliverToBoxAdapter(
                      child: Column(
                        children: [
                          QuickTiles(onAdd: _tap),
                          UsualStrip(onAdd: _tap),
                        ],
                      ),
                    )
            else if (found.isEmpty)
              PageSliver(
                top: Gap.xl,
                child: SliverToBoxAdapter(child: _nothing()),
              )
            else
              PageSliver(
                child: TillResults(found: found, onAdd: _choose),
              ),
          ];
          final bill = [
            PinnedHeaderSliver(child: _total()),
            const PageSliver(child: SliverToBoxAdapter(child: BillSlip())),
          ];
          final till = TillFrame(
            step: step,
            button: searching && !wide ? null : _button(step, due),
            page: switch (step) {
              Filling() when wide => AppPage(slivers: bill),
              Filling() => AppPage(
                title: 'Counter',
                controller: _scroll,
                actions: const [NoticeBell()],
                slivers: [...products, if (!searching) ...bill],
              ),
              Paying() => TillPay(paying: step, due: due),
              Sold() => TillDone(step, printer: _printer),
            },
          );
          if (!wide) return till;
          return Row(
            children: [
              Expanded(
                child: AppPage(
                  title: 'Counter',
                  controller: _scroll,
                  actions: const [NoticeBell()],
                  slivers: products,
                ),
              ),
              SizedBox(width: math.min(420, box.maxWidth * 0.46), child: till),
            ],
          );
        },
      ),
    );
  }

  Widget _searchBox() => ColoredBox(
    color: context.pal.bg,
    child: LayoutBuilder(
      builder: (context, box) => Padding(
        padding: EdgeInsets.fromLTRB(
          pageInset(box.maxWidth),
          Gap.s,
          pageInset(box.maxWidth),
          Gap.m,
        ),
        child: Shaker(
          key: _box,
          child: SearchPill(
            controller: _typed,
            focusNode: _focus,
            hint: context.roomy ? 'Search or scan' : 'Search',
            heroTag: null,
            onChanged: _search,
            // The keyboard goes away, so that the bill can be seen. The next scan finds its
            // way by itself.
            onSubmitted: _enter,
          ),
        ),
      ),
    ),
  );

  Widget _allTiles() => Consumer(
    builder: (context, ref, _) {
      final picks = ref.watch(quickPicksProvider), size = QuickTile.sizeOf(context);
      return PageSliver(
        top: 0,
        child: SliverWidthBuilder(
          builder: (context, wide) {
            final across = math.max(1, (wide / (size.width * 1.4)).ceil());
            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: across,
                mainAxisExtent: size.height + Gap.s,
                mainAxisSpacing: QuickTiles.gap,
                crossAxisSpacing: QuickTiles.gap,
              ),
              // Whole rows only, so that none stands alone at the end.
              itemCount: picks.length < across ? picks.length : picks.length ~/ across * across,
              itemBuilder: (_, i) => QuickTile(picks[i], onAdd: _tap),
            );
          },
        ),
      );
    },
  );

  Widget _total() => ColoredBox(
    color: context.pal.bg,
    child: LayoutBuilder(
      builder: (context, box) => Padding(
        padding: EdgeInsets.fromLTRB(
          pageInset(box.maxWidth),
          Gap.l,
          pageInset(box.maxWidth),
          Gap.s,
        ),
        child: const BillTotal(),
      ),
    ),
  );

  Widget _nothing() => EmptyState(
    art: const Spot(SpotKind.search),
    title: 'No products found',
    body: 'Check the spelling',
    action: 'Clear search',
    onAction: _clearSearch,
  );

  Widget _button(TillStep step, Money due) => StepButton(
    step: step.runtimeType,
    label: switch (step) {
      Filling() => 'Take payment',
      Paying(sent: null) => 'Mark as paid',
      Paying() => 'Try again',
      Sold() => 'New sale',
    },
    // The amount goes on to the page of the payment, where it is the largest thing there is.
    trailing: switch (ref.watch(shownTotalProvider)) {
      final total when step is Filling && total.isPositive => '$total',
      _ => null,
    },
    icon: switch (step) {
      Filling() => null,
      Paying() => Icons.check_rounded,
      Sold() => Icons.add_rounded,
    },
    celebrate: step is Paying,
    onPressed: switch (step) {
      Filling() => ref.watch(billViewProvider.select((v) => v.isEmpty)) ? null : _takePayment,
      Paying(:final given) when !given.isZero && given < due => null,
      Paying() => ref.read(tillProvider.notifier).finish,
      Sold() => _next,
    },
  );
}
