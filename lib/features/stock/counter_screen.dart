import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../counter/widgets/notice_bell.dart';
import '../counter/widgets/step_button.dart';
import 'bill.dart';
import 'shelves.dart';
import 'till.dart';
import 'widgets/bill_printer.dart';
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
    // What can be handed over comes before what is sold out.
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
      return _add(context, product);
    }
    // Words with several answers leave the list for a finger to choose from.
    if (!looksLikeBarcode(text) || _find(text).isNotEmpty) return;
    _clearSearch();
    _box.currentState?.play();
    Haptics.error();
    final hidden = byBarcode(ref.read(shelvesProvider), text);
    Toast.show(
      context,
      hidden == null
          ? 'No product has the barcode $text'
          : '${hidden.name} is hidden. Put it on sale first.',
      tone: Tone.bad,
    );
  }

  /// A barcode scanner is a keyboard in a hurry. Nobody should have to tap the search box
  /// before each scan, so whatever is typed on a real keyboard goes there by itself.
  KeyEventResult _onKey(KeyEvent event) {
    if (!_here || event is KeyUpEvent || _inTextField) return KeyEventResult.ignored;
    final text = _typed.text;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter when text.isNotEmpty:
        _enter(text);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.backspace when text.isNotEmpty:
        _type(text.substring(0, text.length - 1));
        return KeyEventResult.handled;
    }
    final keys = HardwareKeyboard.instance;
    final letter = event.character;
    if (letter == null || keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    // A space at the start presses the button that has the focus.
    if (!RegExp(text.isEmpty ? r'^[^\s\x00-\x1F]$' : r'^[^\x00-\x1F]$').hasMatch(letter)) {
      return KeyEventResult.ignored;
    }
    _type('$text$letter');
    return KeyEventResult.handled;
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

  void _add(BuildContext from, Product p) {
    _backToBill();
    final keeper = ref.read(counterBillProvider.notifier);
    final asks =
        p.needsRx && !ref.read(counterBillProvider).rxSeen && !ref.read(billViewProvider).needsRx;
    if (!keeper.add(p)) return sayNoMore(context, p, ref.read(clockProvider)());
    if (from != context) {
      FlyToCart.send(from, a: Color(p.colorA), b: Color(p.colorB)).ignore();
    } else {
      Haptics.tick();
    }
    if (asks) {
      _focus.unfocus();
      askForPrescription(context).ignore();
    }
  }

  /// From the results it is back to the bill, where the new line is on top.
  void _choose(BuildContext from, Product p) {
    _focus.unfocus();
    _clearSearch();
    _add(context, p);
  }

  void _takePayment() {
    final view = ref.read(billViewProvider);
    if (view.short.firstOrNull case final line?) {
      throw AppFault(
        'short',
        line.stock == 0
            ? '${line.product.name} is sold out'
            : 'Only ${line.stock} of ${line.product.name} left',
      );
    }
    if (view.needsRx && !ref.read(counterBillProvider).rxSeen) {
      _askThenPay().ignore();
    } else {
      ref.read(tillProvider.notifier).takePayment();
    }
  }

  Future<void> _askThenPay() async {
    final seen = await askForPrescription(context);
    if (seen && mounted) ref.read(tillProvider.notifier).takePayment();
  }

  void _next() {
    final printer = _printer.currentState;
    printer == null ? ref.read(tillProvider.notifier).next() : printer.tearOff().ignore();
  }

  // ── The page ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.watch(productsProvider);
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
            if (!searching)
              wide ? _allTiles() : SliverToBoxAdapter(child: QuickTiles(onAdd: _add))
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
            hint: MediaQuery.textScalerOf(context).scale(10) < 16 ? 'Search or scan' : 'Search',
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
        child: SliverLayoutBuilder(
          builder: (context, box) {
            final across = math.max(1, (box.crossAxisExtent / (size.width * 1.4)).ceil());
            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: across,
                mainAxisExtent: size.height + Gap.s,
                mainAxisSpacing: Gap.s,
                crossAxisSpacing: Gap.s,
              ),
              // Whole rows only, so that none stands alone at the end.
              itemCount: picks.length < across ? picks.length : picks.length ~/ across * across,
              itemBuilder: (_, i) => QuickTile(picks[i], onAdd: _add),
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
          Gap.m,
          pageInset(box.maxWidth),
          Gap.s,
        ),
        child: const BillTotal(),
      ),
    ),
  );

  Widget _nothing() => EmptyState(
    art: const Spot(SpotKind.search),
    title: 'Nothing found',
    body: 'Check the spelling, or search by ingredient or barcode.',
    action: 'Clear the search',
    onAction: _clearSearch,
  );

  Widget _button(TillStep step, Money due) => StepButton(
    step: step.runtimeType,
    label: switch (step) {
      Filling() => 'Take payment',
      Paying(sent: null) => 'Finish sale',
      Paying() => 'Try again',
      Sold() => 'Next customer',
    },
    icon: switch (step) {
      Filling() => Icons.payments_rounded,
      Paying() => Icons.check_rounded,
      Sold() => Icons.arrow_forward_rounded,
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
